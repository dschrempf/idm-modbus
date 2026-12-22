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
-- A drive that gave way to a run already going
-- ('IDM.Navigator.Schedule.Step.GaveWay') has no @phase@, @write@ or
-- @final@ line, and its @end@ line's @detail@ names the signs. Nor has a
-- @final@ line any other drive that wrote nothing.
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
    entryNames,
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
    signsText,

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
import Data.Aeson.Types (Parser, parseMaybe)
import Data.Bool (bool)
import qualified Data.ByteString as B
import Data.List (intercalate, isSuffixOf)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import Data.Time (NominalDiffTime, ZonedTime)
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Capture (Status (..), WatchLine, parseWatchLine, watchLine, watchRead)
import IDM.Navigator.Capture.Fields (Delivery (..), answeredStatus, delivery, deliveryText, endingText, failureText, hex, number, object, openFailureText, parseHex, parseSoftware, parseSpelled, parseStamp, parseValueOf, refusalText, software, stamp, value)
import IDM.Navigator.Client (Unread)
import IDM.Navigator.Drive (Command (..), DriveEventOn (..), Finish (..), SkipReason (..))
import IDM.Navigator.Duration (positiveSeconds, wholeSeconds)
import IDM.Navigator.Link (LinkEventOn (..))
import IDM.Navigator.Named (compressor1Status)
import IDM.Navigator.Register (Cost (..), Register (..), Value)
import IDM.Navigator.Rounds (Outage (..), RoundEventOver (..))
import IDM.Navigator.Schedule (End (..), LastEnd (..), Phase (..), Surplus (..), boundMax, boundMin, bounds, noLimit, untilOf, untilText)
import IDM.Navigator.Schedule.Drive (Steered (..))
import IDM.Navigator.Schedule.Step (Computation (..), Done (..), Event (..), Sign (..))
import IDM.Navigator.Signals (Interruption (..))
import IDM.Navigator.Software (ModbusVersion, Writability (..))
import IDM.Navigator.Target (SomeTarget (..), Target (..), targetRegister)
import IDM.Navigator.Write (Confirmation (..), Outcome (..), freeTarget, targetAt)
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

-- | Why a write was skipped.
data SkipWhy
  = SkipNoSession
  | SkipNotWritable
  | -- | the round has no read of 4122
    SkipNoDraw
  deriving (Show, Eq, Enum, Bounded)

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
  | -- | the drive gave way to a run already going: the signs of it, as
    -- 'signsText' states them
    EndGaveWay String
  | -- | the exception's text
    EndError String
  deriving (Show, Eq)

-- | What an event's line is, which its @event@ names.
data EntryKind
  = BeginKind
  | SessionKind
  | UnopenedKind
  | LostKind
  | RetiredKind
  | WriteKind
  | SkipKind
  | UnsteppedKind
  | FinalKind
  | PhaseKind
  | StartKind
  | StopKind
  | ExportKind
  | SteerKind
  | SignalKind
  | EndKind
  deriving (Eq, Enum, Bounded)

entryKind :: Entry -> EntryKind
entryKind e = case e of
  BeginLine {} -> BeginKind
  SessionLine {} -> SessionKind
  UnopenedLine _ -> UnopenedKind
  LostLine _ -> LostKind
  RetiredLine _ -> RetiredKind
  WriteLine {} -> WriteKind
  SkipLine {} -> SkipKind
  UnsteppedLine _ -> UnsteppedKind
  FinalLine -> FinalKind
  PhaseLine {} -> PhaseKind
  StartLine -> StartKind
  StopLine -> StopKind
  ExportLine _ -> ExportKind
  SteerLine {} -> SteerKind
  SignalLine _ -> SignalKind
  EndLine _ -> EndKind

kindName :: EntryKind -> String
kindName k = case k of
  BeginKind -> "begin"
  SessionKind -> "session"
  UnopenedKind -> "unopened"
  LostKind -> "lost"
  RetiredKind -> "retired"
  WriteKind -> "write"
  SkipKind -> "skip"
  UnsteppedKind -> "unstepped"
  FinalKind -> "final"
  PhaseKind -> "phase"
  StartKind -> "start"
  StopKind -> "stop"
  ExportKind -> "export"
  SteerKind -> "steer"
  SignalKind -> "signal"
  EndKind -> "end"

