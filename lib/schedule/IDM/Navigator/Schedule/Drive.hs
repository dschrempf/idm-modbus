-- |
-- Module      :  IDM.Navigator.Schedule.Drive
-- Description :  A schedule as a drive: when it steps, and what it sees of a round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What joins a 'Schedule' to "IDM.Navigator.Drive": the registers the step
-- reads, the 'Observation' it makes of a round, the rounds it steps in,
-- whether it gives way to a run already going, and the 'Steering' a person
-- changes its phases by while it runs. @idm-drive@ keeps the link, the
-- signals and the printing.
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
import qualified Data.List.NonEmpty as NE
import IDM.Navigator.Client (Answer (..), Sample (..))
import IDM.Navigator.Drive (DriveOn (..), defaultReopening)
import IDM.Navigator.Duration (Instant, diffInstant)
import IDM.Navigator.Link (SentAt (..))
import IDM.Navigator.Named (compressor1Status, heatPumpElectricPower)
import IDM.Navigator.Register (Register (..))
import IDM.Navigator.Rounds (AskedOver (..), RoundOn, RoundOver (..), askedAt, roundSample)
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Software (Writability (..))
import IDM.Navigator.Target (Target (..), targetRegister)

-- | A round the schedule stepped in, on sessions viewed as @v@.
data SteppedOn v = Stepped
  { -- | the reads of 'observedRegisters' only
    steppedRound :: RoundOn v,
    -- | what the step saw of the round
    steppedObservation :: Observation,
    -- | what the step did besides its commands, in order
    steppedEvents :: [Event]
  }

-- | The registers read every round, beside the schedule's watch: 1100, 4122,
-- 74 and 4108. The step follows the first two; the last two tell a run
-- already going at the start, and record afterwards what someone else wrote.
observedRegisters :: [Register]
observedRegisters = [compressor1Status, heatPumpElectricPower, targetRegister PvSurplus, targetRegister HeatPumpPowerLimit]

-- | When the round's read of 1100 went out, where it asked 1100.
compressorSent :: RoundOn v -> Maybe SentAt
compressorSent r = askedTime <$> askedAt r (registerAddress compressor1Status)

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
data Standing
  = -- | no round has told yet whether a run is already going, so none was
    -- stepped
    Unchecked Progress
  | Running Progress
  | Over

-- | The schedule as a drive, which reads 'observedRegisters' and writes the
-- schedule's finals, and the steering of its phases. It counts its time from
-- when it is made.
--
-- The drive gives way to a run already going: the first round that could
-- write and read all of 1100, 74 and 4108 decides, by 'signsOf'. A sign ends
-- the drive with 'GaveWay' before it wrote anything, so without finals, and
-- without a report; without one that round is the first stepped. A round
-- before it is not stepped, so writes nothing: what the drive wrote itself
-- would be a sign to the next. Later rounds look for no sign.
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
  standing <- newMVar (Unchecked notBegun)
  let settling previous = modifyMVar_ standing $ \st -> pure $ case st of
        Running p -> Running (settle previous p)
        _ -> st
      stepping previous r
        | Just session <- roundSession r,
          writable session == CanWrite = do
            o <- observation clock begun r
            let running p =
                  let (p', es, result) = step s (settle previous p) o
                   in (either (const Over) (const (Running p')) result, (Just es, result))
            (stepped, result) <- modifyMVar standing $ \st -> pure $ case st of
              Over -> (Over, (Nothing, Right []))
              Running p -> running p
              Unchecked p -> case NE.nonEmpty <$> signsOf o of
                Nothing -> (st, (Nothing, Right []))
                Just Nothing -> running p
                Just (Just signs) -> (Over, (Nothing, Left (GaveWay signs)))
            mapM_ (report . Stepped r o) stepped
            pure result
        | otherwise = settling previous >> pure (Right [])
      steering :: Phases -> (Steered -> IO ()) -> IO Steered
      steering ps recorded = modifyMVar standing $ \st -> do
        let steered as p = either (\e -> (st, EndsOnArrival e)) (\p' -> (as p', Accepted)) (steer s ps p)
            (st', r) = case st of
              Unchecked p -> steered Unchecked p
              Running p -> steered Running p
              Over -> (Over, Ending)
        recorded r
        pure (st', r)
      drive' = Drive observedRegisters stepping (finalCommands (scheduleFinal s)) defaultReopening
  pure (drive', Steering steering (modifyMVar_ standing (const (pure Over))))

-- | What the schedule sees of a round: 'observedRegisters', and the time the
-- read of 1100 went out, since the drive began; the time of the step where
-- the round did not ask 1100.
observation :: IO Instant -> Instant -> RoundOn v -> IO Observation
observation clock begun r = do
  at <- maybe clock (pure . sentMonotonic) (compressorSent r)
  pure
    Observation
      { observedAt = SinceBegun (diffInstant at begun),
        observedCompressor = compressorOf =<< readingAt compressor1Status,
        observedDraw = drawOf =<< readingAt heatPumpElectricPower,
        observedSurplus = heldOf =<< readingAt (targetRegister PvSurplus),
        observedLimit = heldOf =<< readingAt (targetRegister HeatPumpPowerLimit)
      }
  where
    readingAt reg = either (const Nothing) (Just . answerReading) . sampleResult =<< roundSample r (registerAddress reg)
