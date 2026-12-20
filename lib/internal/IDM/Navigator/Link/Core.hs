-- |
-- Module      :  IDM.Navigator.Link.Core
-- Description :  The part of a link that does not depend on its channel
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A link holds one session of a channel and sends one request at a time on
-- it, from any thread, under its lock. Each call drops a session whose
-- connection has ended, retires one idle past its limit, opens a session
-- where none is held, sends, and drops the session where the request ended
-- its connection.
--
-- Its 'callIO' runs any request on the session a link holds, which is why
-- the package does not expose this module: a channel's link,
-- "IDM.Navigator.Link" for Modbus, re-exports a link's making and closing
-- and gives a consumer only that channel's typed requests, of type @r@. A
-- channel states how its sessions open, end and idle in a 'Sessions'. Each
-- channel's connection paces its own requests, waiting a pause after each
-- request it sent before the request returns, or the exception that
-- interrupted it goes on, so that the lock, held through the pause, paces
-- the requests of every thread, and the request that ended a session the
-- opening of the next.
--
-- A reply and an event carry a session's view, of type @v@, never the
-- session itself, so that nothing reaches the session but through the link.
module IDM.Navigator.Link.Core
  ( -- * What a call came to
    LinkEventOn (..),
    SkipReason (..),
    Exchange (..),
    SentAt (..),
    sentNow,
    Reply (..),
    replyAfter,
    replyKept,
    aroundReply,

    -- * A channel's sessions
    Sessions (..),
    openingCaught,

    -- * One call at a time
    LinkState,
    holding,
    step,

    -- * The link
    LinkRequestsOn (..),
    ChannelLink,
    newLink,
    closeLink,
    dropSession,
    withLinkOn,
    linkOpenings,
    linkClocks,
    callIO,
  )
where

import Control.Concurrent.MVar (MVar, newMVar, putMVar, takeMVar)
import Control.Exception (IOException, SomeException, bracket, catch, displayException, mask, mask_, onException, throwIO, try)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime, ZonedTime (..), zonedTimeToUTC)
import IDM.Navigator.Duration (Clocks (..), Instant)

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

-- | When a request was sent: after the wait for the lock, and for an
-- opening. 'zonedTimeToUTC' compares two across processes.
data SentAt = SentAt
  { sentLocal :: ZonedTime,
    -- | the 'monotonic' clock, for durations within the process
    sentMonotonic :: Instant
  }
  deriving (Show)

-- | Now, on the clocks given.
sentNow :: (Applicative m) => Clocks m -> m SentAt
sentNow c = SentAt <$> local c <*> monotonic c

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

-- | What the link did with its session after the request, as 'replyBefore'
-- says before it: the loss of a session whose connection the request ended.
replyAfter :: Reply v o e a -> [LinkEventOn v o e]
replyAfter r = case replyResult r of
  Right x | Just why <- exchangeEnded x -> [SessionDropped why]
  _ -> []

-- | The session the request went out on, where it did not end its
-- connection.
replyKept :: Reply v o e a -> Maybe v
replyKept r = case replyResult r of
  Right x | Nothing <- exchangeEnded x -> Just (exchangeSession x)
  _ -> Nothing

-- | The action given, with what the link did reported around it by the
-- callback given: 'replyBefore' first, 'replyAfter' once the action has
-- returned, so that what the action reports of the request comes between.
aroundReply :: (Monad m) => (LinkEventOn v o e -> m ()) -> Reply v o e a -> m b -> m b
aroundReply report r act = mapM_ report (replyBefore r) *> act <* mapM_ report (replyAfter r)

-- | How a channel's sessions, of type @s@, open, close, end and idle.
data Sessions m s v o e = Sessions
  { -- | a new session, or why there is none
    openSession :: m (Either o s),
    closeSession :: s -> m (),
    -- | what a reply and an event say of a session
    viewOf :: s -> v,
    -- | why the session's connection ended, if it has
    endedOf :: s -> m (Maybe e),
    -- | the time since the session's last answer, or its opening, where it
    -- is longer than the session may stay idle and still be asked;
    -- 'Nothing' for one that may be asked, as one that does not go idle
    idlePast :: s -> m (Maybe NominalDiffTime),
    -- | the clocks that stamp a request as it is sent, and that a wait
    -- between two calls sleeps by, as a web write's for the hour; a call
    -- does not sleep, since the connection paces
    sessionClocks :: Clocks m
  }

-- | The sessions given, whose opening, where it throws an 'IOException',
-- opens none and fails as the function given makes it, as one that could
-- not connect.
openingCaught :: (IOException -> o) -> Sessions IO s v o e -> Sessions IO s v o e
openingCaught failed rq = rq {openSession = either (Left . failed) id <$> try (openSession rq)}

