{-# LANGUAGE DataKinds #-}
{-# LANGUAGE RankNTypes #-}

-- |
-- Module      :  IDM.Navigator.Link.Internal
-- Description :  A Modbus link's requests, and those on the controller, which the package does not expose
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What a Modbus link is made of: its requests on one session, a
-- 'LinkRequests', which "IDM.Navigator.Link" re-exports so that a consumer
-- can make a link of requests of its own, a fake's; and 'sessionRequests',
-- those on the controller. Its 'openSession' opens a session and its
-- requests read and write on it, so a consumer that reached it would read
-- and write without a link: the package does not expose it, and a program
-- makes a link on the controller with 'IDM.Navigator.Link.withLink'.
module IDM.Navigator.Link.Internal
  ( LinkRequests,
    ModbusRequests (..),
    Writer (..),
    sessionRequests,
  )
where

import Control.Monad (guard)
import qualified Data.ByteString as B
import IDM.Modbus.TCP (Direction (..), Ending, Failure, ReadRequest)
import IDM.Navigator.Client (OpenFailure (..), Poll (..), Sample, Session, SessionView, close, ended, sampleOf, sessionIdleTime, sessionPoll, sessionView, writable)
import qualified IDM.Navigator.Client.Internal as Client.Internal
import IDM.Navigator.Duration (systemClocks)
import IDM.Navigator.Link.Core (LinkRequestsOn (..), Sessions (..), openingCaught)
import IDM.Navigator.Register (Register, Value, registerRead)
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write.Core (Outcome, write)

-- | A write of any target on one session.
newtype Writer m = Writer (forall c. Target c -> Value -> m (Outcome c))

-- | A Modbus link's requests on one session, of type @s@.
data ModbusRequests m s = ModbusRequests
  { readSample :: s -> Register -> m Sample,
    -- | as 'IDM.Navigator.Client.Internal.readRaw'
    readRaw :: s -> ReadRequest -> m (Either (Failure 'Reading) B.ByteString),
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    writerOn :: s -> Maybe (Writer m)
  }

-- | The requests a Modbus link is made of, on sessions of type @s@, viewed
-- as @v@.
type LinkRequests m s v = LinkRequestsOn ModbusRequests m s v OpenFailure Ending

-- | The requests of a link on the controller, a session made by the action
-- given, as 'IDM.Navigator.Client.open' makes one. An opening that throws an
-- 'Control.Exception.IOException' opens none, as one that could not connect.
sessionRequests :: IO (Either OpenFailure Session) -> LinkRequests IO Session SessionView
sessionRequests opening =
  LinkRequests
    { linkSessions =
        openingCaught
          CouldNotConnect
          Sessions
            { openSession = opening,
              closeSession = close,
              viewOf = sessionView,
              endedOf = ended,
              idlePast = \s -> (\idle -> idle <$ guard (idle > pollIdleLimit (sessionPoll s))) <$> sessionIdleTime s,
              sessionClocks = systemClocks
            },
      linkRequests =
        ModbusRequests
          { readSample = \s reg -> sampleOf (sessionView s) reg <$> Client.Internal.readRaw s (registerRead reg),
            readRaw = Client.Internal.readRaw,
            writerOn = either (const Nothing) (\w -> Just (Writer (write w))) . writable
          }
    }
