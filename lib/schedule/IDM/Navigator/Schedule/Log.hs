{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Schedule.Log
-- Description :  The lines idm-drive writes: its reads as a watch writes them, and its events
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What @idm-drive@ prints, as pure functions, and their parsers, which
-- @idm-runtable@ reads a drive file with. A read is the line of
-- 'IDM.Navigator.Capture.watchLine'; every other line is an 'Entry', stamped
-- by 'eventLine', which 'parseDriveLine' returns as the writer takes it. The
-- executable keeps the clocks, the printing and the signals.
--
-- The schedule is stepped only in a round with a writable session
-- ('IDM.Navigator.Schedule.Drive.scheduleDrive'), so a round that cannot
-- write leaves no line for what it held back: its
-- @session@, @lost@ or @unopened@ line implies it. A @retired@ line, with the
-- seconds the session had been idle, precedes the @session@ line of the one
-- opened in its place. Outside the finals, a
-- @skip@ with @no-session@ follows only a write that lost the session, or
-- an @unopened@ line where the link could not open one for a write, and
-- one with @not-writable@ does not occur. In the finals, @not-writable@
-- says the controller runs other software, or refused its version read: a
-- version read that ended the connection is an @unopened@ line, and the
-- finals open again. On other software the drive does
-- not see the compressor's stop and runs until a signal; an update restarts
-- the controller, which resets 74 and 4108.
--
-- An @unstepped@ line follows the reads of a round the drive did not step
-- for its mark ('IDM.Navigator.Drive.Unstepped'): @outage@ where an alarm
-- code read 20101, the display's notice that it has lost the central unit,
-- and @unknown@ where one was not read on a session that stands. Every
-- other round is marked none, or unknown after its @lost@ or @unopened@
-- line, and leaves no line for it.
--
-- A @steer@ line is written as a change of phases comes, and the @phase@
-- lines of the round that begins them follow it: none where that round
-- does not come, as on other software or where the drive ends first.
module IDM.Navigator.Schedule.Log
  ( -- * Lines
    DriveLine (..),
    driveLine,
    parseDriveLine,

    -- * Event lines
    Entry (..),
    Control (..),
    WriteOutcome (..),
    Delivery (..),
    SkipWhy (..),
    SteerOutcome (..),
    EndWhy (..),
    entryName,
    outageText,
    eventLine,
    parseEntry,
    beginEntry,
    driveEntry,
    stepEntry,
    steerEntry,
    steerRefusal,
    signalEntry,
    endEntry,

    -- * Fields
    phaseKeys,
    parsePhase,
    address,
  )
where

import Control.Applicative ((<|>))
import Control.Exception (SomeException (..), displayException, fromException)
import Data.Aeson (Key, Object, (.:), (.:?))
import qualified Data.Aeson as A
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import Data.Aeson.Types (Parser)
import Data.Bool (bool)
import qualified Data.ByteString as B
import Data.List (intercalate, isSuffixOf)
import Data.Maybe (listToMaybe)
import qualified Data.Text as T
import Data.Time (NominalDiffTime, ZonedTime)
import IDM.Modbus.TCP (Address (..), Failure (..))
import IDM.Navigator.Capture (Status, WatchLine, parseWatchLine, watchLine, watchRead)
import IDM.Navigator.Capture.Fields (endingText, hex, number, object, openFailureText, parseHex, parseSoftware, parseStamp, parseValueOf, software, stamp, value, versionStatus)
import IDM.Navigator.Client (Unread)
import IDM.Navigator.Drive (Command (..), DriveEventOn (..), Finish (..), SkipReason (..))
import IDM.Navigator.Duration (positiveSeconds, wholeSeconds)
import IDM.Navigator.Link (LinkEventOn (..))
import IDM.Navigator.Register (Cost (..), Register (..), SCost (..), Value)
import IDM.Navigator.Rounds (Outage (..), RoundEventOn (..))
import IDM.Navigator.Schedule (End (..), LastEnd (..), Phase (..), Surplus (..), boundMax, boundMin, bounds)
import IDM.Navigator.Schedule.Drive (Steered (..))
import IDM.Navigator.Schedule.Step (Computation (..), Done (..), Event (..))
import IDM.Navigator.Signals (Interruption (..))
import IDM.Navigator.Software (ModbusVersion)
import IDM.Navigator.Target (SomeTarget (..), Target, targetCost, targetRegister, targets)
import IDM.Navigator.Writability (Writability (..))
import IDM.Navigator.Write (Confirmation (..), Outcome (..))
import System.Posix.Types (ProcessID)

-- | A line of a drive file: a read, as a watch writes it, or an event.
data DriveLine
  = DriveRead WatchLine
  | DriveEvent ZonedTime Entry
  deriving (Show)

-- | A line of a drive file.
driveLine :: DriveLine -> Encoding
driveLine l = case l of
  DriveRead w -> watchLine w
  DriveEvent t e -> eventLine t e

-- | Read what 'driveLine' writes: a line of a drive file, or of a watch,
-- which holds reads only. An event has an @event@.
parseDriveLine :: A.Value -> Parser DriveLine
parseDriveLine = A.withObject "drive line" $ \o -> do
  name <- o .:? "event"
  case name of
    Nothing -> DriveRead <$> parseWatchLine o
    Just n -> DriveEvent <$> (o .: "time" >>= parseStamp) <*> parseEntry n o

-- | An event, by the name of its line.
data Entry
  = -- | the first line: the process to send SIGTERM to, the schedule's
    -- path, the socket that takes a change of phases, and the schedule's file
    -- as read
    BeginLine ProcessID FilePath Control T.Text
  | -- | a session opened, the software it read, and whether the drive may
    -- write on it
    SessionLine (Status ModbusVersion) Writability
  | -- | why the link opened no session
    UnopenedLine String
  | -- | why the session ended
    LostLine String
  | -- | how long the session retired had been idle
    RetiredLine NominalDiffTime
  | WriteLine (Target 'Free) Value WriteOutcome
  | SkipLine (Target 'Free) SkipWhy
  | -- | a round the drive did not step, by its mark
    UnsteppedLine Outage
  | -- | the finals begin
    FinalLine
  | PhaseLine Int (Phase LastEnd)
  | StartLine
  | StopLine
  | ExportLine Computation
  | -- | a change of phases, as its text came, and what came of it
    SteerLine T.Text SteerOutcome
  | -- | a signal, by its name
    SignalLine String
  | -- | the last line
    EndLine EndWhy
  deriving (Show, Eq)

-- | The socket of a @begin@ line.
data Control
  = -- | a line written before 2026-12-13 has no field for it
    ControlUnrecorded
  | NoControl
  | ControlAt FilePath
  deriving (Show, Eq)

-- | What came of a write, as its line names it by its @outcome@ and its
-- @detail@.
data WriteOutcome
  = WriteConfirmed
  | -- | the bytes read back
    WriteDidNotStick B.ByteString
  | WriteUnconfirmed
  | WriteReadBackFailed String
  | WriteRefused String
  | WriteFailed String Delivery
  deriving (Show, Eq)

-- | Whether a failed write went out.
data Delivery
  = NothingSent
  | -- | it may have taken effect
    WentOut
  deriving (Show, Eq)

-- | Why a write was skipped.
data SkipWhy
  = SkipNoSession
  | SkipNotWritable
  | -- | the round has no read of 4122
    SkipNoDraw
  deriving (Show, Eq)

data SteerOutcome
  = SteerAccepted
  | -- | why
    SteerRefused String
  deriving (Show, Eq)

-- | Why the drive ended.
data EndWhy
  = EndSchedule
  | EndStop
  | EndSignal
  | -- | the exception's text
    EndError String
  deriving (Show, Eq)

-- | The name of an event's line.
entryName :: Entry -> String
entryName e = case e of
  BeginLine {} -> "begin"
  SessionLine {} -> "session"
  UnopenedLine _ -> "unopened"
  LostLine _ -> "lost"
  RetiredLine _ -> "retired"
  WriteLine {} -> "write"
  SkipLine {} -> "skip"
  UnsteppedLine _ -> "unstepped"
  FinalLine -> "final"
  PhaseLine {} -> "phase"
  StartLine -> "start"
  StopLine -> "stop"
  ExportLine _ -> "export"
  SteerLine {} -> "steer"
  SignalLine _ -> "signal"
  EndLine _ -> "end"

-- | The line of an event at the time given.
eventLine :: ZonedTime -> Entry -> Encoding
eventLine t e = object (("time", stamp t) : ("event", E.string (entryName e)) : fields)
  where
    fields = case e of
      BeginLine pid path control text ->
        [("pid", E.int32 (fromIntegral pid)), ("schedule", E.string path)]
          <> case control of
            ControlUnrecorded -> []
            NoControl -> [("control", E.null_)]
            ControlAt c -> [("control", E.string c)]
          <> [("text", E.text text)]
      SessionLine sw writable -> [("software", software sw), ("writable", E.bool (writable == CanWrite))]
      UnopenedLine why -> [("why", E.string why)]
      LostLine why -> [("why", E.string why)]
      RetiredLine idle -> [("idle", number (realToFrac idle))]
      WriteLine t' v o -> [("address", address t'), ("value", value v)] <> outcomeFields o
      SkipLine t' why -> [("address", address t'), ("why", E.string (skipText why))]
      UnsteppedLine o -> [("outage", E.string (outageText o))]
      FinalLine -> []
      PhaseLine i p -> [("index", E.int i), ("phase", object (phaseKeys p))]
      StartLine -> []
      StopLine -> []
      ExportLine c ->
        [ ("pv", number (computationPv c)),
          ("draw", number (computationDraw c)),
          ("export", number (computationExport c)),
          ("written", number (computationWritten c))
        ]
      SteerLine text o ->
        ("text", E.text text) : case o of
          SteerAccepted -> [("outcome", E.text "accepted"), ("detail", E.null_)]
          SteerRefused why -> [("outcome", E.text "refused"), ("detail", E.string why)]
      SignalLine name -> [("name", E.string name)]
      EndLine why -> case why of
        EndSchedule -> [("why", E.text "schedule"), ("detail", E.null_)]
        EndStop -> [("why", E.text "stop"), ("detail", E.null_)]
        EndSignal -> [("why", E.text "signal"), ("detail", E.null_)]
        EndError d -> [("why", E.text "error"), ("detail", E.string d)]

