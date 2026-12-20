{-# LANGUAGE DataKinds #-}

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
-- (@doc\/modbus.md@): a session's connection waits its
-- 'IDM.Navigator.Client.pollInterval'
-- after each request it sent before the request returns, or the exception
-- that interrupted it goes on, and the link's lock is held through it.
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
-- backend's link: the types of a reply, and a link's making and closing,
-- 'newLink', 'closeLink', 'dropSession', 'withLinkOn' and 'linkOpenings'.
--
-- 'withLink' makes a link on the controller, and 'newLink' and
-- 'withLinkOn' one of any 'LinkRequests', such as a fake's. The requests on
-- the controller, which would read and write on a session without a link,
-- are in the private "IDM.Navigator.Link.Internal".
module IDM.Navigator.Link
  ( -- * What a call came to
    LinkEventOn (..),
    LinkEvent,
    OpenFailure (..),
    SkipReason (..),
    Exchange (..),
    SentAt (..),
    Reply (..),
    replyAfter,
    replyKept,
    aroundReply,
    LinkReply,

    -- * Requests
    Sessions (..),
    Clocks (..),
    systemClocks,
    Instant (..),
    diffInstant,
    addInstant,
    LinkRequestsOn (..),
    LinkRequests,
    ModbusRequests (..),
    Writer (..),

    -- * The link
    ChannelLink,
    LinkOn,
    Link,
    newLink,
    closeLink,
    dropSession,
    withLinkOn,
    withLink,
    readAt,
    readRawAt,
    writeTo,
    linkOpenings,
  )
where

import qualified Data.ByteString as B
import IDM.Modbus.TCP (Direction (..), Ending, Failure, ReadRequest)
import IDM.Navigator.Client (OpenFailure (..), Sample, Session, SessionView)
import IDM.Navigator.Duration (Clocks (..), Instant (..), addInstant, diffInstant, systemClocks)
import IDM.Navigator.Link.Core
import IDM.Navigator.Link.Internal (LinkRequests, ModbusRequests (..), Writer (..), sessionRequests)
import IDM.Navigator.Register (Register, Value)
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write.Core (Outcome)

type LinkEvent = LinkEventOn SessionView OpenFailure Ending

-- | What a call through a link came to, on sessions viewed as @v@.
type LinkReply v a = Reply v OpenFailure Ending a

-- | A Modbus session, shared by whatever asks through it, on sessions of
-- type @s@, viewed as @v@.
type LinkOn s v = ChannelLink ModbusRequests s v OpenFailure Ending

type Link = LinkOn Session SessionView

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO (Either OpenFailure Session) -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | Read a register through the link.
readAt :: LinkOn s v -> Register -> IO (LinkReply v Sample)
readAt link reg = callIO link (\rq s -> Just (readSample rq s reg))

-- | Read registers through the link, the table's or not, as
-- 'IDM.Navigator.Client.Internal.readRaw' does.
readRawAt :: LinkOn s v -> ReadRequest -> IO (LinkReply v (Either (Failure 'Reading) B.ByteString))
readRawAt link r = callIO link (\rq s -> Just (readRaw rq s r))

-- | Write a value to a target through the link, where the session runs the
-- software the table describes, as 'IDM.Navigator.Write.Core.write' does.
writeTo :: LinkOn s v -> Target c -> Value -> IO (LinkReply v (Outcome c))
writeTo link t v =
  callIO link (\rq -> fmap (\(Writer w) -> w t v) . writerOn rq)
