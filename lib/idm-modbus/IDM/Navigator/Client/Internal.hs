-- |
-- Module      :  IDM.Navigator.Client.Internal
-- Description :  A session's connection, which the package does not expose
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What "IDM.Navigator.Write" needs of a session and a consumer must not
-- reach: its connection, which writes.
module IDM.Navigator.Client.Internal
  ( Poll (..),
    defaultPoll,
    Session (..),
  )
where

import IDM.Modbus.TCP.Internal (Connection, Failure, FunctionCode (..))
import IDM.Navigator.Software (ModbusVersion)

-- | How to pace a sweep.
--
-- The Navigator answers one request at a time and is reported to stall when
-- several clients poll it hard, so a pause between requests is the default
-- rather than an optimization to be discovered later.
data Poll = Poll
  { pollFunctionCode :: FunctionCode,
    -- | pause between requests
    pollIntervalMicroseconds :: Int,
    -- | how long a session may stay idle and still be asked, under the time
    -- after which the controller closes it (@doc\/modbus.md@); a link
    -- opens a new one instead
    pollIdleLimitMicroseconds :: Int
  }
  deriving (Show, Eq)

defaultPoll :: Poll
defaultPoll =
  Poll
    { pollFunctionCode = ReadHoldingRegisters,
      pollIntervalMicroseconds = 150000,
      pollIdleLimitMicroseconds = 10000000
    }

-- | A connection, and the software the controller ran when it was made.
--
-- An update restarts the controller, which ends the connection, and every
-- later request on it fails unsent; so the version holds for as long as the
-- session can ask anything. A new connection is a new session, read anew.
--
-- The controller closes a connection that has been idle for some seconds, so
-- a session held between requests further apart is lost at the next one;
-- 'IDM.Navigator.Client.sessionIdleSeconds' says how long it has been idle,
-- and "IDM.Navigator.Link" retires it and opens a new one in its place.
data Session = Session
  { sessionConnection :: Connection,
    sessionPoll :: Poll,
    -- | why the controller refused the version: 20.24-1574 lists none of
    -- its registers. A version read that ended the connection opens no
    -- session.
    sessionSoftware :: Either Failure ModbusVersion
  }
