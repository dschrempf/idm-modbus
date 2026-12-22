{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Link
-- Description :  Checks of a link, from several threads, against a fake controller
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Link (linkChecks) where

import Check (Check, expect, that)
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, readMVar, takeMVar, threadDelay, throwTo, tryPutMVar)
import Control.Exception (Exception, SomeException, onException, try)
import Control.Monad (join, replicateM, when)
import qualified Data.ByteString as B
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.List (sortOn)
import Data.Time (diffUTCTime, getZonedTime, zonedTimeToUTC)
import FakeController (Controller (..), FakeSession (..), RoundRequest (..), askedOn, controller, fakeLinkIO, requestsOf)
import IDM.Modbus.TCP (Address (..), Ending (..), Failure (..))
import IDM.Navigator.Capture (modbusTexts, sampleTry)
import IDM.Navigator.Capture.Tenacity (Captured (..), Incomplete (..), Tenacity (..), Texts (..), capture, causeText, defaultTenacity)
import IDM.Navigator.Client (sampleRegister)
import IDM.Navigator.Drive (Command (..), DriveEventOn (..), DriveOn (..), DriveRequests (..), Finish (..), defaultReopening, driveRequestsOn, driveWith)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Link
import IDM.Navigator.Register (Register (..), Value (..), isReadable)
import IDM.Navigator.Rounds (AskedOver (..), RoundOver (..), period, positiveSecondsOf, readRound, restrict, roundRequestsOn)
import IDM.Navigator.Table (navigator10)
import IDM.Navigator.Target (Target (..))
import IDM.Navigator.Write (Confirmation (..), Outcome (..))
import Support (fakeWaitClocks)
import System.Timeout (timeout)

-- | The fake controller, and what it timed of its reads and writes.
data Fake = Fake
  { fakeController :: IORef Controller,
    fakeInFlight :: IORef Int,
    -- | whether a request arrived while another was in flight
    fakeOverlapped :: IORef Bool,
    -- | latest first
    fakeDone :: IORef [Done]
  }

-- | When a request the fake answered began and ended, on the monotonic
-- clock.
data Done = Done
  { doneStart :: Instant,
    doneEnd :: Instant
  }

data Interrupt = Interrupt
  deriving (Show)

instance Exception Interrupt

-- | A controller that answers every read with a register of 1, and
-- confirms every write.
readingOne :: Controller
readingOne = controller {controllerAnswers = repeat (Right (B.pack [0, 1]))}

-- | A fake of the controller given, which has timed no request.
newFake :: Controller -> IO Fake
newFake c = Fake <$> newIORef c <*> newIORef 0 <*> newIORef False <*> newIORef []

-- | A link's requests of the fake, on the host's clocks, each read and
-- write held up by the action given on its session before it is answered.
fakeRequests :: Fake -> (FakeSession -> IO ()) -> LinkRequests IO FakeSession FakeSession
fakeRequests f holdUp = rq {linkSessions = (linkSessions rq) {sessionClocks = systemClocks}}
  where
    rq = fakeLinkIO (fakeController f) timed (const True)
    timed :: RoundRequest -> IO a -> IO a
    timed q act = maybe act (\s -> timing (holdUp s >> act)) (askedOn q)
    timing act = do
      start <- monotonicNow
      n <- atomicModifyIORef' (fakeInFlight f) (\k -> (k + 1, k + 1))
      when (n > 1) (writeIORef (fakeOverlapped f) True)
      r <- act `onException` leave
      leave
      end <- monotonicNow
      atomicModifyIORef' (fakeDone f) (\ds -> (Done start end : ds, ()))
      pure r
    leave = atomicModifyIORef' (fakeInFlight f) (\k -> (k - 1, ()))

-- | Holds up no request.
promptly :: FakeSession -> IO ()
promptly = const (pure ())

-- | How many sessions the fake opened, and those it closed, in order.
sessionsOf :: Fake -> IO (Int, [FakeSession])
sessionsOf f = (\c -> (controllerSessions c, [s | Closing s <- requestsOf c])) <$> readIORef (fakeController f)

