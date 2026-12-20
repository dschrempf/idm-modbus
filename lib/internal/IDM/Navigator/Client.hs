{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}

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
-- describes gives. A program asks through its link, "IDM.Navigator.Link",
-- which opens its sessions with 'open', or 'openAt' with the defaults.
--
-- A session judges against the one table, "IDM.Navigator.Table", whatever
-- controller it reaches: 'writable' and 'viewWritable' compare the software
-- it read with the table's, and 'sampleAgreement' says how the two agree.
-- 'sampleOf' decodes by the register given, but labels a code by the
-- table's enumeration at its address, also for a 'Register' a consumer
-- built rather than took from the table.
--
-- 'Session', 'open', 'close', 'ended', 'SessionView',
-- 'sessionView', 'viewWritable', 'viewWritability', 'Writable', 'writable',
-- 'sessionSoftware' and 'Unread' share their names with those of the web
-- channel, "IDM.Navigator.Web.Session", and so does 'UnreadRefused': import
-- one of the two qualified where both are in scope. 'SessionViewOn' and
-- 'writableSession' are the same in both, "IDM.Navigator.Software"'s.
module IDM.Navigator.Client
  ( navigatorPort,
    navigatorUnit,
    Poll (..),
    defaultPoll,
    Session,
    sessionPoll,
    sessionSoftware,
    Unread (..),
    sessionIdleTime,
    ended,
    OpenFailure (..),
    open,
    openAt,
    close,
    SessionViewOn (..),
    SessionView,
    sessionView,
    viewWritable,
    viewWritability,
    viewAgreement,
    Writable,
    writableSession,
    writable,
    Answer (..),
    ReadFailure (..),
    Sample (..),
    sampleOf,
    readOne,
    readRaw,
  )
where

import Control.Applicative (liftA3)
import Control.Exception (IOException, onException, try)
import qualified Data.ByteString as B
import Data.Text (Text)
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal
import IDM.Navigator.Client.Internal
import IDM.Navigator.Named (softwareMajor, softwareMinor, softwarePatch)
import IDM.Navigator.Register
import IDM.Navigator.Software (Agreement, Mismatch, ModbusVersion (..), SessionViewOn (..), Writability, checked, modbusAgreement, writability, writableBy, writableSession)
import qualified IDM.Navigator.Software as Software
import IDM.Navigator.Table (enumLabel, navigator10Software)

-- | The port a Navigator's Modbus TCP server listens on.
navigatorPort :: Port
navigatorPort = Port 502

-- | The unit id a Navigator answers as.
navigatorUnit :: UnitId
navigatorUnit = UnitId 1

-- | What a link, a round and a capture say of a Modbus session.
type SessionView = SessionViewOn Unread ModbusVersion

sessionView :: Session -> SessionView
sessionView = SessionView . sessionSoftware

-- | 'Right' where the session runs the software the table describes, major,
-- minor and patch, as 'writable' requires.
viewWritable :: SessionView -> Either (Mismatch Unread ModbusVersion) ()
viewWritable = checked modbusAgreement navigator10Software . viewSoftware

-- | 'viewWritable' as a 'Writability': whether a write may go out on a session of the view.
viewWritability :: SessionView -> Writability
viewWritability = writability . viewWritable

-- | How the software the session read agrees with the software the table
-- describes, by which every read on it is decoded; 'Nothing' where the
-- version was not read.
viewAgreement :: SessionView -> Maybe Agreement
viewAgreement = either (const Nothing) (Just . modbusAgreement navigator10Software) . viewSoftware

-- | Why no session was opened. Either may pass: a caller tries again.
data OpenFailure
  = -- | what connecting threw: no address answered, or none in time
    CouldNotConnect IOException
  | -- | the version read ended the connection, which is closed
    VersionReadEnded Ending
  deriving (Show, Eq)

-- | Connect and read the version. A version the controller refuses, or
-- answers otherwise than as a register, leaves the session open for reads,
-- its 'Unread'; a version read that ended the connection opens none, so
-- that a session that cannot write is one whose controller answered.
open :: Patience -> Poll -> Host -> Port -> UnitId -> IO (Either OpenFailure Session)
open patience poll host port unit =
  try (connect patience (pollInterval poll) host port unit) >>= \case
    Left e -> pure (Left (CouldNotConnect e))
    Right conn -> do
      software <- readSoftware conn (pollFunctionCode poll) `onException` disconnect conn
      case software of
        Left why -> Left (VersionReadEnded why) <$ disconnect conn
        Right v -> pure (Right (Session conn poll v))

