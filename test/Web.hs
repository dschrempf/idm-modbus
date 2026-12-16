{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Web
-- Description :  Checks of a web link, a web round and the hold of the installer level, against fakes
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The hold's decisions, which have no IO, are checked in "Hold".
module Web (webLinkChecks, webRoundChecks, otherLevel) where

import Check (Check, expect, that, timedOut)
import Control.Concurrent (forkIO, killThread, newEmptyMVar, putMVar, readMVar, takeMVar, threadDelay)
import Control.Concurrent.Async (ExceptionInLinkedThread (..))
import Control.Exception (Exception, SomeException, bracket, finally, fromException, onException, throwIO, try)
import Control.Monad (forever, replicateM, void, when)
import Control.Monad.Trans.State.Strict (State, modify, runState)
import qualified Data.Aeson as A
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe, mapMaybe)
import qualified Data.Text as T
import Data.Time (LocalTime (..), NominalDiffTime, ZonedTime, defaultTimeLocale, fromGregorian, getZonedTime, midnight, parseTimeOrError)
import IDM.Modbus.TCP (Host (..), Port (..))
import IDM.Navigator.Capture.Tenacity (Captured (..), Cause (..), Fatal (..), Incomplete (..), Tenacity (..), capture, defaultTenacity)
import qualified IDM.Navigator.Capture.Walk as Walk
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Web
import IDM.Navigator.Web.Clock (ClockSetting (..), Force (..), Offset (..))
import IDM.Navigator.Web.Installer
import IDM.Navigator.Web.Level (Entry (..), HourStep (..), Leave (..), LevelSent (..), Renewal (..), Unleavable (..))
import IDM.Navigator.Web.Link
import qualified IDM.Navigator.Web.Link as WL
import IDM.Navigator.Web.Lock (SharedExclusive (..))
import qualified IDM.Navigator.Web.Rounds as WR
import IDM.Navigator.Web.Session (Ending (..), Failure (..))
import qualified IDM.Navigator.Web.Session as Session
import IDM.Navigator.Writability (Writability (..))
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB
import qualified Network.WebSockets as WS
import Support (fakeWaitClock, json, writableWhere)
import System.Timeout (timeout)

-- | What a fake web backend has seen, its sessions numbered from 1 in the
-- order opened, and viewed as ten times their number.
data Fake = Fake
  { fakeOpened :: IORef Int,
    -- | how many sessions may open; the rest fail
    fakeOpenable :: Int,
    fakeInFlight :: IORef Int,
    -- | whether a request arrived while another was in flight
    fakeOverlapped :: IORef Bool,
    -- | as a connection does: a request's failure
    fakeEnded :: IORef [(Int, Ending)],
    -- | what the fake was asked, latest first
    fakeLog :: IORef [String]
  }

newFake :: Int -> IO Fake
newFake openable = Fake <$> newIORef 0 <*> pure openable <*> newIORef 0 <*> newIORef False <*> newIORef [] <*> newIORef []

said :: Fake -> String -> IO ()
said f m = atomicModifyIORef' (fakeLog f) (\ms -> (m : ms, ()))

sayings :: Fake -> IO [String]
sayings f = reverse <$> readIORef (fakeLog f)

-- | A request on a session, as the fake sees it.
asking :: Fake -> IO a -> IO a
asking f act = do
  n <- atomicModifyIORef' (fakeInFlight f) (\k -> (k + 1, k + 1))
  when (n > 1) (writeIORef (fakeOverlapped f) True)
  r <- act `onException` leave
  r <$ leave
  where
    leave = atomicModifyIORef' (fakeInFlight f) (\k -> (k - 1, ()))

-- | End the session given, as a request's failure does.
endSession :: Fake -> Int -> Ending -> IO ()
endSession f s why = atomicModifyIORef' (fakeEnded f) (\es -> ((s, why) : es, ()))

-- | A web link's requests of the fake: the answers to a query and the
-- level's writes on each session.
fakeRequests :: Fake -> (Int -> Query -> IO (Either Failure [A.Value])) -> (Int -> Maybe (WL.Writes IO)) -> WL.LinkRequests IO Int Int
fakeRequests f answer writes =
  WL.LinkRequests
    { WL.linkSessions =
        Sessions
          { openSession = do
              n <- atomicModifyIORef' (fakeOpened f) (\k -> (k + 1, k + 1))
              pure (if n <= fakeOpenable f then Right n else Left (NotAuthorized Nothing)),
            closeSession = const (pure ()),
            viewOf = (* 10),
            endedOf = \s -> lookup s <$> readIORef (fakeEnded f),
            idleFor = const (pure 0),
            idleLimit = const Nothing,
            pauseBetween = const 0,
            pacingClock = monotonicNow,
            pacingSleep = delayFor,
            wallClock = getZonedTime
          },
      WL.askOn = \s q -> asking f (answer s q) >>= traverse stamped,
      WL.writesOn = writes
    }