-- | Read the fields of an event's line, by its name.
parseEntry :: String -> Object -> Parser Entry
parseEntry name o = case name of
  "begin" -> BeginLine . fromInteger <$> o .: "pid" <*> o .: "schedule" <*> control <*> o .: "text"
  "session" -> SessionLine <$> (o .: "software" >>= parseSoftware) <*> (bool CannotWrite CanWrite <$> o .: "writable")
  "unopened" -> UnopenedLine <$> o .: "why"
  "lost" -> LostLine <$> o .: "why"
  "retired" -> RetiredLine . realToFrac <$> (o .: "idle" :: Parser Double)
  "write" -> do
    t <- target
    WriteLine t <$> (o .: "value" >>= parseValueOf (targetRegister t)) <*> outcome
  "skip" -> SkipLine <$> target <*> (o .: "why" >>= named "a skip" [("no-session", SkipNoSession), ("not-writable", SkipNotWritable), ("no-draw", SkipNoDraw)])
  "unstepped" -> UnsteppedLine <$> (o .: "outage" >>= named "a mark" [(outageText m, m) | m <- [NoOutage, InOutage, OutageUnknown]])
  "final" -> pure FinalLine
  "phase" -> PhaseLine <$> o .: "index" <*> (o .: "phase" >>= parsePhase)
  "start" -> pure StartLine
  "stop" -> pure StopLine
  "export" -> fmap ExportLine (Computation <$> o .: "pv" <*> o .: "draw" <*> o .: "export" <*> o .: "written")
  "steer" -> do
    text <- o .: "text"
    detail <- o .: "detail"
    o .: "outcome" >>= \oc -> case (oc :: String, detail) of
      ("accepted", Nothing) -> pure (SteerLine text SteerAccepted)
      ("refused", Just why) -> pure (SteerLine text (SteerRefused why))
      _ -> fail ("a steer " <> oc <> " with the detail " <> show detail)
  "signal" -> SignalLine <$> o .: "name"
  "end" -> do
    detail <- o .: "detail"
    o .: "why" >>= \why -> case (why :: String, detail) of
      ("schedule", Nothing) -> pure (EndLine EndSchedule)
      ("stop", Nothing) -> pure (EndLine EndStop)
      ("signal", Nothing) -> pure (EndLine EndSignal)
      ("error", Just d) -> pure (EndLine (EndError d))
      _ -> fail ("an end " <> why <> " with the detail " <> show detail)
  _ -> fail (name <> ": not an event idm-drive writes")
  where
    control = maybe ControlUnrecorded (maybe NoControl ControlAt) <$> o .:? "control" <|> pure ControlUnrecorded
    target = do
      n <- o .: "address"
      maybe (fail (show n <> ": not a target a drive writes")) pure (freeTargetAt (Address n))
    outcome = do
      detail <- o .: "detail"
      o .: "outcome" >>= \oc -> case (oc :: String, detail) of
        ("confirmed", Nothing) -> pure WriteConfirmed
        ("did-not-stick", Just d) -> WriteDidNotStick <$> parseHex d
        ("unconfirmed", Nothing) -> pure WriteUnconfirmed
        ("read-back-failed", Just d) -> pure (WriteReadBackFailed d)
        ("refused", Just d) -> pure (WriteRefused d)
        ("failed", Just d)
          | Just f <- unsuffixed nothingSent d -> pure (WriteFailed f NothingSent)
          | Just f <- unsuffixed wentOut d -> pure (WriteFailed f WentOut)
        _ -> fail ("a write " <> oc <> " with the detail " <> show detail)
    unsuffixed suffix d
      | suffix `isSuffixOf` d = Just (take (length d - length suffix) d)
      | otherwise = Nothing
    named :: String -> [(String, a)] -> String -> Parser a
    named what known w = maybe (fail (w <> ": not " <> what)) pure (lookup w known)

