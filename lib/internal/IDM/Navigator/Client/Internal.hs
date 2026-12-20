{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  IDM.Navigator.Client.Internal
-- Description :  A session's connection and its read, which the package does not expose
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What the package's own modules need of a session and a consumer must not
-- reach: its connection, which the write of "IDM.Navigator.Write.Core"
-- goes out on, and its read, 'readRaw', which a link sends, as its
-- requests on the controller in "IDM.Navigator.Link.Internal" say, and
-- that write reads with, so that a consumer reads only through its link.
module IDM.Navigator.Client.Internal
  ( Poll (..),
    defaultPoll,
    Session (..),
    Unread,
    readRaw,
  )
where

import qualified Data.ByteString as B
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal (BadAnswer, Connection, Direction (..), Failure, FunctionCode (..), ReadRequest, readRegisters)
import IDM.Navigator.Software (ModbusVersion)

-- | How a session reads, and how its connection paces its requests.
--
-- The Navigator answers one request at a time and is reported to stall when
-- several clients poll it hard, so a pause between requests is the default
-- rather than an optimization to be discovered later.
data Poll = Poll
  { pollFunctionCode :: FunctionCode,
    -- | the pause after each request the connection sends, before the
    -- request returns or the exception that interrupted it goes on:
    -- 'IDM.Modbus.TCP.Internal.connect'
    pollInterval :: NominalDiffTime,
    -- | how long a session may stay idle and still be asked, under the time
    -- after which the controller closes it (@doc\/modbus.md@); a link
    -- opens a new one instead
    pollIdleLimit :: NominalDiffTime
  }
  deriving (Show, Eq)

defaultPoll :: Poll
defaultPoll =
  Poll
    { pollFunctionCode = ReadHoldingRegisters,
      pollInterval = 0.15,
      pollIdleLimit = 10
    }

-- | A connection, and the software the controller ran when it was made.
--
-- An update restarts the controller, which ends the connection, and every
-- later request on it fails unsent; so the version holds for as long as the
-- session can ask anything. A new connection is a new session, read anew.
--
-- The controller closes a connection that has been idle for some seconds, so
-- a session held between requests further apart is lost at the next one;
-- 'IDM.Navigator.Client.sessionIdleTime' says how long it has been idle,
-- and "IDM.Navigator.Link" retires it and opens a new one in its place.
data Session = Session
  { sessionConnection :: Connection,
    sessionPoll :: Poll,
    -- | the version, or why the controller's answer did not give it
    sessionSoftware :: Either Unread ModbusVersion
  }

-- | Why the version could not be read off 522 to 526, the controller having
-- answered: the 'BadAnswer' of a read that did not end the connection,
-- since one that ended it is no session (see 'IDM.Navigator.Client.open').
-- 20.24-1574, which lists none of them, refuses them with
-- 'IDM.Modbus.TCP.IllegalDataAddress'.
type Unread = BadAnswer 'Reading

-- | Read registers, the table's or not, by the session's function code: the
-- bytes in wire order, or the failure. What tells the width of a register
-- the parameter list does not name.
readRaw :: Session -> ReadRequest -> IO (Either (Failure 'Reading) B.ByteString)
readRaw s = readRegisters (sessionConnection s) (pollFunctionCode (sessionPoll s))
