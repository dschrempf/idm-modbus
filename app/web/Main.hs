{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  Main
-- Description :  Read a Navigator 10's web backend, and open or close the Fachmann level
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (ThreadId, myThreadId, throwTo)
import Control.Exception (AsyncException (UserInterrupt), finally, onException)
import Control.Monad (void)
import Data.Aeson (Value (..), encode, object, pairs, (.=))
import Data.Aeson.Encoding (encodingToLazyByteString)
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', newIORef)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (ZonedTime, defaultTimeLocale, formatTime, getZonedTime)
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Software (Mismatch, WebVersion (..), mismatchText)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web
import IDM.Navigator.Web.Fachmann
import IDM.Navigator.Web.Level
import IDM.Navigator.Web.Link (LinkEvent, LinkEventOn (..), SkipReason (..), closeLink, holding, newLink, sessionRequests)
import IDM.Navigator.Web.Rounds (Period (..))
import qualified IDM.Navigator.Web.Rounds as Rounds
import IDM.Navigator.Web.Session
import System.Environment (getArgs, getProgName, lookupEnv)
import System.Exit (ExitCode (..), exitFailure)
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import System.Posix.Signals (Handler (..), Signal, installHandler, sigHUP, sigINT, sigTERM)
import Text.Printf (printf)
import Text.Read (readMaybe)

data Mode
  = -- | the user level, the controller's clock, the notices standing
    Report
  | -- | settings, read for a person
    Show [SettingId]
  | -- | the capture format of @captures\/navigator-10-webwatch-*.jsonl@:
    -- a line per query of a round
    Watch Period [Query] Hold
  | Enter
  | Leave

-- | What a watch does about the user level.
data Hold
  = -- | nothing: it reads at whatever level the controller is at
    AsItIs
  | -- | it enters the Fachmann level, renews it, and leaves it on every exit
    HoldFachmann

-- | Where the PIN comes from, so that it stays out of the shell history and
-- the process list.
pinVariable :: String
pinVariable = "IDM_PIN"

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  (host, mode) <- case args of
    (h : rest) -> (,) (Host h) <$> modeArg rest
    [] -> usage
  pin <- lookupEnv pinVariable >>= maybe (die (pinVariable <> " is not set")) (pure . Pin)
  run host pin mode

modeArg :: [String] -> IO Mode
modeArg args = case args of
  ["--status"] -> pure Report
  ("--show" : ids@(_ : _)) -> Show <$> traverse settingArg ids
  ("--watch" : period : rest) -> do
    p <- periodArg period
    (queries, hold) <- watchArgs rest
    pure (Watch p queries hold)
  ["--enter-fachmann"] -> pure Enter
  ["--leave-fachmann"] -> pure Leave
  _ -> usage

periodArg :: String -> IO Period
periodArg a = case readMaybe a of
  Just n | n > 0 -> pure (Period n)
  _ -> die (a <> ": not a positive whole number of seconds")

-- | The reason is asked first in a round, and makes the settings optional.
watchArgs :: [String] -> IO ([Query], Hold)
watchArgs = flags [] AsItIs
  where
    -- the flags come in either order, each at most once
    flags reason hold args = case args of
      ("--reason" : rest) | null reason -> flags [SystemOverview] hold rest
      ("--fachmann" : rest) | AsItIs <- hold -> flags reason HoldFachmann rest
      (f : _) | f `elem` watchFlags -> die (f <> ": given twice")
      ids
        | null ids && null reason -> usage
        | f : _ <- filter (`elem` watchFlags) ids -> die (f <> ": a flag goes before the settings")
        | otherwise -> (\qs -> (reason <> qs, hold)) <$> traverse (fmap SettingDetail . settingArg) ids
    watchFlags = ["--reason", "--fachmann"]

settingArg :: String -> IO SettingId
settingArg a = case readMaybe a :: Maybe Int of
  -- the controller names a setting in its answer as it spells the id
  Just n | n >= 0 -> pure (SettingId (T.pack (show n)))
  _ -> die (a <> ": not a setting id")

usage :: IO a
usage = do
  name <- getProgName
  hPutStrLn stderr $ "usage: " <> name <> " HOST --status"
  hPutStrLn stderr $ "       " <> name <> " HOST --show SETTING..."
  hPutStrLn stderr $ "       " <> name <> " HOST --watch SECONDS [--reason] [--fachmann] SETTING..."
  hPutStrLn stderr $ "       " <> name <> " HOST --enter-fachmann | --leave-fachmann"
  hPutStrLn stderr ""
  hPutStrLn stderr $ "  " <> pinVariable <> " holds the PIN of the web interface."
  hPutStrLn stderr "  --status prints the user level, the controller's clock, the"
  hPutStrLn stderr "  notices standing, and what the heat pump does and at whose"
  hPutStrLn stderr "  request, by the keys the web interface translates. --show reads"
  hPutStrLn stderr "  settings by the id the settings tree gives them, e.g. 4768 for the"
  hPutStrLn stderr "  sensor values, and names the user level where it does not reach one."
  hPutStrLn stderr "  --watch asks the given settings every SECONDS until interrupted,"
  hPutStrLn stderr "  and prints a line per request: the request, the local time it was"
  hPutStrLn stderr "  asked, and the responses, verbatim but for what names the machine."
  hPutStrLn stderr "  --reason asks the system overview as well, first in every round;"
  hPutStrLn stderr "  its heatpump holds the mode and the request's reason."
  hPutStrLn stderr $ "  --fachmann holds the Fachmann level beside the rounds: it reads the"
  hPutStrLn stderr $ "  user level every " <> show (round holdPeriodSeconds :: Int) <> " s, whatever SECONDS, enters the level, renews"
  hPutStrLn stderr $ "  it " <> show (round (renewAfterSeconds / 60) :: Int) <> " minutes from each entry, and leaves it on every exit"
  hPutStrLn stderr "  where its own entry may stand; a line records each change of level."
  hPutStrLn stderr $ "  It gives up after " <> show tries <> " entries in a row that did not take, and"
  hPutStrLn stderr "  reads on."
  hPutStrLn stderr "  --enter-fachmann sends the code of the controller's clock, from"
  hPutStrLn stderr "  Kunde only; --leave-fachmann acknowledges the notice that level"
  hPutStrLn stderr "  raises, from Fachmann only. The level holds, for the display as"
  hPutStrLn stderr "  well, until it is left or the controller ends it, sixty minutes"
  hPutStrLn stderr "  from the entry."
  hPutStrLn stderr "  Each session first reads the controller's software, which every"
  hPutStrLn stderr "  mode prints and every line of a watch records. Where it is not the"
  hPutStrLn stderr "  software the table describes, a read warns on stderr and the level"
  hPutStrLn stderr "  is left as it is."
  exitFailure
  where
    Tries tries = maxTries

run :: Host -> Pin -> Mode -> IO ()
run host pin mode = case mode of
  Watch period ids hold -> watch host pin period ids hold
  _ -> withSession defaultPace host webPort pin (session mode) >>= either (die . show) pure
  where
    session m s = do
      printf "software    %s\n" (softwareLine (sessionSoftware s))
      case m of
        Report -> do
          warn (sessionView s)
          st <- askStatus s >>= orDie
          printf "user level  %s\nclock       %s\nprotocol    %d\n" (levelText (statusUserLevel st)) (show (statusClock st)) (statusProtocol st)
          standing <- askNotifications s >>= orDie
          mapM_ (\n -> printf "notice      %s %s\n" (codeText (notificationCode n)) (notificationText n)) standing
          op <- askOperation s >>= orDie
          printf "operation   %s\n" (modeText (operationMode op))
          case operationReasons op of
            [] -> putStrLn "reason      none"
            rs -> mapM_ (printf "reason      %s\n" . reasonText) rs
        Show ids -> do
          warn (sessionView s)
          refused <- concat <$> traverse (showSetting s) ids
          if null refused then pure () else exitFailure
        Enter -> writableOrDie s >>= enterFachmann >>= orDie >>= reportEntry
        Leave -> writableOrDie s >>= leaveFachmann >>= orDie >>= reportExit
        Watch {} -> pure ()
    codeText (NotificationCode c) = c

-- | Print a setting, or that the user level does not reach it; the
-- setting, if so.
showSetting :: Session -> SettingId -> IO [SettingId]
showSetting s i =
  askSetting s i >>= \case
    Left (Refused r) -> do
      st <- askStatus s >>= orDie
      let SettingId t = r
      printf "%s not accessible at user level %s\n" t (levelText (statusUserLevel st))
      pure [r]
    r -> [] <$ (orDie r >>= putStr . renderSetting)

softwareLine :: Either Unread WebVersion -> String
softwareLine = either (\u -> "not read: " <> show u) (T.unpack . webVersionText)

mismatch :: Mismatch Unread WebVersion -> String
mismatch = T.unpack . mismatchText (T.pack . show) webVersionText navigator10Software

-- | On the terminal, both versions, where the session read another software
-- than the table describes.
warn :: SessionView -> IO ()
warn = either (hPutStrLn stderr . ("warning: " <>) . mismatch) pure . viewWritable

writableOrDie :: Session -> IO Writable
writableOrDie = either (die . ("refused, nothing sent: " <>) . mismatch) pure . writable

reportEntry :: Entry -> IO ()
reportEntry e = case e of
  AlreadyFachmann -> reportLevel Fachmann
  EntryDeclined n -> die (declined (OtherLevel n))
  EntrySent sent -> reportSent Fachmann sent

reportExit :: Exit -> IO ()
reportExit x = case x of
  AlreadyCustomer -> reportLevel Customer
  ExitDeclined n -> die (exitDeclined n)
  NoNotice -> die noNotice
  ExitSent sent -> reportSent Customer sent

declined :: UserLevel -> String
declined level = "user level " <> levelText level <> ": the code is sent from " <> levelText Customer <> " only"

exitDeclined :: Int -> String
exitDeclined n = "user level " <> levelText (OtherLevel n) <> ": only " <> levelText Fachmann <> " is left"

noNotice :: String
noNotice = "user level " <> levelText Fachmann <> ", but no " <> T.unpack userLevelNotice <> " notice to acknowledge"

-- | Nothing was sent.
reportLevel :: UserLevel -> IO ()
reportLevel = printf "user level  %s\n" . levelText

reportSent :: UserLevel -> Sent -> IO ()
reportSent wanted sent = do
  case sentResponses sent of
    [] -> putStrLn "answer      none"
    responses -> mapM_ (BL.putStrLn . encode) responses
  printf "user level  %s -> %s\n" (levelText (sentBefore sent)) (levelText (sentAfter sent))
  if sentAfter sent == wanted then pure () else die "the level did not change"

renderSetting :: Setting -> String
renderSetting st = header <> body (settingValue st)
  where
    SettingId i = settingId st
    header = printf "%s %s%s\n" i (settingName st) (maybe "" (\(ParameterId p) -> " " <> T.unpack p) (settingParameter st))
    body v = case v of
      SettingFloat x -> printf "  %s\n" (show x)
      SettingInt n -> printf "  %d\n" n
      SettingBool b -> printf "  %s\n" (show b)
      SettingChoice (ChoiceIndex n) -> printf "  choice %d\n" n
      SettingChoice (ChoiceKey k) -> printf "  choice %s\n" k
      SettingInfo rows -> concatMap row rows
      -- the whole detail, so a type can be read before it has a parser
      SettingOther kind whole -> printf "  (type %s, not read)\n  %s\n" kind (T.unpack (TE.decodeUtf8 (BL.toStrict (encode whole))))
    row r = case r of
      InfoReading d l x u -> printf "  %-9s %-40s %10s %s\n" (maybe "" T.unpack d) l (infoText x) u
      InfoCells cs -> "  " <> T.unpack (T.intercalate " | " cs) <> "\n"
    infoText (InfoNumber x) = show x
    infoText (InfoText t) = T.unpack t

modeText :: OperationMode -> String
modeText m = case m of
  OtherMode n -> "mode " <> show n
  _ -> show m

-- | The key, or the value of a bit that has none.
reasonText :: Reason -> String
reasonText r = case r of
  Unnamed b -> "bit " <> show b
  _ -> maybe (show r) T.unpack (reasonKey r)

levelText :: UserLevel -> String
levelText l = case l of
  Customer -> "Kunde (0)"
  Fachmann -> "Fachmann (2)"
  OtherLevel n -> show n

-- | Ask the same queries round after round, a line per request, until
-- interrupted, through a link ("IDM.Navigator.Web.Link") that opens a
-- session again where one has ended.
--
-- Each request a lost session cost is still a line, with an @error@, so the
-- gap is in the capture. Every line carries the software of the session it
-- was asked on, which a new session reads anew.
--
-- At 'HoldFachmann', 'withFachmann' holds the level beside the rounds, on
-- the same link; a change of level is a line of its own, 'levelLine'. The
-- level is left on every exit where the watch's own entry may stand, with
-- SIGINT, SIGTERM and SIGHUP ignored from the first of them on.
watch :: Host -> Pin -> Period -> [Query] -> Hold -> IO ()
watch host pin period queries hold = do
  hSetBuffering stdout LineBuffering
  let opening = open defaultPace host webPort pin
  -- a PIN that is refused now will be refused at every round
  first <- opening
  held <- case (first, hold) of
    (Left e@(NotAuthorized _), _) -> die (show e)
    (Left e, AsItIs) -> Nothing <$ complain (show e)
    -- the level must be read before anything is sent
    (Left e, HoldFachmann) -> die (show e)
    (Right s, AsItIs) -> Just s <$ warn (sessionView s)
    (Right s, HoldFachmann) -> pure (Just s)
  link <- newLink (sessionRequests opening) (holding held)
  let reading :: IO ()
      reading = Rounds.rounds link roundEvent period [Rounds.need queries (const (pure ()))]
  flip finally (closeLink link) $ case hold of
    AsItIs -> reading
    HoldFachmann -> do
      myThreadId >>= interruptOnSignals
      withFachmann link holdEvent (reading `onException` ignoreSignals)
        >>= either (die . notHeldText) pure

-- | A query of a round, or what the link did for it.
roundEvent :: Rounds.RoundEvent -> IO ()
roundEvent e = case e of
  Rounds.AskDone a -> do
    let line = BL.putStrLn . encode . watchLine (Rounds.askedAt a) (Rounds.askedSession a) (Rounds.askedQuery a)
    case Rounds.askedResult a of
      Nothing -> line (Left "not connected")
      Just (Left failure) -> complain (show failure) >> line (Left (show failure))
      Just (Right ms) -> line (Right ms)
  Rounds.LinkDid l -> linkEvent l

-- | What the link did with its session: a new session warns where it reads
-- other software than the table describes.
linkEvent :: LinkEvent -> IO ()
linkEvent l = case l of
  SessionOpened v -> warn v
  SessionNotOpened why -> complain (T.unpack why)
  SessionDropped _ -> pure ()
  SessionRetired _ _ -> pure ()

-- | What the hold of the level did.
holdEvent :: HoldEvent -> IO ()
holdEvent e = case e of
  LevelChanged v change level -> levelLine v change level
  LevelUnread failure -> complain (show failure)
  RenewalNotLeft why -> complain ("leaving to renew: " <> notLeftText why)
  ExitNotLeft why -> complain ("the level was not left: " <> notLeftText why)
  HoldLink l -> linkEvent l

notLeftText :: NotLeft -> String
notLeftText n = case n of
  LeaveUnsent NoSession -> "no session"
  LeaveUnsent SoftwareDiffers -> "the session runs other software than the table describes"
  LeaveDeclined k -> exitDeclined k
  LeaveWithoutNotice -> noNotice
  LeaveFailed failure -> show failure
  LeaveUnchanged level -> "user level " <> levelText level <> ", the level did not change"

notHeldText :: NotHeld SessionView -> String
notHeldText n = case n of
  HeldNoSession -> "no session"
  HeldUnread failure -> show failure
  HeldUnwritable v -> either (("refused, nothing sent: " <>) . mismatch) (const "refused, nothing sent") (viewWritable v)
  HeldAt k -> declined (OtherLevel k)
  HeldNotLeft why -> notLeftText why

-- | Handle SIGINT, SIGTERM and SIGHUP, in place of GHC's default for SIGINT
-- and the system's for SIGHUP, which would end the watch without leaving the
-- level, as where the ssh session it runs in drops. The first of them
-- ignores all three from then on and interrupts the watch, whose leave then
-- runs under the ordinary mask, so that its requests' timeouts still work.
interruptOnSignals :: ThreadId -> IO ()
interruptOnSignals mainThread = do
  fired <- newIORef False
  let on signal interruption = void (installHandler signal (Catch (once fired interruption)) Nothing)
  on sigINT (throwTo mainThread UserInterrupt)
  -- the exit status of a process the signal ended
  on sigTERM (throwTo mainThread (ExitFailure (128 + fromIntegral sigTERM)))
  on sigHUP (throwTo mainThread (ExitFailure (128 + fromIntegral sigHUP)))
  where
    once fired interruption = do
      first <- atomicModifyIORef' fired (\f -> (True, not f))
      if first then ignoreSignals >> interruption else pure ()

-- | Ignore SIGINT, SIGTERM and SIGHUP, also for an exit that no signal began: under
-- the ordinary mask, a second interruption would arrive at the first wait
-- for an answer.
ignoreSignals :: IO ()
ignoreSignals = mapM_ ignore [sigINT, sigTERM, sigHUP]
  where
    ignore :: Signal -> IO ()
    ignore signal = void (installHandler signal Ignore Nothing)

changeText :: Change -> String
changeText c = case c of
  LevelEntered -> "entered"
  LevelLeaving -> "leaving"
  LevelRenewed -> "renewed"
  LevelFellBack -> "fell-back"
  LevelFailed _ -> "failed"
  LevelGaveUp -> "gave-up"
  LevelNotWritable -> "not-writable"
  LevelLeft -> "left"

-- | What went wrong in a change, where something did.
changeError :: Change -> Maybe String
changeError c = case c of
  LevelFailed (AnsweredAt _) -> Just "answered, but the level did not change"
  LevelFailed (Declined n) -> Just (declined (OtherLevel n))
  LevelFailed (FailedWith failure) -> Just (show failure)
  _ -> Nothing

-- | A line of a webwatch for a change of level, beside the lines of its
-- reads. It has no @request@ and no @responses@, so that a reader of the
-- reads skips it.
levelLine ::
  -- | the session the change went out on
  Maybe SessionView ->
  Change ->
  -- | the level the controller reported after the change
  Maybe UserLevel ->
  IO ()
levelLine v change level = do
  t <- getZonedTime
  BL.putStrLn . encodingToLazyByteString . pairs $
    "captured" .= stamp t
      <> "software" .= fmap (softwareJSON . viewSoftware) v
      <> "level" .= changeText change
      <> "userLevel" .= fmap levelText level
      <> "error" .= changeError change

complain :: String -> IO ()
complain = hPutStrLn stderr

-- | A line of a watch: an entry of a @webapi@ capture, with the time to the
-- millisecond, the software of the session, and what went wrong if nothing
-- came back.
watchLine :: ZonedTime -> Maybe SessionView -> Query -> Either String [Value] -> Value
watchLine t v q r =
  object
    [ "request" .= queryJSON q,
      "captured" .= stamp t,
      "software" .= fmap (softwareJSON . viewSoftware) v,
      "responses" .= either (const []) id r,
      "error" .= either Just (const Nothing) r
    ]

-- | The local time, to the millisecond.
stamp :: ZonedTime -> String
stamp = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%S%3Q%Ez"

-- | The version a session read, as a capture records it: the page's string,
-- or why it was not read.
softwareJSON :: Either Unread WebVersion -> Value
softwareJSON = either (\u -> object ["error" .= show u]) (String . webVersionText)

orDie :: Either Failure a -> IO a
orDie = either (die . show) pure

die :: String -> IO a
die m = hPutStrLn stderr m >> exitFailure