-- | Messages, stamped as a session stamps them.
stamped :: [A.Value] -> IO (Session.Timed ZonedTime)
stamped ms = (\t -> Session.Timed t ms t) <$> getZonedTime

-- | A status answer at the level given.
statusMessage :: UserLevel -> A.Value
statusMessage l = json ("{\"status\":{\"userlevel\":" <> show (userLevelNumber l) <> ",\"jsonVersion\":11,\"timestamp\":1790697120000}}")

-- | Level 4, which the captures have not seen.
otherLevel :: OtherLevel
otherLevel = case userLevel 4 of
  OtherLevel o -> o
  l -> error ("not another level: " <> show l)

-- | Every query answered with a status at customer level, after the time given.
answeringAfter :: NominalDiffTime -> Int -> Query -> IO (Either Failure [A.Value])
answeringAfter t _ _ = delayFor t >> pure (Right [statusMessage Customer])

-- | The session a reply's request went out on, if it went out.
answeredOn :: Reply v o e a -> Maybe v
answeredOn r = either (const Nothing) (Just . exchangeSession) (replyResult r)

data Boom = Boom
  deriving (Show, Eq)

instance Exception Boom

webLinkChecks :: IO [Check]
webLinkChecks = do
  results <-
    timeout 30000000 $
      sequence
        [ oneAtATime,
          reopened,
          levelOnTableSoftware,
          entryWaitsUnlocked,
          entryLossReported,
          clockWaitsUnlocked,
          exitGivesUpOnUnreadSoftware,
          exitGivesUpWithoutSession,
          notOpenedAtBegin,
          renewing,
          renewalUntaken,
          fallingBack,
          givingUp,
          beginningAtInstaller,
          refusedAtOtherSoftware,
          cancelledInRequest,
          enteredBeforeAction,
          failedBeforeTheSave,
          pastDueBarred,
          pastDueUnread,
          lateEntry,
          barredForAWhile,
          unreadForAWhile,
          holdDies,
          twoHolders,
          waitingForLeave,
          lastOfTwo,
          onceEntered,
          onceWhole,
          onceUnderAnother,
          onceUntaken,
          onceLeftToOthers,
          onceThrown,
          walkGoesOnPastNoReply,
          walkStopsOnOtherSoftware,
          walkStopsOnRefusedPin
        ]
  backend <- backendChecks
  pure $
    backend <> case results of
      Just cs -> cs
      Nothing -> [("the checks of a web link and the hold", Left "they did not end within 30 s")]

-- | What a fake web backend on the loopback interface does with a
-- connection.
data Answer
  = -- | reads the upgrade and answers it with the status line given, then
    -- closes
    Unavailable String
  | -- | reads the upgrade and closes without an answer
    Silent
  | -- | takes the PIN, refuses the version read, and answers every request
    -- after it with a status at customer level
    Serving
  | -- | as 'Serving', but answers the first request after the version read
    -- with a close frame of the reason given
    Closing String

-- | Accept connections, each answered as the script's next 'Answer' says,
-- 'Serving' once the script is done.
fakeBackend :: IORef [Answer] -> N.Socket -> IO ()
fakeBackend script lsock = forever $ do
  (sock, _) <- N.accept lsock
  a <- atomicModifyIORef' script (\case [] -> ([], Serving); x : xs -> (xs, x))
  forkIO . void $ (try (answering a sock) :: IO (Either SomeException ())) `finally` N.close sock
  where
    answering a sock = case a of
      Unavailable line -> do
        _ <- NB.recv sock 4096
        NB.sendAll sock (BC.pack ("HTTP/1.1 " <> line <> "\r\nContent-Length: 0\r\n\r\n"))
      Silent -> void (NB.recv sock 4096)
      Serving -> do
        conn <- accepted sock
        forever (WS.receiveDataMessage conn >> WS.sendTextData conn (A.encode (statusMessage Customer)))
      Closing why -> do
        conn <- accepted sock
        _ <- WS.receiveDataMessage conn
        WS.sendCloseCode conn 1011 (BL.pack why)
        forever (WS.receiveDataMessage conn)
    accepted sock = do
      conn <- WS.acceptRequest =<< WS.makePendingConnection sock WS.defaultConnectionOptions
      WS.sendTextData conn (BL.pack "{\"authorized\":true}")
      _ <- WS.receiveDataMessage conn
      WS.sendTextData conn (BL.pack "{\"setting\":{\"note\":{\"text\":\"setting item [4754] is not accessible!\"}}}")
      pure conn

