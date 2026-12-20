{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Web.Link
-- Description :  Checks of a web link, its writes, the walk and the hold through it, against a fake link
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Web.Link
  ( clockWaitsUnlocked,
    entryLossReported,
    entryWaitsUnlocked,
    exitGivesUpOnUnreadSoftware,
    exitGivesUpWithoutSession,
    levelOnTableSoftware,
    notOpenedAtBegin,
    oneAtATime,
    reopened,
    walkGoesOnPastNoReply,
    walkStopsOnOtherSoftware,
    walkStopsOnRefusedPin,
  )
where

import Check (Check, expect, that)
import Control.Concurrent (MVar, forkIO, myThreadId, newEmptyMVar, putMVar, readMVar, takeMVar, threadDelay)
import Control.Monad (forever, replicateM, void)
import qualified Data.Aeson as A
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Capture.Tenacity (Captured (..), Cause (..), Fatal (..), Incomplete (..), Tenacity (..), capture, defaultTenacity)
import qualified IDM.Navigator.Capture.Walk as Walk
import IDM.Navigator.Duration (timeoutAfter)
import IDM.Navigator.Web
import IDM.Navigator.Web.Clock (ClockSetting (..), Force (..), Offset (..))
import IDM.Navigator.Web.Installer
import IDM.Navigator.Web.Level (Entry (..), HourStep (..), LevelSent (..), Renewal (..))
import IDM.Navigator.Web.Link
import qualified IDM.Navigator.Web.Link as WL
import IDM.Navigator.Web.Session (BadAnswer (..), Ending (..), Failure (..), OpenFailure (..))
import Support (fakeWaitClocks, writableWhere)
import Web.Fake

-- | Several threads at once: one request at a time, each reply naming the
-- session by its view, and one opening among them.
oneAtATime :: IO Check
oneAtATime = do
  f <- newFake 1
  link <- WL.newLink (fakeRequests f (answeringAfter 0.01) (const Nothing))
  waits <- replicateM 8 $ do
    done <- newEmptyMVar
    _ <- forkIO (WL.askStatus link >>= putMVar done)
    pure (readMVar done)
  replies <- sequence waits
  overlapped <- readIORef (fakeOverlapped f)
  pure
    ( "a web link sends one request at a time from several threads, and names a reply by the session's view",
      do
        that "two requests were in flight at once" (not overlapped)
        expect (map answeredOn replies) (replicate 8 (Just 10))
        expect (concatMap replyBefore replies) [SessionOpened 10]
        expect [statusUserLevel <$> exchangeResult x | Right x <- map replyResult replies] (replicate 8 (Right Customer))
    )

-- | A request that ended its session, and the opening for the next.
reopened :: IO Check
reopened = do
  f <- newFake 2
  let answer s q
        | s == 1 = Left (Ended NoAnswer) <$ endSession f s NoAnswer
        | otherwise = answeringAfter 0 s q
  link <- WL.newLink (fakeRequests f answer (const Nothing))
  first <- WL.askTimed link StatusOverview
  second <- WL.askTimed link StatusOverview
  pure
    ( "a web link drops a session a request ended, and opens another for the next",
      do
        expect (fmap exchangeEnded (replyResult first)) (Right (Just NoAnswer))
        expect (replyBefore first) [SessionOpened 10]
        expect (replyBefore second) [SessionOpened 20]
        expect (answeredOn second) (Just 20)
    )

-- | A walk through a link records a request that got no reply and asks
-- the next, which the link sends on a new session, of the same software.
walkGoesOnPastNoReply :: IO Check
walkGoesOnPastNoReply = do
  f <- newFake 2
  let answer s q
        | s == 1, q == HomeOverview = Left (Ended NoAnswer) <$ endSession f s NoAnswer
        | otherwise = answeringAfter 0 s q
      rq = fakeRequests f answer (const Nothing)
  link <- WL.newLink rq {WL.linkSessions = (WL.linkSessions rq) {viewOf = const (10 :: Int)}}
  (clock, slept) <- fakeWaitClocks
  walked <- capture defaultTenacity clock (Walk.linkAsking (const (pure ())) link) (\walkAsk -> mapM_ walkAsk [StatusOverview, HomeOverview, StatusOverview])
  pauses <- slept
  opened <- readIORef (fakeOpened f)
  pure
    ( "a walk through a web link records a request that got no reply, pauses, and asks the next on a new session of the same software",
      do
        expect (map Walk.entryQuery (capturedRecords walked)) [StatusOverview, HomeOverview, StatusOverview]
        expect [why | Walk.Entry _ _ (Walk.NoResponse why) <- capturedRecords walked] [Ended NoAnswer]
        expect (capturedUnreplied walked) 1
        expect (capturedSession walked) (Just 10)
        expect (capturedIncomplete walked) Nothing
        expect pauses [pauseAfterFailure defaultTenacity]
        expect opened 2
    )

-- | A walk stops where a session runs other software than its first.
walkStopsOnOtherSoftware :: IO Check
walkStopsOnOtherSoftware = do
  f <- newFake 2
  let answer s q
        | s == 1, q == HomeOverview = Left (Ended NoAnswer) <$ endSession f s NoAnswer
        | otherwise = answeringAfter 0 s q
  link <- WL.newLink (fakeRequests f answer (const Nothing))
  (clock, _) <- fakeWaitClocks
  walked <- capture defaultTenacity clock (Walk.linkAsking (const (pure ())) link) (\walkAsk -> mapM_ walkAsk [StatusOverview, HomeOverview, HomeDetail])
  pure
    ( "a walk through a web link stops where a new session runs other software than its first, and keeps what it walked on the first",
      do
        expect (map Walk.entryQuery (capturedRecords walked)) [StatusOverview, HomeOverview]
        expect (capturedIncomplete walked) (Just (Incomplete (Just HomeDetail) (SessionChanged 10 20)))
    )

-- | A walk stops at once where the controller refuses the PIN.
walkStopsOnRefusedPin :: IO Check
walkStopsOnRefusedPin = do
  f <- newFake 0
  link <- WL.newLink (fakeRequests f (answeringAfter 0) (const Nothing))
  (clock, slept) <- fakeWaitClocks
  walked <- capture defaultTenacity clock (Walk.linkAsking (const (pure ())) link) (\walkAsk -> mapM_ walkAsk [StatusOverview, HomeOverview])
  pauses <- slept
  pure
    ( "a walk through a web link stops at once, asking nothing again, where the controller refuses the PIN",
      do
        expect (map Walk.entryQuery (capturedRecords walked)) []
        expect (capturedIncomplete walked) (Just (Incomplete (Just StatusOverview) (Fatally (OpeningRefused (NotAuthorized Nothing)))))
        expect pauses []
    )

-- | No level write on a session the table does not describe, and nothing
-- asked.
levelOnTableSoftware :: IO Check
levelOnTableSoftware = do
  f <- newFake 1
  link <- WL.newLink (fakeRequests f (answeringAfter 0) (const Nothing))
  entry <- WL.enterInstaller unwaited link
  renewal <- WL.renewInstaller unwaited link
  exit <- WL.leaveInstaller link
  clock <- WL.setClock Forced unwaited link
  pure
    ( "a web link changes the level or the clock only on a session on the table's software, and sends nothing on another",
      do
        expect (either Just (const Nothing) (replyResult entry)) (Just (NotWritableOn 10))
        expect (either Just (const Nothing) (replyResult renewal)) (Just (NotWritableOn 10))
        expect (either Just (const Nothing) (replyResult exit)) (Just (NotWritableOn 10))
        expect (either Just (const Nothing) (replyResult clock)) (Just (NotWritableOn 10))
    )

-- | An entry near the hour lets another request through while it waits.
entryWaitsUnlocked :: IO Check
entryWaitsUnlocked = do
  f <- newFake 1
  let writes =
        unexpectedWrites
          { WL.enterWrite =
              WL.HourWrite
                (said f "enter once" >> pure (Right (HourTurnsIn 0.3)))
                (said f "enter after the hour" >> pure (Right (EntrySent (LevelSent Customer (Right Installer) (Right [])))))
          }
      answer s q = said f "status" >> answeringAfter 0 s q
  linked <- newEmptyMVar
  (clock, slept) <- fakeWaitClocks
  link <- WL.newLink (onClocks (askingWhileAsleep linked clock) (fakeRequests f answer (const (Just writes))))
  putMVar linked link
  entry <- timeoutAfter 5 (WL.enterInstaller (said f . ("wait " <>) . show) link)
  sleeps <- slept
  order <- sayings f
  pure
    ( "an entry near the hour says how long it waits for the hour to turn, and sleeps by the web link's clocks with its lock released",
      do
        expect sleeps [0.3]
        expect order ["enter once", "wait 0.3s", "status", "enter after the hour"]
        expect (replyBefore <$> entry) (Just [SessionOpened 10])
        expect (fmap exchangeResult . replyResult <$> entry) (Just (Right (Right (EntrySent (LevelSent Customer (Right Installer) (Right []))))))
    )

-- | An entry whose first step ended its session reports the loss before
-- the opening of the session its second step goes out on.
entryLossReported :: IO Check
entryLossReported = do
  f <- newFake 2
  let entered = EntrySent (LevelSent Customer (Right Installer) (Right []))
      writes s = Just unexpectedWrites {WL.enterWrite = WL.HourWrite (endSession f s NoAnswer >> pure (Right (HourTurnsIn 0.05))) (pure (Right entered))}
  (clock, slept) <- fakeWaitClocks
  link <- WL.newLink (onClocks clock (fakeRequests f (answeringAfter 0) writes))
  entry <- WL.enterInstaller unwaited link
  sleeps <- slept
  pure
    ( "an entry whose first step ended its session reports the loss before its second step's session",
      do
        expect sleeps [0.05]
        expect (replyBefore entry) [SessionOpened 10, SessionDropped NoAnswer, SessionOpened 20]
        expect (fmap exchangeResult (replyResult entry)) (Right (Right entered))
    )

-- | A write of the clock near the hour lets another request through while
-- it waits, and both its steps take the force given.
clockWaitsUnlocked :: IO Check
clockWaitsUnlocked = do
  f <- newFake 1
  let written = ClockWithin (Offset 0 1)
      writes =
        unexpectedWrites
          { WL.clockWrite = \force ->
              WL.HourWrite
                (said f ("clock once " <> show force) >> pure (Right (HourTurnsIn 0.3)))
                (said f ("clock after the hour " <> show force) >> pure (Right written))
          }
      answer s q = said f "status" >> answeringAfter 0 s q
  linked <- newEmptyMVar
  (clock, slept) <- fakeWaitClocks
  link <- WL.newLink (onClocks (askingWhileAsleep linked clock) (fakeRequests f answer (const (Just writes))))
  putMVar linked link
  set <- timeoutAfter 5 (WL.setClock Forced (said f . ("wait " <>) . show) link)
  sleeps <- slept
  order <- sayings f
  pure
    ( "a write of the clock near the hour says how long it waits for the hour to turn, and sleeps by the web link's clocks with its lock released",
      do
        expect sleeps [0.3]
        expect order ["clock once Forced", "wait 0.3s", "status", "clock after the hour Forced"]
        expect (replyBefore <$> set) (Just [SessionOpened 10])
        expect (fmap exchangeResult . replyResult <$> set) (Just (Right (Right written)))
    )

-- | The requests given, on the clocks given.
onClocks :: Clocks IO -> WL.LinkRequests IO Int Int -> WL.LinkRequests IO Int Int
onClocks clocks rq = rq {WL.linkSessions = (WL.linkSessions rq) {sessionClocks = clocks}}

-- | The clocks given, whose sleep asks for the status through the link
-- once it is put, as another thread would while the sleeper waits: a
-- sleep under the link's lock would not return, which the check's timeout
-- ends.
askingWhileAsleep :: MVar (WL.LinkOn Int Int) -> Clocks IO -> Clocks IO
askingWhileAsleep linked clocks = clocks {sleep = \d -> sleep clocks d >> readMVar linked >>= void . WL.askStatus}

-- | The writes of a session on which an entry takes and a leave fails,
-- ending the session.
failingLeave :: Fake -> Int -> Maybe (WL.Writes IO)
failingLeave f s
  | s == 1 =
      Just
        unexpectedWrites
          { WL.enterWrite = WL.HourWrite (pure (Right (StepDone entered))) (pure (Right entered)),
            WL.renewWrite = WL.HourWrite (pure (Right (StepDone renewed))) (pure (Right renewed)),
            WL.leaveWrite = do
              said f "leave"
              endSession f s NoAnswer
              pure (Left (Ended NoAnswer))
          }
  -- the sessions after the first could not read the software
  | otherwise = Nothing
  where
    entered = EntrySent (LevelSent Customer (Right Installer) (Right []))
    renewed = RenewalSent (LevelSent Installer (Right Installer) (Right []))

-- | A wait for the hour a check does not watch.
unwaited :: NominalDiffTime -> IO ()
unwaited = const (pure ())

-- | Writes that answer each a failure, so that a check sees a write it
-- does not expect; a check replaces those it expects.
unexpectedWrites :: WL.Writes IO
unexpectedWrites =
  WL.Writes
    { WL.enterWrite = unexpectedHour,
      WL.renewWrite = unexpectedHour,
      WL.clockWrite = const unexpectedHour,
      WL.leaveWrite = unexpected
    }
  where
    unexpectedHour = WL.HourWrite unexpected unexpected
    unexpected :: IO (Either Failure a)
    unexpected = pure (Left (BadAnswer (Unrecognized A.Null)))

-- | A hold through a link of the fake, whose action returns once the entry
-- took; the events it reported.
holdThrough :: Fake -> IO (Either (NotHeld Int) (), [HoldEventOn Int Ending])
holdThrough f = do
  link <- WL.newLink (fakeRequests f (answeringAfter 0) (failingLeave f))
  lock <- newFakeLock
  events <- newIORef []
  entered <- newEmptyMVar
  let report e = do
        modifyIORef' events (e :)
        case e of
          LevelChanged _ LevelEntered _ -> putMVar entered ()
          _ -> pure ()
  -- a clock the sleeps of this thread advance, so that the leave's wait
  -- costs nothing; the rounds after the first, in the hold's thread, sleep
  -- until the exit cancels them, so that the clock the leave reads does not
  -- depend on how far that thread got
  clock <- newIORef 0
  caller <- myThreadId
  let held = holdRequestsOn (fakeLock lock) (writableWhere (== 10)) link
      asCaller t = myThreadId >>= \me -> if me == caller then modifyIORef' clock (+ t) else forever (threadDelay maxBound)
      rq = held {holdClocks = (holdClocks held) {monotonic = Instant <$> readIORef clock, sleep = asCaller}}
  r <- withInstallerOn rq report (takeMVar entered)
  (,) r . reverse <$> readIORef events

-- | W1: the leave on exit fails on the link's session, and the new session
-- could not read the software: the leave gives up there.
exitGivesUpOnUnreadSoftware :: IO Check
exitGivesUpOnUnreadSoftware = do
  f <- newFake 2
  (r, events) <- holdThrough f
  leaves <- filter (== "leave") <$> sayings f
  pure
    ( "the leave on exit tries a new session where the request failed, and gives up where that one could not read the software",
      do
        expect r (Right ())
        expect (length leaves) 1
        expect
          [e | e <- events, notLink e]
          [ LevelChanged 10 LevelEntered (Just Installer),
            LeaveWaits tryGap,
            ExitNotLeft (LeaveFailed (Ended NoAnswer)),
            ExitNotLeft (LeaveSkipped (NotWritableOn 20))
          ]
        that "the second session was not opened" (LinkDid (SessionOpened 20) `elem` events)
    )

-- | The leave on exit, where no new session opens, tries once more only.
exitGivesUpWithoutSession :: IO Check
exitGivesUpWithoutSession = do
  f <- newFake 1
  (r, events) <- holdThrough f
  pure
    ( "the leave on exit gives up after a second try that found no session",
      do
        expect r (Right ())
        expect
          [e | e <- events, notLink e]
          [ LevelChanged 10 LevelEntered (Just Installer),
            LeaveWaits tryGap,
            ExitNotLeft (LeaveFailed (Ended NoAnswer)),
            ExitNotLeft (LeaveSkipped NoSession)
          ]
    )

-- | No session opens: the hold runs nothing, and says why the link could
-- not open one.
notOpenedAtBegin :: IO Check
notOpenedAtBegin = do
  f <- newFake 0
  (r, events) <- holdThrough f
  pure
    ( "a hold that finds no session runs nothing, and says why the link opened none",
      do
        expect r (Left (UnheldNotOpened (NotAuthorized Nothing)))
        expect events [LinkDid (SessionNotOpened (NotAuthorized Nothing))]
    )
