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
-- A reply and an event carry a view of the session, never the session: what
-- a caller says of a request, such as the software it went out on, it reads
-- off the view. What does not depend on the channel is shared with the web
-- backend's link, and so are the types of a reply.
module IDM.Navigator.Link
  ( -- * What a call came to
    LinkEventOn (..),
    LinkEvent,
    SkipReason (..),
    Exchange (..),
    SentAt (..),
    Reply (..),

    -- * Requests
    Sessions (..),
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
import Control.Exception (IOException, bracket, try)
import Data.Bifunctor (first)
import qualified Data.Text as T
import Data.Time (getZonedTime)
import GHC.Clock (getMonotonicTime)
import IDM.Modbus.TCP (Ending)
import IDM.Navigator.Client (Poll (..), Sample, Session, SessionView, close, ended, readOne, sessionIdleSeconds, sessionPoll, sessionView, writable)
import IDM.Navigator.Link.Core
import IDM.Navigator.Register (Register, Value)
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write (Outcome, write)

type LinkEvent = LinkEventOn SessionView Ending

-- | A write of any target on one session.
newtype Writer m = Writer (forall c. Target c -> Value -> m (Outcome c))

-- | The requests a link is made of, on sessions of type @s@, viewed as @v@.
data LinkRequests m s v = LinkRequests
  { linkSessions :: Sessions m s v Ending,
    readSample :: s -> Register -> m Sample,
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    writerOn :: s -> Maybe (Writer m)
  }

-- | The requests of a link on the controller, a session made by the action
-- given. An opening that throws an 'IOException' opens none, and says why.
sessionRequests :: IO Session -> LinkRequests IO Session SessionView
sessionRequests opening =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = first (T.pack . show) <$> (try opening :: IO (Either IOException Session)),
            closeSession = close,
            viewOf = sessionView,
            endedOf = ended,
            idleFor = sessionIdleSeconds,
            idleLimit = seconds . pollIdleLimitMicroseconds . sessionPoll,
            pauseBetween = seconds . pollIntervalMicroseconds . sessionPoll,
            pacingClock = getMonotonicTime,
            pacingSleep = threadDelay . ceiling . (* 1e6),
            wallClock = getZonedTime
          },
      readSample = readOne,
      writerOn = either (const Nothing) (\w -> Just (Writer (write w))) . writable
    }
  where
    seconds = (/ 1e6) . fromIntegral

-- | One read, as a link makes it under its lock, from the state given to the
-- state after it.
readStep :: (Monad m) => LinkRequests m s v -> LinkState s Ending -> Register -> m (LinkState s Ending, Reply v Ending Sample)
readStep rq st reg = step (linkSessions rq) st (\s -> Right (readSample rq s reg))

-- | A session, shared by whatever asks through it, on sessions of type @s@,
-- viewed as @v@.
data LinkOn s v = Link
  { linkCore :: LinkCore s v Ending,
    linkReads :: s -> Register -> IO Sample,
    linkWriterOn :: s -> Maybe (Writer IO)
  }

type Link = LinkOn Session SessionView

-- | A link in the state given; 'holding' 'Nothing' for one that opens its
-- session when first asked.
newLink :: LinkRequests IO s v -> LinkState s Ending -> IO (LinkOn s v)
newLink rq st = (\c -> Link c (readSample rq) (writerOn rq)) <$> newLinkCore (linkSessions rq) st

-- | Close the session the link holds, once the call in progress, if any, has
-- returned. The link opens a new one when next asked.
closeLink :: LinkOn s v -> IO ()
closeLink = closeLinkCore . linkCore

-- | A link for the action given, closed when it returns or throws.
withLinkOn :: LinkRequests IO s v -> (LinkOn s v -> IO a) -> IO a
withLinkOn rq = bracket (newLink rq (holding Nothing)) closeLink

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO Session -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | Read a register through the link.
readAt :: LinkOn s v -> Register -> IO (Reply v Ending Sample)
readAt link reg = callIO (linkCore link) (\s -> Right (linkReads link s reg))

-- | Write a value to a target through the link, as 'write' does, where the
-- session runs the software the table describes.
writeTo :: LinkOn s v -> Target c -> Value -> IO (Reply v Ending (Outcome c))
writeTo link t v =
  callIO (linkCore link) (\s -> maybe (Left SoftwareDiffers) (\(Writer w) -> Right (w t v)) (linkWriterOn link s))

-- | How many openings the link has begun, an opening that threw among them:
-- what a caller that bounds its openings counts.
linkOpenings :: LinkOn s v -> IO Int
linkOpenings = coreOpenings . linkCore