-- | The checks of a web link on sessions to a fake backend on the loopback
-- interface, which answers each connection as a script says.
backendChecks :: IO [Check]
backendChecks = do
  script <- newIORef [Unavailable ("503 Service Unavailable " <> mac), Silent, Closing (myIdm <> " " <> mac)]
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let pace = Session.defaultPace {Session.paceInterval = 0, Session.pacePatience = 2}
        opening = Session.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Session.Pin "0000")
    bracket (forkIO (fakeBackend script lsock)) killThread $ \_ ->
      WL.withLink opening $ \link -> do
        asked <- try (replicateM 4 (WL.askStatus link))
        pure $ case asked of
          Left (e :: SomeException) -> let threw = Left ("a request threw: " <> show e) in [threw, threw]
          Right replies -> [handshakes replies, closed replies]
  pure $
    zip
      [ "a web link fails to open where the handshake is answered 503 or not at all, throws nothing, and opens on the next request",
        "a web session lost to a close frame says why redacted, as does a handshake's status line, and the web link opens another"
      ]
      (fromMaybe (repeat timedOut) results)
  where
    mac = "00:1A:2B:3C:4D:5E"
    myIdm = "m12345@abcdef"
    handshakes replies = case replies of
      [unavailable, silent, opened, _] -> do
        expect (replyBefore unavailable) [SessionNotOpened (Ended (Lost "the handshake was answered 503 Service Unavailable <redacted>: Wrong response status or message."))]
        expect (either Just (const Nothing) (replyResult unavailable)) (Just NoSession)
        expect (replyBefore silent) [SessionNotOpened (Ended (Lost "Network.WebSockets.Client.newClientConnection: no handshake response from server"))]
        expect (either Just (const Nothing) (replyResult silent)) (Just NoSession)
        that ("the third request opened no session: " <> show (replyBefore opened)) (isOpened (replyBefore opened))
      _ -> Left ("not four replies: " <> show (length replies))
    closed replies = case replies of
      [_, _, closing, served] -> do
        let why = Lost "CloseRequest 1011 \"<redacted> <redacted>\""
        expect [(exchangeResult x, exchangeEnded x) | Right x <- [replyResult closing]] [(Left (Ended why), Just why)]
        that ("the fourth request opened no session: " <> show (replyBefore served)) (isOpened (replyBefore served))
        expect [statusUserLevel <$> exchangeResult x | Right x <- [replyResult served]] [Right Customer]
      _ -> Left ("not four replies: " <> show (length replies))
    isOpened before = case before of
      [SessionOpened _] -> True
      _ -> False
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 4
      pure sock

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
  first <- WL.ask link StatusOverview
  second <- WL.ask link StatusOverview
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
  (clock, slept) <- fakeWaitClock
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
  (clock, _) <- fakeWaitClock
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
  (clock, slept) <- fakeWaitClock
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
  entry <- WL.enterInstaller link
  renewal <- WL.renewInstaller link
  exit <- WL.leaveInstaller link
  clock <- WL.setClock Forced link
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
  let writes = WL.Writes $ \w ->
        said f (show w) >> case w of
          WL.Once WL.EnterLevel -> pure (Right (HourTurnsIn 0.3))
          WL.AfterTheHour WL.EnterLevel -> pure (Right (EntrySent (LevelSent Customer (Right Installer) (Right []))))
          _ -> unexpected
      answer s q = said f "status" >> answeringAfter 0 s q
  link <- WL.newLink (fakeRequests f answer (const (Just writes)))
  done <- newEmptyMVar
  _ <- forkIO (WL.enterInstaller link >>= putMVar done)
  threadDelay 100000
  asked <- timeout 150000 (WL.askStatus link)
  entry <- takeMVar done
  order <- sayings f
  pure
    ( "an entry near the hour waits for it to turn with the web link's lock released",
      do
        that "a request waited for the entry's wait" (maybe False (const True) asked)
        expect order ["Once EnterLevel", "status", "AfterTheHour EnterLevel"]
        expect (replyBefore entry) [SessionOpened 10]
        expect (fmap exchangeResult (replyResult entry)) (Right (Right (EntrySent (LevelSent Customer (Right Installer) (Right [])))))
    )

