{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  Main
-- Description :  Read a Navigator 10's web backend, open or close the installer level, and set its clock
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (myThreadId)
import Control.Exception (finally, handle, onException)
import Control.Monad ((>=>))
import Data.Aeson (Value, encode)
import Data.Aeson.Encoding (encodingToLazyByteString)
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', newIORef)
import qualified Data.Text as T
import Data.Time (NominalDiffTime, getZonedTime)
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Capture.Tenacity (Captured (..), Tenacity, capture)
import qualified IDM.Navigator.Capture.Walk as Walk
import IDM.Navigator.Capture.Web (declined, failureText, levelText, nothingSent, unreadAfter)
import qualified IDM.Navigator.Capture.Web as Capture
import IDM.Navigator.Cli (Unparsed (..), captureEnding)
import qualified IDM.Navigator.Cli as Cli
import IDM.Navigator.Cli.Web (Hold (..), LeaveLock (..), Mode (..), webArguments)
import IDM.Navigator.Signals (ignoreSignals, interruptOnSignals, interruptionExitCode)
import IDM.Navigator.Web
import IDM.Navigator.Web.Clock
import IDM.Navigator.Web.Installer
import IDM.Navigator.Web.Level
import IDM.Navigator.Web.Link (Exchange (..), Link, LinkEvent, LinkEventOn (..), Reply (..), SentAt (..), SkipReason (..), WebReply, aroundReply, closeLink, newLink, sessionRequests)
import qualified IDM.Navigator.Web.Link as WL
import IDM.Navigator.Web.Lock (InstallerLock, asLastHolder, installerLock)
import IDM.Navigator.Web.Rounds (Period (..))
import qualified IDM.Navigator.Web.Rounds as Rounds
import IDM.Navigator.Web.Session
import System.Environment (getArgs, getProgName, lookupEnv)
import System.Exit (ExitCode (..), exitFailure, exitSuccess, exitWith)
import System.IO (BufferMode (..), Handle, hFlush, hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import Text.Printf (printf)
import Texts

-- | Where the PIN comes from, so that it stays out of the shell history and
-- the process list.
pinVariable :: String
pinVariable = "IDM_PIN"

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  (host, mode) <- case webArguments args of
    Right parsed -> pure parsed
    Left Help -> usage stdout >> exitSuccess
    Left Usage -> usage stderr >> exitFailure
    Left (Invalid e) -> die e
  pin <- lookupEnv pinVariable >>= maybe (die (pinVariable <> " is not set")) (pure . Pin)
  run host pin mode

usage :: Handle -> IO ()
usage h = do
  name <- getProgName
  hPutStrLn h $ "usage: " <> name <> " HOST --status"
  hPutStrLn h $ "       " <> name <> " HOST --show SETTING..."
  hPutStrLn h $ "       " <> name <> " HOST --notices"
  hPutStrLn h $ "       " <> name <> " HOST --watch SECONDS [--reason] [--installer] SETTING..."
  hPutStrLn h $ "       " <> name <> " HOST [TENACITY] --walk [--installer] [SETTING...]"
  hPutStrLn h $ "       " <> name <> " HOST [TENACITY] --graphs [--installer] [GRAPH...] --span FROM[:STEP[:TO]]..."
  hPutStrLn h $ "       " <> name <> " HOST --enter-installer | --leave-installer [--force]"
  hPutStrLn h $ "       " <> name <> " HOST --set-clock [--force]"
  hPutStrLn h ""
  hPutStrLn h $ "  " <> pinVariable <> " holds the PIN of the web interface."
  hPutStrLn h "  --status prints the user level, the controller's clock, the"
  hPutStrLn h "  notices standing, and what the heat pump does and at whose"
  hPutStrLn h "  request, by the keys the web interface translates. --show reads"
  hPutStrLn h "  settings by the id the settings tree gives them, e.g. 4768 for the"
  hPutStrLn h "  sensor values, and says where the user level does not reach one. A"
  hPutStrLn h "  menu, or an id the settings tree lacks, gets no answer in time, which"
  hPutStrLn h "  it says; --walk reads a menu."
  hPutStrLn h "  --notices prints the display's log of notices, its last 100, a line"
  hPutStrLn h "  per notice, newest first, each with the software and the time it was"
  hPutStrLn h "  asked; the controller shows it at installer level only."
  hPutStrLn h "  --show and --notices read at whatever level the controller is at, and"
  hPutStrLn h "  what it refused once more at installer level: they enter it, trying"
  hPutStrLn h "  as --installer does, and leave it on exit where they entered it and no"
  hPutStrLn h "  other holder on this host holds it; an installer level standing they"
  hPutStrLn h "  read at, and neither renew nor leave. A change of level is a line, on"
  hPutStrLn h "  stderr for --show, among the notices for --notices."
  hPutStrLn h "  --watch asks the given settings every SECONDS until interrupted,"
  hPutStrLn h "  and prints a line per request: the request, the local time it was"
  hPutStrLn h "  asked, and the responses, verbatim but for what names the machine."
  hPutStrLn h "  --reason asks the system overview as well, first in every round;"
  hPutStrLn h "  its heatpump holds the mode and the request's reason."
  hPutStrLn h $ "  --installer holds the installer level beside the rounds: it reads"
  hPutStrLn h $ "  the user level every " <> show (round holdPeriod :: Int) <> " s, whatever SECONDS, enters the level, renews"
  hPutStrLn h $ "  it " <> show (round (renewAfter / 60) :: Int) <> " minutes from each entry or renewal, and leaves it on every"
  hPutStrLn h "  exit where no other holder on this host holds it still; a line"
  hPutStrLn h "  records each change of level. A renewal sends the code again at"
  hPutStrLn h "  installer level, which never leaves the level. A level it finds open"
  hPutStrLn h $ "  it renews at once. It gives up after " <> show tries <> " tries in a row that did not take,"
  hPutStrLn h "  and reads on."
  hPutStrLn h "  The holders on this host share a lock in $XDG_RUNTIME_DIR, which must"
  hPutStrLn h "  be set."
  hPutStrLn h "  --walk asks every page of the web interface, every graph over the last"
  hPutStrLn h "  30 hours and the last eight days, and the settings tree, of which it"
  hPutStrLn h "  reads only the items that hold a value and opens no menu that acts on"
  hPutStrLn h "  the machine, and prints a JSON object: the software, an entry per"
  hPutStrLn h "  request with the responses, verbatim but for what names the machine,"
  hPutStrLn h "  and where the walk stopped, if it did. Given settings, it walks only"
  hPutStrLn h "  the settings tree below each, after the status, which names the user"
  hPutStrLn h "  level: each must be a menu the whole walk opens, which it finds as the"
  hPutStrLn h "  whole walk does, asking the menus above it; the capture names them."
  hPutStrLn h "  --graphs asks the graphs given, or every graph the controller lists,"
  hPutStrLn h "  over each span, its seconds back from now as the controller takes them:"
  hPutStrLn h "  FROM, STEP 0 where not given, which lets the controller choose, and TO,"
  hPutStrLn h "  where given, where the span ends; it prints as --walk does. A graph"
  hPutStrLn h "  answers only its channels of the current level. --installer holds the"
  hPutStrLn h "  level as for --watch, its changes printed on stderr."
  hPutStrLn h "  After the graphs, --walk and --graphs ask the log N2_LOG_HISTORY,"
  hPutStrLn h "  which dates the controller's last restart and answers at installer"
  hPutStrLn h "  level only, and warn where it did not answer."
  hPutStrLn h "  --walk and --graphs are captures that read once."
  mapM_ (hPutStrLn h) Cli.tenacityUsage
  hPutStrLn h "  --enter-installer sends the code of the controller's clock, from"
  hPutStrLn h "  customer level only; --leave-installer acknowledges the notice that"
  hPutStrLn h "  level raises, from installer level only, and refuses where a holder"
  hPutStrLn h "  on this host holds the lock, unless --force. The level holds, for"
  hPutStrLn h "  the display as well, until it is left or the controller ends it,"
  hPutStrLn h "  sixty minutes from the last entry or renewal."
  hPutStrLn h "  --set-clock sets the controller's clock to the host's local time, at"
  hPutStrLn h $ "  customer or installer level, where it is surely more than " <> seconds clockThreshold <> " off and less"
  hPutStrLn h $ "  than " <> minutes clockBound <> "; --force writes it whatever the offset. Where the hour"
  hPutStrLn h "  turns too soon on either clock, it waits for the hour first, since"
  hPutStrLn h "  the code of the installer level is spelled from the controller's"
  hPutStrLn h "  clock. It prints the offset, the controller's clock less the host's,"
  hPutStrLn h "  before and after, and fails where the clock is still off after it."
  hPutStrLn h "  Each session first reads the controller's software, which every"
  hPutStrLn h "  mode prints and every line of a watch records. Where it is not the"
  hPutStrLn h "  software the table describes, a read warns on stderr and the level"
  hPutStrLn h "  is left as it is."
  where
    Tries tries = maxTries

run :: Host -> Pin -> Mode -> IO ()
run host pin mode = case mode of
  Watch period ids hold -> watch host pin period ids hold
  Walk hold tenacity below -> walkCapture host pin hold tenacity below (Walk.walk below)
  Graphs ids spans hold tenacity -> walkCapture host pin hold tenacity [] (\_ -> Walk.graphs spans ids)
  Show ids -> showSettings host pin ids
  Notices -> noticesCapture host pin
  Report -> oneShot host pin report
  Enter -> oneShot host pin (WL.enterInstaller hourWaits >=> written >=> either (die . nothingSent) pure >=> reportEntry)
  SetClock force -> oneShot host pin (WL.setClock force hourWaits >=> written >=> either (die . nothingSent) pure >=> reportClock)
  Leave heed ->
    installerLock host >>= \case
      Nothing -> case heed of
        Overridden -> leaving
        Heeded -> die (noLock <> "; --force leaves the level all the same")
      Just lock -> asLastHolder lock leaving >>= maybe (othersHold heed) pure
  where
    leaving = oneShot host pin (WL.leaveInstaller >=> written >=> either (die . nothingSent) pure >=> reportLeave)
    othersHold heed = case heed of
      Overridden -> complain heldByOthers >> leaving
      Heeded -> die (heldByOthers <> ": nothing sent; --force leaves the level all the same")

-- | Run the action on a link whose first session is opened now, and close
-- the link after.
oneShot :: Host -> Pin -> (Link -> IO a) -> IO a
oneShot host pin action = do
  link <- firstLink host pin Dies
  action link `finally` closeLink link

-- | Print the software, the user level, the controller's clock, the notices
-- standing, and what the heat pump does and at whose request.
report :: Link -> IO ()
report link = do
  (v, st) <- answered status link StatusOverview
  printf "software    %s\n" (softwareLine (viewSoftware v))
  printf "user level  %s\nclock       %s\nprotocol    %d\n" (levelText (statusUserLevel st)) (show (statusClock st)) (statusProtocol st)
  (_, standing) <- answered notifications link NotificationOverview
  mapM_ (\n -> printf "notice      %s %s\n" (codeText (notificationCode n)) (notificationText n)) standing
  (_, op) <- answered operation link SystemOverview
  printf "operation   %s\n" (modeText (operationMode op))
  case operationReasons op of
    [] -> putStrLn "reason      none"
    rs -> mapM_ (printf "reason      %s\n" . reasonText) rs
  where
    codeText (NotificationCode c) = c

-- | A read through the link, and the view of the session it went out on;
-- or the program ends saying why not.
answered :: (Value -> Maybe a) -> Link -> Query -> IO (SessionView, a)
answered parse link q =
  askOn parse link q >>= \case
    Left why -> die why
    Right (v, _, r) -> (,) v <$> orDie r

-- | What a write through the link came to, after the software of the session
-- it went out on; or the program ends saying why it went out on none. A
-- session on other software is refused, which says what a warning would.
written :: WebReply SessionView a -> IO a
written reply = do
  aroundReply writeEvent reply $ case replyResult reply of
    Left NoSession -> die "no session, nothing sent"
    Left (NotWritableOn v) -> printSoftware v >> die ("refused, nothing sent: " <> unwritableText v)
    Right x -> exchangeResult x <$ printSoftware (exchangeSession x)
  where
    printSoftware = printf "software    %s\n" . softwareLine . viewSoftware
    writeEvent l = case l of
      SessionOpened _ -> pure ()
      _ -> linkEvent l

-- | Say that a write waits for the hour to turn, since the code of the
-- installer level is spelled from the controller's clock.
hourWaits :: NominalDiffTime -> IO ()
hourWaits t = complain ("waiting " <> seconds t <> " for the hour to turn")

-- | The lock of the holders of the installer level at the host, or why
-- there is none.
lockOrDie :: Host -> IO InstallerLock
lockOrDie host = installerLock host >>= maybe (die noLock) pure

-- | Read once through a link, at whatever level the controller is at, and
-- what the level refused once more at installer level, 'readAtInstaller',
-- its changes of level printed on the handle given. SIGINT, SIGTERM and
-- SIGHUP interrupt the reads, and are ignored from the first of them on, or
-- from the reads' end, so that nothing cuts the leave short.
once :: Host -> Pin -> Handle -> (Link -> IO (FirstRead a)) -> IO a
once host pin h firstRead = do
  lock <- lockOrDie host
  link <- firstLink host pin Dies
  flip finally (closeLink link) . handle (exitWith . interruptionExitCode) $ do
    myThreadId >>= interruptOnSignals (const (pure ()))
    readAtInstaller lock link (holdEvent h) ignoreSignals (firstRead link)

-- | What a read through the link came to: the session it went out on, when
-- it was sent, and its result; or why it went out on none.
type Asked a = Either String (SessionView, SentAt, Either Failure a)

-- | Read through the link, saying what the link did with its session.
askOn :: (Value -> Maybe a) -> Link -> Query -> IO (Asked a)
askOn parse link q = do
  reply <- WL.askFor parse link q
  aroundReply linkEvent reply . pure $ case replyResult reply of
    Left why -> Left (skipText why)
    Right x -> Right (exchangeSession x, exchangeSent x, exchangeResult x)

-- | Print settings for a person, read as 'once' reads. Exit with failure
-- where a setting was not printed.
showSettings :: Host -> Pin -> [SettingId] -> IO ()
showSettings host pin ids = do
  shown <- once host pin stderr $ \link -> do
    let reading i = (,) i <$> askOn setting link (SettingDetail i)
        refused (_, r) = case r of
          Right (_, _, Left (Refused _)) -> True
          _ -> False
    first <- traverse reading ids
    pure $
      if any refused first
        then SomeRefused first (traverse (\r -> if refused r then reading (fst r) else pure r) first)
        else AllRead first
  case [v | (_, Right (v, _, _)) <- shown] of
    v : _ -> printf "software    %s\n" (softwareLine (viewSoftware v))
    [] -> pure ()
  printed <- traverse (uncurry showSetting) shown
  if and printed then pure () else exitFailure

-- | Print a setting, or why not on stderr. Whether it was printed.
showSetting :: SettingId -> Asked Setting -> IO Bool
showSetting i@(SettingId t) r = case r of
  Right (_, _, Right st) -> True <$ putStr (renderSetting st)
  Right (_, _, Left (Ended NoAnswer)) -> False <$ complain (unansweredText i)
  -- the refusal names the setting
  Right (_, _, Left failure@(Refused _)) -> False <$ complain (failureText failure)
  Right (_, _, Left failure) -> False <$ complain (T.unpack t <> ": " <> failureText failure)
  Left why -> False <$ complain (T.unpack t <> ": " <> why)

-- | Print the display's log of notices, read as 'once' reads, a line per
-- notice, 'Capture.noticeLine', beside the lines of the changes of level,
-- newest first as the controller orders them. Exit with failure where it
-- was not printed.
noticesCapture :: Host -> Pin -> IO ()
noticesCapture host pin = do
  hSetBuffering stdout LineBuffering
  done <- once host pin stdout $ \link -> do
    let reading = askOn noticeLog link NotificationOverview
    first <- reading
    case first of
      Right (_, _, Right LogWithheld) -> pure (SomeRefused (printedLog first) (printedLog <$> reading))
      _ -> pure (AllRead (printedLog first))
  done
  where
    -- printed once the one-shot has exited, with the level left
    printedLog :: Asked NoticeLog -> IO ()
    printedLog r = case r of
      Right (v, sent, Right (Logged ns)) ->
        mapM_ (BL.putStrLn . encodingToLazyByteString . Capture.noticeLine . Capture.NoticeLine (sentLocal sent) (Capture.webSoftware (viewSoftware v))) ns
      Right (_, _, Right LogWithheld) -> die ("the controller withheld the log of notices, which it shows at " <> levelText Installer <> " only")
      Right (_, _, Left failure) -> die (failureText failure)
      Left why -> die why

reportEntry :: Entry -> IO ()
reportEntry e = case e of
  EntryAtInstaller -> reportLevel Installer
  EntryDeclined o -> die (declined o)
  EntrySent sent -> reportSent Installer sent

reportLeave :: Leave -> IO ()
reportLeave x = case x of
  LeaveAtCustomer -> reportLevel Customer
  LeaveDeclined u -> die (unleavableText u)
  LeaveSent sent -> reportSent Customer sent

-- | Nothing was sent.
reportLevel :: UserLevel -> IO ()
reportLevel = printf "user level  %s\n" . levelText

-- | The request went out, or may have.
reportSent :: UserLevel -> LevelSent -> IO ()
reportSent wanted sent = do
  case sentResponses sent of
    Left failure -> putStrLn ("answer      " <> failureText failure)
    Right [] -> putStrLn "answer      none"
    Right responses -> mapM_ (BL.putStrLn . encode) responses
  case sentAfter sent of
    Right after -> do
      printf "user level  %s -> %s\n" (levelText (sentBefore sent)) (levelText after)
      if after == wanted then pure () else die "the level did not change"
    Left failure -> die (unreadAfter failure)

reportClock :: ClockSetting -> IO ()
reportClock c = case c of
  ClockWithin o -> printf "offset      %s, within %s: nothing sent\n" (offsetText o) (seconds clockThreshold)
  ClockBeyond o -> die ("offset " <> offsetText o <> ", possibly past " <> minutes clockBound <> ": nothing sent; check the host's clock, or pass --force")
  ClockDeclined o -> die ("user level " <> levelText (OtherLevel o) <> ": the clock is set at " <> levelText Customer <> " or " <> levelText Installer <> " only")
  ClockWritten sent -> do
    printf "offset      %s\n" (offsetText (clockBefore sent))
    printf "sent        %s\n" (T.unpack (clockText (clockTarget sent)))
    case clockResponses sent of
      Left failure -> putStrLn ("answer      " <> failureText failure)
      Right [] -> putStrLn "answer      none"
      Right responses -> mapM_ (BL.putStrLn . encode) responses
    case clockAfter sent of
      Left failure -> die ("sent, but the offset was not read after it: " <> failureText failure)
      Right after -> do
        printf "offset      %s\n" (offsetText after)
        case judged Judged after of
          Just (ClockWithin _) -> pure ()
          _ -> die "the clock is still off"

-- | Ask the same queries round after round, a line per request, until
-- interrupted, through a link ("IDM.Navigator.Web.Link") that opens a
-- session again where one has ended.
--
-- Each request a lost session cost is still a line, with an @error@, so the
-- gap is in the capture. Every line carries the software of the session it
-- was asked on, which a new session reads anew.
--
-- At 'HoldInstaller', 'withInstaller' holds the level beside the rounds, on
-- the same link; a change of level is a line of its own, 'levelLine'. The
-- level is left on every exit where no other holder on the host holds it,
-- with SIGINT, SIGTERM and SIGHUP ignored from the first of them on.
watch :: Host -> Pin -> Period -> [Query] -> Hold -> IO ()
watch host pin period queries hold = do
  hSetBuffering stdout LineBuffering
  lock <- case hold of
    AsItIs -> pure Nothing
    HoldInstaller -> Just <$> lockOrDie host
  link <- firstLink host pin (openingFails hold)
  let reading :: IO ()
      reading = Rounds.rounds link roundEvent period [Rounds.need queries (const (pure ()))]
  flip finally (closeLink link) $ case lock of
    Nothing -> reading
    Just l -> handle (exitWith . interruptionExitCode) $ do
      myThreadId >>= interruptOnSignals (const (pure ()))
      withInstaller l link (holdEvent stdout) (reading `onException` ignoreSignals)
        >>= either (die . notHeldText) pure

-- | What a failure to open the first session does to a program.
data OpeningFails
  = -- | it is reported, and the link opens a session when first asked
    Complains
  | -- | it ends the program
    Dies

-- | What a failure to open the first session does to a watch or a walk: at
-- 'HoldInstaller' the level must be read before anything is sent.
openingFails :: Hold -> OpeningFails
openingFails hold = case hold of
  AsItIs -> Complains
  HoldInstaller -> Dies

-- | A link whose first session is opened now: a PIN refused now would be
-- refused at every request, so it ends the program, and any other failure
-- as the second argument says. The link's first
-- opening takes the session opened here, and warns where it runs other
-- software.
firstLink :: Host -> Pin -> OpeningFails -> IO Link
firstLink host pin fails = do
  let opening = open defaultPace host webPort pin
  first <- opening
  case (first, fails) of
    (Left e@(NotAuthorized _), _) -> die (failureText e)
    (Left e, Complains) -> complain (failureText e)
    (Left e, Dies) -> die (failureText e)
    (Right _, _) -> pure ()
  pending <- newIORef (either (const Nothing) Just first)
  let handedOver = atomicModifyIORef' pending (\s -> (Nothing, s)) >>= maybe opening (pure . Right)
  newLink (sessionRequests handedOver)

-- | Walk the backend as the body says, through a link, going on past a
-- failed request as the tenacity says, and print the capture,
-- 'Walk.webapiCapture' of the menus given, however the walk ended, SIGINT, SIGTERM and SIGHUP
-- among the ways. At 'HoldInstaller', 'withInstaller' holds the level while
-- it walks, its changes printed on stderr, and the capture is printed before
-- the level is left. Then it says what the walk came to and exits as
-- 'captureEnding' says.
walkCapture :: Host -> Pin -> Hold -> Tenacity -> [SettingId] -> ((String -> IO ()) -> (Query -> IO (Maybe Walk.Entry)) -> IO ()) -> IO ()
walkCapture host pin hold tenacity below body = do
  lock <- case hold of
    AsItIs -> pure Nothing
    HoldInstaller -> Just <$> lockOrDie host
  link <- firstLink host pin (openingFails hold)
  let walking = do
        walked <- capture tenacity systemClocks (Walk.linkAsking linkEvent link) (body (complain . ("warning: " <>)))
        -- nothing cuts the capture short
        ignoreSignals
        BL.putStr (Walk.webapiCapture below walked)
        hFlush stdout
        mapM_ complain (undatedWarning (Walk.restartDating (capturedRecords walked)))
        pure walked
  walked <- flip finally (closeLink link) . handle (exitWith . interruptionExitCode) $ do
    myThreadId >>= interruptOnSignals (const (pure ()))
    case lock of
      Nothing -> walking
      Just l -> withInstaller l link (holdEvent stderr) walking >>= either (die . notHeldText) pure
  let (lines', code) = captureEnding (BL.unpack . encode . queryJSON) Walk.webTexts walked
  mapM_ complain lines'
  if code == ExitSuccess then pure () else exitWith code

-- | A query of a round, or what the link did for it.
roundEvent :: Rounds.RoundEvent -> IO ()
roundEvent e = case e of
  Rounds.ReadDone a -> do
    let line = BL.putStrLn . encodingToLazyByteString . Capture.watchLine . Capture.RequestLine (sentLocal (Rounds.askedTime a)) (Capture.sessionSoftware (fst <$> Rounds.askedSent a)) (Rounds.askedKey a)
    case snd <$> Rounds.askedSent a of
      Nothing -> line (Left "not connected")
      Just (Left failure) -> complain (failureText failure) >> line (Left (failureText failure))
      Just (Right ms) -> line (Right ms)
  Rounds.LinkDid l -> linkEvent l

-- | What the link did with its session: a new session warns where it reads
-- other software than the table describes.
linkEvent :: LinkEvent -> IO ()
linkEvent l = case l of
  SessionOpened v -> Cli.warnWeb v
  SessionNotOpened why -> complain (failureText why)
  SessionOpeningThrew what -> complain what
  SessionDropped _ -> pure ()
  SessionRetired _ _ -> pure ()

-- | What the hold of the level did, a change of level printed on the handle
-- given.
holdEvent :: Handle -> HoldEvent -> IO ()
holdEvent h e = case e of
  LevelChanged v change level -> do
    case change of
      LevelUnread failure -> complain (failureText failure)
      LevelNotWritable -> complain ("the user level is not changed: " <> unwritableText v)
      _ -> pure ()
    levelLine h (Just v) change level
  RenewalNotSent why -> complain ("the renewal sent nothing: " <> notRenewedText why)
  WaitingForLeave -> complain "waiting for another program on this host to leave the installer level"
  LeaveWaits t -> complain ("waiting " <> seconds t <> " to leave the installer level, since a leave sooner after its code does not take")
  ExitNotLeft why -> complain ("the level was not left: " <> notLeftText why)
  LinkDid l -> linkEvent l

-- | Print 'Capture.levelLine', stamped now.
levelLine :: Handle -> Maybe SessionView -> Change -> Maybe UserLevel -> IO ()
levelLine h v change level = do
  t <- getZonedTime
  BL.hPutStrLn h (encodingToLazyByteString (Capture.levelLine (Capture.LevelLine t (Capture.webSoftware . viewSoftware <$> v) (Capture.levelChange (maybe "no session" unwritableText v) change) level)))

complain :: String -> IO ()
complain = hPutStrLn stderr

orDie :: Either Failure a -> IO a
orDie = either (die . failureText) pure

die :: String -> IO a
die m = hPutStrLn stderr m >> exitFailure
