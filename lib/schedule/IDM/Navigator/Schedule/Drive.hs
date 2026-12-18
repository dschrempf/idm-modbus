-- |
-- Module      :  IDM.Navigator.Schedule.Drive
-- Description :  A schedule as a drive: when it steps, and what it sees of a round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What joins a 'Schedule' to "IDM.Navigator.Drive": the registers the step
-- reads, the 'Observation' it makes of a round, the rounds it steps in, and
-- the 'Steering' a person changes its phases by while it runs. @idm-drive@
-- keeps the link, the signals and the printing.
module IDM.Navigator.Schedule.Drive
  ( scheduleDrive,
    Steering (..),
    Steered (..),
    SteppedOn (..),
    observedRegisters,
    compressorSent,
  )
where

import Control.Concurrent.MVar (modifyMVar, modifyMVar_, newMVar)
import Data.List (find)
import IDM.Navigator.Client (Answer (..), Sample (..))
import IDM.Navigator.Drive (DriveOn (..), defaultReopening)
import IDM.Navigator.Duration (Instant, diffInstant)
import IDM.Navigator.Link (SentAt (..))
import IDM.Navigator.Named (compressor1Status, heatPumpElectricPower)
import IDM.Navigator.Register (Register (..))
import IDM.Navigator.Rounds (AskedOn (..), RoundOn (..), roundSample)
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Writability (Writability (..))

-- | A round the schedule stepped in, on sessions viewed as @v@.
data SteppedOn v = Stepped
  { -- | the reads of 'observedRegisters' only
    steppedRound :: RoundOn v,
    -- | what the step saw of the round
    steppedObservation :: Observation,
    -- | what the step did besides its commands, in order
    steppedEvents :: [Event]
  }

-- | The registers the step reads every round, beside the schedule's watch:
-- 1100 and 4122.
observedRegisters :: [Register]
observedRegisters = [compressor1Status, heatPumpElectricPower]

-- | When the round's read of 1100 went out, where it asked 1100.
compressorSent :: RoundOn v -> Maybe SentAt
compressorSent r = askedTime <$> find ((== registerAddress compressor1Status) . registerAddress . askedRegister) (roundReads r)

-- | Changing the phases of a running schedule, from any thread.
data Steering = Steering
  { -- | the phases replace the current phase and every later one from the
    -- next round that steps, as 'IDM.Navigator.Schedule.Step.steer' says.
    -- The action is handed what came of them, and runs before any round
    -- can step on them, and before a round's report of that step: a
    -- program records the change there, so that the lines of the round
    -- that begins the phases follow its record. It runs under the lock a
    -- round steps under, so it should return soon, and it must not steer
    -- again or close the steering.
    steerWith :: Phases -> (Steered -> IO ()) -> IO Steered,
    -- | the schedule takes no more phases: its finals begin
    closeSteering :: IO ()
  }

-- | What came of a change of phases.
data Steered
  = -- | the next round that steps begins them, unless another change or
    -- the drive's end comes first
    Accepted
  | -- | none will: the schedule ended, or its finals began
    Ending
  | -- | none will: they would all end in the round that begins them, and
    -- the schedule with them ('IDM.Navigator.Schedule.Step.steer'); the
    -- end of the last
    EndsOnArrival End
  deriving (Show, Eq)

-- | Where a schedule stands, for a step and a change of phases alike.
data Standing = Running Progress | Over

-- | The schedule as a drive, which reads 'observedRegisters' and writes the
-- schedule's finals, and the steering of its phases. It counts its time from
-- when it is made.
--
-- A round is stepped only where its session runs the software the table
-- describes, so that its commands can go out. A round that cannot write is
-- not stepped, and the schedule waits for one that can. Every round the
-- drive calls it for settles what the commands before it came to
-- ('IDM.Navigator.Schedule.Step.settle'), stepped or not; the drive does
-- not call it for a round in an outage ('IDM.Navigator.Drive.Unstepped'),
-- and hands the next round it calls it for what they came to. So a
-- phase's 88 goes again until a write of it went out, and a 74 that did not
-- go out stays due: a write that failed, was refused or was skipped waits
-- for the next round stepped, not for the next phase or a whole @every@.
-- Beyond that, what the writes came to does not steer the schedule: it is
-- fixed before the run, or changed by a person through the 'Steering'.
scheduleDrive ::
  -- | whether a session runs the software the table describes
  (v -> Writability) ->
  -- | the monotonic clock, the drive's
  IO Instant ->
  -- | handed every round the schedule stepped in, its last included
  (SteppedOn v -> IO ()) ->
  Schedule ->
  IO (DriveOn v Done, Steering)
scheduleDrive writable clock report s = do
  begun <- clock
  standing <- newMVar (Running notBegun)
  let settling previous = modifyMVar_ standing $ \st -> pure $ case st of
        Running p -> Running (settle previous p)
        Over -> Over
      stepping previous r
        | Just session <- roundSession r,
          writable session == CanWrite = do
            o <- observation clock begun r
            stepped <- modifyMVar standing $ \st -> pure $ case st of
              Over -> (Over, Nothing)
              Running p ->
                let (p', es, result) = step s (settle previous p) o
                 in (either (const Over) (const (Running p')) result, Just (es, result))
            case stepped of
              Nothing -> pure (Right [])
              Just (es, result) -> report (Stepped r o es) >> pure result
        | otherwise = settling previous >> pure (Right [])
      steering :: Phases -> (Steered -> IO ()) -> IO Steered
      steering ps recorded = modifyMVar standing $ \st -> do
        let (st', r) = case st of
              Running p -> either (\e -> (Running p, EndsOnArrival e)) (\p' -> (Running p', Accepted)) (steer s ps p)
              Over -> (Over, Ending)
        recorded r
        pure (st', r)
      drive' = Drive observedRegisters stepping (finalCommands (scheduleFinal s)) defaultReopening
  pure (drive', Steering steering (modifyMVar_ standing (const (pure Over))))

-- | What the schedule sees of a round: 1100 and 4122, and the time the read
-- of 1100 went out, since the drive began; the time of the step where the
-- round did not ask 1100.
observation :: IO Instant -> Instant -> RoundOn v -> IO Observation
observation clock begun r = do
  at <- maybe clock (pure . sentMonotonic) (compressorSent r)
  pure
    Observation
      { observedAt = SinceBegun (diffInstant at begun),
        observedCompressor = compressorOf =<< readingAt compressor1Status,
        observedDraw = drawOf =<< readingAt heatPumpElectricPower
      }
  where
    readingAt reg = either (const Nothing) (Just . answerReading) . sampleResult =<< roundSample r (registerAddress reg)