-- | An entry whose first step ended its session reports the loss before
-- the opening of the session its second step goes out on.
entryLossReported :: IO Check
entryLossReported = do
  f <- newFake 2
  let entered = EntrySent (LevelSent Customer (Right Installer) (Right []))
      writes s = Just $ WL.Writes $ \case
        WL.Once WL.EnterLevel -> endSession f s NoAnswer >> pure (Right (HourTurnsIn 0.05))
        WL.AfterTheHour WL.EnterLevel -> pure (Right entered)
        _ -> unexpected
  link <- WL.newLink (fakeRequests f (answeringAfter 0) writes)
  entry <- WL.enterInstaller link
  pure
    ( "an entry whose first step ended its session reports the loss before its second step's session",
      do
        expect (replyBefore entry) [SessionOpened 10, SessionDropped NoAnswer, SessionOpened 20]
        expect (fmap exchangeResult (replyResult entry)) (Right (Right entered))
    )

-- | A write of the clock near the hour lets another request through while
-- it waits, and both its steps take the force given.
clockWaitsUnlocked :: IO Check
clockWaitsUnlocked = do
  f <- newFake 1
  let written = ClockWithin (Offset 0 1)
      writes = WL.Writes $ \w ->
        said f (show w) >> case w of
          WL.Once (WL.SetClock _) -> pure (Right (HourTurnsIn 0.3))
          WL.AfterTheHour (WL.SetClock _) -> pure (Right written)
          _ -> unexpected
      answer s q = said f "status" >> answeringAfter 0 s q
  link <- WL.newLink (fakeRequests f answer (const (Just writes)))
  done <- newEmptyMVar
  _ <- forkIO (WL.setClock Forced link >>= putMVar done)
  threadDelay 100000
  asked <- timeout 150000 (WL.askStatus link)
  clock <- takeMVar done
  order <- sayings f
  pure
    ( "a write of the clock near the hour waits for it to turn with the web link's lock released",
      do
        that "a request waited for the clock's wait" (maybe False (const True) asked)
        expect order ["Once (SetClock Forced)", "status", "AfterTheHour (SetClock Forced)"]
        expect (replyBefore clock) [SessionOpened 10]
        expect (fmap exchangeResult (replyResult clock)) (Right (Right written))
    )

-- | The writes of a session on which an entry takes and a leave fails,
-- ending the session.
failingLeave :: Fake -> Int -> Maybe (WL.Writes IO)
failingLeave f s
  | s == 1 =
      Just $ WL.Writes $ \case
        WL.Once WL.EnterLevel -> pure (Right (StepDone entered))
        WL.AfterTheHour WL.EnterLevel -> pure (Right entered)
        WL.Once WL.RenewLevel -> pure (Right (StepDone renewed))
        WL.AfterTheHour WL.RenewLevel -> pure (Right renewed)
        WL.LeaveLevel -> do
          said f "leave"
          endSession f s NoAnswer
          pure (Left (Ended NoAnswer))
        _ -> unexpected
  -- the sessions after the first could not read the software
  | otherwise = Nothing
  where
    entered = EntrySent (LevelSent Customer (Right Installer) (Right []))
    renewed = RenewalSent (LevelSent Installer (Right Installer) (Right []))