-- | The name of an event's line.
entryName :: Entry -> String
entryName = kindName . entryKind

-- | The name of every event's line.
entryNames :: [String]
entryNames = map kindName [minBound ..]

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
      WriteLine t' v o -> [("address", address t'), ("value", value v)] <> spelled "outcome" (outcomeSpelling o)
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
      SteerLine text o -> ("text", E.text text) : spelled "outcome" (steerSpelling o)
      SignalLine name -> [("name", E.string name)]
      EndLine why -> spelled "why" (endSpelling why)
    -- a name, and its @detail@
    spelled key (name, detail) = [(key, E.string name), ("detail", maybe E.null_ E.string detail)]

-- | Read the fields of an event's line, by its name.
parseEntry :: String -> Object -> Parser Entry
parseEntry name o =
  parseSpelled "an event idm-drive writes" kindName [minBound ..] name >>= \k -> case k of
    BeginKind -> BeginLine . fromInteger <$> o .: "pid" <*> o .: "schedule" <*> control <*> o .: "text"
    SessionKind -> SessionLine <$> (o .: "software" >>= parseSoftware) <*> (bool CannotWrite CanWrite <$> o .: "writable")
    UnopenedKind -> UnopenedLine <$> o .: "why"
    LostKind -> LostLine <$> o .: "why"
    RetiredKind -> RetiredLine . realToFrac <$> (o .: "idle" :: Parser Double)
    WriteKind -> do
      t <- target
      WriteLine t <$> (o .: "value" >>= parseValueOf (targetRegister t)) <*> spelled "outcome" "a write's outcome" outcomeSpelling outcomesWith
    SkipKind -> SkipLine <$> target <*> (o .: "why" >>= parseSpelled "a skip" skipText [minBound ..])
    UnsteppedKind -> UnsteppedLine <$> (o .: "outage" >>= parseSpelled "a mark" outageText [NoOutage, InOutage, OutageUnknown])
    FinalKind -> pure FinalLine
    PhaseKind -> PhaseLine <$> o .: "index" <*> (o .: "phase" >>= parsePhase)
    StartKind -> pure StartLine
    StopKind -> pure StopLine
    ExportKind -> fmap ExportLine (Computation <$> o .: "pv" <*> o .: "draw" <*> o .: "export" <*> o .: "written")
    SteerKind -> SteerLine <$> o .: "text" <*> spelled "outcome" "a steer's outcome" steerSpelling steersWith
    SignalKind -> SignalLine <$> o .: "name"
    EndKind -> EndLine <$> spelled "why" "an end" endSpelling endsWith
  where
    control = maybe ControlUnrecorded (maybe NoControl ControlAt) <$> o .:? "control" <|> pure ControlUnrecorded
    target = do
      n <- o .: "address"
      maybe (fail (show n <> ": not a target a drive writes")) pure (targetAt (Address n) >>= \(SomeTarget t) -> freeTarget t)
    -- a name and its @detail@, as the value of those the detail may stand
    -- for that is spelled so
    spelled :: Key -> String -> (a -> (String, Maybe String)) -> (Maybe String -> [a]) -> Parser a
    spelled key what spelling known = do
      given <- o .: key
      detail <- o .: "detail"
      parseSpelled what spelling (known detail) (given, detail)

-- | A mark as an @unstepped@ line spells it.
outageText :: Outage -> String
outageText o = case o of
  NoOutage -> "none"
  InOutage -> "outage"
  OutageUnknown -> "unknown"

-- | Why a write was skipped, as a @skip@ line spells it.
skipText :: SkipWhy -> String
skipText why = case why of
  SkipNoSession -> "no-session"
  SkipNotWritable -> "not-writable"
  SkipNoDraw -> "no-draw"

-- | What came of a write, as its line spells it by its @outcome@ and its
-- @detail@.
outcomeSpelling :: WriteOutcome -> (String, Maybe String)
outcomeSpelling o = case o of
  WriteConfirmed -> ("confirmed", Nothing)
  WriteDidNotStick bytes -> ("did-not-stick", Just (hex bytes))
  WriteUnconfirmed -> ("unconfirmed", Nothing)
  WriteReadBackFailed f -> ("read-back-failed", Just f)
  WriteRefused r -> ("refused", Just r)
  WriteFailed f d -> ("failed", Just (f <> deliveryText d))

