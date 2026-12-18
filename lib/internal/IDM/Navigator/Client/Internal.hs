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
    Unread (..),
  )
where

import Data.Time (NominalDiffTime)
import Data.Word (Word8)
import IDM.Modbus.TCP.Internal (Connection, ExceptionCode, FunctionCode (..), UnitId)
import IDM.Navigator.Software (ModbusVersion)

-- | How a session reads, and how its connection paces its requests.
--
-- The Navigator answers one request at a time and is reported to stall when
-- several clients poll it hard, so a pause between requests is the default
-- rather than an optimization to be discovered later.
data Poll = Poll
  { pollFunctionCode :: FunctionCode,
    -- | the pause after each request the connection sends, before the
    -- request returns: 'IDM.Modbus.TCP.Internal.connect'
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
-- answered: what a read answers without ending the connection, since one that
-- ended it is no session (see 'IDM.Navigator.Client.open'). Each but the
-- first is an answer that does not read as the register; the wire's
-- 'IDM.Modbus.TCP.Failure' names it alike.
data Unread
  = -- | the controller refused a register of the version, as 20.24-1574,
    -- which lists none of them, does with 'IDM.Modbus.TCP.IllegalDataAddress'
    UnreadRefused ExceptionCode
  | -- | an answer that ends after its function code, with neither a byte
    -- count nor an exception code: 'IDM.Modbus.TCP.ShortResponse'
    UnreadShort
  | -- | an answer with another function code than the request's, neither its
    -- own nor its refusal: 'IDM.Modbus.TCP.UnexpectedFunctionCode'
    UnreadFunctionCode Word8
  | -- | an answer from another unit than the one asked:
    -- 'IDM.Modbus.TCP.UnexpectedUnit'
    UnreadUnit UnitId
  | -- | an answer with another number of bytes than one register, the
    -- bytes it carries: 'IDM.Modbus.TCP.UnexpectedCount'
    UnreadCount Int
  deriving (Show, Eq)
