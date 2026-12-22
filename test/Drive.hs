{-# LANGUAGE DataKinds #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE TupleSections #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Drive
-- Description :  Checks of a drive and of a schedule's drive, against the fake controller
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Drive (driveChecks) where

import Check (Check, expect, inCase, that, timedOut)
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar)
import Control.Exception (SomeException, fromException, throwIO, toException, try)
import Control.Monad (join, when)
import Control.Monad.Trans.State.Strict (State, gets, modify)
import qualified Data.ByteString as B
import Data.Either (rights)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.List (isInfixOf)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import Data.Word (Word16)
import FakeController (Controller (..), FakeSession (..), RoundRequest (..), Seen (..), controller, fakeClocks, fakeLinkIO, inIO, requestedBesideAlarms, requestsOf, saw, seenOf, seenRound)
import IDM.Modbus.TCP.Internal (Address (..), BadAnswer (..), Direction (..), Ending (..), ExceptionCode (..), Failure (..))
import IDM.Navigator.Cli.Output (Printed (..), withOutput)
import IDM.Navigator.Client (OpenFailure)
import IDM.Navigator.Drive (Command (..), DriveEventOn (RoundEvent, Skipped, Wrote), DriveOn (..), DriveRequests (..), Finish (..), ReleasedOn (..), Reopening (..), SkipReason (..), WrittenOn (..), defaultReopening, driveWith, release)
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Duration (delayFor, hoistClocks, timeoutAfter)
import IDM.Navigator.Link (withLinkOn)
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Drive
import IDM.Navigator.Schedule.Parse (parseSchedule)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Software (Writability (..))
import IDM.Navigator.Target
import IDM.Navigator.Write.Core
import Schedule (withPhases)
import Support (Signalled (..), refusedConnect, register, surplusOf, versionEnded, writableWhere)

