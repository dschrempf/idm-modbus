-- |
-- Module      :  IDM.Navigator.Client
-- Description :  Reading registers off a Navigator 10
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Reading only. Writing some registers wears out an EEPROM
-- ('registerPersistence'), and has its interface in "IDM.Navigator.Write".
--
-- A read goes through a 'Session', which reads the controller's software
-- when it opens, so that what was read can be said to have been read on it.
-- A write needs a 'Writable', which only a session on the software the table
-- describes gives.
--
-- 'Session', 'open', 'close', 'ended', 'withSession', 'SessionView',
-- 'sessionView', 'viewSoftware', 'viewWritable', 'Writable', 'writable' and
-- 'sessionSoftware' share their names with those of the web channel,
-- "IDM.Navigator.Web.Session": import one of the two qualified where both
-- are in scope.
module IDM.Navigator.Client
  ( navigatorPort,
    navigatorUnit,
    Poll (..),
    defaultPoll,
    Session,
    sessionPoll,
    sessionSoftware,
    sessionIdleSeconds,
    ended,
    open,
    close,
    withSession,
    SessionView (..),
    sessionView,
    viewWritable,
    viewAgreement,
    Writable,
    writableSession,
    writable,
    Answer (..),
    Sample (..),
    sampleOf,
    readOne,
    readAddress,
    readMany,
    probe,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (bracket, onException)
import qualified Data.ByteString as B
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import IDM.Modbus.TCP.Internal
import IDM.Navigator.Client.Internal
import IDM.Navigator.Register
import IDM.Navigator.Software (Agreement, Mismatch, ModbusVersion (..), checked, modbusAgreement)
import IDM.Navigator.Table (enumLabel, navigator10Software)

-- | The port a Navigator's Modbus TCP server listens on.
navigatorPort :: Port
navigatorPort = Port 502

-- | The unit id a Navigator answers as.
navigatorUnit :: UnitId
navigatorUnit = UnitId 1

-- | What a link, a round and a capture say of a session: the software it
-- read, and so whether a write may go out on it. It holds nothing to ask the
-- session with.
newtype SessionView = SessionView
  { -- | as 'sessionSoftware'
    viewSoftware :: Either Failure ModbusVersion
  }
  deriving (Show, Eq)

sessionView :: Session -> SessionView
sessionView = SessionView . sessionSoftware

-- | 'Right' where the session runs the software the table describes, major,
-- minor and patch, as 'writable' requires.
viewWritable :: SessionView -> Either (Mismatch Failure ModbusVersion) ()
viewWritable = (() <$) . checked modbusAgreement navigator10Software . viewSoftware

-- | How the software the session read agrees with the software the table
-- describes, by which every read on it is decoded; 'Nothing' where the
-- controller refused the version.
viewAgreement :: SessionView -> Maybe Agreement
viewAgreement = either (const Nothing) (Just . modbusAgreement navigator10Software) . viewSoftware

-- | Connect and read the version, or throw an
-- 'Control.Exception.IOException': what 'connect' throws, or, where the
-- version read ended the connection, one that says how, so that the caller
-- tries again as after a failed connect. A version the controller refuses
-- leaves the session open for reads.
open :: Patience -> Poll -> Host -> Port -> UnitId -> IO Session
open patience poll host port unit = do
  conn <- connect patience host port unit
  software <- readSoftware conn poll `onException` disconnect conn
  case software of
    Left why -> do
      disconnect conn
      ioError (userError ("the connection ended while the software was read: " <> show why))
    Right v -> pure (Session conn poll v)

close :: Session -> IO ()
close = disconnect . sessionConnection

-- | Seconds since the session's last answer, or its opening.
sessionIdleSeconds :: Session -> IO Double
sessionIdleSeconds = idleSeconds . sessionConnection

-- | Why the session's connection ended, if it has; every later request on it
-- fails unsent.
ended :: Session -> IO (Maybe Ending)
ended = endedWith . sessionConnection

withSession :: Patience -> Poll -> Host -> Port -> UnitId -> (Session -> IO a) -> IO a
withSession patience poll host port unit = bracket (open patience poll host port unit) close

-- | Major, minor and patch, at 522, 524 and 526, each a register of its own:
-- asked for two, each refuses. 'Left' where a read ended the connection.
readSoftware :: Connection -> Poll -> IO (Either Ending (Either Failure ModbusVersion))
readSoftware conn poll = do
  major <- part 522
  minor <- part 524
  patch <- part 526
  pure $ case mapMaybe endedBy [major, minor, patch] of
    why : _ -> Left why
    [] -> Right (ModbusVersion <$> major <*> minor <*> patch)
  where
    endedBy r = case r of
      Left (Ended why) -> Just why
      Left (Unsent why) -> Just why
      _ -> Nothing
    part a = do
      r <- readRegisters conn (pollFunctionCode poll) (Address a) singleRegister
      case r of
        Left (Unsent _) -> pure ()
        _ -> threadDelay (pollIntervalMicroseconds poll)
      pure (r >>= word)
    word bytes = case B.unpack bytes of
      [hi, lo] -> Right (fromIntegral hi * 256 + fromIntegral lo)
      _ -> Left (ShortResponse (B.length bytes))

-- | A session on the software the table describes; see 'writable'.
newtype Writable = Writable {writableSession :: Session}

-- | The session, if it read the software the table describes, major, minor
-- and patch.
writable :: Session -> Either (Mismatch Failure ModbusVersion) Writable
writable s = Writable s <$ viewWritable (sessionView s)

-- | A register that answered, at both levels: the number the machine sent, and
-- that number read the Navigator's way. A capture keeps the first, a reader
-- wants the second.
data Answer = Answer
  { -- | the bytes, in wire order
    answerRaw :: B.ByteString,
    answerWritten :: Value,
    answerReading :: Reading Value
  }

-- | One register and what it said.
--
-- The answer is decoded, and its code labeled, by the table, whatever
-- software the session runs. An update moves registers without notice, as
-- 4112 on 20.24-2608, so a reading on other software may mean something else
-- with nothing in it to show; 'sampleAgreement' says whether the table
-- describes the software it was read on. A reading on other software is
-- kept all the same: what to do with it is the caller's decision.
data Sample = Sample
  { sampleRegister :: Register,
    sampleResult :: Either Failure Answer,
    -- | the label of a code, where the table gives one
    sampleLabel :: Maybe Text,
    -- | 'viewAgreement' of the session it was read on: 'Just' 'IDM.Navigator.Software.Agrees'
    -- where the table describes its software, 'Nothing' where the controller
    -- refused the version
    sampleAgreement :: Maybe Agreement
  }

readOne :: Session -> Register -> IO Sample
readOne s reg = sampleOf (sessionView s) reg <$> readAddress s (registerAddress reg) (registerWidth (registerDatatype reg))

-- | Read the registers at an address, the table's or not, by the session's
-- function code: the bytes in wire order, or the failure. What tells the
-- width of a register the parameter list does not name.
readAddress :: Session -> Address -> Quantity -> IO (Either Failure B.ByteString)
readAddress s = readRegisters (sessionConnection s) (pollFunctionCode (sessionPoll s))

-- | What a register said, from what its read returned on a session of the
-- view given: the bytes in wire order, or the failure. A replay builds the
-- view from the software its capture recorded.
sampleOf :: SessionView -> Register -> Either Failure B.ByteString -> Sample
sampleOf view reg raw =
  Sample
    { sampleRegister = reg,
      sampleResult = result,
      sampleLabel = case result of
        Right (Answer _ _ (Measured (Code n))) -> enumLabel (registerAddress reg) n
        _ -> Nothing,
      sampleAgreement = viewAgreement view
    }
  where
    result = case raw of
      Left e -> Left e
      Right bytes -> case (asWritten reg bytes, decode reg bytes) of
        (Just written, Just v) -> Right (Answer bytes written v)
        _ -> Left (ShortResponse (B.length bytes))

-- | Read registers one after another, pausing in between.
--
-- Registers that cannot be read at all are skipped rather than reported as
-- failures: asking a write-only address for its value is a mistake in the
-- caller, not a fault of the machine.
readMany :: Session -> [Register] -> IO [Sample]
readMany s = probe s . filter (isReadable . registerAccess)

-- | Read every register given, whatever its access right.
--
-- This is what a capture does. An address the parameter list marks write-only
-- answers all the same, and recording that is the point of the capture; see
-- @doc\/verification\/2026-09-19-scan.md@.
probe :: Session -> [Register] -> IO [Sample]
probe s = go
  where
    go [] = pure []
    go (r : rs) = do
      sample <- readOne s r
      case sampleResult sample of
        -- nothing was sent, so there is nothing to pace
        Left (Unsent _) -> pure ()
        _ -> threadDelay (pollIntervalMicroseconds (sessionPoll s))
      (sample :) <$> go rs
