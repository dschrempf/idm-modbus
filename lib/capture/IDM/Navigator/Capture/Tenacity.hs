{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Capture.Tenacity
-- Description :  How a capture that reads once goes on past a failure, and when it gives up
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A capture that reads once, a walk of the web backend, a scan or a widths
-- probe, asks its requests in turn through a link, and a request that fails
-- does not end it:
--
-- * one that went out, or may have, and got no reply is recorded and never
--   sent again: a channel ends a session that a reply missed, since the
--   reply may still come and be taken for the next request's;
-- * one that did not go out, the link holding no session, is asked again.
--
-- After either it pauses 'pauseAfterFailure', and it gives up once nothing
-- has replied for 'giveUpAfter'. It stops at once where its first request
-- does not go out, so that a host down from the start is not waited for,
-- where the controller refuses it outright, as a PIN, where a session runs
-- other software than the capture's first, and on an exception, a signal's
-- among them. What it captured is kept, however it ends.
module IDM.Navigator.Capture.Tenacity
  ( -- * Going on past a failure
    Tenacity (..),
    defaultTenacity,
    Verdict (..),
    afterFailure,

    -- * A capture
    Try (..),
    WaitClock (..),
    waitClockIO,
    Cause (..),
    causeText,
    Incomplete (..),
    Captured (..),
    requests,
    capture,
  )
where

import Control.Exception (Exception, SomeException, displayException, fromException, throwIO, try)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Signals (Interruption (..), signalName)
import Text.Printf (printf)

-- | How a capture goes on past a failed request.
data Tenacity = Tenacity
  { -- | how long nothing may reply before the capture gives up
    giveUpAfter :: NominalDiffTime,
    -- | the wait after a failed request, before the next request
    pauseAfterFailure :: NominalDiffTime
  }
  deriving (Show, Eq)

-- | Five minutes without a reply, so that a capture outlasts a restart of
-- the controller, and ten seconds after each failure.
defaultTenacity :: Tenacity
defaultTenacity = Tenacity {giveUpAfter = 300, pauseAfterFailure = 10}

-- | What a capture does after a failed request.
data Verdict
  = PauseAndGoOn
  | GiveUpNow
  deriving (Show, Eq)

-- | The verdict after a failed request, nothing having replied for the time
-- given.
afterFailure :: Tenacity -> NominalDiffTime -> Verdict
afterFailure t silent
  | silent >= giveUpAfter t = GiveUpNow
  | otherwise = PauseAndGoOn

-- | What asking a request once came to, on a session viewed as @v@, and the
-- record @r@ the capture keeps of it.
data Try v r
  = -- | the controller replied, also with a refusal of the request
    Replied v r
  | -- | it went out, or may have, and got no reply; the record says so, and
    -- the text why
    NoReply v r String
  | -- | it did not go out, and is asked again: why
    NotSent String
  | -- | the controller refused the capture as a whole, as a PIN: why
    Fatal String

-- | The monotonic clock and the sleep a capture waits by, which the test
-- suite fakes.
data WaitClock = WaitClock
  { waitClock :: IO NominalDiffTime,
    waitSleep :: NominalDiffTime -> IO ()
  }

waitClockIO :: WaitClock
waitClockIO = WaitClock monotonicNow delayFor

-- | Why a capture stopped before its end, on sessions viewed as @v@.
data Cause v
  = -- | the first request did not go out, nothing having gone out before:
    -- why
    NeverSent String
  | -- | as 'Fatal' says
    Fatally String
  | -- | nothing replied for the time given; the last failure
    GaveUp NominalDiffTime String
  | -- | a session viewed otherwise than the capture's first: the first, then
    -- the other
    SessionChanged v v
  | -- | a signal
    Interrupted Interruption
  | -- | another exception, as it displays itself
    Threw String
  deriving (Show, Eq)

-- | As a capture records a cause, and a person reads it, given how a
-- session's view reads.
causeText :: (v -> String) -> Cause v -> String
causeText viewText c = case c of
  NeverSent why -> "nothing went out: " <> why
  Fatally why -> why
  GaveUp silent why -> printf "nothing replied for %.0f s, the last failure: %s" (realToFrac silent :: Double) why
  SessionChanged from to -> "a session runs " <> viewText to <> ", the capture began on " <> viewText from
  Interrupted (Interruption signal) -> "interrupted by " <> signalName signal
  Threw what -> what

-- | Where a capture stopped, and why.
data Incomplete q v = Incomplete
  { -- | the request in flight, 'Nothing' between two
    incompleteRequest :: Maybe q,
    incompleteCause :: Cause v
  }
  deriving (Show, Eq)

-- | What a capture of requests @q@ kept, on sessions viewed as @v@.
data Captured q v r = Captured
  { -- | the session of the first request that went out, 'Nothing' where
    -- none did
    capturedSession :: Maybe v,
    -- | a record per request that went out, in order
    capturedRecords :: [r],
    -- | how many of them got no reply
    capturedUnreplied :: Int,
    -- | 'Nothing' where the capture got to its end
    capturedIncomplete :: Maybe (Incomplete q v)
  }

-- | The same capture, its requests as the function given makes them.
requests :: (q -> q') -> Captured q v r -> Captured q' v r
requests f c = c {capturedIncomplete = (\i -> i {incompleteRequest = f <$> incompleteRequest i}) <$> capturedIncomplete c}

data Stop = Stop
  deriving (Show)

instance Exception Stop

-- | Run a capture: the body asks its requests through the function it is
-- handed, which tries each as the trying given and returns its record where
-- the controller replied. Whatever stops the body is caught, and what was
-- captured is returned with it.
capture :: (Eq v) => Tenacity -> WaitClock -> (q -> IO (Try v r)) -> ((q -> IO (Maybe r)) -> IO ()) -> IO (Captured q v r)
capture t clock trying body = do
  records <- newIORef []
  unreplied <- newIORef 0
  first <- newIORef Nothing
  inFlight <- newIORef Nothing
  stopped <- newIORef Nothing
  lastReply <- waitClock clock >>= newIORef
  let stop c = writeIORef stopped (Just c) >> throwIO Stop
      onSession v =
        readIORef first >>= \case
          Nothing -> writeIORef first (Just v)
          Just f
            | f == v -> pure ()
            | otherwise -> stop (SessionChanged f v)
      keep v r = do
        onSession v
        modifyIORef' records (r :)
        writeIORef inFlight Nothing
      failed why next = do
        silent <- (-) <$> waitClock clock <*> readIORef lastReply
        case afterFailure t silent of
          GiveUpNow -> stop (GaveUp silent why)
          PauseAndGoOn -> waitSleep clock (pauseAfterFailure t) >> next
      ask q = do
        writeIORef inFlight (Just q)
        trying q >>= \case
          Fatal why -> stop (Fatally why)
          NotSent why ->
            readIORef first >>= \case
              Nothing -> stop (NeverSent why)
              Just _ -> failed why (ask q)
          Replied v r -> do
            keep v r
            waitClock clock >>= writeIORef lastReply
            pure (Just r)
          NoReply v r why -> do
            keep v r
            modifyIORef' unreplied (+ 1)
            failed why (pure Nothing)
  outcome <- try (body ask)
  incomplete <- case outcome of
    Right () -> pure Nothing
    Left e -> do
      cause <- case fromException e of
        Just Stop -> fromMaybe (Threw "stopped for no cause") <$> readIORef stopped
        Nothing -> pure (causeOf e)
      (\q -> Just (Incomplete q cause)) <$> readIORef inFlight
  Captured
    <$> readIORef first
    <*> (reverse <$> readIORef records)
    <*> readIORef unreplied
    <*> pure incomplete
  where
    causeOf :: SomeException -> Cause v
    causeOf e
      | Just i <- fromException e = Interrupted i
      | otherwise = Threw (displayException e)