-- | Run in a thread of its own; the action given waits for its result.
concurrently :: IO a -> IO (IO (Either SomeException a))
concurrently act = do
  done <- newEmptyMVar
  _ <- forkIO (try act >>= putMVar done)
  pure (readMVar done)

-- | The session a reply's request went out on, if it went out.
answeredOn :: LinkReply FakeSession a -> Maybe FakeSession
answeredOn r = either (const Nothing) (Just . exchangeSession) (replyResult r)

register1100 :: Register
register1100 = case filter ((== Address 1100) . registerAddress) navigator10 of
  r : _ -> r
  [] -> error "no register 1100"

linkChecks :: IO [Check]
linkChecks = do
  results <- timeout 20000000 (sequence [viewed, sentAfterWait, overlap, closedStaysClosed, endedByWrite, interrupted, blockedReport, finalsBehindRequest, scanPastEnded])
  pure $ case results of
    Just cs -> cs
    Nothing -> [("the checks of a link", Left "they did not end within 20 s")]

-- | A scan through a link records a read that ended its connection, and
-- reads the next on a new session.
scanPastEnded :: IO Check
scanPastEnded = do
  f <- newFake readingOne {controllerAnswers = Right (B.pack [0, 1]) : Left (Ended NoAnswer) : controllerAnswers readingOne}
  let regs = take 3 (filter (isReadable . registerAccess) navigator10)
      rq = fakeRequests f promptly
  link <- newLink rq {linkSessions = (linkSessions rq) {viewOf = const (10 :: Int)}}
  (clock, slept) <- fakeWaitClocks
  scanned <- capture defaultTenacity clock (\r -> sampleTry <$> readAt link r) (\ask -> mapM_ ask regs)
  pauses <- slept
  (opened, _) <- sessionsOf f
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
  f <- newFake readingOne
  let rq = fakeRequests f promptly
  link <- newLink rq {linkSessions = (linkSessions rq) {viewOf = \(FakeSession n) -> show (n * 10)}}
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
  f <- newFake readingOne
  entered <- newEmptyMVar
  link <- newLink (fakeRequests f (\_ -> tryPutMVar entered () >>= \first -> when first (threadDelay 200000)))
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
          let waited = diffInstant (sentMonotonic (askedTime a)) asked
              stamped = diffUTCTime (zonedTimeToUTC (sentLocal (askedTime a))) (zonedTimeToUTC askedLocal)
          that ("the local stamp is " <> show stamped <> " after the ask, the monotonic one " <> show waited) (abs (stamped - waited) < 0.05)
        _ -> Left ("not one read of 1100 in the round, and two reads or more at the fake\n      got " <> show r)
    )

-- | Requests from two threads never overlap at the fake.
overlap :: IO Check
overlap = do
  f <- newFake readingOne
  link <- newLink (fakeRequests f (const (delayFor 0.002)))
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
        expect (map answeredOn (either (const []) id rs)) (replicate 20 (Just (FakeSession 1)))
    )

-- | A closed link opens no session, for a thread that outlives its owner.
closedStaysClosed :: IO Check
closedStaysClosed = do
  f <- newFake readingOne
  link <- newLink (fakeRequests f promptly)
  _ <- readAt link register1100
  closeLink link
  after <- readAt link register1100
  sessions <- sessionsOf f
  pure
    ( "a closed link closes its session and opens none after, answering NoSession",
      do
        expect (replyBefore after, either Just (const Nothing) (replyResult after)) ([], Just NoSession)
        expect sessions (1, [FakeSession 1])
    )

-- | A session that a write ended is dropped before the next read.
endedByWrite :: IO Check
endedByWrite = do
  f <- newFake readingOne {controllerWrites = [Failed (Ended NoAnswer)]}
  link <- newLink (fakeRequests f promptly)
  w <- writeTo link PvSurplus (Real 1)
  (_, closed) <- sessionsOf f
  r <- readAt link register1100
  pure
    ( "a session that a write ended is closed with the write, and the next read goes out on a new one",
      do
        expect (replyBefore w) [SessionOpened (FakeSession 1)]
        expect (fmap exchangeEnded (replyResult w)) (Right (Just NoAnswer))
        expect (fmap exchangeResult (replyResult w)) (Right (Failed (Ended NoAnswer)))
        expect closed [FakeSession 1]
        expect (replyBefore r) [SessionOpened (FakeSession 2)]
        expect (answeredOn r) (Just (FakeSession 2))
    )

