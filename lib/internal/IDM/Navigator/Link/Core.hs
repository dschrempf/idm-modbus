-- |
-- Module      :  IDM.Navigator.Link.Core
-- Description :  The part of a link that does not depend on its channel
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A link holds one session of a channel and sends one request at a time on
-- it, from any thread, under its lock. Each call drops a session whose
-- connection has ended, retires one idle past its limit, waits out what is
-- left of the pause since the last answer, whichever thread asked for it,
-- opens a session where none is held, sends, and drops the session where
-- the request ended its connection.
--
-- This module runs any request on the session it holds, which is why the
-- package does not expose it: a channel's link, "IDM.Navigator.Link" for
-- Modbus, gives a consumer only that channel's typed requests. A channel
-- states how its sessions open, end, idle and pace in a 'Sessions'; one
-- that paces inside its own requests, as the web backend's does, pauses 0
-- here, and one that does not go idle has no limit.
--
-- A reply and an event carry a session's view, of type @v@, never the
-- session itself, so that nothing reaches the session but through the link.
module IDM.Navigator.Link.Core
  ( -- * What a call came to
    LinkEventOn (..),
    SkipReason (..),
    Writability (..),
    Exchange (..),
    SentAt (..),
    Reply (..),

    -- * A channel's sessions
    Sessions (..),

    -- * One call at a time
    LinkState,
    holding,
    step,

    -- * The link
    LinkCore,
    coreSessions,
    newLinkCore,
    closeLinkCore,
    dropSessionCore,
    callIO,
    coreOpenings,
  )
where

import Control.Concurrent.MVar (MVar, newMVar, putMVar, takeMVar)
import Control.Exception (SomeException, catch, displayException, mask, mask_, onException, throwIO)
import Control.Monad (when)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime, ZonedTime (..), zonedTimeToUTC)

-- | What a link did with its session in a call, beside the request, on
-- sessions viewed as @v@ that fail to open for reasons of type @o@ and end
-- for reasons of type @e@.
data LinkEventOn v o e
  = -- | a session was opened, and read the software
    SessionOpened v
  | -- | why no session could be opened
    SessionNotOpened o
  | -- | an exception interrupted an opening, as a signal's does: what it
    -- says. The call it was made for threw it on, and this comes back with
    -- the next call's result.
    SessionOpeningThrew String
  | -- | why the session's connection ended; it is closed
    SessionDropped e
  | -- | the session had been idle the time given, past its limit, and is
    -- closed before it is asked anything
    SessionRetired v NominalDiffTime
  deriving (Show, Eq)

-- | Why a request was not sent, on sessions viewed as @v@.
data SkipReason v
  = -- | none could be opened, or the link is closed
    NoSession
  | -- | a write, on the session of the view given, which runs other
    -- software than the table describes, or whose version read the
    -- controller refused; the channel's @viewWritable@ says which
    NotWritableOn v
  deriving (Show, Eq)

-- | Whether a session may write: whether it gives the channel's
-- @Writable@, which it does only on the software the table describes.
-- "IDM.Navigator.Software" exports it, and @writability@ reads it from a
-- channel's @viewWritable@.
data Writability = CanWrite | CannotWrite
  deriving (Show, Eq)

-- | A request that went out.
data Exchange v e a = Exchange
  { exchangeSession :: v,
    exchangeSent :: SentAt,
    exchangeResult :: a,
    -- | why the request ended the connection, where it did; the link has
    -- closed the session and holds none
    exchangeEnded :: Maybe e
  }
  deriving (Show, Eq)

-- | When a request was sent: after the wait for the lock, for an opening
-- and for the pause since the last answer. 'zonedTimeToUTC' compares two
-- across processes.
data SentAt = SentAt
  { sentLocal :: ZonedTime,
    -- | 'pacingClock', for durations within the process
    sentMonotonic :: NominalDiffTime
  }
  deriving (Show)

-- | The same instant, in the same zone, and the same monotonic time.
instance Eq SentAt where
  SentAt a m == SentAt b n = zonedTimeToUTC a == zonedTimeToUTC b && zonedTimeZone a == zonedTimeZone b && m == n

