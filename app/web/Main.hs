{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  Main
-- Description :  Read a Navigator 10's web backend, and open or close the Fachmann level
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (ThreadId, myThreadId, threadDelay, throwTo)
import Control.Exception (AsyncException (UserInterrupt), finally)
import Control.Monad (unless, void)
import Data.Aeson (Value (..), encode, object, pairs, (.=))
import Data.Aeson.Encoding (encodingToLazyByteString)
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (ZonedTime, defaultTimeLocale, formatTime, getZonedTime)
import GHC.Clock (getMonotonicTime)
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Software (Mismatch, WebVersion (..), mismatchText)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web
import IDM.Navigator.Web.Fachmann hiding (Change (..))
import IDM.Navigator.Web.Level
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

-- | Seconds from the start of one round of a watch to the start of the next.
newtype Period = Period Int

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
    p@(Period n) <- periodArg period
    (queries, hold) <- watchArgs rest
    case hold of
      HoldFachmann
        | not (periodFits (fromIntegral n)) ->
            die (period <> ": --fachmann renews the level " <> marginText <> " before it ends, and needs a shorter period")
      _ -> pure (Watch p queries hold)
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
  hPutStrLn stderr "  --fachmann reads the user level first in every round, enters the"
  hPutStrLn stderr $ "  Fachmann level, renews it " <> show (round (renewAfterSeconds / 60) :: Int) <> " minutes from each entry, and leaves it"
  hPutStrLn stderr "  on every exit where its own entry may stand; a line records each"
  hPutStrLn stderr $ "  change of level. It gives up after " <> show tries <> " entries in a row that did"
  hPutStrLn stderr $ "  not take, and reads on. It needs SECONDS shorter than " <> marginText <> "."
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

-- | 'renewalMarginSeconds', for a person.
marginText :: String
marginText = show (round renewalMarginSeconds :: Int) <> " s"

run :: Host -> Pin -> Mode -> IO ()
run host pin mode = case mode of
  Watch period ids hold -> watch host pin period ids hold
  _ -> withSession defaultPace host webPort pin (session mode) >>= either (die . show) pure
  where
    session m s = do
      printf "software    %s\n" (softwareLine (sessionSoftware s))
      case m of
        Report -> do
          warn s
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
          warn s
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
warn :: Session -> IO ()
warn s = either (hPutStrLn stderr . ("warning: " <>) . mismatch) (const (pure ())) (writable s)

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
-- interrupted.
--
-- A session that ends is opened again for the next request. Each request it
-- cost is still a line, with an @error@, so the gap is in the capture. Every
-- line carries the software of the session it was asked on, which a new
-- session reads anew.
--
-- At 'HoldFachmann', the level is read first in every round and 'decide'
-- says what to do about it; a change of level is a line of its own,
-- 'levelLine'. A Fachmann level the watch did not enter it reads at, and
-- enters its own once that one falls back. The level is left on every exit where the watch's own entry
-- may stand, its 'Claim', with SIGINT, SIGTERM and SIGHUP ignored from the
-- first of them on.
watch :: Host -> Pin -> Period -> [Query] -> Hold -> IO ()
watch host pin (Period seconds) queries hold = do
  hSetBuffering stdout LineBuffering
  current <- newIORef Nothing
  claim <- newIORef Unclaimed
  -- a PIN that is refused now will be refused at every round
  first <- open defaultPace host webPort pin
  case (first, hold) of
    (Left e@(NotAuthorized _), _) -> die (show e)
    (Left e, AsItIs) -> complain (show e) >> rounds current claim Nothing
    -- the level must be read before anything is sent
    (Left e, HoldFachmann) -> die (show e)
    (Right s, AsItIs) -> warn s >> writeIORef current (Just s) >> rounds current claim Nothing
    (Right s, HoldFachmann) -> do
      writeIORef current (Just s)
      w <- writableOrDie s
      myThreadId >>= interruptOnSignals
      since <- begin w
      rounds current claim (Just (Holding (Tries 0) since))
        `finally` (ignoreSignals >> leaveAtExit host pin current claim)
  where
    rounds current claim h = getMonotonicTime >>= go current claim h
    go current claim h due = do
      now <- getMonotonicTime
      threadDelay (round (max 0 (due - now) * 1e6))
      h' <- maybe (pure Nothing) (levelRound host pin current claim) h
      sweep current queries
      -- a round that overran starts the next at once, without catching up
      getMonotonicTime >>= go current claim h' . max (due + fromIntegral seconds)
    sweep _ [] = pure ()
    sweep current (q : qs) =
      connected host pin current >>= \case
        Nothing -> getZonedTime >>= \t -> line t Nothing q (Left "not connected") >> sweep current qs
        Just s -> do
          t <- getZonedTime
          r <- ask s q
          either (\e -> complain (show e) >> line t (Just s) q (Left (show e))) (line t (Just s) q . Right) r
          dropEnded current s
          sweep current qs
    line t s q r = BL.putStrLn (encode (watchLine t s q r))

-- | The session of the watch, opened again if it has ended.
connected :: Host -> Pin -> IORef (Maybe Session) -> IO (Maybe Session)
connected host pin current =
  readIORef current >>= \case
    Just s -> pure (Just s)
    Nothing -> do
      r <- open defaultPace host webPort pin >>= either (\e -> Nothing <$ complain (show e)) (\s -> Just s <$ warn s)
      r <$ writeIORef current r

-- | Close the session if a request ended it, so that the next opens another.
dropEnded :: IORef (Maybe Session) -> Session -> IO ()
dropEnded current s = ended s >>= maybe (pure ()) (const (close s >> writeIORef current Nothing))

-- | The level before the first round. Kunde is entered in the first round,
-- and Fachmann left now, to be entered 'gapSeconds' later, so that the watch
-- knows when its sixty minutes began. At any other level, or at Fachmann
-- without its notice, the watch exits, having sent nothing.
begin :: Writable -> IO (Since Double)
begin w = do
  level <- statusUserLevel <$> (askStatus s >>= orDie)
  case level of
    Customer -> pure Unentered
    OtherLevel _ -> die (declined level)
    Fachmann ->
      leaveFachmann w >>= orDie >>= \case
        AlreadyCustomer -> pure Unentered
        ExitDeclined n -> die (exitDeclined n)
        NoNotice -> die noNotice
        ExitSent sent
          | sentAfter sent == Customer -> do
              levelLine (Just s) LevelLeaving (Just Customer) Nothing
              Paused <$> getMonotonicTime
          | otherwise -> die ("user level " <> levelText (sentAfter sent) <> ": the level did not change")
  where
    s = writableSession w

-- | Read the level and act on it, first in a round, where the watch stands
-- at instants on the monotonic clock, and keep the 'Claim' for the leave on
-- exit. 'Nothing' once the watch has given up.
levelRound :: Host -> Pin -> IORef (Maybe Session) -> IORef Claim -> Holding Double -> IO (Maybe (Holding Double))
levelRound host pin current claim h@Holding {holdingTries = tries, holdingSince = since} =
  connected host pin current >>= \case
    -- no level read: nothing to decide on
    Nothing -> pure (Just h)
    Just s -> do
      level <- askStatus s >>= either (\e -> Nothing <$ complain (show e)) (pure . Just . statusUserLevel)
      dropEnded current s
      now <- getMonotonicTime
      let w = either (const Nothing) Just (writable s)
          decision = decide (maybe CannotWrite (const CanWrite) w) level (fmap (now -) h)
          noted change = levelLine (Just s) change level Nothing
      case (decision, w) of
        (Hold, _) -> pure (Just h)
        (Unwritable, _) -> Just h {holdingSince = Barred} <$ noted LevelNotWritable
        (GiveUp, _) -> Nothing <$ noted LevelGaveUp
        (FellBack, _) -> Just h {holdingSince = Unentered} <$ (writeIORef claim Unclaimed >> noted LevelFellBack)
        (Try, Just wr) -> Just <$> entry s wr
        (Renew, Just wr) -> Just <$> renewal s wr
        -- 'decide' tries nothing without a 'Writable'
        (_, Nothing) -> pure (Just h)
  where
    entry s wr = do
      started <- getMonotonicTime
      -- an entry interrupted in flight may have gone out
      writeIORef claim Pending
      a <- attempt <$> enterFachmann wr
      writeIORef claim (claimAfter a)
      case a of
        Took -> levelLine (Just s) (took since) (Just Fachmann) Nothing
        Untaken u -> levelLine (Just s) LevelFailed (untakenLevel u) (Just (untakenText u))
        Preempted -> pure ()
      pure (afterTry started tries a)
    untakenLevel u = case u of
      AnsweredAt l -> Just l
      Declined n -> Just (OtherLevel n)
      FailedWith _ -> Nothing
    untakenText u = case u of
      AnsweredAt _ -> "answered, but the level did not change"
      Declined n -> declined (OtherLevel n)
      FailedWith e -> show e
    renewal s wr =
      leaveFachmann wr >>= \case
        Right (ExitSent sent)
          | sentAfter sent == Customer -> do
              writeIORef claim Unclaimed
              levelLine (Just s) LevelLeaving (Just Customer) Nothing
              Holding tries . Paused <$> getMonotonicTime
          | otherwise -> h <$ complain ("leaving to renew: user level " <> levelText (sentAfter sent) <> ", the level did not change")
        -- fell back between the two reads
        Right AlreadyCustomer -> Holding tries Unentered <$ (writeIORef claim Unclaimed >> levelLine (Just s) LevelFellBack (Just Customer) Nothing)
        Right (ExitDeclined n) -> h <$ complain ("leaving to renew: " <> exitDeclined n)
        Right NoNotice -> h <$ complain ("leaving to renew: " <> noNotice)
        Left e -> h <$ complain ("leaving to renew: " <> show e)
    -- the entry that ends a renewal's pause
    took (Paused _) = LevelRenewed
    took _ = LevelEntered

-- | What a try of the leave on exit came to.
data LeaveTry
  = -- | another session could do better: this one could not be opened, or
    -- its request failed
    TryAnother
  | -- | the level read Kunde, and nothing was sent
    FoundCustomer
  | -- | the level was left, or is not to be left: another session, whose
    -- controller answers alike, could not do better
    Finished

-- | Leave the level as the watch ends, where the watch's own entry may
-- stand, on its session or, if that fails, on a new one. Only Fachmann is
-- left: at Kunde, or at another level, nothing is sent. After an entry that
-- did not read Fachmann, Kunde is read again once 'settleMicroseconds' have
-- passed, since the controller may not have applied the entry yet.
leaveAtExit :: Host -> Pin -> IORef (Maybe Session) -> IORef Claim -> IO ()
leaveAtExit host pin current claim =
  readIORef claim >>= \case
    Unclaimed -> pure ()
    Held -> do
      dropInterrupted
      void leaving
    Pending -> do
      dropInterrupted
      leaving >>= \case
        FoundCustomer -> threadDelay settleMicroseconds >> void leaving
        _ -> pure ()
  where
    -- a session the interruption ended would only fail the first try
    dropInterrupted = readIORef current >>= mapM_ (dropEnded current)
    leaving =
      leaveOnce >>= \case
        TryAnother -> do
          readIORef current >>= mapM_ close
          writeIORef current Nothing
          leaveOnce
        r -> pure r
    leaveOnce =
      connected host pin current >>= \case
        Nothing -> TryAnother <$ complain "the level was not left: no session"
        Just s -> case writable s of
          Left m -> Finished <$ complain ("the level was not left: " <> mismatch m)
          Right w ->
            leaveFachmann w >>= \case
              Right (ExitSent sent) -> do
                levelLine (Just s) LevelLeft (Just (sentAfter sent)) Nothing
                unless (sentAfter sent == Customer) (complain "the level did not change")
                pure Finished
              Right AlreadyCustomer -> pure FoundCustomer
              Right (ExitDeclined n) -> Finished <$ complain ("the level was not left: " <> exitDeclined n)
              Right NoNotice -> Finished <$ complain ("the level was not left: " <> noNotice)
              Left e -> TryAnother <$ complain ("the level was not left: " <> show e)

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

-- | A change of level, as a line of a webwatch names it.
data Change
  = LevelEntered
  | -- | a renewal begins
    LevelLeaving
  | LevelRenewed
  | -- | Kunde, or another level, where Fachmann was entered
    LevelFellBack
  | -- | a try that did not take
    LevelFailed
  | LevelGaveUp
  | LevelNotWritable
  | -- | the leave on exit
    LevelLeft

changeText :: Change -> String
changeText c = case c of
  LevelEntered -> "entered"
  LevelLeaving -> "leaving"
  LevelRenewed -> "renewed"
  LevelFellBack -> "fell-back"
  LevelFailed -> "failed"
  LevelGaveUp -> "gave-up"
  LevelNotWritable -> "not-writable"
  LevelLeft -> "left"

-- | A line of a webwatch for a change of level, beside the lines of its
-- reads. It has no @request@ and no @responses@, so that a reader of the
-- reads skips it.
levelLine ::
  Maybe Session ->
  Change ->
  -- | the level the controller reported after the change
  Maybe UserLevel ->
  -- | what went wrong, for 'LevelFailed'
  Maybe String ->
  IO ()
levelLine s change level e = do
  t <- getZonedTime
  BL.putStrLn . encodingToLazyByteString . pairs $
    "captured" .= stamp t
      <> "software" .= fmap (softwareJSON . sessionSoftware) s
      <> "level" .= changeText change
      <> "userLevel" .= fmap levelText level
      <> "error" .= e

complain :: String -> IO ()
complain = hPutStrLn stderr

-- | A line of a watch: an entry of a @webapi@ capture, with the time to the
-- millisecond, the software of the session, and what went wrong if nothing
-- came back.
watchLine :: ZonedTime -> Maybe Session -> Query -> Either String [Value] -> Value
watchLine t s q r =
  object
    [ "request" .= queryJSON q,
      "captured" .= stamp t,
      "software" .= fmap (softwareJSON . sessionSoftware) s,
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
