{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  Link
-- Description :  Checks of a link, from several threads, against a fake controller
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Link (linkChecks, tableView) where

import Check (Check, expect, that)
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, readMVar, takeMVar, threadDelay, throwTo, tryPutMVar)
import Control.Exception (Exception, SomeException, onException, try)
import Control.Monad (replicateM, when)
import qualified Data.ByteString as B
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.List (sortOn)
import Data.Time (NominalDiffTime, diffUTCTime, getZonedTime, zonedTimeToUTC)
import IDM.Modbus.TCP (Address (..), Direction (..), Ending (..), Failure (..))
import IDM.Navigator.Capture (modbusTexts, sampleTry)
import IDM.Navigator.Capture.Tenacity (Captured (..), Incomplete (..), Tenacity (..), Texts (..), capture, causeText, defaultTenacity)
import IDM.Navigator.Client (SessionView (..), sampleOf, sampleRegister)
import IDM.Navigator.Drive (Command (..), DriveEventOn (..), DriveOn (..), Finish (..), defaultReopening, driveRequestsOn, driveWith)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Link
import IDM.Navigator.Register (Register (..), Value (..), isReadable)
import IDM.Navigator.Rounds (AskedOn (..), Period (..), RoundOn (..), readRound, restrict, roundRequestsOn)
import IDM.Navigator.Software (ModbusVersion (..), Patch (..), Software (..))
import IDM.Navigator.Table (navigator10, navigator10Software)
import IDM.Navigator.Target (Target (..))
import IDM.Navigator.Write (Confirmation (..), Outcome (..))
import Support (fakeWaitClock)
import System.Timeout (timeout)

-- | What a fake controller has seen, its sessions numbered from 1 in the
-- order opened.
data Fake = Fake
  { fakeOpened :: IORef Int,
    fakeInFlight :: IORef Int,
    -- | whether a request arrived while another was in flight
    fakeOverlapped :: IORef Bool,
    -- | latest first
    fakeDone :: IORef [Done],
    -- | as a connection does: a request's failure, or an exception in one
    fakeEnded :: IORef [(Int, Ending)],
    -- | latest first
    fakeClosed :: IORef [Int],
    -- | the link's waits, latest first
    fakeSlept :: IORef [NominalDiffTime]
  }

-- | When a request the fake answered began and ended, on the monotonic
-- clock.
data Done = Done
  { doneStart :: NominalDiffTime,
    doneEnd :: NominalDiffTime
  }