-- | What a link holds between calls, on sessions of type @s@ that fail to
-- open for reasons of type @o@ and end for reasons of type @e@.
data LinkState s o e = LinkState
  { stateSession :: Maybe s,
    stateUse :: Use,
    -- | what the calls an exception ended did, oldest first
    statePending :: [LinkEventOn s o e]
  }

-- | Whether a link may open a session.
data Use
  = InUse
  | -- | closed, so that a thread that outlives the link's owner opens no
    -- session that nothing would close
    Closed

-- | A link's state that holds the session given, if any, and has not asked
-- anything yet.
holding :: Maybe s -> LinkState s o e
holding s = LinkState s InUse []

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
        sentAt <- sentNow (sessionClocks rq)
        a <- send
        why <- endedOf rq s
        st4 <- case why of
          Just _ -> without st3 s []
          Nothing -> pure st3
        pure (replied st4 (Right (Exchange (viewOf rq s) sentAt a why)))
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
      Just s -> idlePast rq s >>= maybe (pure st) (\idle -> without st s [SessionRetired s idle])
    ensureOpen st = case (stateSession st, stateUse st) of
      (Just _, _) -> pure st
      (Nothing, Closed) -> pure st
      (Nothing, InUse) -> do
        opened <- openSession rq
        let st' = case opened of
              Right s -> st {stateSession = Just s, statePending = statePending st <> [SessionOpened s]}
              Left why -> st {statePending = statePending st <> [SessionNotOpened why]}
        st' <$ commit st'

-- | The requests a link is made of: its channel's sessions, of type @s@,
-- and the channel's requests on one, of type @r m s@.
data LinkRequestsOn r m s v o e = LinkRequests
  { linkSessions :: Sessions m s v o e,
    linkRequests :: r m s
  }

-- | A session of a channel, shared by whatever asks through it, with the
-- channel's requests, of type @r@.
data ChannelLink r s v o e = ChannelLink
  { linkMadeOf :: LinkRequestsOn r IO s v o e,
    linkState :: MVar (LinkState s o e),
    linkOpened :: IORef Int
  }

-- | A link that opens its session when first asked.
newLink :: LinkRequestsOn r IO s v o e -> IO (ChannelLink r s v o e)
newLink rq = ChannelLink rq <$> newMVar (holding Nothing) <*> newIORef 0

-- | Close the session the link holds, once the call in progress, if any, has
-- returned, and the link: it opens no session after, and a call answers
-- 'NoSession'.
closeLink :: ChannelLink r s v o e -> IO ()
closeLink = endSession (const Closed)

-- | Close the session the link holds, once the call in progress, if any, has
-- returned. The link opens a new one when next asked, unless it is closed.
dropSession :: ChannelLink r s v o e -> IO ()
dropSession = endSession id

-- | A link for the action given, closed when it returns or throws.
withLinkOn :: LinkRequestsOn r IO s v o e -> (ChannelLink r s v o e -> IO a) -> IO a
withLinkOn rq = bracket (newLink rq) closeLink

-- | Close the session the link holds, and its use as the function given
-- makes it.
endSession :: (Use -> Use) -> ChannelLink r s v o e -> IO ()
endSession after link = mask_ $ do
  st <- takeMVar (linkState link)
  let rest = putMVar (linkState link) st {stateSession = Nothing, stateUse = after (stateUse st)}
  maybe (pure ()) (closeSession (linkSessions (linkMadeOf link))) (stateSession st) `onException` rest
  rest

-- | How many openings the link has begun, an opening that threw among them:
-- what a caller that bounds its openings counts.
linkOpenings :: ChannelLink r s v o e -> IO Int
linkOpenings = readIORef . linkOpened

-- | The clocks of the link's sessions, 'sessionClocks'.
linkClocks :: ChannelLink r s v o e -> Clocks IO
linkClocks = sessionClocks . linkSessions . linkMadeOf

-- | A call under the link's lock, of a request the channel's requests make
-- on the session. An exception puts the state back as the call last
-- committed it, with an opening that threw as a 'SessionOpeningThrew'.
callIO :: ChannelLink r s v o e -> (r IO s -> s -> Maybe (IO a)) -> IO (Reply v o e a)
callIO link request = mask $ \restore -> do
  st <- takeMVar (linkState link)
  latest <- newIORef st
  let rq = linkSessions (linkMadeOf link)
      opening = do
        atomicModifyIORef' (linkOpened link) (\n -> (n + 1, ()))
        openSession rq `catch` \e -> do
          modifyIORef' latest (\l -> l {statePending = statePending l <> [SessionOpeningThrew (displayException (e :: SomeException))]})
          throwIO e
      interrupted = readIORef latest >>= putMVar (linkState link)
  (st', reply) <- restore (stepCommitting rq {openSession = opening} (writeIORef latest) st (request (linkRequests (linkMadeOf link)))) `onException` interrupted
  putMVar (linkState link) st'
  pure reply