-- | What a call came to.
data Reply v o e a = Reply
  { -- | what the link did with its session before the request, in order,
    -- after what the calls an exception ended had done
    replyBefore :: [LinkEventOn v o e],
    replyResult :: Either (SkipReason v) (Exchange v e a)
  }
  deriving (Show, Eq)

-- | How a channel's sessions, of type @s@, open, close, end and pace.
data Sessions m s v o e = Sessions
  { -- | a new session, or why there is none
    openSession :: m (Either o s),
    closeSession :: s -> m (),
    -- | what a reply and an event say of a session
    viewOf :: s -> v,
    -- | why the session's connection ended, if it has
    endedOf :: s -> m (Maybe e),
    -- | the time since the session's last answer, or its opening
    idleFor :: s -> m NominalDiffTime,
    -- | how long a session may stay idle and still be asked; 'Nothing' for
    -- one that does not go idle
    idleLimit :: s -> Maybe NominalDiffTime,
    -- | the time from an answer to the next request
    pauseBetween :: s -> NominalDiffTime,
    -- | the monotonic clock
    pacingClock :: m NominalDiffTime,
    pacingSleep :: NominalDiffTime -> m (),
    -- | the local time, which stamps a request as it is sent
    wallClock :: m ZonedTime
  }

-- | What a link holds between calls, on sessions of type @s@ that fail to
-- open for reasons of type @o@ and end for reasons of type @e@.
data LinkState s o e = LinkState
  { stateSession :: Maybe s,
    stateUse :: Use,
    stateLastAnswer :: Maybe Answer,
    -- | what the calls an exception ended did, oldest first
    statePending :: [LinkEventOn s o e]
  }

-- | Whether a link may open a session.
data Use
  = InUse
  | -- | closed, so that a thread that outlives the link's owner opens no
    -- session that nothing would close
    Closed

-- | The last answer, which the next request, or the opening of a session
-- for it, waits a pause after.
data Answer = Answer
  { -- | when the request returned, by 'pacingClock'
    answeredAt :: NominalDiffTime,
    -- | the pause of the session it returned on, which outlasts the session
    answerPause :: NominalDiffTime
  }

-- | A link's state that holds the session given, if any, and has not asked
-- anything yet.
holding :: Maybe s -> LinkState s o e
holding s = LinkState s InUse Nothing []

-- | An event, with its session viewed.
viewed :: (s -> v) -> LinkEventOn s o e -> LinkEventOn v o e
viewed f e = case e of
  SessionOpened s -> SessionOpened (f s)
  SessionNotOpened why -> SessionNotOpened why
  SessionOpeningThrew what -> SessionOpeningThrew what
  SessionDropped why -> SessionDropped why
  SessionRetired s idle -> SessionRetired (f s) idle

-- | A call, from the state given to the state after it: what a request
-- needs done with the session, the request, and what its connection came
-- to. A request that is 'Nothing' on the session is skipped, as
-- 'NotWritableOn'.
step ::
  (Monad m) =>
  Sessions m s v o e ->
  LinkState s o e ->
  (s -> Maybe (m a)) ->
  m (LinkState s o e, Reply v o e a)
step rq = stepCommitting rq (const (pure ()))

-- | 'step', committing every change of the state before the next step, so
-- that an exception in a step leaves the last.
stepCommitting ::
  (Monad m) =>
  Sessions m s v o e ->
  (LinkState s o e -> m ()) ->
  LinkState s o e ->
  (s -> Maybe (m a)) ->
  m (LinkState s o e, Reply v o e a)
