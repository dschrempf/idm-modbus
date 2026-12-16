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
    Unsent (..),
    Fatal (..),
    skipped,
    WaitClock (..),
    waitClockIO,
    Failed (..),
    Cause (..),
    Texts (..),
    causeText,
    Incomplete (..),
    Captured (..),
    requests,
    capture,
  )
where

import Control.Exception (Exception, SomeException, displayException, fromException, throwIO, try)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Link (LinkEventOn (..), SkipReason (..))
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

-- | What asking a request once came to, on a session viewed as @v@ of a
-- channel whose sessions fail to open as @o@ and whose requests fail as
-- @e@, and the record @r@ the capture keeps of it.
data Try v o e r
  = -- | the controller replied, also with a refusal of the request
    Replied v r
  | -- | it went out, or may have, and got no reply; the record says so,
    -- and the failure why
    NoReply v r e
  | -- | it did not go out, and is asked again
    NotSent (Unsent o e)
  | -- | the capture as a whole is refused
    Fatal (Fatal o)
  deriving (Show, Eq)

-- | Why a request did not go out.
data Unsent o e
  = -- | the link held no session: why the first opening it tried before
    -- the request failed, where it tried one
    NoSessionHeld (Maybe o)
  | -- | the session had ended before the request went out: why
    SessionHadEnded e
  deriving (Show, Eq)

-- | Why a capture is refused as a whole.
data Fatal o
  = -- | the controller refused a session, as a PIN: why
    OpeningRefused o
  | -- | the link refused a read, as it refuses a write on other software
    ReadRefused
  deriving (Show, Eq)

-- | What a request the link sent nothing for came to, given which failures
-- to open a session refuse the capture as a whole, and what the link did
-- before: where it held no session, 'Fatal' where an opening failed so,
-- else 'NotSent'; where it refused the request, 'Fatal'.
skipped :: (o -> Bool) -> [LinkEventOn v o x] -> SkipReason v -> Try v o e r
skipped refuses events reason = case reason of
  NoSession -> case filter refuses unopened of
    refused : _ -> Fatal (OpeningRefused refused)
    [] -> NotSent (NoSessionHeld (listToMaybe unopened))
  NotWritableOn _ -> Fatal ReadRefused
  where
    unopened = [o | SessionNotOpened o <- events]

-- | The monotonic clock and the sleep a capture waits by, which the test
-- suite fakes.
data WaitClock = WaitClock
  { waitClock :: IO NominalDiffTime,
    waitSleep :: NominalDiffTime -> IO ()
  }

waitClockIO :: WaitClock
waitClockIO = WaitClock monotonicNow delayFor

-- | A failed request a capture went on past.
data Failed o e
  = -- | as 'NotSent'
    FailedUnsent (Unsent o e)
  | -- | as 'NoReply': why
    FailedUnreplied e
  deriving (Show, Eq)

-- | Why a capture stopped before its end, on sessions viewed as @v@, as
-- 'Try' fails.
data Cause v o e
  = -- | the first request did not go out, nothing having gone out before
    NeverSent (Unsent o e)
  | -- | as 'Fatal' says
    Fatally (Fatal o)
  | -- | nothing replied for the time given; the last failure
    GaveUp NominalDiffTime (Failed o e)
  | -- | a session viewed otherwise than the capture's first: the first, then
    -- the other
    SessionChanged v v
  | -- | a signal
    Interrupted Interruption
  | -- | another exception, as it displays itself
    Threw String
  deriving (Show, Eq)

-- | How a channel's views and failures read, where a capture records a
-- cause and a person reads it.
data Texts v o e = Texts
  { -- | a session's view
    textView :: v -> String,
    -- | why a session did not open
    textOpening :: o -> String,
    -- | why a request did not go out, its session having ended
    textEndedBefore :: e -> String,
    -- | why a request that went out, or may have, got no reply
    textNoReply :: e -> String
  }

-- | As a capture records a cause, and a person reads it.
causeText :: Texts v o e -> Cause v o e -> String
causeText t c = case c of
  NeverSent why -> "nothing went out: " <> unsentText why
  Fatally why -> case why of
    OpeningRefused o -> textOpening t o
    ReadRefused -> "the link refused a read"
  GaveUp silent why -> printf "nothing replied for %.0f s, the last failure: %s" (realToFrac silent :: Double) (failedText why)
  SessionChanged from to -> "a session runs " <> textView t to <> ", the capture began on " <> textView t from
  Interrupted (Interruption signal) -> "interrupted by " <> signalName signal
  Threw what -> what
  where
    unsentText u = case u of
      NoSessionHeld Nothing -> "no session"
      NoSessionHeld (Just o) -> "no session: " <> textOpening t o
      SessionHadEnded e -> textEndedBefore t e
    failedText f = case f of
      FailedUnsent u -> unsentText u
      FailedUnreplied e -> textNoReply t e

-- | Where a capture stopped, and why.
data Incomplete q v o e = Incomplete
  { -- | the request in flight, 'Nothing' between two
    incompleteRequest :: Maybe q,
    incompleteCause :: Cause v o e
  }
  deriving (Show, Eq)

-- | What a capture of requests @q@ kept, on sessions viewed as @v@, as
-- 'Try' fails.
data Captured q v o e r = Captured
  { -- | the session of the first request that went out, 'Nothing' where
    -- none did
    capturedSession :: Maybe v,
    -- | a record per request that went out, in order
    capturedRecords :: [r],
    -- | how many of them got no reply
    capturedUnreplied :: Int,
    -- | 'Nothing' where the capture got to its end
    capturedIncomplete :: Maybe (Incomplete q v o e)
  }

-- | The same capture, its requests as the function given makes them.
requests :: (q -> q') -> Captured q v o e r -> Captured q' v o e r
requests f c = c {capturedIncomplete = (\i -> i {incompleteRequest = f <$> incompleteRequest i}) <$> capturedIncomplete c}

data Stop = Stop
  deriving (Show)

instance Exception Stop

-- | Run a capture: the body asks its requests through the function it is
-- handed, which tries each as the trying given and returns its record where
-- the controller replied. Whatever stops the body is caught, and what was
-- captured is returned with it.
capture :: (Eq v) => Tenacity -> WaitClock -> (q -> IO (Try v o e r)) -> ((q -> IO (Maybe r)) -> IO ()) -> IO (Captured q v o e r)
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
              Just _ -> failed (FailedUnsent why) (ask q)
          Replied v r -> do
            keep v r
            waitClock clock >>= writeIORef lastReply
            pure (Just r)
          NoReply v r why -> do
            keep v r
            modifyIORef' unreplied (+ 1)
            failed (FailedUnreplied why) (pure Nothing)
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
    causeOf :: SomeException -> Cause v o e
    causeOf e
      | Just i <- fromException e = Interrupted i
      | otherwise = Threw (displayException e)
