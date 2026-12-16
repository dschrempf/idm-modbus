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
--
-- A line kind is one record, which its writer takes and its parser returns:
-- what the line holds, typed where it reads back, so that the format is
-- stated once, by the two side by side, and a reader of a capture is a
-- parser of this module rather than a second statement of it.
-- An older form a capture holds is a constructor of its record. Every line
-- is written with aeson, in the field order and spacing @tools\/@ reads,
-- and the test suite checks every line of @tools\/fixtures\/@ against it.
module IDM.Navigator.Capture
  ( -- * A watch
    WatchLine (..),
    LineRead (..),
    Status (..),
    Raw (..),
    LineSoftware (..),
    watchRead,
    watchLine,
    parseWatchLine,

    -- * A scan and a widths probe
    scanCapture,
    sampleTry,
    WidthRead (..),
    widthsCapture,
    widthTry,
    modbusViewText,
    modbusTexts,

    -- * Fields
    stamp,
    parseStamp,
    software,
    versionStatus,
    parseSoftware,
    lineSoftwareField,
    parseLineSoftware,
    readFields,
    statusFields,
    parseStatus,
    namesMachine,
    endingText,
    openFailureText,

    -- * JSON
    object,
    number,
    value,
    parseValueOf,
    hex,
    parseHex,
  )
where