-- | What a fake's writes answer to a write the check does not expect: a
-- failure, so that the check sees it.
unexpected :: IO (Either Failure a)
unexpected = pure (Left (Unrecognized A.Null))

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
  -- a clock the hold's sleeps advance, so that the leave's wait costs nothing
  clock <- newIORef 0
  let rq = (holdRequestsOn (fakeLock lock) (writableWhere (== 10)) link) {holdClock = readIORef clock, holdSleep = \t -> modifyIORef' clock (+ t)}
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

notLink :: HoldEventOn v e -> Bool
notLink = \case
  LinkDid _ -> False
  _ -> True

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

-- | A lock of the host in memory: how many hold it shared, and whether one
-- holds it exclusive.
newtype FakeLock = FakeLock (IORef (Int, Bool))

newFakeLock :: IO FakeLock
newFakeLock = FakeLock <$> newIORef (0, False)

fakeLock :: FakeLock -> HoldLock IO
fakeLock l = HoldLock {lockTry = tryFakeLock l, lockShared = waiting}
  where
    waiting = tryFakeLock l Shared >>= maybe (threadDelay 100 >> waiting) pure

tryFakeLock :: FakeLock -> SharedExclusive -> IO (Maybe (IO ()))
tryFakeLock (FakeLock r) mode = atomicModifyIORef' r $ \(n, ex) -> case mode of
  Shared | not ex -> ((n + 1, ex), Just (atomicModifyIORef' r (\(k, e) -> ((k - 1, e), ()))))
  Exclusive | n == 0 && not ex -> ((n, True), Just (atomicModifyIORef' r (\(k, _) -> ((k, False), ()))))
  _ -> ((n, ex), Nothing)

logged :: Controller -> String -> IO ()
logged c m = readIORef (ctlClock c) >>= \t -> modifyIORef' (ctlLog c) ((t, m) :)

-- | A reply on session 1, sent at once.
onSession :: a -> Reply Int Failure Ending a
onSession a = Reply [] (Right (Exchange 1 (SentAt stamp 0) a Nothing))

stamp :: ZonedTime
stamp = parseTimeOrError False defaultTimeLocale "%Y-%m-%dT%H:%M:%S%Ez" "2026-12-06T12:00:00+01:00"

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
      holdClock = readIORef (ctlClock c),
      -- the action, in another thread, gets a turn between two rounds
      holdSleep = \t -> modifyIORef' (ctlClock c) (+ t) >> threadDelay 100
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

-- | Checks of a web round, read off a fake in 'State'.
webRoundChecks :: [Check]
webRoundChecks =
  [ ( "a web round stamps a query with the time it was sent, reports a loss after its query, and goes on",
      do
        let (r, seen) = roundOf [StatusOverview, sensors, SystemOverview]
        expect (length (WR.roundAsked r)) 3
        expect
          seen
          [ "link opened 10",
            "asked StatusOverview at 5s on 10: answered",
            "asked SettingDetail (SettingId \"4768\") at 6s on 10: failed",
            "link dropped",
            "link not opened",
            "asked SystemOverview at 1s on none: unsent"
          ]
    ),
    ( "a web round asks nothing after a query that found no session, and has each query it cost in it, unasked",
      do
        let (r, seen) = roundOf [SystemOverview, StatusOverview, sensors]
        expect (length (WR.roundAsked r)) 3
        expect
          seen
          [ "link not opened",
            "asked SystemOverview at 1s on none: unsent",
            "asked StatusOverview at 1s on none: unsent",
            "asked SettingDetail (SettingId \"4768\") at 1s on none: unsent"
          ]
    ),
    ( "a web round asks each query some need names once, in the order of first mention",
      expect
        (WR.needed [WR.need [StatusOverview, sensors] (const (pure ())), WR.need [sensors, SystemOverview] (const (pure ()))] :: [Query])
        [StatusOverview, sensors, SystemOverview]
    ),
    ( "a web need is due in every so many rounds, the first included",
      let needs = [WR.need [StatusOverview] (const (pure ())), WR.needEvery (WR.every @2) [sensors] (const (pure ()))]
       in expect [WR.needed (WR.dueAt n needs) :: [Query] | n <- [0 .. 2]] [[StatusOverview, sensors], [StatusOverview], [StatusOverview, sensors]]
    )
  ]
  where
    sensors = SettingDetail (SettingId (T.pack "4768"))
    roundOf qs = (\(a, s) -> (a, reverse s)) (runState (WR.readRound requests saw qs) [])
    requests :: WR.RoundRequests (State [String]) Int
    requests = WR.RoundRequests answer (pure stamp) (pure 1) (const (pure ()))
    answer q = pure $ case q of
      StatusOverview -> Reply [SessionOpened 10] (Right (Exchange 10 (SentAt stamp 5) (Right [statusMessage Customer]) Nothing))
      SystemOverview -> Reply [SessionNotOpened (NotAuthorized Nothing)] (Left NoSession)
      _ -> Reply [] (Right (Exchange 10 (SentAt stamp 6) (Left (Ended NoAnswer)) (Just NoAnswer)))
    saw :: WR.RoundEventOn Int -> State [String] ()
    saw e = modify (describe e :)
    describe e = case e of
      WR.ReadDone a ->
        "asked "
          <> show (WR.askedQuery a)
          <> " at "
          <> show (sentMonotonic (WR.askedTime a))
          <> " on "
          <> maybe "none" (show . fst) (WR.askedSent a)
          <> ": "
          <> maybe "unsent" (either (const "failed") (const "answered") . snd) (WR.askedSent a)
      WR.LinkDid (SessionOpened v) -> "link opened " <> show v
      WR.LinkDid (SessionNotOpened _) -> "link not opened"
      WR.LinkDid (SessionOpeningThrew _) -> "link opening threw"
      WR.LinkDid (SessionDropped _) -> "link dropped"
      WR.LinkDid (SessionRetired _ _) -> "link retired"
