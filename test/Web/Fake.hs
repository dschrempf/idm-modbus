{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Web.Fake
-- Description :  A fake web link's requests, a fake lock, and what several groups of web checks share
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Web.Fake
  ( Boom (..),
    Fake (..),
    FakeLock (..),
    answeredOn,
    answeringAfter,
    collectedFor,
    endSession,
    fakeLock,
    fakeRequests,
    newFake,
    newFakeLock,
    notLink,
    otherLevel,
    said,
    sayings,
    stamp,
    statusMessage,
    tryFakeLock,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (Exception, onException)
import Control.Monad (when)
import qualified Data.Aeson as A
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (isJust)
import Data.Time (NominalDiffTime, ZonedTime, defaultTimeLocale, getZonedTime, parseTimeOrError)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Web
import IDM.Navigator.Web.Installer
import IDM.Navigator.Web.Link
import qualified IDM.Navigator.Web.Link as WL
import IDM.Navigator.Web.Lock (SharedExclusive (..))
import IDM.Navigator.Web.Session (Ending (..), Failure (..))
import qualified IDM.Navigator.Web.Session as Session
import Support (json)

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
      WL.askOn = \s q -> asking f (answer s q) >>= \r -> (\t -> r >>= collectedFor q t) <$> getZonedTime,
      WL.writesOn = writes
    }

-- | Messages as a connection collects them for the query, up to the first
-- that 'replyTo' reads as its reply, stamped at the time given; none such
-- is no answer.
collectedFor :: Query -> t -> [A.Value] -> Either Failure (Session.Timed t)
collectedFor q t ms = case break (isJust . replyTo q) ms of
  (earlier, m : _) | Just r <- replyTo q m -> Right (Session.Timed t earlier m r t)
  _ -> Left (Ended NoAnswer)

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

notLink :: HoldEventOn v e -> Bool
notLink = \case
  LinkDid _ -> False
  _ -> True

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

stamp :: ZonedTime
stamp = parseTimeOrError False defaultTimeLocale "%Y-%m-%dT%H:%M:%S%Ez" "2026-12-06T12:00:00+01:00"
