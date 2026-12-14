{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Schedule.Log
-- Description :  The lines idm-drive writes: its reads as a watch writes them, and its events
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What @idm-drive@ prints, as pure functions, so that the test suite checks
-- the lines @tools\/runtable.py@ reads. A read is the line of
-- 'IDM.Navigator.Capture.watchLine'; every other line is an 'Entry', stamped
-- by 'eventLine'. The executable keeps the clocks, the printing and the
-- signals.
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
  ( -- * Event lines
    Entry (..),
    eventLine,
    beginEntry,
    driveEntry,
    stepEntry,
    steerEntry,
    steerRefusal,
    signalEntry,
    endEntry,

    -- * Fields
    phaseKeys,
    address,
  )
where

import Control.Exception (SomeException (..), displayException, fromException)
import Data.Aeson (Key)
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import Data.List (intercalate)
import qualified Data.Text as T
import Data.Time (ZonedTime)
import IDM.Modbus.TCP (Address (..), Failure (..))
import IDM.Navigator.Capture (endingText, hex, number, object, openFailureText, software, stamp, value, watchLineOn)
import IDM.Navigator.Client (Unread)
import IDM.Navigator.Drive (Command (..), DriveEventOn (..), Finish (..), SkipReason (..))
import IDM.Navigator.Link (LinkEventOn (..))
import IDM.Navigator.Register (Cost (..), Register (..))
import IDM.Navigator.Rounds (Outage (..), RoundEventOn (..))
import IDM.Navigator.Schedule (Bounds (..), End (..), Phase (..), Seconds (..), Surplus (..))
import IDM.Navigator.Schedule.Drive (Steered (..))
import IDM.Navigator.Schedule.Step (Computation (..), Done (..), Event (..))
import IDM.Navigator.Signals (Interruption (..))
import IDM.Navigator.Software (ModbusVersion)
import IDM.Navigator.Target (Target, targetRegister)
import IDM.Navigator.Write (Confirmation (..), Outcome (..))
import System.Posix.Types (ProcessID)

-- | An event: its name and its fields, each a JSON value.
data Entry = Entry
  { entryName :: String,
    entryFields :: [(Key, Encoding)]
  }
  deriving (Show, Eq)

-- | The line of an event at the time given.
eventLine :: ZonedTime -> Entry -> Encoding
eventLine t (Entry name fields) = object (("time", stamp t) : ("event", E.string name) : fields)

-- | The first line: the process to send SIGTERM to, the schedule's path, the
-- socket that takes a change of phases, and the schedule's file as read.
beginEntry ::
  ProcessID ->
  FilePath ->
  -- | the socket, where the drive listens on one
  Maybe FilePath ->
  T.Text ->
  Entry
beginEntry pid path control text =
  Entry
    "begin"
    [ ("pid", E.int32 (fromIntegral pid)),
      ("schedule", E.string path),
      ("control", maybe E.null_ E.string control),
      ("text", E.text text)
    ]

-- | What a drive event comes to: a read's line, as a watch writes it, or an
-- event.
driveEntry ::
  -- | the software a session read, by its view
  (v -> Either Unread ModbusVersion) ->
  -- | whether a session runs the software the table describes, by its view
  (v -> Bool) ->
  DriveEventOn v ->
  Either Encoding Entry
driveEntry softwareOf writableOn e = case e of
  RoundEvent (ReadDone a) -> Left (watchLineOn softwareOf a)
  RoundEvent (LinkDid (SessionOpened s)) ->
    Right
      ( Entry
          "session"
          [ ("software", software (Just (softwareOf s))),
            ("writable", E.bool (writableOn s))
          ]
      )
  RoundEvent (LinkDid (SessionNotOpened why)) -> Right (Entry "unopened" [("why", E.string (openFailureText why))])
  RoundEvent (LinkDid (SessionOpeningThrew what)) -> Right (Entry "unopened" [("why", E.string what)])
  RoundEvent (LinkDid (SessionDropped why)) -> Right (Entry "lost" [("why", E.string (endingText why))])
  RoundEvent (LinkDid (SessionRetired _ idle)) -> Right (Entry "retired" [("idle", number (realToFrac idle))])
  Wrote (Command t v) o ->
    Right (Entry "write" ([("address", address t), ("value", value v)] <> outcomeFields o))
  Skipped (Command t _) why ->
    Right (Entry "skip" [("address", address t), ("why", E.text (skipText why))])
  Unstepped o -> Right (Entry "unstepped" [("outage", E.text (outageText o))])
  Finals -> Right (Entry "final" [])
  where
    outageText o = case o of
      NoOutage -> "none"
      InOutage -> "outage"
      OutageUnknown -> "unknown"
    skipText why = case why of
      NoSession -> "no-session"
      NotWritableOn _ -> "not-writable"

-- | What the step did. The executable stamps @start@ and @stop@ with the
-- time the read of 1100 went out, and the rest with the time they are written.
stepEntry :: Event -> Entry
stepEntry e = case e of
  BeganPhase i p -> Entry "phase" [("index", E.int i), ("phase", object (phaseKeys p))]
  CompressorStarted -> Entry "start" []
  CompressorStopped -> Entry "stop" []
  Exported c ->
    Entry
      "export"
      [ ("pv", number (computationPv c)),
        ("draw", number (computationDraw c)),
        ("export", number (computationExport c)),
        ("written", number (computationWritten c))
      ]
  NoDraw t -> Entry "skip" [("address", address t), ("why", E.text "no-draw")]

-- | A change of phases, as its text came, and what came of it: refused
-- where it states no phases, with why, or where the schedule does not take
-- them, by 'steerRefusal'. The @phase@ lines of the round that begins them
-- follow.
steerEntry :: T.Text -> Either [String] Steered -> Entry
steerEntry text result = Entry "steer" (("text", E.text text) : outcome)
  where
    outcome = case either (Just . intercalate "\n") steerRefusal result of
      Nothing -> [("outcome", E.text "accepted"), ("detail", E.null_)]
      Just why -> [("outcome", E.text "refused"), ("detail", E.string why)]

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
      AfterStart (Seconds n) -> "after-start = " <> show n <> " has passed, so it"
      _ -> "its end"

-- | A signal, by its name.
signalEntry :: String -> Entry
signalEntry name = Entry "signal" [("name", E.string name)]

-- | The last line: why the drive ended.
endEntry :: Finish Done -> Entry
endEntry f = Entry "end" $ case f of
  Finished ScheduleDone -> [("why", E.text "schedule"), ("detail", E.null_)]
  Finished Stopped -> [("why", E.text "stop"), ("detail", E.null_)]
  Interrupted e
    | signalled e -> [("why", E.text "signal"), ("detail", E.null_)]
    | otherwise -> [("why", E.text "error"), ("detail", E.string (inner e))]
  where
    -- the exception's own text, without the context GHC 9.10 appends
    inner (SomeException x) = displayException x
    signalled :: SomeException -> Bool
    signalled e = case fromException e of
      Just (Interruption _) -> True
      Nothing -> False

-- | The @outcome@ and @detail@ of a write.
outcomeFields :: Outcome 'Free -> [(Key, Encoding)]
outcomeFields o = case o of
  Sent Confirmed -> plain "confirmed"
  Sent (DidNotStick bytes) -> detailed "did-not-stick" (hex bytes)
  Sent Unconfirmed -> plain "unconfirmed"
  Sent (ReadBackFailed f) -> detailed "read-back-failed" (show f)
  Refused r -> detailed "refused" (show r)
  Failed f -> detailed "failed" (show f <> sent f)
  where
    plain name = [("outcome", E.text name), ("detail", E.null_)]
    detailed name d = [("outcome", E.text name), ("detail", E.string d)]
    sent (Unsent _) = "; nothing was sent"
    sent _ = "; the request went out and may have taken effect"

-- | A phase's keys, as the file names them, and their values, each written
-- as TOML and JSON both write it.
phaseKeys :: Phase -> [(Key, Encoding)]
phaseKeys p =
  surplus
    <> [("every", E.int n) | Just (Seconds n) <- [phaseEvery p]]
    <> [("target", number x) | Just x <- [phaseTarget p]]
    <> [("limit", number x) | Just x <- [phaseLimit p]]
    <> [end]
  where
    surplus = case phaseSurplus p of
      Constant x -> [("surplus", number x)]
      Export pv (Bounds lo hi) ->
        ("pv", number pv) : [("min", number x) | Just x <- [lo]] <> [("max", number x) | Just x <- [hi]]
    end = case phaseEnd p of
      AtStart -> ("until", E.text "start")
      AtStop -> ("until", E.text "stop")
      AfterStart (Seconds n) -> ("after-start", E.int n)
      For (Seconds n) -> ("for", E.int n)

-- | A target's address, as a JSON number.
address :: Target 'Free -> Encoding
address t = let Address a = registerAddress (targetRegister t) in E.word16 a
