-- |
-- Module      :  IDM.Navigator.Schedule.Drive
-- Description :  A schedule as a drive: when it steps, and what it sees of a round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What joins a 'Schedule' to "IDM.Navigator.Drive": the registers the step
-- reads, the 'Observation' it makes of a round, and the rounds it steps in.
-- @idm-drive@ keeps the link, the signals and the printing.
module IDM.Navigator.Schedule.Drive
  ( scheduleDrive,
    SteppedOn (..),
    observedRegisters,
    compressorSent,
  )
where

import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (find)
import Data.Maybe (mapMaybe)
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Client (Answer (..), Sample (..))
import IDM.Navigator.Drive (DriveOn (..), defaultReopening)
import IDM.Navigator.Link (SentAt (..))
import IDM.Navigator.Register (Register (..))
import IDM.Navigator.Rounds (AskedOn (..), RoundOn (..), roundSample)
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Step
import qualified IDM.Navigator.Table as Table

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
observedRegisters = mapMaybe (either (const Nothing) Just . Table.readableAt) [1100, 4122]

-- | When the round's read of 1100 went out, where it asked 1100.
compressorSent :: RoundOn v -> Maybe SentAt
compressorSent r = askedTime <$> find ((== Address 1100) . registerAddress . askedRegister) (roundReads r)

-- | The schedule as a drive, which reads 'observedRegisters' and writes the
-- schedule's finals. It counts its time from when it is made.
--
-- A round is stepped only where its session runs the software the table
-- describes, so that its commands can go out. A round that cannot write is
-- not stepped, and the schedule waits for one that can: a phase's 88, which
-- goes in its first round only, is not lost to it. The schedule is fixed
-- before the run, so what its writes came to does not steer it.
scheduleDrive ::
  -- | whether a session runs the software the table describes
  (v -> Bool) ->
  -- | the monotonic clock, the drive's
  IO NominalDiffTime ->
  -- | handed every round the schedule stepped in, its last included
  (SteppedOn v -> IO ()) ->
  Schedule ->
  IO (DriveOn v Done)
scheduleDrive writable clock report s = do
  begun <- clock
  progress <- newIORef notBegun
  let stepping _ r
        | Just session <- roundSession r,
          writable session = do
            o <- observation clock begun r
            (p', es, result) <- (\p -> step s p o) <$> readIORef progress
            writeIORef progress p'
            report (Stepped r o es)
            pure result
        | otherwise = pure (Right [])
  pure (Drive observedRegisters stepping (finalCommands (scheduleFinal s)) defaultReopening)

-- | What the schedule sees of a round: 1100 and 4122, and the time the read
-- of 1100 went out, since the drive began; the time of the step where the
-- round did not ask 1100.
observation :: IO NominalDiffTime -> NominalDiffTime -> RoundOn v -> IO Observation
observation clock begun r = do
  at <- maybe clock (pure . sentMonotonic) (compressorSent r)
  pure
    Observation
      { observedAt = Instant (at - begun),
        observedCompressor = compressorOf =<< readingAt 1100,
        observedDraw = drawOf =<< readingAt 4122
      }
  where
    readingAt a = either (const Nothing) (Just . answerReading) . sampleResult =<< roundSample r (Address a)