-- | The outcomes a write's line with the @detail@ given may hold.
outcomesWith :: Maybe String -> [WriteOutcome]
outcomesWith detail =
  [WriteConfirmed, WriteUnconfirmed]
    <> concat
      [ [WriteReadBackFailed d, WriteRefused d]
          <> [WriteDidNotStick b | Just b <- [parseMaybe parseHex d]]
          <> [WriteFailed f dl | dl <- [NothingSent, WentOut], Just f <- [unsuffixed (deliveryText dl) d]]
      | Just d <- [detail]
      ]
  where
    unsuffixed suffix d
      | suffix `isSuffixOf` d = Just (take (length d - length suffix) d)
      | otherwise = Nothing

-- | What came of a change of phases, as a @steer@ line spells it by its
-- @outcome@ and its @detail@.
steerSpelling :: SteerOutcome -> (String, Maybe String)
steerSpelling o = case o of
  SteerAccepted -> ("accepted", Nothing)
  SteerRefused why -> ("refused", Just why)

-- | The outcomes a @steer@ line with the @detail@ given may hold.
steersWith :: Maybe String -> [SteerOutcome]
steersWith detail = SteerAccepted : map SteerRefused (maybe [] pure detail)

-- | Why the drive ended, as an @end@ line spells it by its @why@ and its
-- @detail@.
endSpelling :: EndWhy -> (String, Maybe String)
endSpelling why = case why of
  EndSchedule -> ("schedule", Nothing)
  EndStop -> ("stop", Nothing)
  EndSignal -> ("signal", Nothing)
  EndGaveWay d -> ("gave-way", Just d)
  EndError d -> ("error", Just d)

-- | The ends an @end@ line with the @detail@ given may hold.
endsWith :: Maybe String -> [EndWhy]
endsWith detail = [EndSchedule, EndStop, EndSignal] <> concat [[EndGaveWay d, EndError d] | Just d <- [detail]]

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
  RoundEvent (LinkDid (SessionOpened s)) -> Right (SessionLine (answeredStatus (softwareOf s)) (writableOn s))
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
  Finished (GaveWay signs) -> EndGaveWay (signsText signs)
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

-- | The signs of a run already going, each with the value read, as the
-- @end@ line and @idm-drive@'s message state them.
signsText :: NonEmpty Sign -> String
signsText = intercalate ", " . map text . NE.toList
  where
    text s = case s of
      CompressorRuns -> on (registerAddress compressor1Status) "1, the compressor on"
      SurplusStands x -> on (addressOf' PvSurplus) (show x <> " kW, above 0")
      LimitStands x -> on (addressOf' HeatPumpPowerLimit) (show x <> " kW, not " <> show noLimit)
    on (Address a) what = show a <> " reads " <> what
    addressOf' = registerAddress . targetRegister

-- | What came of a write, as its line names it.
writeOutcome :: Outcome 'Free -> WriteOutcome
writeOutcome o = case o of
  Sent Confirmed -> WriteConfirmed
  Sent (DidNotStick bytes) -> WriteDidNotStick bytes
  Sent Unconfirmed -> WriteUnconfirmed
  Sent (ReadBackFailed f) -> WriteReadBackFailed (failureText f)
  Refused r -> WriteRefused (refusalText r)
  Failed f -> WriteFailed (failureText f) (delivery f)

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
      Ends (AfterStart n) -> ("after-start", seconds n)
      Ends (For n) -> ("for", seconds n)
      e -> ("until", maybe E.null_ E.string (untilText e))
    seconds = E.integer . toInteger . wholeSeconds

-- | Read what 'phaseKeys' writes.
parsePhase :: A.Value -> Parser (Phase LastEnd)
parsePhase = A.withObject "phase" $ \o -> do
  surplus <- (Constant <$> o .: "surplus") <|> (Export <$> o .: "pv" <*> boundsIn o)
  every <- o .:? "every" >>= traverse positive
  target <- o .:? "target"
  limit <- o .:? "limit"
  end <-
    (o .: "until" >>= \u -> maybe (fail (u <> ": not an end")) pure (untilOf u))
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