-- | The checks of a drive against the fake controller.
driveChecks :: IO [Check]
driveChecks = do
  let wrote = [pure (Right [surplusOf 1])]
      done = wrote <> [pure (Left "done")]
  (ended, c0) <- driveAgainst [s1] [] compressorOnReads [] [register 1100] done exampleFinals
  (thrown, c1) <- driveAgainst [s1] [] compressorOnReads [] [register 1100] [pure (Right [surplusOf 1]), throwIO (userError "step")] exampleFinals
  (unopened, c2) <- driveAgainst [] (replicate 5 (Left refusedConnect)) [] [] [register 1100] [pure (Right [surplusOf 1])] exampleFinals
  (other, c3) <- driveAgainst [] [] compressorOnReads [] [register 1100] [pure (Right [surplusOf 1])] exampleFinals
  (_, c4) <- driveAgainst [s1, s2] [] compressorOnReads [Sent Confirmed, Failed (Ended NoAnswer)] [register 1100] wrote exampleFinals
  let firstFinal = SawWrote (Command PvTarget (Real 0)) (Sent Confirmed)
      signalled = toException Signalled
      throwing = Rigged [] (const False) [Right (Sent Confirmed), Left signalled] [Nothing, Just signalled, Just signalled] []
  (reported, c5) <- driveRigged (Rigged [] (\e -> e == SawFinals || e == firstFinal) [] [] []) [s1] [] compressorOnReads [register 1100] done exampleFinals
  (interrupted, c6) <- driveRigged (Rigged [] (const False) [Right (Sent Confirmed), Left signalled] [] []) [s1, s2] [] compressorOnReads [register 1100] done exampleFinals
  (reopened, c7) <- driveRigged throwing [s1, s2] [] compressorOnReads [register 1100] done exampleFinals
  (_, c8) <- driveRigged throwing {riggedOpenings = Nothing : replicate 3 (Just signalled)} [s1] [] compressorOnReads [register 1100] done exampleFinals
  -- s1 goes idle after its write, in the second round's step
  (idled, c9) <-
    rig (Rigged [] (const False) [] [] []) [s1, s2] [] compressorOnReads $ \run rq report -> do
      steps <- newIORef [pure (Right [surplusOf 1]), Left "done" <$ run (modify (\c -> c {controllerIdle = [s1]}))]
      driveWith rq report (period (positiveSecondsOf @10)) [] (Drive [register 1100] (\_ _ -> next steps) exampleFinals defaultReopening)
  let twoRounds = [pure (Right []), pure (Right [])]
  (_, c11) <- driveRigged (Rigged [] (== SawRetired s1 11) [] [] [s1]) [s1, s2] [] compressorOnReads [register 1100] twoRounds exampleFinals
  (_, c12) <- driveRigged (Rigged [] (== SawDropped NoAnswer) [] [] []) [s1, s2] [] [Left (Ended NoAnswer)] [register 1100] twoRounds exampleFinals
  (_, c10) <- driveAgainst [s1, s2] [Right (), Left versionEnded] compressorOnReads [Sent Confirmed, Failed (Ended NoAnswer)] [register 1100] wrote exampleFinals
  (_, c13) <- driveAgainst [s1, s2] [] compressorOnReads [Sent Confirmed, Failed (Ended NoAnswer)] [register 1100] [pure (Right [surplusOf 1]), pure (Right [surplusOf 2]), pure (Left "done")] exampleFinals
  (readNothing, c18) <- driveAgainst [s1] [] [] [] [] [pure (Right [surplusOf 1]), pure (Left "done")] exampleFinals
  let zero = Right (B.pack [0, 0])
      lost20101 = Right (B.pack [0x4e, 0x85])
      fourWords = replicate 4 (Right (B.pack [0, 1]))
      outageSteps = [pure (Right [surplusOf 1]), pure (Right [surplusOf 2]), pure (Left "done")]
  -- the second round's 1952 reads 20101
  (inOutage, c26) <- driveRigged (Rigged (replicate 5 zero <> [zero, lost20101]) (const False) [] [] []) [s1] [] fourWords [register 1100] outageSteps exampleFinals
  -- the first round's 1950 is refused, on a session that stands
  (refusedAlarm, c27) <- driveRigged (Rigged [Left (BadAnswer (DeviceException ServerDeviceFailure))] (const False) [] [] []) [s1] [] fourWords [register 1100] outageSteps exampleFinals
  -- the first round's 1950 loses the session
  (_, c28) <- driveRigged (Rigged [Left (Ended NoAnswer)] (const False) [] [] []) [s1, s2] [] fourWords [register 1100] outageSteps exampleFinals
  -- the first final loses the session, and no opening after it succeeds
  let losing = Rigged [] (const False) [Right (Sent Confirmed), Right (Failed (Ended NoAnswer))] [] []
      noneAfter = Right () : replicate 5 (Left refusedConnect)
  (_, c14) <- driveRiggedWith (Reopening 2 5) losing [s1] noneAfter compressorOnReads [register 1100] wrote exampleFinals
  (_, c29) <- driveRigged losing [s1] noneAfter compressorOnReads [register 1100] wrote exampleFinals
  -- exits before, in and after the first command
  let exits writes steps' = driveRigged (Rigged [] (const False) writes [] []) [s1, s2] [] (compressorOnReads <> compressorOnReads) [register 1100] steps' exampleFinals
  (_, unwrittenEnd) <- exits [] [pure (Left "done")]
  (signalledBefore, unwrittenSignal) <- exits [] [throwIO Signalled]
  (signalledIn, writtenSignal) <- exits [Left signalled] wrote
  (signalledAfter, writtenThenSignal) <- exits [] (wrote <> [throwIO Signalled])
  unsent <- mapM (\o -> snd <$> exits [Right o] done) [Failed (Unsent ConnectionClosed), Refused (NotFinite 1)]
  (_, unanswered) <- exits [Right (Failed (Ended NoAnswer))] done
  (_, deviceRefused) <- exits [Right (Failed (BadAnswer (DeviceException ServerDeviceFailure)))] done
  (_, sentThenUnsent) <- exits [Right (Sent Confirmed), Right (Refused (NotFinite 1))] (wrote <> done)
  (released, c15) <- rig (Rigged [] (const False) [Right (Failed (Ended NoAnswer))] [] []) [s1, s2] [] [] (\_ rq report -> release rq defaultReopening report exampleFinals)
  counted <- newIORef (0 :: Int)
  let threeRounds _ _ = atomicModifyIORef' counted (\k -> (k + 1, if k >= 2 then Left "done" else Right []))
      float = Right (B.pack [0, 0, 0, 0])
      word = Right (B.pack [0, 1])
  (_, c17) <-
    rig (Rigged [] (const False) [] [] []) [s1] [] [float, word, word, float, word] $ \_ rq report ->
      driveWith rq report (period (positiveSecondsOf @10)) [needEvery (every @2) [register 4108] (const (pure ()))] (Drive [register 1100] threeRounds [] defaultReopening)
  (releasedThrowing, c16) <- rig (Rigged [] (const False) [Left signalled] [] []) [s1, s2] [] [] (\_ rq report -> release rq defaultReopening report exampleFinals)
  -- release runs masked, so a timeout bounds only the wait for its thread
  releasedClosed <- do
    outcome <- newEmptyMVar
    _ <- forkIO (rig (Rigged [] (const False) [] [] []) [s1] [] [] (\_ rq report -> ML.closeLink (driveLink rq) >> release rq defaultReopening report exampleFinals) >>= putMVar outcome)
    timeoutAfter 5 (takeMVar outcome)
  let twoPhases =
        either (error . unlines) id . parseSchedule . T.pack $
          withPhases [["target = 1.0", "surplus = 1.0", "until = \"start\""], ["target = -0.5", "surplus = 2.0", "until = \"stop\""]]
      compressorOffRead = Right (B.pack [0, 0])
      compressorOnRead = Right (B.pack [0, 1])
      drawn = Right (B.pack [0, 0, 0, 0])
      -- 74 at -0.5 and 4108 at -1.0, as a drive's finals leave them
      surplusAtRest = Right (B.pack [0, 0, 0xbf, 0])
      limitAtRest = Right (B.pack [0, 0, 0xbf, 0x80])
      atRest = [surplusAtRest, limitAtRest]
      offRound = [compressorOffRead, drawn] <> atRest
      onRound = [compressorOnRead, drawn] <> atRest
      notRead = Left (BadAnswer (DeviceException ServerDeviceFailure))
  steps <- newIORef []
  -- the second round reads Ein, then loses the session on 4122
  (scheduled, c19) <-
    rig (Rigged [] (const False) [] [] []) [s1, s2] [] (offRound <> [compressorOnRead, Left (Ended NoAnswer)] <> onRound <> offRound) $ \run rq report -> do
      begun <- run (gets (Instant . controllerClock))
      (d, _) <- scheduleDrive (writableWhere (`elem` [s1, s2])) (monotonic (driveClocks rq)) (\st -> atomicModifyIORef' steps (\sts -> (st : sts, ()))) twoPhases
      (,) begun <$> driveWith rq report (roundPeriod twoPhases) [] d
  stepped <- reverse <$> readIORef steps
  othersSteps <- newIORef []
  -- on other software, until the report of a second session stops the drive
  (_, c20) <-
    rig (Rigged [] (== SawOpened s2) [] [] []) [] [] (offRound <> onRound) $ \_ rq report -> do
      (d, _) <- scheduleDrive (const CannotWrite) (monotonic (driveClocks rq)) (\st -> atomicModifyIORef' othersSteps (\sts -> (st : sts, ()))) twoPhases
      driveWith rq report (roundPeriod twoPhases) [] d
  steppedOnOthers <- readIORef othersSteps
  steers <- newIORef []
  -- the report of the first round steers in a phase, the next round begins it
  (steeredAfter, c21) <-
    rig (Rigged [] (const False) [] [] []) [s1] [] (offRound <> onRound <> offRound) $ \_ rq report -> do
      rec' <- newIORef Nothing
      let steerOnce st = do
            when (BeganPhase 0 (NE.head (phaseList (schedulePhases twoPhases))) `elem` steppedEvents st) $
              readIORef rec' >>= mapM_ (\steering -> steerWith steering (Phases [] (Phase (Constant 3) Nothing Nothing Nothing AtStop)) (const (pure ())) >>= \r -> atomicModifyIORef' steers (\rs -> (r : rs, ())))
      (d, steering) <- scheduleDrive (const CanWrite) (monotonic (driveClocks rq)) steerOnce twoPhases
      atomicModifyIORef' rec' (const (Just steering, ()))
      finish <- driveWith rq report (roundPeriod twoPhases) [] d
      after <- steerWith steering (Phases [] (Phase (Constant 4) Nothing Nothing Nothing AtStop)) (const (pure ()))
      pure (finish, after)
  steeredBefore <- readIORef steers
  -- the report of the round the compressor starts in steers in a phase
  -- that would end on arrival
  refusals <- newIORef []
  (_, c25) <-
    rig (Rigged [] (const False) [] [] []) [s1] [] (offRound <> onRound <> onRound <> offRound) $ \_ rq report -> do
      rec' <- newIORef Nothing
      let steerAtStart st =
            when (CompressorStarted `elem` steppedEvents st) $
              readIORef rec' >>= mapM_ (\steering -> steerWith steering (Phases [] (Phase (Constant 3) Nothing Nothing Nothing (Ends AtStart))) (const (pure ())) >>= \r -> atomicModifyIORef' refusals (\rs -> (r : rs, ())))
      (d, steering) <- scheduleDrive (const CanWrite) (monotonic (driveClocks rq)) steerAtStart twoPhases
      atomicModifyIORef' rec' (const (Just steering, ()))
      driveWith rq report (roundPeriod twoPhases) [] d
  refused <- readIORef refusals
  -- the record of a change tries to close the steering, which takes the
  -- lock a round steps under
  (_, recording) <- scheduleDrive (const CanWrite) (pure (Instant 0)) (const (pure ())) twoPhases
  records <- newIORef []
  let recordTrying r = do
        closed <- timeoutAfter 0.2 (closeSteering recording)
        atomicModifyIORef' records (\rs -> ((r, closed) : rs, ()))
      phase3 = Phases [] (Phase (Constant 3) Nothing Nothing Nothing AtStop)
  recordedSteer <- timeoutAfter 5 $ do
    accepted <- steerWith recording phase3 recordTrying
    closeSteering recording
    ending <- steerWith recording phase3 (\r -> atomicModifyIORef' records (\rs -> ((r, Just ()) : rs, ())))
    pure (accepted, ending)
  recorded <- reverse <$> readIORef records
  let targeted = either (error . unlines) id . parseSchedule . T.pack $ withPhases [["target = 1.0", "surplus = 1.0", "until = \"stop\""]]
      againAfter outcomes =
        rig (Rigged [] (const False) (map Right outcomes) [] []) [s1, s2] [] (offRound <> onRound <> offRound) $ \_ rq report -> do
          (d, _) <- scheduleDrive (writableWhere (`elem` [s1, s2])) (monotonic (driveClocks rq)) (const (pure ())) targeted
          driveWith rq report (roundPeriod targeted) [] d
  -- 88's write ends the session, and 74 is skipped
  (_, c23) <- againAfter [Failed (Ended NoAnswer)]
  -- 88 is refused, and 74 fails, with the session standing
  (_, c24) <- againAfter [Refused (NotFinite 1), Failed (BadAnswer (DeviceException ServerDeviceFailure))]
  -- the schedule's drive over the rounds' answers: its end, what a change
  -- of phases then comes to, the phases each stepped round began, and the
  -- controller
  let over answers = do
        began <- newIORef []
        (r, c) <- rig (Rigged [] (const False) [] [] []) [s1] [] answers $ \_ rq report -> do
          (d, steering) <- scheduleDrive (const CanWrite) (monotonic (driveClocks rq)) (\st -> atomicModifyIORef' began (\bs -> ([i | BeganPhase i _ <- steppedEvents st] : bs, ()))) targeted
          finish <- driveWith rq report (roundPeriod targeted) [] d
          (,) finish <$> steerWith steering phase3 (const (pure ()))
        (r,c,) . reverse <$> readIORef began
      surplus3 = Right (B.pack [0, 0, 0x40, 0x40])
      limit2 = Right (B.pack [0, 0, 0x40, 0])
      going =
        [ ([compressorOnRead, drawn] <> atRest, CompressorRuns :| []),
          ([compressorOffRead, drawn, surplus3, limitAtRest], SurplusStands 3 :| []),
          ([compressorOffRead, drawn, surplusAtRest, limit2], LimitStands 2 :| []),
          ([compressorOnRead, drawn, surplus3, limit2], CompressorRuns :| [SurplusStands 3, LimitStands 2])
        ]
      -- each without one of 1100, 74 and 4108
      untold = [[notRead, drawn] <> atRest, [compressorOffRead, drawn, notRead, limitAtRest], [compressorOffRead, drawn, surplusAtRest, notRead]]
  gaveWay <- mapM (\(answers, signs) -> (,) signs <$> over answers) going
  toldLater <- mapM (\first' -> over (first' <> offRound <> onRound <> offRound)) untold
  gaveWayLater <- mapM (\first' -> over (first' <> [compressorOffRead, drawn, surplus3, limitAtRest])) untold
  withoutDraw <- over ([compressorOffRead, notRead] <> atRest <> onRound <> offRound)
  signsWhileRunning <- over (offRound <> [compressorOnRead, drawn, surplus3, limit2] <> offRound)
  -- every report queued behind a print that never returns, and a signal in
  -- the second round
  signalSteps <- newIORef [pure (Right [surplusOf 1]), throwIO Signalled]
  let signalStep _ _ = next signalSteps
  queued <-
    timeoutAfter 5 . withOutput 0.1 $ \output ->
      rig (Rigged [] (const False) [] [] []) [s1] [] compressorOnReads $ \_ rq _ ->
        driveWith rq (const (output (delayFor 10))) (period (positiveSecondsOf @10)) [] (Drive [register 1100] signalStep exampleFinals defaultReopening)
  pure
    [ ( "the finals go out in the order 88, 4108, 74, after the step's end, and the session is closed",
        do
          expect (reason ended) (Just "done")
          expect (writesOf c0) ((s1, 74, Real 1) : finalsOn s1)
          expect (dropWhile (/= SawFinals) (seenOf c0)) (SawFinals : [SawWrote cmd (Sent Confirmed) | cmd <- exampleFinals])
          expect (lastOf 1 (requestsOf c0)) [Closing s1]
      ),
      ( "the finals go out after an exception from the step",
        do
          expect (thrownBy thrown) (Just (userError "step"))
          expect (writesOf c1) ((s1, 74, Real 1) : finalsOn s1)
          that "no finals were reported" (SawFinals `elem` seenOf c1)
      ),
      ( "a write with no session, or on a session of other software, is skipped, and a drive that had no other ends without finals",
        do
          expect (reason unopened) (Just "no more steps")
          expect (writesOf c2) []
          expect (skipped c2) [(PvSurplus, NoSession)]
          expect (length [() | SawNotOpened _ <- seenOf c2]) 2
          expect (reason other) (Just "no more steps")
          expect (writesOf c3) []
          expect (skipped c3) [(PvSurplus, NotWritableOn s1)]
          expect (lastOf 1 (requestsOf c3)) [Closing s1]
          mapM_ (\c -> that "finals were reported" (SawFinals `notElem` seenOf c)) [c2, c3]
      ),
      ( "a drive that ends, or is interrupted, before a command may have reached the controller writes no finals",
        do
          signalledBy signalledBefore
          expect (map writesOf [unwrittenEnd, unwrittenSignal]) [[], []]
          -- an unsent and a refused command
          expect (map writesOf unsent) [[(s1, 74, Real 1)], [(s1, 74, Real 1)]]
          mapM_ (\c -> that "finals were reported" (SawFinals `notElem` seenOf c)) (unwrittenEnd : unwrittenSignal : unsent)
          expect (lastOf 1 (requestsOf unwrittenSignal)) [Closing s1]
      ),
      ( "a drive writes its finals once a command may have reached the controller: sent, failed without an answer or by the device's, or interrupted, whatever came after it",
        do
          signalledBy signalledIn
          expect (writesOf writtenSignal) ((s1, 74, Real 1) : finalsOn s2)
          signalledBy signalledAfter
          expect (writesOf writtenThenSignal) ((s1, 74, Real 1) : finalsOn s1)
          expect (writesOf unanswered) ((s1, 74, Real 1) : finalsOn s2)
          expect (writesOf deviceRefused) ((s1, 74, Real 1) : finalsOn s1)
          expect (writesOf sentThenUnsent) ([(s1, 74, Real 1), (s1, 74, Real 1)] <> finalsOn s1)
      ),
      ( "the finals try three openings, 10 s apart, after a session they lost",
        do
          expect (writesOf c29) [(s1, 74, Real 1), (s1, 88, Real 0)]
          expect (skipped c29) [(t, NoSession) | Command t _ <- exampleFinals]
          expect (lastOf 6 (requestsOf c29)) [SleepFor 10, Opening, SleepFor 10, Opening, SleepFor 10, Opening]
      ),
      ( "a drive whose step and needs name no register reads the alarm codes, and writes on their session",
        do
          expect (reason readNothing) (Just "done")
          expect (writesOf c18) ((s1, 74, Real 1) : finalsOn s1)
          expect (skipped c18) []
      ),
      ( "a final whose write lost the session goes again on a session the finals open",
        do
          expect (writesOf c4) ([(s1, 74, Real 1), (s1, 88, Real 0)] <> finalsOn s2)
          that "no loss was reported" (SawDropped NoAnswer `elem` seenOf c4)
          that "the lost session was not closed" (Closing s1 `elem` requestsOf c4)
          expect (lastOf 1 (requestsOf c4)) [Closing s2]
      ),
      ( "a report that throws in the finals stops none of them, and is thrown again after them",
        do
          expect (either fromException (const Nothing) reported) (Just (userError "report"))
          expect (writesOf c5) ((s1, 74, Real 1) : finalsOn s1)
          expect (lastOf 1 (requestsOf c5)) [Closing s1]
      ),
      ( "a final whose write throws, as where a signal lands in its wait, goes again on a new session, and the drive ends Interrupted",
        do
          signalledBy interrupted
          expect (writesOf c6) ([(s1, 74, Real 1), (s1, 88, Real 0)] <> finalsOn s2)
          that "no abandoned session was reported" (SawDropped Abandoned `elem` seenOf c6)
          that "the abandoned session was not closed" (Closing s1 `elem` requestsOf c6)
      ),
      ( "an opening in the finals that throws is a failed one, within the three",
        do
          signalledBy reopened
          expect (writesOf c7) ([(s1, 74, Real 1), (s1, 88, Real 0)] <> finalsOn s2)
          expect (length [() | SawNotOpened _ <- seenOf c7] + length [() | SawOpeningThrew _ <- seenOf c7]) 2
          expect (length [() | Opening <- requestsOf c7]) 4
          expect (length [() | Opening <- requestsOf c8]) 4
          expect (writesOf c8) [(s1, 74, Real 1), (s1, 88, Real 0)]
          expect (skipped c8) [(t, NoSession) | Command t _ <- exampleFinals]
      ),
      ( "the finals retire a session idle past its limit, and write on a new one",
        do
          either (\e -> Left ("threw " <> show e)) (\f -> expect (reason f) (Just "done")) idled
          expect (writesOf c9) ((s1, 74, Real 1) : finalsOn s2)
          that "no retirement was reported" (SawRetired s1 11 `elem` seenOf c9)
          that "the retired session was not closed" (Closing s1 `elem` requestsOf c9)
          expect (lastOf 1 (requestsOf c9)) [Closing s2]
      ),
      ( "the finals count a session whose version read ended the connection as a failed opening, and write on the next",
        do
          expect (writesOf c10) ([(s1, 74, Real 1), (s1, 88, Real 0)] <> finalsOn s2)
          that "the failed opening was not reported" (SawNotOpened versionEnded `elem` seenOf c10)
          expect (skipped c10) []
          expect (lastOf 1 (requestsOf c10)) [Closing s2]
      ),
      ( "the finals wait 10 s before opening in place of a session they lost, and open at once in place of one they retired",
        do
          that ("no wait between the loss and the opening: " <> show (requestsOf c4)) (isInfixOf [Closing s1, SleepFor 10, Opening] (requestsOf c4))
          that ("no wait between the abandonment and the opening: " <> show (requestsOf c6)) (isInfixOf [SleepFor 10, Closing s1, Opening] (requestsOf c6))
          that ("no opening at once after the retirement: " <> show (requestsOf c9)) (isInfixOf [Closing s1, Opening] (requestsOf c9))
      ),
      ( "the step is handed what the commands of the round before came to: their outcomes, or why they were skipped",
        do
          expect [h | SawHanded h <- seenOf c13] [[], [Written (surplusOf 1) (Right (Sent Confirmed))], [Written (surplusOf 2) (Right (Failed (Ended NoAnswer)))]]
          expect [h | SawHanded h <- seenOf c2] [[], [Written (surplusOf 1) (Left NoSession)]]
          expect [h | SawHanded h <- seenOf c3] [[], [Written (surplusOf 1) (Left (NotWritableOn s1))]]
      ),
      ( "after a round marked InOutage the step is not called and nothing is sent; the next round steps, handed what the last commands came to, and the finals go out as ever",
        do
          expect (either (const Nothing) reason inOutage) (Just "done")
          expect [e | e <- seenOf c26, isStepOrUnstep e] [SawHanded [], SawUnstepped InOutage, SawHanded [Written (surplusOf 1) (Right (Sent Confirmed))], SawHanded [Written (surplusOf 2) (Right (Sent Confirmed))]]
          expect (writesOf c26) ([(s1, 74, Real 1), (s1, 74, Real 2)] <> finalsOn s1)
          expect (skipped c26) []
      ),
      ( "a round marked OutageUnknown on a standing session is not stepped either, and one whose alarm codes lost the session is stepped and its commands skipped",
        do
          expect (either (const Nothing) reason refusedAlarm) (Just "done")
          expect [e | e <- seenOf c27, isStepOrUnstep e] [SawUnstepped OutageUnknown, SawHanded [], SawHanded [Written (surplusOf 1) (Right (Sent Confirmed))], SawHanded [Written (surplusOf 2) (Right (Sent Confirmed))]]
          expect (writesOf c27) ([(s1, 74, Real 1), (s1, 74, Real 2)] <> finalsOn s1)
          expect [o | SawUnstepped o <- seenOf c28] []
          expect (skipped c28) [(PvSurplus, NoSession)]
          expect (writesOf c28) ((s2, 74, Real 2) : finalsOn s2)
      ),
      ( "a drive reads a need in the rounds it is due in, and the step's registers in every round",
        expect [a | ReadOn _ (Address a) <- requestedBesideAlarms c17] [4108, 1100, 1100, 4108, 1100]
      ),
      ( "the finals open as many sessions as the drive's reopening says, as far apart",
        do
          expect (length [() | Opening <- requestsOf c14]) 3
          expect (lastOf 4 (requestsOf c14)) [SleepFor 5, Opening, SleepFor 5, Opening]
          expect (skipped c14) [(t, NoSession) | Command t _ <- exampleFinals]
      ),
      ( "release alone writes the finals on a session of its own, again after a loss, and says what each came to",
        do
          case released of
            Left e -> Left ("threw " <> show e)
            Right r -> do
              expect (releasedWrites r) [Written c (Right (Sent Confirmed)) | c <- exampleFinals]
              expect (show (releasedThrown r)) (show (Nothing :: Maybe SomeException))
          expect (take 1 (seenOf c15)) [SawFinals]
          expect (writesOf c15) ((s1, 88, Real 0) : finalsOn s2)
          case releasedThrowing of
            Left e -> Left ("threw " <> show e)
            Right r -> do
              expect (fromException =<< releasedThrown r) (Just Signalled)
              expect (releasedWrites r) [Written c (Right (Sent Confirmed)) | c <- exampleFinals]
          expect (writesOf c16) ((s1, 88, Real 0) : finalsOn s2)
      ),
      ( "release on a closed link skips the finals at once, opening and waiting for nothing",
        case releasedClosed of
          Nothing -> timedOut
          Just (Left e, _) -> Left ("threw " <> show e)
          Just (Right r, c) -> do
            expect (releasedWrites r) [Written cmd (Left NoSession) | cmd <- exampleFinals]
            expect (requestsOf c) []
            expect (skipped c) [(t, NoSession) | Command t _ <- exampleFinals]
      ),
      ( "a schedule steps only in a round that can write, so a phase's 88 waits for one, and none on other software; its observation is stamped with the send time of 1100",
        do
          expect (either (const Nothing) (reason . snd) scheduled) (Just Stopped)
          expect (writesOf c19) ([(s1, 88, Real 1), (s1, 74, Real 1), (s2, 88, Real (-0.5)), (s2, 74, Real 2)] <> finalsOn s2)
          expect (skipped c19) []
          expect (length steppedOnOthers) 0
          expect (writesOf c20) []
          expect (skipped c20) []
          let phases = phaseList (schedulePhases twoPhases)
          expect (map steppedEvents stepped) [[BeganPhase 0 (NE.head phases)], [CompressorStarted, BeganPhase 1 (phases NE.!! 1)], [CompressorStopped]]
          case scheduled of
            Left e -> Left ("threw " <> show e)
            Right (begun, _) ->
              expect
                (map (observedAt . steppedObservation) stepped)
                [SinceBegun (diffInstant (ML.sentMonotonic (askedTime a)) begun) | st <- stepped, a <- roundReads (steppedRound st), registerAddress (askedKey a) == Address 1100]
      ),
      ( "a schedule gives way to the compressor on, 74 above 0 or 4108 other than -1.0 in its first round, sending nothing, finals included, and takes no phases then",
        mapM_
          ( \(signs, (r, c, began)) -> inCase (show signs) $ do
              (finish, after) <- either (\e -> Left ("threw " <> show e)) Right r
              expect (reason finish) (Just (GaveWay signs))
              expect after Ending
              expect began []
              expect (writesOf c) []
              that "finals were reported" (SawFinals `notElem` seenOf c)
              expect (lastOf 1 (requestsOf c)) [Closing s1]
          )
          gaveWay
      ),
      ( "a round without 1100, 74 or 4108 tells the schedule nothing and is not stepped; the next that has them all runs it or gives way",
        do
          mapM_
            ( \(r, c, began) -> do
                expect (either (const Nothing) (reason . fst) r) (Just Stopped)
                expect began [[0], [], []]
                expect (writesOf c) ([(s1, 88, Real 1), (s1, 74, Real 1), (s1, 74, Real 1)] <> finalsOn s1)
            )
            toldLater
          mapM_
            ( \(r, c, began) -> do
                expect (either (const Nothing) (reason . fst) r) (Just (GaveWay (SurplusStands 3 :| [])))
                expect began []
                expect (writesOf c) []
            )
            gaveWayLater
      ),
      ( "a schedule begins without 4122 in its first round, and gives way to no sign in a later one",
        mapM_
          ( \(r, c, _) -> do
              expect (either (const Nothing) (reason . fst) r) (Just Stopped)
              expect (writesOf c) ([(s1, 88, Real 1), (s1, 74, Real 1), (s1, 74, Real 1)] <> finalsOn s1)
          )
          [withoutDraw, signsWhileRunning]
      ),
      ( "phases steered in from a report go out from the next round, and a schedule that ended takes none",
        do
          expect (either (const Nothing) (reason . fst) steeredAfter) (Just Stopped)
          expect steeredBefore [Accepted]
          expect (either (const Nothing) (Just . snd) steeredAfter) (Just Ending)
          expect (writesOf c21) ([(s1, 88, Real 1), (s1, 74, Real 1), (s1, 74, Real 3)] <> finalsOn s1)
      ),
      ( "a schedule's 88 that did not go out goes again in the next round, and its 74 with it, whether the session was lost or stands",
        do
          expect (writesOf c23) ([(s1, 88, Real 1), (s2, 88, Real 1), (s2, 74, Real 1)] <> finalsOn s2)
          expect (skipped c23) [(PvSurplus, NoSession)]
          expect (writesOf c24) ([(s1, 88, Real 1), (s1, 74, Real 1), (s1, 88, Real 1), (s1, 74, Real 1)] <> finalsOn s1)
      ),
      ( "a schedule refuses phases steered in that would end on arrival, and runs on with its own",
        do
          expect refused [EndsOnArrival AtStart]
          expect (writesOf c25) ([(s1, 88, Real 1), (s1, 74, Real 1), (s1, 88, Real (-0.5)), (s1, 74, Real 2), (s1, 74, Real 2)] <> finalsOn s1)
      ),
      ( "a change of phases is recorded with its outcome before the steering answers, under the lock a round steps under",
        case recordedSteer of
          Nothing -> timedOut
          Just steered' -> do
            expect steered' (Accepted, Ending)
            expect recorded [(Accepted, Nothing), (Ending, Just ())]
      ),
      ( "a print that never returns, behind which every report queues, holds back neither the rounds nor a signal's finals",
        case queued of
          Nothing -> timedOut
          Just ((finish, c22), printed) -> do
            expect printed Dropped
            signalledBy finish
            expect (writesOf c22) ((s1, 74, Real 1) : finalsOn s1)
      ),
      ( "a report that throws on a round's retirement or loss of a session leaves it closed",
        do
          that "the retired session was not closed" (Closing s1 `elem` requestsOf c11)
          that "no retirement was reported" (SawRetired s1 11 `elem` seenOf c11)
          that "the lost session was not closed" (Closing s1 `elem` requestsOf c12)
          that "no loss was reported" (SawDropped NoAnswer `elem` seenOf c12)
      )
    ]
  where
    s1 = FakeSession 1
    s2 = FakeSession 2
    compressorOnReads = replicate 2 (Right (B.pack [0, 1]))
    finalsOn s = [(s, 88, Real 0), (s, 4108, Real (-1)), (s, 74, Real (-0.5))]
    reason f = case f of
      Finished r -> Just r
      Interrupted _ -> Nothing
    thrownBy f = case f of
      Finished _ -> Nothing
      Interrupted e -> fromException e
    signalledBy r = case r of
      Right (Interrupted e) -> expect (fromException e) (Just Signalled)
      _ -> Left ("expected Interrupted by Signalled\n      got " <> show r)
    skipped c = [(t, why) | SawSkipped (Command t _) why <- seenOf c]
    isStepOrUnstep e = case e of
      SawHanded _ -> True
      SawUnstepped _ -> True
      _ -> False
    lastOf n xs = drop (length xs - n) xs

