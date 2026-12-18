{-# LANGUAGE DataKinds #-}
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
-- (@doc\/modbus.md@): a session's connection waits its 'pollInterval'
-- after each answer before the request returns, and the link's lock is held
-- through it.
--
-- Each call, under the link's lock, drops a session whose connection has
-- ended, retires one idle past its limit, opens a session where none is
-- held, sends, and drops the session where the request ended its
-- connection. A read holds the lock for one register; a write for all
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
    OpenFailure (..),
    SkipReason (..),
    Exchange (..),
    SentAt (..),
    Reply (..),
    LinkReply,

    -- * Requests
    Sessions (..),
    Clocks (..),
    systemClocks,
    Instant (..),
    diffInstant,
    addInstant,
    LinkRequests (..),
    Writer (..),
    sessionRequests,

    -- * The link
    LinkOn,
    Link,
    newLink,
    closeLink,
    withLinkOn,
    withLink,
    readAt,
    readRawAt,
    writeTo,
    linkOpenings,
  )
where

import Control.Exception (IOException, bracket, try)
import Control.Monad (guard)
import qualified Data.ByteString as B
import IDM.Modbus.TCP (Direction (..), Ending, Failure, ReadRequest)
import IDM.Navigator.Client (OpenFailure (..), Poll (..), Sample, Session, SessionView, close, ended, readOne, sessionIdleTime, sessionPoll, sessionView, writable)
import qualified IDM.Navigator.Client as Client
import IDM.Navigator.Duration (Clocks (..), Instant (..), addInstant, diffInstant, systemClocks)
import IDM.Navigator.Link.Core
import IDM.Navigator.Register (Register, Value)
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write (Outcome, write)

type LinkEvent = LinkEventOn SessionView OpenFailure Ending

-- | What a call through a link came to, on sessions viewed as @v@.
type LinkReply v a = Reply v OpenFailure Ending a

-- | A write of any target on one session.
newtype Writer m = Writer (forall c. Target c -> Value -> m (Outcome c))

-- | The requests a link is made of, on sessions of type @s@, viewed as @v@.
data LinkRequests m s v = LinkRequests
  { linkSessions :: Sessions m s v OpenFailure Ending,
    readSample :: s -> Register -> m Sample,
    -- | as 'IDM.Navigator.Client.readRaw'
    readRaw :: s -> ReadRequest -> m (Either (Failure 'Reading) B.ByteString),
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    writerOn :: s -> Maybe (Writer m)
  }

-- | The requests of a link on the controller, a session made by the action
-- given, as 'IDM.Navigator.Client.open' makes one. An opening that throws an
-- 'IOException' opens none, as one that could not connect.
sessionRequests :: IO (Either OpenFailure Session) -> LinkRequests IO Session SessionView
sessionRequests opening =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = either (Left . CouldNotConnect) id <$> (try opening :: IO (Either IOException (Either OpenFailure Session))),
            closeSession = close,
            viewOf = sessionView,
            endedOf = ended,
            idlePast = \s -> (\idle -> idle <$ guard (idle > pollIdleLimit (sessionPoll s))) <$> sessionIdleTime s,
            sessionClocks = systemClocks
          },
      readSample = readOne,
      readRaw = Client.readRaw,
      writerOn = either (const Nothing) (\w -> Just (Writer (write w))) . writable
    }

-- | A session, shared by whatever asks through it, on sessions of type @s@,
-- viewed as @v@.
data LinkOn s v = Link
  { linkCore :: LinkCore s v OpenFailure Ending,
    linkReads :: s -> Register -> IO Sample,
    linkReadsRaw :: s -> ReadRequest -> IO (Either (Failure 'Reading) B.ByteString),
    linkWriterOn :: s -> Maybe (Writer IO)
  }

type Link = LinkOn Session SessionView

-- | A link that opens its session when first asked.
newLink :: LinkRequests IO s v -> IO (LinkOn s v)
newLink rq = (\c -> Link c (readSample rq) (readRaw rq) (writerOn rq)) <$> newLinkCore (linkSessions rq) (holding Nothing)

-- | Close the session the link holds, once the call in progress, if any, has
-- returned, and the link: it opens no session after, and a call answers
-- 'NoSession'.
closeLink :: LinkOn s v -> IO ()
closeLink = closeLinkCore . linkCore

-- | A link for the action given, closed when it returns or throws.
withLinkOn :: LinkRequests IO s v -> (LinkOn s v -> IO a) -> IO a
withLinkOn rq = bracket (newLink rq) closeLink

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO (Either OpenFailure Session) -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | Read a register through the link.
readAt :: LinkOn s v -> Register -> IO (LinkReply v Sample)
readAt link reg = callIO (linkCore link) (\s -> Just (linkReads link s reg))

-- | Read registers through the link, the table's or not, as
-- 'IDM.Navigator.Client.readRaw' does.
readRawAt :: LinkOn s v -> ReadRequest -> IO (LinkReply v (Either (Failure 'Reading) B.ByteString))
readRawAt link rq = callIO (linkCore link) (\s -> Just (linkReadsRaw link s rq))

-- | Write a value to a target through the link, as 'write' does, where the
-- session runs the software the table describes.
writeTo :: LinkOn s v -> Target c -> Value -> IO (LinkReply v (Outcome c))
writeTo link t v =
  callIO (linkCore link) (fmap (\(Writer w) -> w t v) . linkWriterOn link)

-- | How many openings the link has begun, an opening that threw among them:
-- what a caller that bounds its openings counts.
linkOpenings :: LinkOn s v -> IO Int
linkOpenings = coreOpenings . linkCore
