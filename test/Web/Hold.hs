{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Web.Hold
-- Description :  Checks of the hold of the installer level in IO, against a fake controller on a clock of its own
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The hold's decisions, which have no IO, are checked in "Hold".
module Web.Hold
  ( barredForAWhile,
    beginningAtInstaller,
    cancelledInRequest,
    cancelledInRenewal,
    enteredBeforeAction,
    failedBeforeTheSave,
    fallingBack,
    givingUp,
    holdDies,
    lastOfTwo,
    lateEntry,
    onceEntered,
    onceLeftToOthers,
    onceThrown,
    onceUnderAnother,
    onceUntaken,
    onceWhole,
    pastDueBarred,
    pastDueUnread,
    refusedAtOtherSoftware,
    renewalUntaken,
    renewing,
    twoHolders,
    unreadForAWhile,
    waitingForLeave,
  )
where

import Check (Check, expect, that)
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Concurrent.Async (ExceptionInLinkedThread (..))
import Control.Exception (SomeException, fromException, onException, throwIO, try)
import Control.Monad (when)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (mapMaybe)
import Data.Time (LocalTime (..), NominalDiffTime, fromGregorian, midnight)
import IDM.Navigator.Software (Writability (..))
import IDM.Navigator.Web
import IDM.Navigator.Web.Installer
import IDM.Navigator.Web.Level (Entry (..), Leave (..), LevelSent (..), Renewal (..), Unleavable (..))
import IDM.Navigator.Web.Link
import IDM.Navigator.Web.Lock (SharedExclusive (..))
import IDM.Navigator.Web.Session (Ending (..), Failure (..), OpenFailure (..))
import Support (writableWhere)
import System.Timeout (timeout)
import Web.Fake

-- | A fake controller for the hold, on a clock of its own that the hold's
-- sleeps advance.
data Controller = Controller
  { ctlLevel :: IORef UserLevel,
    -- | whether an entry takes
    ctlTakes :: Bool,
    -- | whether a renewal takes; one that does not ends the level
    ctlRenewalTakes :: Bool,
    ctlClock :: IORef NominalDiffTime,
    -- | what was asked, and when, latest first
    ctlLog :: IORef [(NominalDiffTime, String)],
    -- | what the hold reported, and when, latest first
    ctlEvents :: IORef [(NominalDiffTime, HoldEventOn Int Ending)],
    -- | the lock of the host, which holds of the controller share
    ctlLock :: FakeLock
  }

newController :: UserLevel -> Bool -> IO Controller
newController l takes = Controller <$> newIORef l <*> pure takes <*> pure True <*> newIORef 0 <*> newIORef [] <*> newIORef [] <*> newFakeLock

-- | Another holder of the controller given: the same controller and lock,
-- its own clock and events, so that one's sleeps do not move the other's
-- rounds.
anotherHolder :: Controller -> IO Controller
anotherHolder c = (\clock e -> c {ctlClock = clock, ctlEvents = e}) <$> newIORef 0 <*> newIORef []

logged :: Controller -> String -> IO ()
logged c m = readIORef (ctlClock c) >>= \t -> modifyIORef' (ctlLog c) ((t, m) :)

-- | A reply on session 1, sent at once.
onSession :: a -> Reply Int OpenFailure Ending a
onSession a = Reply [] (Right (Exchange 1 (SentAt stamp (Instant 0)) a Nothing))

controllerRequests :: Controller -> HoldRequests IO Int Ending
controllerRequests c =
  HoldRequests
    { holdStatus = do
        logged c "status"
        l <- readIORef (ctlLevel c)
        pure (onSession (Right (Status l (LocalTime (fromGregorian 2026 12 6) midnight) 11))),
      holdEnter = do
        logged c "enter"
        before <- readIORef (ctlLevel c)
        case before of
          Customer
            | ctlTakes c -> onSession (Right (EntrySent (LevelSent Customer (Right Installer) (Right [])))) <$ writeIORef (ctlLevel c) Installer
            | otherwise -> pure (onSession (Right (EntrySent (LevelSent Customer (Right Customer) (Right [])))))
          Installer -> pure (onSession (Right EntryAtInstaller))
          OtherLevel o -> pure (onSession (Right (EntryDeclined o))),
      holdRenew = do
        logged c "renew"
        before <- readIORef (ctlLevel c)
        case before of
          Installer
            | ctlRenewalTakes c -> pure (onSession (Right (RenewalSent (LevelSent Installer (Right Installer) (Right [])))))
            | otherwise -> onSession (Right (RenewalSent (LevelSent Installer (Right Customer) (Right [])))) <$ writeIORef (ctlLevel c) Customer
          Customer -> pure (onSession (Right RenewalAtCustomer))
          OtherLevel o -> pure (onSession (Right (RenewalDeclined o))),
      holdLeave = do
        logged c "leave"
        before <- readIORef (ctlLevel c)
        case before of
          Installer -> onSession (Right (LeaveSent (LevelSent Installer (Right Customer) (Right [])))) <$ writeIORef (ctlLevel c) Customer
          Customer -> pure (onSession (Right LeaveAtCustomer))
          OtherLevel o -> pure (onSession (Right (LeaveDeclined (UnleavableAt o)))),
      holdWritable = const CanWrite,
      holdReopen = logged c "reopen",
      holdLock = fakeLock (ctlLock c),
      holdClocks =
        Clocks
          { monotonic = Instant <$> readIORef (ctlClock c),
            -- the action, in another thread, gets a turn between two rounds
            sleep = \t -> modifyIORef' (ctlClock c) (+ t) >> threadDelay 100,
            local = pure stamp
          }
    }

reportTo :: Controller -> HoldEventOn Int Ending -> IO ()
reportTo c e = readIORef (ctlClock c) >>= \t -> modifyIORef' (ctlEvents c) ((t, e) :)

-- | The changes the hold reported, and when.
changes :: Controller -> IO [(NominalDiffTime, Change)]
changes c = mapMaybe change . reverse <$> readIORef (ctlEvents c)
  where
    change (t, e) = case e of
      LevelChanged _ ch _ -> Just (t, ch)
      _ -> Nothing

-- | Wait until the controller's clock reaches the instant given.
untilClock :: Controller -> NominalDiffTime -> IO ()
untilClock c t = readIORef (ctlClock c) >>= \now -> when (now < t) (threadDelay 200 >> untilClock c t)

-- | Wait until the hold reports the change given.
untilChange :: Controller -> Change -> IO ()
untilChange c ch = changes c >>= \cs -> when (ch `notElem` map snd cs) (threadDelay 200 >> untilChange c ch)

renewing :: IO Check
renewing = do
  c <- newController Customer True
  r <- withInstallerOn (controllerRequests c) (reportTo c) (untilClock c 7000)
  cs <- changes c
  pure
    ( "the hold enters at once, renews 55 minutes from each entry or renewal by an entry at installer level, and leaves on exit",
      do
        expect r (Right ())
        expect (take 3 cs) [(0, LevelEntered), (3300, LevelRenewed), (6600, LevelRenewed)]
        expect (map snd (drop 3 cs)) [LevelLeft]
    )

renewalUntaken :: IO Check
renewalUntaken = do
  c <- (\c -> c {ctlRenewalTakes = False}) <$> newController Customer True
  r <- withInstallerOn (controllerRequests c) (reportTo c) (untilClock c 3400)
  cs <- changes c
  pure
    ( "a renewal that left the level at customer level is a failed try, and the hold enters from customer level 30 s later",
      do
        expect r (Right ())
        expect (take 3 cs) [(0, LevelEntered), (3300, LevelFailed (AnsweredAt Customer)), (3330, LevelEntered)]
    )

fallingBack :: IO Check
fallingBack = do
  c <- newController Customer True
  r <- withInstallerOn (controllerRequests c) (reportTo c) $ do
    untilClock c 600
    writeIORef (ctlLevel c) Customer
    untilChange c LevelFellBack
    untilClock c 1200
  cs <- changes c
  pure
    ( "the hold enters again in the round after it saw the level fall back",
      do
        expect r (Right ())
        expect (map snd cs) [LevelEntered, LevelFellBack, LevelEntered, LevelLeft]
        case cs of
          [_, (fell, _), (again, _), _] -> expect (again - fell) holdPeriod
          _ -> Right ()
    )

givingUp :: IO Check
givingUp = do
  c <- newController Customer False
  r <- withInstallerOn (controllerRequests c) (reportTo c) (untilChange c LevelGaveUp)
  cs <- changes c
  asked <- reverse <$> readIORef (ctlLog c)
  let failed = LevelFailed (AnsweredAt Customer)
  pure
    ( "the hold tries 30 s apart, gives up after three tries, and leaves on exit only after reading Customer twice",
      do
        expect r (Right ())
        expect cs [(0, failed), (30, failed), (60, failed), (90, LevelGaveUp)]
        -- the leave on exit, after an entry that may still take
        expect (map snd (dropWhile ((/= "leave") . snd) asked)) ["leave", "leave"]
    )

beginningAtInstaller :: IO Check
beginningAtInstaller = do
  c <- newController Installer True
  r <- withInstallerOn (controllerRequests c) (reportTo c) (untilClock c 60)
  cs <- changes c
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  pure
    ( "the hold renews an installer level standing as it begins, at once, and leaves it on exit",
      do
        expect r (Right ())
        expect asked ["renew", "leave"]
        expect (take 1 cs) [(0, LevelRenewed)]
        expect (map snd cs) [LevelRenewed, LevelLeft]
    )

refusedAtOtherSoftware :: IO Check
refusedAtOtherSoftware = do
  c <- newController Customer True
  ran <- newIORef False
  r <- withInstallerOn (controllerRequests c) {holdWritable = const CannotWrite} (reportTo c) (writeIORef ran True)
  other <- newController (OtherLevel otherLevel) True
  r' <- withInstallerOn (controllerRequests other) (reportTo other) (writeIORef ran True)
  didRun <- readIORef ran
  pure
    ( "the hold runs nothing on other software or at another level, and says why",
      do
        expect r (Left (UnheldUnwritable 1))
        expect r' (Left (UnheldAt otherLevel))
        that "the action ran" (not didRun)
    )

-- | The action returns while the hold is in a request: the hold is
-- interrupted before the leave goes out.
cancelledInRequest :: IO Check
cancelledInRequest = do
  c <- newController Customer True
  started <- newEmptyMVar
  tries <- newIORef (0 :: Int)
  let entering = do
        logged c "enter"
        n <- atomicModifyIORef' tries (\k -> (k + 1, k + 1))
        -- the first round's, before the action, does not take; the thread's
        -- is cut short
        if n == 1
          then pure (onSession (Right (EntrySent (LevelSent Customer (Right Customer) (Right [])))))
          else do
            putMVar started ()
            threadDelay 10000000 `onException` logged c "interrupted"
            holdEnter (controllerRequests c)
  r <- withInstallerOn (controllerRequests c) {holdEnter = entering} (reportTo c) (takeMVar started)
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  pure
    ( "the hold's thread, cut short in an entry, ends before the leave on exit, which reads customer level again",
      do
        expect r (Right ())
        expect asked ["enter", "enter", "interrupted", "leave", "leave"]
    )

-- | The action returns while the hold is in a renewal: the renewal may have
-- gone out, so the leave on exit waits 'tryGap' after it.
cancelledInRenewal :: IO Check
cancelledInRenewal = do
  c <- newController Installer True
  started <- newEmptyMVar
  tries <- newIORef (0 :: Int)
  let renewing' = do
        n <- atomicModifyIORef' tries (\k -> (k + 1, k + 1))
        -- the first round's, before the action, takes; the thread's is cut
        -- short
        if n == 1
          then holdRenew (controllerRequests c)
          else do
            logged c "renew"
            putMVar started ()
            threadDelay 10000000 `onException` logged c "interrupted"
            holdRenew (controllerRequests c)
  r <- withInstallerOn (controllerRequests c) {holdRenew = renewing'} (reportTo c) (takeMVar started)
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  waits <- (\es -> [w | (_, LeaveWaits w) <- reverse es]) <$> readIORef (ctlEvents c)
  pure
    ( "the hold's thread, cut short in a renewal, ends before the leave on exit, which waits for the gap after it",
      do
        expect r (Right ())
        expect asked ["renew", "renew", "interrupted", "leave"]
        expect waits [tryGap]
    )

-- | The first round enters the level before the action begins.
enteredBeforeAction :: IO Check
enteredBeforeAction = do
  c <- newController Customer True
  r <- withInstallerOn (controllerRequests c) (reportTo c) (readIORef (ctlLevel c))
  pure ("the hold enters the level before the action begins", expect r (Right Installer))

-- | An entry fails before its save, its status read unanswered, and a
-- person enters installer level at the display meanwhile: the hold renews
-- that level, and leaves it on exit.
failedBeforeTheSave :: IO Check
failedBeforeTheSave = do
  c <- newController Customer True
  let entering = do
        logged c "enter"
        writeIORef (ctlLevel c) Installer
        pure (onSession (Left (Ended NoAnswer)))
  r <- withInstallerOn (controllerRequests c) {holdEnter = entering} (reportTo c) (untilClock c 120)
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  cs <- changes c
  pure
    ( "after an entry that failed before its save, the hold renews an installer level someone else entered, and leaves it on exit",
      do
        expect r (Right ())
        expect asked ["enter", "renew", "leave"]
        expect (map snd cs) [LevelFailed (FailedWith (Ended NoAnswer)), LevelRenewed, LevelLeft]
    )

-- | When the hold read the level.
statusTimes :: Controller -> IO [NominalDiffTime]
statusTimes c = map fst . filter ((== "status") . snd) . reverse <$> readIORef (ctlLog c)

-- | Wait until the controller's clock reaches the instant given, or the
-- hold has read the level more often than a hold at its period would by
-- then, so that one that reads with no pause ends too.
untilClockOrReads :: Controller -> NominalDiffTime -> IO ()
untilClockOrReads c t = do
  now <- readIORef (ctlClock c)
  n <- length <$> statusTimes c
  when (now < t && n < 2 * ceiling (t / holdPeriod) + 2) (threadDelay 200 >> untilClockOrReads c t)

-- | The hold's first entry does not take, and from its next round on the
-- session gives no Writable: rounds past the instant its next try was due
-- read the level once a period.
pastDueBarred :: IO Check
pastDueBarred = do
  c <- newController Customer False
  let rq = controllerRequests c
      statusRead = do
        r <- holdStatus rq
        n <- length <$> statusTimes c
        pure (if n > 2 then r {replyResult = (\x -> x {exchangeSession = 2}) <$> replyResult r} else r)
  r <- withInstallerOn rq {holdStatus = statusRead, holdWritable = writableWhere (/= 2)} (reportTo c) (untilClockOrReads c 200)
  reads' <- statusTimes c
  pure
    ( "a hold past the instant of its try, on a session that gives no Writable, reads the level once a period",
      do
        expect r (Right ())
        expect (take 6 reads') [0, 0, 30, 60, 90, 120]
    )

-- | The hold entered, and finds no session from before the renewal is due
-- on: it tries once a period.
pastDueUnread :: IO Check
pastDueUnread = do
  c <- newController Customer True
  let rq = controllerRequests c
      statusRead = do
        r <- holdStatus rq
        now <- readIORef (ctlClock c)
        pure (if now < 3000 then r else Reply [SessionNotOpened (NotAuthorized Nothing)] (Left NoSession))
  r <- withInstallerOn rq {holdStatus = statusRead} (reportTo c) (untilClockOrReads c 3500)
  reads' <- filter (>= 3000) <$> statusTimes c
  pure
    ( "a hold past the instant of its renewal, without a session, reads the level once a period",
      do
        expect r (Right ())
        expect (take 12 reads') [3000, 3030 .. 3330]
    )

-- | The first entry answers at customer level and takes late, once the next
-- round has read Customer, before the next entry reads the level: the
-- installer level is the hold's, which renews it and leaves it on exit.
lateEntry :: IO Check
lateEntry = do
  c <- newController Customer False
  entries <- newIORef (0 :: Int)
  let rq = controllerRequests c
      entering = do
        n <- atomicModifyIORef' entries (\k -> (k + 1, k + 1))
        when (n == 2) (writeIORef (ctlLevel c) Installer)
        holdEnter rq
  r <- withInstallerOn rq {holdEnter = entering} (reportTo c) (untilClockOrReads c 90)
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  pure
    ( "an entry that takes after the round that tried again read Customer is the hold's, which renews it and leaves it on exit",
      do
        expect r (Right ())
        expect asked ["enter", "enter", "renew", "leave"]
    )

-- | The hold entered, and the session gives no Writable for two rounds,
-- then does again: the hold renews its entry in time.
barredForAWhile :: IO Check
barredForAWhile = do
  c <- newController Customer True
  let rq = controllerRequests c
      statusRead = do
        r <- holdStatus rq
        now <- readIORef (ctlClock c)
        pure (if now >= 600 && now < 660 then r {replyResult = (\x -> x {exchangeSession = 2}) <$> replyResult r} else r)
  r <- withInstallerOn rq {holdStatus = statusRead, holdWritable = writableWhere (/= 2)} (reportTo c) (untilClockOrReads c 3400)
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  cs <- changes c
  pure
    ( "a hold whose session gives no Writable for a while says so once, and renews the level once one does again",
      do
        expect r (Right ())
        expect asked ["enter", "renew", "leave"]
        expect (take 3 cs) [(0, LevelEntered), (600, LevelNotWritable), (3300, LevelRenewed)]
        expect (map snd (drop 3 cs)) [LevelLeft]
    )

-- | The hold entered, and its reads of the level fail for two rounds: each
-- is a change, and so is the first read after them.
unreadForAWhile :: IO Check
unreadForAWhile = do
  c <- newController Customer True
  let rq = controllerRequests c
      statusRead = do
        r <- holdStatus rq
        now <- readIORef (ctlClock c)
        pure (if now >= 600 && now < 660 then r {replyResult = (\x -> x {exchangeResult = Left (Ended NoAnswer)}) <$> replyResult r} else r)
  r <- withInstallerOn rq {holdStatus = statusRead} (reportTo c) (untilClockOrReads c 700)
  events <- map snd . reverse <$> readIORef (ctlEvents c)
  pure
    ( "a hold reports every failed read of the level with no level, and the first read after them with the level it read",
      do
        expect r (Right ())
        expect
          (take 4 [(ch, l) | LevelChanged _ ch l <- events])
          [ (LevelEntered, Just Installer),
            (LevelUnread (Ended NoAnswer), Nothing),
            (LevelUnread (Ended NoAnswer), Nothing),
            (LevelReadAgain, Just Installer)
          ]
    )

-- | A hold that throws interrupts the action with its exception.
holdDies :: IO Check
holdDies = do
  c <- newController Customer True
  reads' <- newIORef (0 :: Int)
  let rq = controllerRequests c
      failingStatus = do
        n <- atomicModifyIORef' reads' (\k -> (k + 1, k + 1))
        -- the third read is the first of the hold's thread
        if n > 2 then throwIO Boom else holdStatus rq
  r <- timeout 2000000 (try (withInstallerOn rq {holdStatus = failingStatus} (reportTo c) (threadDelay 10000000)))
  pure
    ( "a hold that throws interrupts the action, and its exception comes out of withInstaller",
      case r of
        Nothing -> Left "the action was not interrupted"
        Just (Right _) -> Left "withInstaller returned"
        Just (Left e) -> expect (linkedBoom e) (Just Boom)
    )
  where
    linkedBoom :: SomeException -> Maybe Boom
    linkedBoom e = fromException e >>= \(ExceptionInLinkedThread _ inner) -> fromException inner

-- | A second hold begins and ends while a first holds the level.
twoHolders :: IO Check
twoHolders = do
  c <- newController Customer True
  b <- anotherHolder c
  inner <- newIORef Nothing
  r <- withInstallerOn (controllerRequests c) (reportTo c) $ do
    untilClock c 100
    withInstallerOn (controllerRequests b) (reportTo b) (untilChange b LevelRenewed) >>= writeIORef inner . Just
    untilClock c 200
  r' <- readIORef inner
  cs <- changes c
  second <- filter notLink . map snd . reverse <$> readIORef (ctlEvents b)
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  pure
    ( "a second hold beside a first renews the level the first entered and leaves nothing, and the first never sees the level fall back",
      do
        expect r (Right ())
        expect r' (Just (Right ()))
        expect (map snd cs) [LevelEntered, LevelLeft]
        expect second [LevelChanged 1 LevelRenewed (Just Installer), ExitNotLeft LeaveToOthers]
        expect asked ["enter", "renew", "leave"]
    )

-- | A hold begins while another holder on the host leaves the level.
waitingForLeave :: IO Check
waitingForLeave = do
  c <- newController Customer True
  leaving <- tryFakeLock (ctlLock c) Exclusive
  done <- newEmptyMVar
  _ <- forkIO (withInstallerOn (controllerRequests c) (reportTo c) (untilChange c LevelEntered) >>= putMVar done)
  let waited = readIORef (ctlEvents c) >>= \es -> when (WaitingForLeave `notElem` map snd es) (threadDelay 200 >> waited)
  waited
  threadDelay 2000
  meanwhile <- readIORef (ctlLog c)
  sequence_ leaving
  r <- takeMVar done
  cs <- changes c
  pure
    ( "a hold that begins while another holder leaves says that it waits, and sends nothing until the leave is done",
      do
        that "the other holder took the lock exclusive" (not (null leaving))
        expect meanwhile []
        expect r (Right ())
        expect (map snd cs) [LevelEntered, LevelLeft]
    )

-- | The last holder leaves the level holding the lock exclusive.
lastOfTwo :: IO Check
lastOfTwo = do
  c <- newController Customer True
  let rq = controllerRequests c
      FakeLock state = ctlLock c
  during <- newIORef Nothing
  r <- withInstallerOn rq {holdLeave = (readIORef state >>= writeIORef during . Just) >> holdLeave rq} (reportTo c) (untilChange c LevelEntered)
  leftWith <- readIORef during
  after <- readIORef state
  pure
    ( "the last holder leaves the level holding the lock exclusive, and lets it go after",
      do
        expect r (Right ())
        expect leftWith (Just (0, True))
        expect after (0, False)
    )

-- | A one-shot on the controller given whose first read is refused: the
-- result, and what was asked or done, in order, but the reads of the level.
-- The exit is logged as @exit@, and the reads as @first@ and @again@.
refusedOnce :: Controller -> HoldRequests IO Int Ending -> IO String -> IO (String, [String])
refusedOnce c rq again = do
  r <- readAtInstallerOn rq (reportTo c) (logged c "exit") (logged c "first" >> pure (SomeRefused "first" (logged c "again" >> again)))
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  pure (r, asked)

onceEntered :: IO Check
onceEntered = do
  c <- newController Customer True
  (r, asked) <- refusedOnce c (controllerRequests c) (pure "again")
  cs <- changes c
  waits <- (\es -> [w | (_, LeaveWaits w) <- reverse es]) <$> readIORef (ctlEvents c)
  lock <- let FakeLock l = ctlLock c in readIORef l
  pure
    ( "a one-shot refused at customer level enters, reads again what was refused, and leaves the level after its exit's action, 30 s after the entry",
      do
        expect r "again"
        expect asked ["first", "enter", "again", "exit", "leave"]
        expect cs [(0, LevelEntered), (tryGap, LevelLeft)]
        expect waits [tryGap]
        expect lock (0, False)
    )

onceWhole :: IO Check
onceWhole = do
  c <- newController Customer True
  r <- readAtInstallerOn (controllerRequests c) (reportTo c) (logged c "exit") (logged c "first" >> pure (AllRead "first"))
  asked <- map snd . reverse <$> readIORef (ctlLog c)
  pure
    ( "a one-shot whose first read is whole sends nothing else, not even a read of the level",
      do
        expect r "first"
        expect asked ["first", "exit"]
    )

onceUnderAnother :: IO Check
onceUnderAnother = do
  c <- newController Installer True
  other <- tryFakeLock (ctlLock c) Shared
  (r, asked) <- refusedOnce c (controllerRequests c) (pure "again")
  sequence_ other
  pure
    ( "a one-shot under an installer level another holds reads again at once, and neither renews nor leaves it",
      do
        that "the other holder took the lock" (not (null other))
        expect r "again"
        expect asked ["first", "again", "exit"]
    )

onceUntaken :: IO Check
onceUntaken = do
  c <- newController Customer False
  (r, asked) <- refusedOnce c (controllerRequests c) (pure "again")
  cs <- changes c
  let failed = LevelFailed (AnsweredAt Customer)
  pure
    ( "a one-shot whose entry does not take tries 30 s apart, gives up after three tries with what it read first, and leaves where a code may take late",
      do
        expect r "first"
        expect cs [(0, failed), (30, failed), (60, failed), (90, LevelGaveUp)]
        expect asked ["first", "enter", "enter", "enter", "exit", "leave", "leave"]
    )

onceLeftToOthers :: IO Check
onceLeftToOthers = do
  c <- newController Customer True
  let rq = controllerRequests c
  -- another holder begins once the entry took
  other <- newIORef Nothing
  (r, asked) <- refusedOnce c rq (tryFakeLock (ctlLock c) Shared >>= writeIORef other >> pure "again")
  readIORef other >>= sequence_
  es <- map snd . reverse <$> readIORef (ctlEvents c)
  pure
    ( "a one-shot that entered leaves nothing where another holder took the lock since",
      do
        expect r "again"
        expect asked ["first", "enter", "again", "exit"]
        that "the one-shot said that it left the level to others" (ExitNotLeft LeaveToOthers `elem` es)
    )

onceThrown :: IO Check
onceThrown = do
  c <- newController Customer True
  r <- try (refusedOnce c (controllerRequests c) (throwIO (userError "cut")))
  asked <- filter (/= "status") . map snd . reverse <$> readIORef (ctlLog c)
  pure
    ( "a one-shot cut short in its read again runs its exit's action, leaves the level, and throws again",
      do
        expect (either (Just . show) (const Nothing) (r :: Either IOError (String, [String]))) (Just (show (userError "cut")))
        expect asked ["first", "enter", "again", "exit", "leave"]
    )