import Control.Applicative ((<|>))
import Data.Aeson (Key, Object, (.:), (.:?))
import qualified Data.Aeson as A
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser)
import Data.Bifunctor (first)
import qualified Data.ByteString as B
import Data.ByteString.Builder (Builder)
import Data.Char (digitToInt, isHexDigit)
import Data.List (intersperse)
import Data.Maybe (fromMaybe)
import qualified Data.Text as T
import Data.Time (ZonedTime, defaultTimeLocale, formatTime, parseTimeM)
import IDM.Modbus.TCP (Address (..), Direction (..), Ending (..), ExceptionCode, Failure (..), ReadRequest (..), TransactionId (..), exceptionByte, exceptionCode, quantityCount)
import IDM.Navigator.Capture.Tenacity (Captured (..), Incomplete (..), Texts (..), Try (..), Unsent (..), causeText, requests, skipped)
import IDM.Navigator.Client (Answer (..), OpenFailure (..), ReadFailure (..), Sample (..), SessionView (..), Unread (..))
import IDM.Navigator.Link (Exchange (..), Reply (..), SentAt (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds (AskedOn (..))
import IDM.Navigator.Software (ModbusVersion (..), modbusVersionText)
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web.Redact (redacted)
import Numeric (showHex)

-- | A watch's line, and a drive file's line of a read.
data WatchLine = WatchLine
  { -- | when the read was sent, or asked where it was not
    watchTime :: ZonedTime,
    -- | the software of the session it was asked on
    watchSoftware :: LineSoftware (Status ModbusVersion),
    watchReading :: LineRead
  }
  deriving (Show)

-- | What a line read, and what came back: @error@ where it was not asked.
data LineRead
  = -- | of a register the table lists
    Listed Register (Status Raw)
  | -- | of an address the table no longer lists, 4112 on 20.24-1574: its
    -- bytes in wire order and its value as the line holds them, since no
    -- datatype states how to read the bytes
    Unlisted Address (Status (B.ByteString, A.Value))
  deriving (Show)

-- | What a request came to, as a line records it by its @status@ and its
-- @exception@.
data Status a
  = -- | @ok@
    StatusOk a
  | -- | @exception@: the machine refused it, with the code given. An
    -- unfitted option answers 2, @IllegalDataAddress@, and the capture is
    -- where that is shown.
    StatusException ExceptionCode
  | -- | @error@: the request itself went wrong, which says nothing about the
    -- address
    StatusError
  deriving (Show, Eq)

-- | The bytes a read returned, as a line holds them.
data Raw
  = -- | in wire order
    Raw B.ByteString
  | -- | the bytes and the value, where they name the machine
    RawRedacted
  deriving (Show, Eq)

-- | The software a line records of the session its request went out on.
data LineSoftware v
  = -- | a line written before 2026-11-05 has no field for it
    SoftwareUnrecorded
  | -- | the request went out on no session, @null@
    NoSessionSoftware
  | SessionSoftware v
  deriving (Show, Eq)

-- | The line of a read on any view of a session, given the software it says
-- the session read.
watchRead :: (v -> Either Unread ModbusVersion) -> AskedOn v -> WatchLine
watchRead softwareOf a =
  WatchLine
    { watchTime = sentLocal (askedTime a),
      watchSoftware = maybe NoSessionSoftware (SessionSoftware . versionStatus . softwareOf . fst) (askedSent a),
      watchReading = Listed (askedRegister a) (maybe StatusError (sampleStatus (askedRegister a) . sampleResult . snd) (askedSent a))
    }

-- | A watch's line: its stamp, the software of the session it was asked on,
-- and what came back.
watchLine :: WatchLine -> Encoding
watchLine l =
  object
    ( ("time", stamp (watchTime l))
        : lineSoftwareField software (watchSoftware l)
          <> fieldsOf (watchReading l)
    )
  where
    fieldsOf r = case r of
      Listed reg result -> readFields reg result
      Unlisted (Address addr) result ->
        [("address", E.word16 addr)]
          <> statusOf result
          <> [ ("raw", answered (E.string . hex . fst) result),
               ("value", answered (A.toEncoding . snd) result)
             ]
    answered write result = case result of
      StatusOk a -> write a
      _ -> E.null_

-- | Read a watch's line. Its value is what its raw bytes are as the
-- register's datatype writes them, 'asWritten'; the line's own is not read.
parseWatchLine :: Object -> Parser WatchLine
parseWatchLine o = do
  t <- o .: "time" >>= parseStamp
  sw <- parseLineSoftware parseSoftware o
  n <- o .: "address"
  WatchLine t sw <$> case Table.readableAt n of
    Right reg -> Listed reg <$> parseStatus o (const (o .: "raw" >>= rawOf reg))
    Left Table.Unlisted | n >= 0, n <= 65535 -> Unlisted (Address (fromInteger n)) <$> parseStatus o (const ((,) <$> (o .: "raw" >>= parseHex) <*> o .: "value"))
    Left why -> fail (show n <> ": " <> show why)
  where
    rawOf reg r
      | r == redacted = pure RawRedacted
      | otherwise = do
          bytes <- parseHex (T.unpack r)
          maybe (fail ("raw: not a " <> show (registerDatatype reg))) (const (pure (Raw bytes))) (asWritten reg bytes)

-- | What a sample came to, as a line holds it: redacted where it names the
-- machine.
sampleStatus :: Register -> Either ReadFailure Answer -> Status Raw
sampleStatus reg r = case r of
  Right a
    | namesMachine reg -> StatusOk RawRedacted
    | otherwise -> StatusOk (Raw (answerRaw a))
  Left (ReadFailed e) -> failureStatus e
  Left (WidthDiffers _) -> StatusError

-- | A scan: the software the session read, a read per sample, and where
-- it stopped.
scanCapture :: Captured Register SessionView OpenFailure Ending Sample -> Encoding
scanCapture c =
  document
    (requests request c)
    [readFields (sampleRegister s) (sampleStatus (sampleRegister s) (sampleResult s)) | s <- capturedRecords c]
  where
    request reg = let Address n = registerAddress reg in E.word16 n

-- | What a read of a scan came to, as a capture goes on past it: a read
-- that ended its connection got no reply, one sent on no connection, or
-- that found no session, did not go out, and anything else is a reply,
-- a refusal or a malformed answer too.
sampleTry :: Reply v OpenFailure Ending Sample -> Try v OpenFailure Ending Sample
sampleTry = linkTry sampleResult id

-- | One read of a width probe.
data WidthRead = WidthRead
  { widthRequest :: ReadRequest,
    widthResult :: Either (Failure 'Reading) B.ByteString
  }

-- | What a read of a width probe came to, as 'sampleTry' says.
widthTry :: ReadRequest -> Reply v OpenFailure Ending (Either (Failure 'Reading) B.ByteString) -> Try v OpenFailure Ending WidthRead
widthTry rq = linkTry (first ReadFailed) (WidthRead rq)

-- | What a read through a link came to, its failure as the read function
-- given says.
linkTry :: (a -> Either ReadFailure b) -> (a -> r) -> Reply v OpenFailure Ending a -> Try v OpenFailure Ending r
linkTry resultOf record reply = case replyResult reply of
  Left reason -> skipped (const False) (replyBefore reply) reason
  Right x ->
    let v = exchangeSession x
        a = exchangeResult x
     in case resultOf a of
          Left (ReadFailed (Unsent e)) -> NotSent (SessionHadEnded e)
          Left (ReadFailed (Ended e)) -> NoReply v (record a) e
          _ -> Replied v (record a)

-- | A widths capture: the software the session read, its reads, bytes
-- and nothing else, since no datatype is known to spell them as a number,
-- and where it stopped.
widthsCapture :: Captured ReadRequest SessionView OpenFailure Ending WidthRead -> Encoding
widthsCapture c = document (requests request c) (map fields (capturedRecords c))
  where
    fields (WidthRead rq@(ReadRequest a q) r) =
      requestFields rq
        <> statusFields r
        <> [("raw", either (const E.null_) (if Table.readsMyIdm a q then const redactedJSON else E.string . hex) r)]
    request = object . requestFields
    requestFields (ReadRequest (Address n) q) = [("address", E.word16 n), ("quantity", E.word16 (quantityCount q))]

-- | The software a session read, as a person reads it.
modbusViewText :: SessionView -> String
modbusViewText = either show (T.unpack . modbusVersionText) . viewSoftware

-- | How a scan's or a widths probe's views and failures read.
modbusTexts :: Texts SessionView OpenFailure Ending
modbusTexts =
  Texts
    { textView = modbusViewText,
      textOpening = openFailureText,
      textEndedBefore = ("not sent, the connection had ended: " <>) . endingText,
      textNoReply = endingText
    }

-- | The object of a scan or a widths capture, a field to a line: the
-- software, null where no read went out, the entries, and @incomplete@,
-- null where the capture got to its end, else the @request@ in flight,
-- null between two, and the @error@.
document :: Captured Encoding SessionView OpenFailure Ending r -> [[(Key, Encoding)]] -> Encoding
document c entries =
  E.unsafeToEncoding $
    "{\n"
      <> field ("software", maybe E.null_ (software . versionStatus . viewSoftware) (capturedSession c))
      <> ",\n"
      <> E.fromEncoding (E.text "entries")
      <> ": [\n"
      <> mconcat (intersperse ",\n" (map entry entries))
      <> "\n],\n"
      <> field ("incomplete", maybe E.null_ incomplete (capturedIncomplete c))
      <> "\n}"
  where
    entry fs = " {\n" <> mconcat (intersperse ",\n" (map (("  " <>) . field) fs)) <> "\n }"
    incomplete i =
      object
        [ ("request", fromMaybe E.null_ (incompleteRequest i)),
          ("error", E.string (causeText modbusTexts (incompleteCause i)))
        ]

-- | The local time a read was sent, or asked where it was not, to the
-- millisecond, with its offset.
stamp :: ZonedTime -> Encoding
stamp = E.string . formatTime defaultTimeLocale (stampFormat "%3Q")

-- | The format of a stamp, with the fraction of a second given.
stampFormat :: String -> String
stampFormat fraction = "%Y-%m-%dT%H:%M:%S" <> fraction <> "%Ez"

-- | The local time of a stamp, as 'stamp' writes it.
parseStamp :: String -> Parser ZonedTime
parseStamp t = maybe (fail ("not a stamp: " <> t)) pure (parseTimeM False defaultTimeLocale (stampFormat "%Q") t)

-- | The version a session read, as a capture records it: like a read, with
-- the three numbers where it answered, the status @exception@ where the
-- controller refused it and @error@ where it answered otherwise.
software :: Status ModbusVersion -> Encoding
software version = object (statusOf version <> parts)
  where
    parts = case version of
      StatusOk v -> [("major", E.int (modbusMajor v)), ("minor", E.int (modbusMinor v)), ("patch", E.int (modbusPatch v))]
      _ -> []

-- | A session's version as 'software' records it.
versionStatus :: Either Unread ModbusVersion -> Status ModbusVersion
versionStatus version = case version of
  Right v -> StatusOk v
  Left (UnreadRefused e) -> StatusException e
  Left _ -> StatusError

-- | Read what 'software' writes.
parseSoftware :: A.Value -> Parser (Status ModbusVersion)
parseSoftware = A.withObject "software" $ \o ->
  parseStatus o (const (ModbusVersion <$> o .: "major" <*> o .: "minor" <*> o .: "patch"))

-- | The field @software@ of a line, by the writer of the software given.
lineSoftwareField :: (v -> Encoding) -> LineSoftware v -> [(Key, Encoding)]
lineSoftwareField write sw = case sw of
  SoftwareUnrecorded -> []
  NoSessionSoftware -> [("software", E.null_)]
  SessionSoftware v -> [("software", write v)]

-- | Read the field @software@ of a line, by the parser of the software given.
parseLineSoftware :: (A.Value -> Parser v) -> Object -> Parser (LineSoftware v)
parseLineSoftware parse o = case KM.lookup "software" o of
  Nothing -> pure SoftwareUnrecorded
  Just A.Null -> pure NoSessionSoftware
  Just v -> SessionSoftware <$> parse v

-- | A register and what its read returned. A 'WidthDiffers' is an @error@,
-- its bytes not written, as a failed read's.
readFields :: Register -> Status Raw -> [(Key, Encoding)]
readFields reg result =
  [("address", E.word16 addr)]
    <> statusOf result
    <> [ ("raw", shown (E.string . hex)),
         ("value", shown (maybe E.null_ value . asWritten reg))
       ]
  where
    Address addr = registerAddress reg
    shown write = case result of
      StatusOk (Raw bytes) -> write bytes
      StatusOk RawRedacted -> redactedJSON
      _ -> E.null_

-- | What a read returned, as 'statusOf' records it.
statusFields :: Either (Failure d) a -> [(Key, Encoding)]
statusFields = statusOf . either failureStatus StatusOk

-- | A failure as a line records it: the machine refused it, the status
-- @exception@, or the read itself went wrong, the status @error@.
failureStatus :: Failure d -> Status a
failureStatus f = case f of
  DeviceException e -> StatusException e
  _ -> StatusError

-- | The fields @status@ and @exception@.
statusOf :: Status a -> [(Key, Encoding)]
statusOf result =
  [ ("status", E.text name),
    ("exception", maybe E.null_ (E.word8 . exceptionByte) refusal)
  ]
  where
    (name, refusal) = case result of
      StatusOk _ -> ("ok", Nothing)
      StatusException e -> ("exception", Just e)
      StatusError -> ("error", Nothing)

-- | Read what 'statusOf' writes, and what was answered by the parser given,
-- where the status is @ok@.
parseStatus :: Object -> (Object -> Parser a) -> Parser (Status a)
parseStatus o answered = do
  name <- o .: "status"
  code <- o .:? "exception"
  case (name :: String, code) of
    ("ok", Nothing) -> StatusOk <$> answered o
    ("exception", Just n) -> pure (StatusException (exceptionCode n))
    ("error", Nothing) -> pure StatusError
    _ -> fail ("a status " <> name <> " and an exception " <> show code <> " that do not go together")

-- | Whether a read of the register takes in the myiDM identifier.
namesMachine :: Register -> Bool
namesMachine reg = Table.readsMyIdm (registerAddress reg) (registerWidth (registerDatatype reg))

-- | Why a connection ended, as a capture or a person reads it.
endingText :: Ending -> String
endingText e = case e of
  NoAnswer -> "no answer in time"
  UnexpectedTransaction (TransactionId t) -> "an answer to another request, transaction " <> show t
  -- its bytes could hold the myiDM identifier, as an answer to a read of it
  Malformed frame -> "a malformed frame of " <> show (B.length frame) <> " bytes"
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

-- | Read what 'hex' writes.
parseHex :: String -> Parser B.ByteString
parseHex = fmap B.pack . pairs
  where
    pairs (x : y : rest)
      | isHexDigit x && isHexDigit y = (fromIntegral (digitToInt x * 16 + digitToInt y) :) <$> pairs rest
    pairs [] = pure []
    pairs _ = fail "not hex"

-- | A value as JSON writes it.
--
-- 'Code', 'Flag', 'Undocumented' and v'DriveSignal' are what 'decode'
-- makes of a word; 'asWritten' applies no convention, so a capture only
-- ever sees the first two.
value :: Value -> Encoding
value v = case v of
  Real x -> number x
  Count n -> E.int n
  Code n -> E.int n
  Flag b -> E.bool b
  Undocumented n -> E.int n
  DriveSignal NotDriven -> E.int (-1)
  DriveSignal (Driven n) -> E.int n

-- | Read what 'value' writes, as the register's datatype reads it, 'parseValue':
-- a @null@ of a @FLOAT@, which stands for a NaN or an infinity, as a NaN,
-- and a number of a @BOOL@ as 'Undocumented'.
parseValueOf :: Register -> A.Value -> Parser Value
parseValueOf reg v = case v of
  A.Null | registerDatatype reg == Float32 -> pure (Real (0 / 0))
  A.Bool b -> spelled (if b then "1" else "0")
  _ | registerDatatype reg == Boolean -> Undocumented <$> A.parseJSON v
  _ -> (show <$> (A.parseJSON v :: Parser Integer)) <|> (show <$> (A.parseJSON v :: Parser Double)) >>= spelled
  where
    spelled t = maybe (fail (t <> ": not a value of " <> show (registerDatatype reg))) pure (parseValue reg (T.pack t))

-- | A number as JSON writes it; JSON has none for NaN or an infinity, so
-- either is @null@, as a value not read is. aeson writes an infinity as a
-- string.
number :: Double -> Encoding
number x
  | isNaN x || isInfinite x = E.null_
  | otherwise = E.double x