stepCommitting rq commit st0 request = do
  st1 <- dropEnded st0
  st2 <- retireIdle st1
  st3 <- ensureOpen st2
  case stateSession st3 of
    Nothing -> pure (replied st3 (Left NoSession))
    Just s -> case request s of
      Nothing -> pure (replied st3 (Left (NotWritableOn (viewOf rq s))))
      Just send -> do
        pace st3
        sentAt <- SentAt <$> wallClock rq <*> pacingClock rq
        a <- send
        t <- pacingClock rq
        let st4 = st3 {stateLastAnswer = Just (Answer t (pauseBetween rq s))}
        commit st4
        why <- endedOf rq s
        st5 <- case why of
          Just _ -> without st4 s []
          Nothing -> pure st4
        pure (replied st5 (Right (Exchange (viewOf rq s) sentAt a why)))
  where
    replied st r = (st {statePending = []}, Reply (map (viewed (viewOf rq)) (statePending st)) r)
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
      Just s -> case idleLimit rq s of
        Nothing -> pure st
        Just limit -> do
          idle <- idleFor rq s
          if idle > limit then without st s [SessionRetired s idle] else pure st
    ensureOpen st = case (stateSession st, stateUse st) of
      (Just _, _) -> pure st
      (Nothing, Closed) -> pure st
      (Nothing, InUse) -> do
        -- an opening sends requests of its own, so it waits the pause too
        pace st
        opened <- openSession rq
        let st' = case opened of
              Right s -> st {stateSession = Just s, statePending = statePending st <> [SessionOpened s]}
              Left why -> st {statePending = statePending st <> [SessionNotOpened why]}
        st' <$ commit st'
    pace st = case stateLastAnswer st of
      Nothing -> pure ()
      Just a -> do
        now <- pacingClock rq
        let left = answeredAt a + answerPause a - now
        when (left > 0) (pacingSleep rq left)

-- | A session of a channel, shared by whatever asks through it.
data LinkCore s v o e = LinkCore
  { coreSessions :: Sessions IO s v o e,
    coreState :: MVar (LinkState s o e),
    coreOpened :: IORef Int
  }

-- | A link in the state given; 'holding' 'Nothing' for one that opens its
-- session when first asked.
newLinkCore :: Sessions IO s v o e -> LinkState s o e -> IO (LinkCore s v o e)
newLinkCore rq st = LinkCore rq <$> newMVar st <*> newIORef 0

-- | Close the session the link holds, once the call in progress, if any, has
-- returned, and the link: it opens no session after, and a call answers
-- 'NoSession'.
closeLinkCore :: LinkCore s v o e -> IO ()
closeLinkCore = endSession (const Closed)

-- | Close the session the link holds, once the call in progress, if any, has
-- returned. The link opens a new one when next asked, unless it is closed.
dropSessionCore :: LinkCore s v o e -> IO ()
dropSessionCore = endSession id

-- | Close the session the link holds, and its use as the function given
-- makes it.
endSession :: (Use -> Use) -> LinkCore s v o e -> IO ()
endSession after link = mask_ $ do
  st <- takeMVar (coreState link)
  let rest = putMVar (coreState link) st {stateSession = Nothing, stateUse = after (stateUse st)}
  maybe (pure ()) (closeSession (coreSessions link)) (stateSession st) `onException` rest
  rest

-- | How many openings the link has begun, an opening that threw among them:
-- what a caller that bounds its openings counts.
coreOpenings :: LinkCore s v o e -> IO Int
coreOpenings = readIORef . coreOpened

-- | A call under the link's lock. An exception puts the state back as the
-- call last committed it, with an opening that threw as a
-- 'SessionOpeningThrew', and the time it was thrown as that of the last
-- answer: the request may have gone out. Its pause is the session's the
-- link holds then, or the last answer's where it holds none.
callIO :: LinkCore s v o e -> (s -> Maybe (IO a)) -> IO (Reply v o e a)
callIO link request = mask $ \restore -> do
  st <- takeMVar (coreState link)
  latest <- newIORef st
  let rq = coreSessions link
      opening = do
        atomicModifyIORef' (coreOpened link) (\n -> (n + 1, ()))
        openSession rq `catch` \e -> do
          modifyIORef' latest (\l -> l {statePending = statePending l <> [SessionOpeningThrew (displayException (e :: SomeException))]})
          throwIO e
      interrupted = do
        t <- pacingClock rq
        l <- readIORef latest
        let pause = maybe (maybe 0 answerPause (stateLastAnswer l)) (pauseBetween rq) (stateSession l)
        putMVar (coreState link) l {stateLastAnswer = Just (Answer t pause)}
  (st', reply) <- restore (stepCommitting rq {openSession = opening} (writeIORef latest) st request) `onException` interrupted
  putMVar (coreState link) st'
  pure reply