-- | 'open' a session on the Navigator at the host, with the defaults:
-- 'defaultPatience', 'defaultPoll', 'navigatorPort' and 'navigatorUnit'.
openAt :: Host -> IO (Either OpenFailure Session)
openAt host = open defaultPatience defaultPoll host navigatorPort navigatorUnit

close :: Session -> IO ()
close = disconnect . sessionConnection

-- | The time since the session's last answer, or its opening.
sessionIdleTime :: Session -> IO NominalDiffTime
sessionIdleTime = idleTime . sessionConnection

-- | Why the session's connection ended, if it has; every later request on it
-- fails unsent.
ended :: Session -> IO (Maybe Ending)
ended = endedWith . sessionConnection

-- | Major, minor and patch, 'softwareMajor', 'softwareMinor' and
-- 'softwarePatch'. 'Left' where a read ended the connection, the first that
-- did.
readSoftware :: Connection -> FunctionCode -> IO (Either Ending (Either Unread ModbusVersion))
readSoftware conn fc = do
  major <- part softwareMajor
  minor <- part softwareMinor
  patch <- part softwarePatch
  pure (liftA3 (liftA3 ModbusVersion) major minor patch)
  where
    part reg = do
      r <- readRegisters conn fc (registerRead reg)
      -- a read answers as many bytes as it asks for, one register's
      pure (either (fmap Left . unreadOf) (Right . Right . B.foldl' (\n b -> n * 256 + fromIntegral b) 0) r)

-- | Why a read of the version failed: the connection ended, or the
-- controller answered something other than the register.
unreadOf :: Failure 'Reading -> Either Ending Unread
unreadOf f = case f of
  Ended why -> Left why
  Unsent why -> Left why
  DeviceException c -> Right (UnreadRefused c)
  ShortResponse _ -> Right UnreadShort
  UnexpectedFunctionCode c -> Right (UnreadFunctionCode c)
  UnexpectedUnit u -> Right (UnreadUnit u)
  UnexpectedCount n -> Right (UnreadCount n)

-- | A session on the software the table describes; see 'writable'.
type Writable = Software.Writable Session

-- | The session, if it read the software the table describes, major, minor
-- and patch.
writable :: Session -> Either (Mismatch Unread ModbusVersion) Writable
writable = writableBy sessionView viewWritable

-- | A register that answered, at both levels: the number the machine sent, and
-- that number read the Navigator's way. A capture keeps the first, a reader
-- wants the second.
data Answer = Answer
  { -- | the bytes, in wire order
    answerRaw :: B.ByteString,
    answerWritten :: Value,
    answerReading :: Reading Value
  }
  deriving (Show, Eq)

-- | Why a sample holds no answer.
data ReadFailure
  = -- | the read failed, as the wire says
    ReadFailed (Failure 'Reading)
  | -- | the read returned these bytes, in wire order, but not as many as the
    -- register's datatype occupies. A live read cannot return them, since a
    -- read asks for that width; a replay of a capture made before the table
    -- changed the width can, as at 4112 or 1072.
    WidthDiffers B.ByteString
  deriving (Show, Eq)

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
    sampleResult :: Either ReadFailure Answer,
    -- | the label of a code, where the table gives one
    sampleLabel :: Maybe Text,
    -- | 'viewAgreement' of the session it was read on: 'Just' 'IDM.Navigator.Software.Agrees'
    -- where the table describes its software, 'Nothing' where the controller
    -- refused the version
    sampleAgreement :: Maybe Agreement
  }
  deriving (Show, Eq)

readOne :: Session -> Register -> IO Sample
readOne s reg = sampleOf (sessionView s) reg <$> readRaw s (registerRead reg)

-- | Read registers, the table's or not, by the session's function code: the
-- bytes in wire order, or the failure. What tells the width of a register
-- the parameter list does not name.
readRaw :: Session -> ReadRequest -> IO (Either (Failure 'Reading) B.ByteString)
readRaw s = readRegisters (sessionConnection s) (pollFunctionCode (sessionPoll s))

-- | What a register said, from what its read returned on a session of the
-- view given: the bytes in wire order, or the failure. A replay builds the
-- view from the software its capture recorded.
sampleOf :: SessionView -> Register -> Either (Failure 'Reading) B.ByteString -> Sample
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
      Left e -> Left (ReadFailed e)
      Right bytes -> case (asWritten reg bytes, decode reg bytes) of
        (Just written, Just v) -> Right (Answer bytes written v)
        _ -> Left (WidthDiffers bytes)
