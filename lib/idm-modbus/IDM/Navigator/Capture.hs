-- |
-- Module      :  IDM.Navigator.Capture
-- Description :  The lines a capture records of what the controller answered
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The format of @captures\/navigator-10-watch-*.jsonl@, a line per read, and
-- the fields the other captures share with it.
--
-- The parameter list is in @data\/navigator-10-registers.tsv@ and is not
-- repeated here, so that a correction to the transcription cannot leave a
-- capture saying something else. The value is the number as written, not as
-- the Navigator means it: a capture that already applied the sentinel rule
-- could not be the evidence for it. A NaN or an infinity, which JSON cannot
-- write, is a @null@ value beside the status @ok@, and the raw bytes keep it.
-- What names the machine is redacted.
module IDM.Navigator.Capture
  ( -- * A watch
    watchLine,
    watchLineOn,

    -- * Fields
    stamp,
    software,
    readFields,
    statusFields,
    namesMachine,
    endingText,

    -- * JSON
    field,
    quote,
    number,
    value,
    hex,
    redactedJSON,
  )
where

import qualified Data.ByteString as B
import Data.Char (isAscii, isControl, ord)
import Data.List (intercalate)
import qualified Data.Text as T
import Data.Time (ZonedTime, defaultTimeLocale, formatTime)
import IDM.Modbus.TCP (Address (..), Ending (..), ExceptionCode, Failure (..), TransactionId (..), exceptionByte)
import IDM.Navigator.Client (Answer (..), Sample (..), SessionView (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds (Asked, AskedOn (..))
import IDM.Navigator.Software (ModbusVersion (..))
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web (redacted)
import Numeric (showHex)
import Text.Printf (printf)

-- | The line of a read: its stamp, the software of the session it was asked
-- on, and what came back.
watchLine :: Asked -> String
watchLine = watchLineOn viewSoftware

-- | 'watchLine' on any view of a session, given the software it says the
-- session read.
watchLineOn :: (v -> Either Failure ModbusVersion) -> AskedOn v -> String
watchLineOn softwareOf a =
  "{"
    <> intercalate
      ", "
      ( map
          field
          ( ("time", quote (stamp (askedAt a)))
              : ("software", software (softwareOf <$> askedSession a))
              : readFields (askedRegister a) (sampleResult <$> askedSample a)
          )
      )
    <> "}"

-- | The local time a read was sent, or asked where it was not, to the
-- millisecond, with its offset.
stamp :: ZonedTime -> String
stamp = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%S%3Q%Ez"

-- | The version a session read, as a capture records it: like a read, with
-- the three numbers where it answered. A read made on no session has none.
software :: Maybe (Either Failure ModbusVersion) -> String
software Nothing = "null"
software (Just version) =
  "{" <> intercalate ", " (map field (statusFields (Just version) <> parts)) <> "}"
  where
    parts = case version of
      Right v -> [("major", show (modbusMajor v)), ("minor", show (modbusMinor v)), ("patch", show (modbusPatch v))]
      Left _ -> []

-- | A register and what its read returned, 'Nothing' where it was not asked.
readFields :: Register -> Maybe (Either Failure Answer) -> [(String, String)]
readFields reg result =
  [("address", show addr)]
    <> statusFields result
    <> [ ("raw", maybe "null" (hidden . quote . hex . answerRaw) answer),
         ("value", maybe "null" (hidden . value . answerWritten) answer)
       ]
  where
    Address addr = registerAddress reg
    hidden = if namesMachine reg then const redactedJSON else id
    answer = either (const Nothing) Just =<< result

-- | Why an address holds no value: the machine refused it, the status
-- @exception@, or the read itself went wrong, the status @error@, which says
-- nothing about the address. An unfitted option answers 2,
-- @IllegalDataAddress@, and the capture is where that is shown.
statusFields :: Maybe (Either Failure a) -> [(String, String)]
statusFields result =
  [ ("status", quote status),
    ("exception", maybe "null" (show . exceptionByte) refusal)
  ]
  where
    status = case result of
      Just (Right _) -> "ok"
      Just (Left (DeviceException _)) -> "exception"
      _ -> "error"
    refusal :: Maybe ExceptionCode
    refusal = case result of
      Just (Left (DeviceException e)) -> Just e
      _ -> Nothing

-- | Whether a read of the register takes in the myiDM identifier.
namesMachine :: Register -> Bool
namesMachine reg = Table.readsMyIdm (registerAddress reg) (registerWidth (registerDatatype reg))

-- | Why a connection ended, as a capture or a person reads it.
endingText :: Ending -> String
endingText e = case e of
  NoAnswer -> "no answer in time"
  UnexpectedTransaction (TransactionId t) -> "an answer to another request, transaction " <> show t
  Malformed frame -> "a malformed frame, " <> hex frame
  ConnectionClosed -> "connection closed"
  Lost why -> why
  Abandoned -> "the request was interrupted"

-- | The marker that stands for what was read, where it names the machine.
redactedJSON :: String
redactedJSON = quote (T.unpack redacted)

field :: (String, String) -> String
field (key, v) = quote key <> ": " <> v

-- | A JSON string, in ASCII.
quote :: String -> String
quote s = "\"" <> concatMap escape s <> "\""
  where
    escape c = case c of
      '"' -> "\\\""
      '\\' -> "\\\\"
      '\n' -> "\\n"
      '\r' -> "\\r"
      '\t' -> "\\t"
      _
        | isAscii c && not (isControl c) -> [c]
        | ord c < 0x10000 -> unit (ord c)
        | otherwise -> let n = ord c - 0x10000 in unit (0xd800 + n `div` 0x400) <> unit (0xdc00 + n `mod` 0x400)
    unit n = "\\u" <> pad (showHex n "")
    pad h = replicate (4 - length h) '0' <> h

hex :: B.ByteString -> String
hex = concatMap (printf "%02x") . B.unpack

-- | A value as JSON writes it.
--
-- 'Code', 'Flag' and v'DriveSignal' are what 'decode' makes of a word;
-- 'asWritten' applies no convention, so a capture only ever sees the first
-- two.
value :: Value -> String
value v = case v of
  Real x -> number x
  Count n -> show n
  Code n -> show n
  Flag b -> if b then "true" else "false"
  DriveSignal NotDriven -> "-1"
  DriveSignal (Driven n) -> show n

-- | A number as JSON writes it; JSON has none for NaN or an infinity, so
-- either is @null@, as a value not read is.
number :: Double -> String
number x
  | isNaN x || isInfinite x = "null"
  | otherwise = show x