-- | How the fake answers a request on a session.
data Answers = Answers
  { readAnswer :: Int -> IO (Either (Failure 'Reading) B.ByteString),
    -- | 'Right' is a write confirmed
    writeAnswer :: Int -> IO (Either (Failure 'Writing) ())
  }

data Interrupt = Interrupt
  deriving (Show)

instance Exception Interrupt

-- | The view of a session on the software the table describes; a fake
-- reads on it.
tableView :: SessionView
tableView = SessionView (Right (ModbusVersion major minor (case patch of Patch n -> n; UnknownPatch -> 0)))
  where
    Software _ major minor patch = navigator10Software

newFake :: IO Fake
newFake = Fake <$> newIORef 0 <*> newIORef 0 <*> newIORef False <*> newIORef [] <*> newIORef [] <*> newIORef [] <*> newIORef []

-- | A link's requests of the fake, pausing the time given between an
-- answer and the next request.
fakeRequests :: Fake -> NominalDiffTime -> Answers -> LinkRequests IO Int Int
fakeRequests f pause answers =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = Right <$> atomicModifyIORef' (fakeOpened f) (\n -> (n + 1, n + 1)),
            closeSession = \s -> atomicModifyIORef' (fakeClosed f) (\ss -> (s : ss, ())),
            viewOf = id,
            endedOf = \s -> lookup s <$> readIORef (fakeEnded f),
            idleFor = const (pure 0),
            idleLimit = const (Just 10),
            pauseBetween = const pause,
            pacingClock = monotonicNow,
            pacingSleep = \t -> atomicModifyIORef' (fakeSlept f) (\ts -> (t : ts, ())) >> delayFor t,
            wallClock = getZonedTime
          },
      readSample = \s r -> sampleOf tableView r <$> asking f s (readAnswer answers s),
      readRaw = \s _ -> asking f s (readAnswer answers s),
      writerOn = \s -> Just (Writer (\_ _ -> either Failed (const (Sent Confirmed)) <$> asking f s (writeAnswer answers s)))
    }

-- | A request on a session, as the fake sees it.
asking :: Fake -> Int -> IO (Either (Failure d) a) -> IO (Either (Failure d) a)
asking f s act = do
  start <- monotonicNow
  n <- atomicModifyIORef' (fakeInFlight f) (\k -> (k + 1, k + 1))
  when (n > 1) (writeIORef (fakeOverlapped f) True)
  r <- act `onException` (leave >> endWith Abandoned)
  leave
  end <- monotonicNow
  atomicModifyIORef' (fakeDone f) (\ds -> (Done start end : ds, ()))
  case r of
    Left (Ended why) -> endWith why
    Left (Unsent why) -> endWith why
    _ -> pure ()
  pure r
  where
    leave = atomicModifyIORef' (fakeInFlight f) (\k -> (k - 1, ()))
    endWith why = atomicModifyIORef' (fakeEnded f) (\es -> ((s, why) : es, ()))

-- | Answers every read with a register of 1 after the time given, and
-- confirms every write after them.
answering :: NominalDiffTime -> Answers
answering t = Answers (const (wait >> pure (Right (B.pack [0, 1])))) (const (wait >> pure (Right ())))
  where
    wait = delayFor t

-- | Run in a thread of its own; the action given waits for its result.
concurrently :: IO a -> IO (IO (Either SomeException a))
concurrently act = do
  done <- newEmptyMVar
  _ <- forkIO (try act >>= putMVar done)
  pure (readMVar done)

-- | The session a reply's request went out on, if it went out.
answeredOn :: LinkReply Int a -> Maybe Int
answeredOn r = either (const Nothing) (Just . exchangeSession) (replyResult r)

register1100 :: Register
register1100 = case filter ((== Address 1100) . registerAddress) navigator10 of
  r : _ -> r
  [] -> error "no register 1100"

linkChecks :: IO [Check]
linkChecks = do
  results <- timeout 20000000 (sequence [viewed, sentAfterWait, overlap, pacing, openingPaced, closedStaysClosed, endedByWrite, interrupted, blockedReport, finalsBehindRequest, scanPastEnded])
  pure $ case results of
    Just cs -> cs
    Nothing -> [("the checks of a link", Left "they did not end within 20 s")]

-- | A scan through a link records a read that ended its connection, and
-- reads the next on a new session.
scanPastEnded :: IO Check
scanPastEnded = do
  f <- newFake
  count <- newIORef (0 :: Int)
  let answers =
        (answering 0)
          { readAnswer = \_ -> do
              n <- atomicModifyIORef' count (\k -> (k + 1, k + 1))
              pure (if n == 2 then Left (Ended NoAnswer) else Right (B.pack [0, 1]))
          }
      regs = take 3 (filter (isReadable . registerAccess) navigator10)
      rq = fakeRequests f 0 answers
  link <- newLink rq {linkSessions = (linkSessions rq) {viewOf = const (10 :: Int)}}
  (clock, slept) <- fakeWaitClock
  scanned <- capture defaultTenacity clock (\r -> sampleTry <$> readAt link r) (\ask -> mapM_ ask regs)
  pauses <- slept
  opened <- readIORef (fakeOpened f)
  pure
    ( "a scan through a link records a read that ended its connection, pauses, and reads the next on a new session",
      do
        expect ((\i -> (registerAddress <$> incompleteRequest i, causeText modbusTexts {textView = show} (incompleteCause i))) <$> capturedIncomplete scanned) Nothing
        expect (map (registerAddress . sampleRegister) (capturedRecords scanned)) (map registerAddress regs)
        expect (capturedUnreplied scanned) 1
        expect (capturedSession scanned) (Just 10)
        expect (capturedIncomplete scanned) Nothing
        expect pauses [pauseAfterFailure defaultTenacity]
        expect opened 2
    )

-- | A reply and an event carry the view of a session, not the session.
viewed :: IO Check
viewed = do
  f <- newFake
  let rq = fakeRequests f 0 (answering 0)
  link <- newLink rq {linkSessions = (linkSessions rq) {viewOf = show . (* 10)}}
  r <- readAt link register1100
  pure
    ( "a link's reply and events carry the view of its session",
      do
        expect (replyBefore r) [SessionOpened "10"]
        expect (exchangeSession <$> replyResult r) (Right "10")
    )

-- | A read that waits for another thread's request is stamped when it goes
-- out, not when it was asked.
sentAfterWait :: IO Check
sentAfterWait = do
  f <- newFake
  entered <- newEmptyMVar
  let answers = (answering 0) {readAnswer = \_ -> tryPutMVar entered () >>= \first -> when first (threadDelay 200000) >> pure (Right (B.pack [0, 1]))}
  link <- newLink (fakeRequests f 0 answers)
  other <- concurrently (readAt link register1100)
  takeMVar entered
  asked <- monotonicNow
  askedLocal <- getZonedTime
  r <- readRound (roundRequestsOn link) (const (pure ())) [register1100]
  _ <- other
  done <- sortOn doneStart <$> readIORef (fakeDone f)
  pure
    ( "a read through a link is stamped when the link sent it, after another thread's request, on both clocks",
      case (roundReads (restrict [register1100] r), done) of
        ([a], d : _ : _) -> do
          that "the read is stamped before the other request ended" (sentMonotonic (askedTime a) >= doneEnd d)
          let waited = sentMonotonic (askedTime a) - asked
              stamped = diffUTCTime (zonedTimeToUTC (sentLocal (askedTime a))) (zonedTimeToUTC askedLocal)
          that ("the local stamp is " <> show stamped <> " after the ask, the monotonic one " <> show waited) (abs (stamped - waited) < 0.05)
        _ -> Left ("not one read of 1100 in the round, and two reads or more at the fake\n      got " <> show r)
    )

-- | Requests from two threads never overlap at the fake.
overlap :: IO Check
overlap = do
  f <- newFake
  link <- newLink (fakeRequests f 0 (answering 0.002))
  readers <- concurrently (replicateM 20 (readAt link register1100))
  writes <- concurrently (replicateM 10 (writeTo link PvSurplus (Real 1) >> readAt link register1100))
  rs <- readers
  ws <- writes
  overlapped <- readIORef (fakeOverlapped f)
  done <- readIORef (fakeDone f)
  pure
    ( "requests from two threads through one link never overlap at the controller",
      do
        that "a thread threw" (either (const False) (const True) rs && either (const False) (const True) ws)
        expect overlapped False
        expect (length done) 40
        expect (map answeredOn (either (const []) id rs)) (replicate 20 (Just 1))
    )

-- | The pause holds across threads, and a lone request does not wait.
pacing :: IO Check
pacing = do
  f <- newFake
  link <- newLink (fakeRequests f 0.02 (answering 0))
  a <- concurrently (replicateM 8 (readAt link register1100))
  b <- concurrently (replicateM 8 (readAt link register1100))
  _ <- a
  _ <- b
  done <- sortOn doneStart <$> readIORef (fakeDone f)
  let gaps = zipWith (\d d' -> doneStart d' - doneEnd d) done (drop 1 done)
  threadDelay 50000
  slept <- length <$> readIORef (fakeSlept f)
  _ <- readAt link register1100
  slept' <- length <$> readIORef (fakeSlept f)
  pure
    ( "a link pauses between the requests of two threads as for one client, and a lone request does not wait",
      do
        expect (length done) 16
        that ("a gap shorter than the pause: " <> show (minimum gaps)) (all (>= 0.02) gaps)
        expect slept' slept
    )

-- | The opening of a session after a request that ended the last waits
-- the pause after its answer, since an opening sends requests too.
openingPaced :: IO Check
openingPaced = do
  f <- newFake
  opened <- newIORef []
  let answers = (answering 0) {readAnswer = \s -> pure (if s == 1 then Left (Ended NoAnswer) else Right (B.pack [0, 1]))}
      rq = fakeRequests f 0.05 answers
      sessions = linkSessions rq
      recorded = do
        t <- monotonicNow
        atomicModifyIORef' opened (\ts -> (t : ts, ()))
        openSession sessions
  link <- newLink rq {linkSessions = sessions {openSession = recorded}}
  _ <- readAt link register1100
  _ <- readAt link register1100
  ends <- map doneEnd <$> readIORef (fakeDone f)
  openings <- readIORef opened
  pure
    ( "a link waits the pause after the answer that ended its session before it opens the next",
      case (openings, reverse ends) of
        ([second, _], firstEnd : _) -> that ("opened " <> show (second - firstEnd) <> " after the answer") (second - firstEnd >= 0.05)
        _ -> Left ("openings " <> show openings <> ", requests ending " <> show ends)
    )

-- | A closed link opens no session, for a thread that outlives its owner.
closedStaysClosed :: IO Check
closedStaysClosed = do
  f <- newFake
  link <- newLink (fakeRequests f 0 (answering 0))
  _ <- readAt link register1100
  closeLink link
  after <- readAt link register1100
  opened <- readIORef (fakeOpened f)
  closed <- readIORef (fakeClosed f)
  pure
    ( "a closed link closes its session and opens none after, answering NoSession",
      do
        expect (replyBefore after, either Just (const Nothing) (replyResult after)) ([], Just NoSession)
        expect (opened, closed) (1, [1])
    )

-- | A session that a write ended is dropped before the next read.
endedByWrite :: IO Check
endedByWrite = do
  f <- newFake
  let answers = (answering 0) {writeAnswer = \s -> pure (if s == 1 then Left (Ended NoAnswer) else Right ())}
  link <- newLink (fakeRequests f 0 answers)
  w <- writeTo link PvSurplus (Real 1)
  closed <- readIORef (fakeClosed f)
  r <- readAt link register1100
  pure
    ( "a session that a write ended is closed with the write, and the next read goes out on a new one",
      do
        expect (replyBefore w) [SessionOpened 1]
        expect (fmap exchangeEnded (replyResult w)) (Right (Just NoAnswer))
        expect (fmap exchangeResult (replyResult w)) (Right (Failed (Ended NoAnswer)))
        expect closed [1]
        expect (replyBefore r) [SessionOpened 2]
        expect (answeredOn r) (Just 2)
    )

-- | An exception in one thread's request leaves the link to the other.
interrupted :: IO Check
interrupted = do
  f <- newFake
  entered <- newEmptyMVar
  never <- newEmptyMVar
  let answers = (answering 0) {readAnswer = \s -> if s == 1 then putMVar entered () >> takeMVar never else pure (Right (B.pack [0, 1]))}
  link <- newLink (fakeRequests f 0 answers)
  done <- newEmptyMVar
  reader <- forkIO (try (readAt link register1100) >>= putMVar done)
  takeMVar entered
  throwTo reader Interrupt
  first <- takeMVar done
  other <- concurrently (readAt link register1100)
  second <- timeout 1000000 other
  closed <- readIORef (fakeClosed f)
  pure
    ( "an exception in one thread's request leaves the link usable by another, which reports the opening of the interrupted call and drops the session it ended",
      do
        that "the interrupted read returned" (either (\Interrupt -> True) (const False) first)
        case second of
          Just (Right r) -> do
            expect (replyBefore r) [SessionOpened 1, SessionDropped Abandoned, SessionOpened 2]
            expect (answeredOn r) (Just 2)
          _ -> Left "the other thread's read did not return within 1 s"
        expect closed [1]
    )

-- | A round whose report blocks holds up no other request.
blockedReport :: IO Check
blockedReport = do
  f <- newFake
  link <- newLink (fakeRequests f 0 (answering 0))
  release <- newEmptyMVar
  reported <- newEmptyMVar
  -- the round's first report blocks, and the others go through
  blocked <- concurrently $ readRound (roundRequestsOn link) (\_ -> tryPutMVar reported () >>= \first -> when first (takeMVar release)) [register1100]
  takeMVar reported
  other <- timeout 1000000 (readAt link register1100)
  putMVar release ()
  _ <- blocked
  pure
    ( "a round whose report blocks holds up no other request through its link",
      expect (answeredOn <$> other) (Just (Just 1))
    )

-- | The finals of a drive wait for a request another thread is in, and then
-- go out on its session.
finalsBehindRequest :: IO Check
finalsBehindRequest = do
  f <- newFake
  entered <- newEmptyMVar
  let answers = (answering 0) {readAnswer = \_ -> tryPutMVar entered () >>= \first -> when first (threadDelay 300000) >> pure (Right (B.pack [0, 1]))}
      finals = [Command PvTarget (Real 0), Command HeatPumpPowerLimit (Real (-1)), Command PvSurplus (Real (-0.5))]
  link <- newLink (fakeRequests f 0 answers)
  events <- newIORef []
  reader <- concurrently (readAt link register1100)
  let step _ _ = takeMVar entered >> pure (Left "done")
      report e = atomicModifyIORef' events (\es -> (e : es, ()))
  finish <- driveWith (driveRequestsOn link) report (Period 10) [] (Drive [] step finals defaultReopening)
  read' <- reader
  seen <- reverse <$> readIORef events
  done <- sortOn doneStart <$> readIORef (fakeDone f)
  overlapped <- readIORef (fakeOverlapped f)
  opened <- readIORef (fakeOpened f)
  pure
    ( "a drive's finals wait for a request another thread is in, and then go out on the link's session",
      do
        that "the drive did not finish with its step's reason" (case finish of Finished "done" -> True; _ -> False)
        expect (either (const Nothing) answeredOn read') (Just 1)
        expect [(c, o) | Wrote c o <- seen] [(c, Sent Confirmed) | c <- finals]
        expect overlapped False
        expect opened 1
        that "a final went out before the read had its answer" (case done of d : rest -> all ((>= doneEnd d) . doneStart) rest && doneEnd d - doneStart d >= 0.3; [] -> False)
    )
