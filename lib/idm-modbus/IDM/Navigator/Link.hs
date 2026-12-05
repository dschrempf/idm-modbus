{-# LANGUAGE RankNTypes #-}

-- |
-- Module      :  IDM.Navigator.Link
-- Description :  One session shared by every part of a program, one request at a time
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A link holds one session to the controller and is the only way to it:
-- every part of a program, from any thread, reads and writes through it.
-- It sends one request at a time, so that two parts never interleave on the
-- socket, and paces them as one client, which the controller needs
-- (@doc\/modbus.md@).
--
-- Each call, under the link's lock, drops a session whose connection has
-- ended, retires one idle past its limit, opens one where none is held,
-- waits out what is left of the pause since the last answer, whichever
-- thread asked for it, sends, and drops the session where the request ended
-- its connection. A read holds the lock for one register; a write for all
-- its requests, so that nothing comes between the check of an EEPROM write
-- and the write it guards.
--
-- What the link did with its session comes back with the call's result, for
-- the caller to report once the lock is released. A call that an exception
-- ends keeps what it did with the session, and what it would have
-- reported comes back with the next call's result.
--
-- A reply names the session its request went out on, so that a caller can
-- say what software it read; asking that session directly passes the lock
-- by.
module IDM.Navigator.Link
  ( -- * What a call came to
    LinkEventOn (..),
    LinkEvent,
    SkipReason (..),
    Exchange (..),
    Reply (..),

    -- * Requests
    LinkRequests (..),
    Writer (..),
    sessionRequests,

    -- * One call at a time
    LinkState,
    holding,
    readStep,

    -- * The link
    LinkOn,
    Link,
    newLink,
    closeLink,
    withLinkOn,
    withLink,
    readAt,
    writeTo,
    linkOpenings,
  )
where

import Control.Concurrent (threadDelay)
import Control.Concurrent.MVar (MVar, newMVar, putMVar, takeMVar)
import Control.Exception (IOException, SomeException, bracket, catch, displayException, mask, mask_, onException, throwIO, try)
import Control.Monad (when)
import Data.Bifunctor (first)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Clock (getMonotonicTime)
import IDM.Modbus.TCP (Ending)
import IDM.Navigator.Client (Poll (..), Sample, Session, close, ended, readOne, sessionIdleSeconds, sessionPoll, writable)
import IDM.Navigator.Register (Register, Value)
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write (Outcome, write)

-- | What a link did with its session in a call, beside the request.
data LinkEventOn s
  = -- | a session was opened, and read the software
    SessionOpened s
  | -- | why no session could be opened
    SessionNotOpened Text
  | -- | why the session's connection ended; it is closed
    SessionDropped Ending
  | -- | the session had been idle the seconds given, past its limit, and is
    -- closed before it is asked anything
    SessionRetired s Double
  deriving (Show, Eq)

type LinkEvent = LinkEventOn Session

-- | Why a request was not sent.
data SkipReason
  = -- | none could be opened
    NoSession
  | -- | a write, on a session that runs other software than the table
    -- describes, or whose version read the controller refused
    SoftwareDiffers
  deriving (Show, Eq)

-- | A request that went out.
data Exchange s a = Exchange
  { exchangeSession :: s,
    exchangeResult :: a,
    -- | why the request ended the connection, where it did; the link has
    -- closed the session and holds none
    exchangeEnded :: Maybe Ending
  }
  deriving (Show, Eq)

-- | What a call came to.
data Reply s a = Reply
  { -- | what the link did with its session before the request, in order,
    -- after what the calls an exception ended had done
    replyBefore :: [LinkEventOn s],
    replyResult :: Either SkipReason (Exchange s a)
  }
  deriving (Show, Eq)

-- | A write of any target on one session.
newtype Writer m = Writer (forall c. Target c -> Value -> m (Outcome c))

-- | The requests a link is made of, on sessions of type @s@.
data LinkRequests m s = LinkRequests
  { -- | a new session, or why there is none
    openSession :: m (Either Text s),
    closeSession :: s -> m (),
    readSample :: s -> Register -> m Sample,
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    writerOn :: s -> Maybe (Writer m),
    -- | why the session's connection ended, if it has
    endedOf :: s -> m (Maybe Ending),
    -- | seconds since the session's last answer, or its opening
    idleFor :: s -> m Double,
    -- | the seconds a session may stay idle and still be asked
    idleLimit :: s -> Double,
    -- | the seconds from an answer to the next request
    pauseBetween :: s -> Double,
    -- | seconds, monotonic
    pacingClock :: m Double,
    pacingSleep :: Double -> m ()
  }

-- | The requests of a link on the controller, a session made by the action
-- given. An opening that throws an 'IOException' opens none, and says why.
sessionRequests :: IO Session -> LinkRequests IO Session
sessionRequests opening =
  LinkRequests
    { openSession = first (T.pack . show) <$> (try opening :: IO (Either IOException Session)),
      closeSession = close,
      readSample = readOne,
      writerOn = either (const Nothing) (\w -> Just (Writer (write w))) . writable,
      endedOf = ended,
      idleFor = sessionIdleSeconds,
      idleLimit = seconds . pollIdleLimitMicroseconds . sessionPoll,
      pauseBetween = seconds . pollIntervalMicroseconds . sessionPoll,
      pacingClock = getMonotonicTime,
      pacingSleep = threadDelay . ceiling . (* 1e6)
    }
  where
    seconds = (/ 1e6) . fromIntegral

-- | What a link holds between calls.
data LinkState s = LinkState
  { stateSession :: Maybe s,
    -- | when the last request returned, by 'pacingClock'
    stateLastAnswer :: Maybe Double,
    -- | what the calls an exception ended did, oldest first
    statePending :: [LinkEventOn s]
  }

-- | A link's state that holds the session given, if any, and has not asked
-- anything yet.
holding :: Maybe s -> LinkState s
holding s = LinkState s Nothing []

-- | One read, as a link makes it under its lock, from the state given to the
-- state after it.
readStep :: (Monad m) => LinkRequests m s -> LinkState s -> Register -> m (LinkState s, Reply s Sample)
readStep requests st reg = call requests (const (pure ())) st (\s -> Right (readSample requests s reg))

-- | A call: what a request needs done with the session, the request, and
-- what its connection came to. Every change of the state is committed
-- before the next step, so that an exception in a step leaves the last.
call ::
  (Monad m) =>
  LinkRequests m s ->
  (LinkState s -> m ()) ->
  LinkState s ->
  (s -> Either SkipReason (m a)) ->
  m (LinkState s, Reply s a)
call rq commit st0 request = do
  st1 <- dropEnded st0
  st2 <- retireIdle st1
  st3 <- ensureOpen st2
  case stateSession st3 of
    Nothing -> pure (replied st3 (Left NoSession))
    Just s -> case request s of
      Left why -> pure (replied st3 (Left why))
      Right send -> do
        pace st3 s
        a <- send
        t <- pacingClock rq
        let st4 = st3 {stateLastAnswer = Just t}
        commit st4
        why <- endedOf rq s
        st5 <- case why of
          Just _ -> without st4 s []
          Nothing -> pure st4
        pure (replied st5 (Right (Exchange s a why)))
  where
    replied st r = (st {statePending = []}, Reply (statePending st) r)
    -- the session given is let go before it is closed, so that a close that
    -- throws leaves none held
    without st s events = do
      let st' = st {stateSession = Nothing, statePending = statePending st <> events}
      commit st'
      closeSession rq s
      pure st'
    dropEnded st = case stateSession st of
      Nothing -> pure st
      Just s -> endedOf rq s >>= maybe (pure st) (\why -> without st s [SessionDropped why])
    retireIdle st = case stateSession st of
      Nothing -> pure st
      Just s -> do
        idle <- idleFor rq s
        if idle > idleLimit rq s then without st s [SessionRetired s idle] else pure st
    ensureOpen st = case stateSession st of
      Just _ -> pure st
      Nothing -> do
        opened <- openSession rq
        let st' = case opened of
              Right s -> st {stateSession = Just s, statePending = statePending st <> [SessionOpened s]}
              Left why -> st {statePending = statePending st <> [SessionNotOpened why]}
        st' <$ commit st'
    pace st s = case stateLastAnswer st of
      Nothing -> pure ()
      Just t -> do
        now <- pacingClock rq
        let left = t + pauseBetween rq s - now
        when (left > 0) (pacingSleep rq left)

-- | A session, shared by whatever asks through it, on sessions of type @s@.
data LinkOn s = Link
  { linkRequests :: LinkRequests IO s,
    linkState :: MVar (LinkState s),
    linkOpened :: IORef Int
  }

type Link = LinkOn Session

-- | A link in the state given; 'holding' 'Nothing' for one that opens its
-- session when first asked.
newLink :: LinkRequests IO s -> LinkState s -> IO (LinkOn s)
newLink rq st = Link rq <$> newMVar st <*> newIORef 0

-- | Close the session the link holds, once the call in progress, if any, has
-- returned. The link opens a new one when next asked.
closeLink :: LinkOn s -> IO ()
closeLink link = mask_ $ do
  st <- takeMVar (linkState link)
  let rest = putMVar (linkState link) st {stateSession = Nothing}
  maybe (pure ()) (closeSession (linkRequests link)) (stateSession st) `onException` rest
  rest

-- | A link for the action given, closed when it returns or throws.
withLinkOn :: LinkRequests IO s -> (LinkOn s -> IO a) -> IO a
withLinkOn rq = bracket (newLink rq (holding Nothing)) closeLink

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO Session -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | Read a register through the link.
readAt :: LinkOn s -> Register -> IO (Reply s Sample)
readAt link reg = callIO link (\s -> Right (readSample (linkRequests link) s reg))

-- | Write a value to a target through the link, as 'write' does, where the
-- session runs the software the table describes.
writeTo :: LinkOn s -> Target c -> Value -> IO (Reply s (Outcome c))
writeTo link t v =
  callIO link (\s -> maybe (Left SoftwareDiffers) (\(Writer w) -> Right (w t v)) (writerOn (linkRequests link) s))

-- | How many openings the link has begun, an opening that threw among them:
-- what a caller that bounds its openings counts.
linkOpenings :: LinkOn s -> IO Int
linkOpenings = readIORef . linkOpened

-- | 'call' under the link's lock. An exception puts the state back as the
-- call last committed it, with an opening that threw as one not opened, and
-- the time it was thrown as that of the last answer: the request may have
-- gone out.
callIO :: LinkOn s -> (s -> Either SkipReason (IO a)) -> IO (Reply s a)
callIO link request = mask $ \restore -> do
  st <- takeMVar (linkState link)
  latest <- newIORef st
  let rq = linkRequests link
      opening = do
        atomicModifyIORef' (linkOpened link) (\n -> (n + 1, ()))
        openSession rq `catch` \e -> do
          modifyIORef' latest (\l -> l {statePending = statePending l <> [SessionNotOpened (T.pack (displayException (e :: SomeException)))]})
          throwIO e
      interrupted = do
        t <- pacingClock rq
        l <- readIORef latest
        putMVar (linkState link) l {stateLastAnswer = Just t}
  (st', reply) <- restore (call rq {openSession = opening} (writeIORef latest) st request) `onException` interrupted
  putMVar (linkState link) st'
  pure reply
