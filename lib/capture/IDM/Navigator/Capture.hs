{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Capture
-- Description :  The lines a capture records of what the controller answered over Modbus
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The formats of @captures\/navigator-10-watch-*.jsonl@, a line per read,
-- and of the scan and widths captures, and the fields the drive log shares
-- with them.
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

    -- * A scan and a widths probe
    scanCapture,
    WidthRead (..),
    widthsCapture,

    -- * Fields
    stamp,
    software,
    readFields,
    statusFields,
    namesMachine,
    endingText,
    openFailureText,

    -- * JSON
    object,
    number,
    value,
    hex,
  )
where

import Data.Aeson (Key)
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import Data.Bifunctor (first)
import qualified Data.ByteString as B
import Data.ByteString.Builder (Builder)
import Data.List (intersperse)
import Data.Time (ZonedTime, defaultTimeLocale, formatTime)
import IDM.Modbus.TCP (Address (..), Direction (..), Ending (..), ExceptionCode, Failure (..), Quantity, TransactionId (..), exceptionByte, quantityCount)
import IDM.Navigator.Client (Answer (..), OpenFailure (..), ReadFailure (..), Sample (..), SessionView (..), Unread (..))
import IDM.Navigator.Link (SentAt (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds (Asked, AskedOn (..))
import IDM.Navigator.Software (ModbusVersion (..))
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web (redacted)
import Numeric (showHex)

-- | The line of a read: its stamp, the software of the session it was asked
-- on, and what came back.
watchLine :: Asked -> Encoding
watchLine = watchLineOn viewSoftware

-- | 'watchLine' on any view of a session, given the software it says the
-- session read.
watchLineOn :: (v -> Either Unread ModbusVersion) -> AskedOn v -> Encoding
watchLineOn softwareOf a =
  object
    ( ("time", stamp (sentLocal (askedTime a)))
        : ("software", software (softwareOf . fst <$> askedSent a))
        : readFields (askedRegister a) (sampleResult . snd <$> askedSent a)
    )

-- | A scan: the software the session read, and a read per sample.
scanCapture :: Either Unread ModbusVersion -> [Sample] -> Encoding
scanCapture version samples =
  document version [readFields (sampleRegister s) (Just (sampleResult s)) | s <- samples]

-- | One read of a width probe.
data WidthRead = WidthRead
  { widthAddress :: Address,
    -- | how many registers were asked for from the address
    widthQuantity :: Quantity,
    widthResult :: Either (Failure 'Reading) B.ByteString
  }

-- | A widths capture: the software the session read, and its reads, bytes
-- and nothing else, since no datatype is known to spell them as a number.
widthsCapture :: Either Unread ModbusVersion -> [WidthRead] -> Encoding
widthsCapture version = document version . map fields
  where
    fields (WidthRead a@(Address n) q r) =
      [("address", E.word16 n), ("quantity", E.word16 (quantityCount q))]
        <> statusFields (Just r)
        <> [("raw", either (const E.null_) (if Table.readsMyIdm a q then const redactedJSON else E.string . hex) r)]

-- | The object of a scan or a widths capture, a field to a line.
document :: Either Unread ModbusVersion -> [[(Key, Encoding)]] -> Encoding
document version entries =
  E.unsafeToEncoding $
    "{\n"
      <> field ("software", software (Just version))
      <> ",\n"
      <> E.fromEncoding (E.text "entries")
      <> ": [\n"
      <> mconcat (intersperse ",\n" (map entry entries))
      <> "\n]\n}"
  where
    entry fs = " {\n" <> mconcat (intersperse ",\n" (map (("  " <>) . field) fs)) <> "\n }"

-- | The local time a read was sent, or asked where it was not, to the
-- millisecond, with its offset.
stamp :: ZonedTime -> Encoding
stamp = E.string . formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%S%3Q%Ez"

-- | The version a session read, as a capture records it: like a read, with
-- the three numbers where it answered, the status @exception@ where the
-- controller refused it and @error@ where it answered otherwise. A read made
-- on no session has none.
software :: Maybe (Either Unread ModbusVersion) -> Encoding
software Nothing = E.null_
software (Just version) = object (statusOf (Just (first unreadRefusal version)) <> parts)
  where
    unreadRefusal u = case u of
      UnreadRefused e -> Just e
      _ -> Nothing
    parts = case version of
      Right v -> [("major", E.int (modbusMajor v)), ("minor", E.int (modbusMinor v)), ("patch", E.int (modbusPatch v))]
      Left _ -> []

-- | A register and what its read returned, 'Nothing' where it was not asked.
-- A 'WidthDiffers' is an @error@, its bytes not written, as a failed read's.
readFields :: Register -> Maybe (Either ReadFailure Answer) -> [(Key, Encoding)]
readFields reg result =
  [("address", E.word16 addr)]
    <> statusOf (first readRefusal <$> result)
    <> [ ("raw", maybe E.null_ (hidden . E.string . hex . answerRaw) answer),
         ("value", maybe E.null_ (hidden . value . answerWritten) answer)
       ]
  where
    Address addr = registerAddress reg
    hidden = if namesMachine reg then const redactedJSON else id
    answer = either (const Nothing) Just =<< result
    readRefusal f = case f of
      ReadFailed e -> refusalOf e
      WidthDiffers _ -> Nothing

-- | Why an address holds no value: the machine refused it, the status
-- @exception@, or the read itself went wrong, the status @error@, which says
-- nothing about the address. An unfitted option answers 2,
-- @IllegalDataAddress@, and the capture is where that is shown.
statusFields :: Maybe (Either (Failure d) a) -> [(Key, Encoding)]
statusFields result = statusOf (first refusalOf <$> result)

-- | The exception the machine refused with, where a failure is a refusal.
refusalOf :: Failure d -> Maybe ExceptionCode
refusalOf f = case f of
  DeviceException e -> Just e
  _ -> Nothing

-- | 'statusFields' of a result whose failure says only the exception, where
-- it is a refusal.
statusOf :: Maybe (Either (Maybe ExceptionCode) a) -> [(Key, Encoding)]
statusOf result =
  [ ("status", E.text status),
    ("exception", maybe E.null_ (E.word8 . exceptionByte) refusal)
  ]
  where
    status = case result of
      Just (Right _) -> "ok"
      Just (Left (Just _)) -> "exception"
      _ -> "error"
    refusal = case result of
      Just (Left e) -> e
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
  Closed -> "closed at this end"

-- | Why no session was opened, as a capture or a person reads it.
openFailureText :: OpenFailure -> String
openFailureText f = case f of
  CouldNotConnect e -> show e
  VersionReadEnded e -> "the connection ended while the software was read: " <> endingText e

-- | The marker that stands for what was read, where it names the machine.
redactedJSON :: Encoding
redactedJSON = E.text redacted

-- | An object with its fields in the order given, separated as Python's
-- @json.dumps@ separates them, @{"a": 1, "b": 2}@, as @tools\/@ writes its
-- fixtures.
object :: [(Key, Encoding)] -> Encoding
object fs = E.unsafeToEncoding ("{" <> mconcat (intersperse ", " (map field fs)) <> "}")

field :: (Key, Encoding) -> Builder
field (k, v) = E.fromEncoding (E.text (K.toText k)) <> ": " <> E.fromEncoding v

hex :: B.ByteString -> String
hex = concatMap byte . B.unpack
  where
    byte b = let h = showHex b "" in replicate (2 - length h) '0' <> h

-- | A value as JSON writes it.
--
-- 'Code', 'Flag' and v'DriveSignal' are what 'decode' makes of a word;
-- 'asWritten' applies no convention, so a capture only ever sees the first
-- two.
value :: Value -> Encoding
value v = case v of
  Real x -> number x
  Count n -> E.int n
  Code n -> E.int n
  Flag b -> E.bool b
  DriveSignal NotDriven -> E.int (-1)
  DriveSignal (Driven n) -> E.int n

-- | A number as JSON writes it; JSON has none for NaN or an infinity, so
-- either is @null@, as a value not read is. aeson writes an infinity as a
-- string.
number :: Double -> Encoding
number x
  | isNaN x || isInfinite x = E.null_
  | otherwise = E.double x