-- | The target a drive may write at an address.
freeTargetAt :: Address -> Maybe (Target 'Free)
freeTargetAt a = listToMaybe [t | SomeTarget s <- targets, Just t <- [free s], registerAddress (targetRegister t) == a]
  where
    free :: Target c -> Maybe (Target 'Free)
    free t = case targetCost t of
      SFree -> Just t
      SEepromCycle -> Nothing

-- | A mark as an @unstepped@ line spells it.
outageText :: Outage -> String
outageText o = case o of
  NoOutage -> "none"
  InOutage -> "outage"
  OutageUnknown -> "unknown"

skipText :: SkipWhy -> String
skipText why = case why of
  SkipNoSession -> "no-session"
  SkipNotWritable -> "not-writable"
  SkipNoDraw -> "no-draw"

-- | The first line, as 'BeginLine' says.
beginEntry ::
  ProcessID ->
  FilePath ->
  -- | the socket, where the drive listens on one
  Maybe FilePath ->
  T.Text ->
  Entry
beginEntry pid path control = BeginLine pid path (maybe NoControl ControlAt control)

-- | What a drive event comes to: a read's line, as a watch writes it, or an
-- event.
driveEntry ::
  -- | the software a session read, by its view
  (v -> Either Unread ModbusVersion) ->
  -- | whether a session runs the software the table describes, by its view
  (v -> Writability) ->
  DriveEventOn v ->
  Either WatchLine Entry
driveEntry softwareOf writableOn e = case e of
  RoundEvent (ReadDone a) -> Left (watchRead softwareOf a)
  RoundEvent (LinkDid (SessionOpened s)) -> Right (SessionLine (versionStatus (softwareOf s)) (writableOn s))
  RoundEvent (LinkDid (SessionNotOpened why)) -> Right (UnopenedLine (openFailureText why))
  RoundEvent (LinkDid (SessionOpeningThrew what)) -> Right (UnopenedLine what)
  RoundEvent (LinkDid (SessionDropped why)) -> Right (LostLine (endingText why))
  RoundEvent (LinkDid (SessionRetired _ idle)) -> Right (RetiredLine idle)
  Wrote (Command t v) o -> Right (WriteLine t v (writeOutcome o))
  Skipped (Command t _) why ->
    Right . SkipLine t $ case why of
      NoSession -> SkipNoSession
      NotWritableOn _ -> SkipNotWritable
  Unstepped o -> Right (UnsteppedLine o)
  Finals -> Right FinalLine

-- | What the step did. The executable stamps @start@ and @stop@ with the
-- time the read of 1100 went out, and the rest with the time they are written.
stepEntry :: Event -> Entry
stepEntry e = case e of
  BeganPhase i p -> PhaseLine i p
  CompressorStarted -> StartLine
  CompressorStopped -> StopLine
  Exported c -> ExportLine c
  NoDraw t -> SkipLine t SkipNoDraw

-- | A change of phases, as its text came, and what came of it: refused
-- where it states no phases, with why, or where the schedule does not take
-- them, by 'steerRefusal'. The @phase@ lines of the round that begins them
-- follow.
steerEntry :: T.Text -> Either [String] Steered -> Entry
steerEntry text result =
  SteerLine text (maybe SteerAccepted SteerRefused (either (Just . intercalate "\n") steerRefusal result))

-- | Why the schedule did not take a change of phases, as the @steer@ line
-- and the reply to it say; 'Nothing' where it took them.
steerRefusal :: Steered -> Maybe String
steerRefusal s = case s of
  Accepted -> Nothing
  Ending -> Just "the drive is ending"
  EndsOnArrival e -> Just (cause e <> " ends the last phase in the round that begins it, and the schedule with it, which writes the finals")
  where
    cause e = case e of
      AtStart -> "the compressor has started, so until = \"start\""
      AfterStart n -> "after-start = " <> show (wholeSeconds n) <> " has passed, so it"
      For _ -> "its end"

-- | A signal, by its name.
signalEntry :: String -> Entry
signalEntry = SignalLine

-- | The last line: why the drive ended.
endEntry :: Finish Done -> Entry
endEntry f = EndLine $ case f of
  Finished ScheduleDone -> EndSchedule
  Finished Stopped -> EndStop
  Interrupted e
    | signalled e -> EndSignal
    | otherwise -> EndError (inner e)
  where
    -- the exception's own text, without the context GHC 9.10 appends
    inner (SomeException x) = displayException x
    signalled :: SomeException -> Bool
    signalled e = case fromException e of
      Just (Interruption _) -> True
      Nothing -> False

-- | What came of a write, as its line names it.
writeOutcome :: Outcome 'Free -> WriteOutcome
writeOutcome o = case o of
  Sent Confirmed -> WriteConfirmed
  Sent (DidNotStick bytes) -> WriteDidNotStick bytes
  Sent Unconfirmed -> WriteUnconfirmed
  Sent (ReadBackFailed f) -> WriteReadBackFailed (show f)
  Refused r -> WriteRefused (show r)
  Failed f@(Unsent _) -> WriteFailed (show f) NothingSent
  Failed f -> WriteFailed (show f) WentOut

-- | The @outcome@ and @detail@ of a write.
outcomeFields :: WriteOutcome -> [(Key, Encoding)]
outcomeFields o = case o of
  WriteConfirmed -> plain "confirmed"
  WriteDidNotStick bytes -> detailed "did-not-stick" (hex bytes)
  WriteUnconfirmed -> plain "unconfirmed"
  WriteReadBackFailed f -> detailed "read-back-failed" f
  WriteRefused r -> detailed "refused" r
  WriteFailed f NothingSent -> detailed "failed" (f <> nothingSent)
  WriteFailed f WentOut -> detailed "failed" (f <> wentOut)
  where
    plain name = [("outcome", E.text name), ("detail", E.null_)]
    detailed name d = [("outcome", E.text name), ("detail", E.string d)]

nothingSent, wentOut :: String
nothingSent = "; nothing was sent"
wentOut = "; the request went out and may have taken effect"

-- | A phase's keys, as the file names them, and their values, each written
-- as TOML and JSON both write it.
phaseKeys :: Phase LastEnd -> [(Key, Encoding)]
phaseKeys p =
  surplus
    <> [("every", seconds n) | Just n <- [phaseEvery p]]
    <> [("target", number x) | Just x <- [phaseTarget p]]
    <> [("limit", number x) | Just x <- [phaseLimit p]]
    <> [end]
  where
    surplus = case phaseSurplus p of
      Constant x -> [("surplus", number x)]
      Export pv b ->
        ("pv", number pv) : [("min", number x) | Just x <- [boundMin b]] <> [("max", number x) | Just x <- [boundMax b]]
    end = case phaseEnd p of
      Ends AtStart -> ("until", E.text "start")
      Ends (AfterStart n) -> ("after-start", seconds n)
      Ends (For n) -> ("for", seconds n)
      AtStop -> ("until", E.text "stop")
    seconds = E.integer . toInteger . wholeSeconds

-- | Read what 'phaseKeys' writes.
parsePhase :: A.Value -> Parser (Phase LastEnd)
parsePhase = A.withObject "phase" $ \o -> do
  surplus <- (Constant <$> o .: "surplus") <|> (Export <$> o .: "pv" <*> boundsIn o)
  every <- o .:? "every" >>= traverse positive
  target <- o .:? "target"
  limit <- o .:? "limit"
  end <-
    ( o .: "until" >>= \u -> case (u :: String) of
        "start" -> pure (Ends AtStart)
        "stop" -> pure AtStop
        _ -> fail (u <> ": not an end")
    )
      <|> (Ends . AfterStart <$> (o .: "after-start" >>= positive))
      <|> (Ends . For <$> (o .: "for" >>= positive))
  pure (Phase surplus every target limit end)
  where
    positive n = maybe (fail (show n <> ": not a positive whole number of seconds")) pure (positiveSeconds n)
    boundsIn o = do
      lo <- o .:? "min"
      hi <- o .:? "max"
      maybe (fail "min is above max") pure (bounds lo hi)

-- | A target's address, as a JSON number.
address :: Target 'Free -> Encoding
address t = let Address a = registerAddress (targetRegister t) in E.word16 a