-- | An exception in one thread's request leaves the link to the other.
interrupted :: IO Check
interrupted = do
  f <- newFake readingOne
  entered <- newEmptyMVar
  never <- newEmptyMVar
  link <- newLink (fakeRequests f (\s -> when (s == FakeSession 1) (putMVar entered () >> takeMVar never)))
  done <- newEmptyMVar
  reader <- forkIO (try (readAt link register1100) >>= putMVar done)
  takeMVar entered
  throwTo reader Interrupt
  first <- takeMVar done
  other <- concurrently (readAt link register1100)
  second <- timeout 1000000 other
  (_, closed) <- sessionsOf f
  pure
    ( "an exception in one thread's request leaves the link usable by another, which reports the opening of the interrupted call and drops the session it ended",
      do
        that "the interrupted read returned" (either (\Interrupt -> True) (const False) first)
        case second of
          Just (Right r) -> do
            expect (replyBefore r) [SessionOpened (FakeSession 1), SessionDropped Abandoned, SessionOpened (FakeSession 2)]
            expect (answeredOn r) (Just (FakeSession 2))
          _ -> Left "the other thread's read did not return within 1 s"
        expect closed [FakeSession 1]
    )

-- | A round whose report blocks holds up no other request.
blockedReport :: IO Check
blockedReport = do
  f <- newFake readingOne
  link <- newLink (fakeRequests f promptly)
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
      expect (answeredOn <$> other) (Just (Just (FakeSession 1)))
    )

-- | The finals of a drive wait for a request another thread is in, and then
-- go out on its session. The drive writes in its first round, so that it has
-- finals; the other thread's read begins in the second.
finalsBehindRequest :: IO Check
finalsBehindRequest = do
  f <- newFake readingOne
  entered <- newEmptyMVar
  reading <- newEmptyMVar
  stepped <- newIORef False
  let written = Command PvSurplus (Real 1)
      finals = [Command PvTarget (Real 0), Command HeatPumpPowerLimit (Real (-1)), Command PvSurplus (Real (-0.5))]
  link <- newLink (fakeRequests f (\_ -> readIORef stepped >>= \second -> when second (tryPutMVar entered () >>= \first -> when first (threadDelay 300000))))
  events <- newIORef []
  let step previous _
        | null previous = pure (Right [written])
        | otherwise = do
            writeIORef stepped True
            concurrently (readAt link register1100) >>= putMVar reading
            takeMVar entered
            pure (Left "done")
      report e = atomicModifyIORef' events (\es -> (e : es, ()))
  finish <- driveWith (driveRequestsOn link) {driveClocks = systemClocks {sleep = const (pure ())}} report (period (positiveSecondsOf @10)) [] (Drive [] step finals defaultReopening)
  read' <- join (takeMVar reading)
  seen <- reverse <$> readIORef events
  done <- sortOn doneStart <$> readIORef (fakeDone f)
  overlapped <- readIORef (fakeOverlapped f)
  (opened, _) <- sessionsOf f
  pure
    ( "a drive's finals wait for a request another thread is in, and then go out on the link's session",
      do
        that "the drive did not finish with its step's reason" (case finish of Finished "done" -> True; _ -> False)
        expect (either (const Nothing) answeredOn read') (Just (FakeSession 1))
        expect [(c, o) | Wrote c o <- seen] [(c, Sent Confirmed) | c <- written : finals]
        expect overlapped False
        expect opened 1
        that "a final went out before the read had its answer" (case drop (length done - 4) done of d : rest -> all ((>= doneEnd d) . doneStart) rest && diffInstant (doneEnd d) (doneStart d) >= 0.3; [] -> False)
    )