-- | The next of the steps given, which ends the drive once they run out.
next :: IORef [IO (Either String [Command])] -> IO (Either String [Command])
next steps = join (atomicModifyIORef' steps (\xs -> case xs of x : rest -> (rest, x); [] -> ([], pure (Left "no more steps"))))

-- | A drive against the fake controller, at a period of 10 s, with no need
-- beside the step, which reads the registers given. The step makes the next
-- of the steps given in each round, and ends the drive once they run out. A
-- write on one of the sessions given as writable comes to the next of the
-- outcomes given, and is confirmed once they run out.
driveAgainst ::
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  [Outcome 'Free] ->
  [Register] ->
  [IO (Either String [Command])] ->
  [Command] ->
  IO (Finish String, Controller)
driveAgainst writables openings answers outcomes regs steps finals = do
  (r, c) <- driveRigged (Rigged [] (const False) (map Right outcomes) [] []) writables openings answers regs steps finals
  either throwIO (\f -> pure (f, c)) r

-- | What throws in a rigged drive.
data Rigged = Rigged
  { -- | the alarm codes' answers, in order; 0 once they run out
    riggedAlarms :: [Either (Failure 'Reading) B.ByteString],
    -- | the reports that throw, once seen
    riggedReport :: Seen -> Bool,
    -- | the writes, in order: an outcome, or what the write throws once
    -- asked; confirmed once they run out
    riggedWrites :: [Either SomeException (Outcome 'Free)],
    -- | the openings, in order: what one throws once asked, or 'Nothing'
    -- where it goes to the controller; all go there once they run out
    riggedOpenings :: [Maybe SomeException],
    -- | the sessions idle past their limit
    riggedIdle :: [FakeSession]
  }

-- | 'driveAgainst' with what throws rigged, and what 'driveWith' threw.
driveRigged ::
  Rigged ->
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  [Register] ->
  [IO (Either String [Command])] ->
  [Command] ->
  IO (Either SomeException (Finish String), Controller)
driveRigged = driveRiggedWith defaultReopening

-- | 'driveRigged' with the finals' openings given.
driveRiggedWith ::
  Reopening ->
  Rigged ->
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  [Register] ->
  [IO (Either String [Command])] ->
  [Command] ->
  IO (Either SomeException (Finish String), Controller)
driveRiggedWith reopening rigged writables openings answers regs steps finals = do
  pending <- newIORef steps
  rig rigged writables openings answers $ \run rq report ->
    let stepNext handed _ = run (saw (SawHanded handed)) >> next pending
     in driveWith rq report (period (positiveSecondsOf @10)) [] (Drive regs stepNext finals reopening)

-- | An action on the fake controller through a link of drive requests,
-- with what throws rigged, handed the way into the controller's state and
-- the report of a drive; and what the action threw.
rig ::
  Rigged ->
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  ((forall b. State Controller b -> IO b) -> DriveRequests FakeSession FakeSession -> (DriveEventOn FakeSession -> IO ()) -> IO a) ->
  IO (Either SomeException a, Controller)
rig rigged writables openings answers act = do
  ref <- newIORef controller {controllerAlarms = riggedAlarms rigged, controllerOpenings = openings, controllerAnswers = answers, controllerWrites = rights (riggedWrites rigged), controllerIdle = riggedIdle rigged}
  writeThrows <- newIORef (map (either Just (const Nothing)) (riggedWrites rigged))
  openingThrows <- newIORef (riggedOpenings rigged)
  let run :: State Controller b -> IO b
      run = inIO ref
      throwing throws act' = atomicModifyIORef' throws (\xs -> case xs of x : rest -> (rest, x); [] -> ([], Nothing)) >>= maybe act' throwIO
      around :: RoundRequest -> IO b -> IO b
      around q act' = case q of
        Opening -> throwing openingThrows act'
        WriteOn {} -> throwing writeThrows act'
        _ -> act'
      linked = fakeLinkIO ref around (`elem` writables)
      requests link = DriveRequests link (hoistClocks run fakeClocks)
      report e = do
        let seen = case e of
              RoundEvent r -> seenRound r
              Wrote c o -> SawWrote c o
              Skipped c why -> SawSkipped c why
              Drive.Unstepped o -> SawUnstepped o
              Drive.Finals -> SawFinals
        run (saw seen)
        when (riggedReport rigged seen) (throwIO (userError "report"))
  finish <- try (withLinkOn linked (\link -> act run (requests link) report))
  (,) finish <$> readIORef ref

-- | The writes a drive made of the fake controller, in order.
writesOf :: Controller -> [(FakeSession, Word16, Value)]
writesOf c = [(s, a, v) | WriteOn s (Address a) v <- requestsOf c]

-- | The finals of the example schedule, in the order they go out.
exampleFinals :: [Command]
exampleFinals = finalCommands (Finals (-0.5) 0 (-1))
