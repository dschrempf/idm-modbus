{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DeriveTraversable #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Capture.Fields
-- Description :  The fields the lines of every capture share, and how JSON is written in them
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A line's stamp, its software, what a request came to, and its value,
-- each written and read back here, so that the watch, the scan, the widths
-- probe, the webwatch and the drive log state them once. A line is written
-- with aeson, in the field order and spacing @tools\/@ reads.
--
-- A name a line spells, of an event, an outcome or a change, is stated once,
-- by a function from the value to its spelling, and read back by
-- 'parseSpelled', which looks it up over the values it may stand for. No
-- line spells a value by a derived 'Show', which renaming a constructor
-- would change: 'failureText', 'unreadText' and 'refusalText' name each
-- constructor, in the spelling the derived one had.
--
-- What a person reads of a Modbus session and its failures is stated here
-- too, since a capture records much of it: 'mismatchLine', and the end of a
-- failed write's line, 'deliveryText'.
module IDM.Navigator.Capture.Fields
  ( -- * Fields
    Status (..),
    Raw (..),
    LineSoftware (..),
    stamp,
    parseStamp,
    software,
    parseSoftware,
    lineSoftwareField,
    parseLineSoftware,
    readFields,
    statusFields,
    statusOf,
    statusName,
    failureStatus,
    answerStatus,
    answeredStatus,
    parseStatus,
    namesMachine,
    redactedJSON,
    endingText,
    noAnswerText,
    abandonedText,
    closedText,
    openFailureText,
    endedBeforeText,
    failureText,
    unreadText,
    Delivery (..),
    delivery,
    deliveryText,
    refusalText,
    mismatchLine,
    unwritableLine,
    parseSpelled,

    -- * JSON
    object,
    field,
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
import qualified Data.ByteString as B
import Data.ByteString.Builder (Builder)
import Data.Char (digitToInt, isHexDigit)
import Data.List (find, intersperse)
import qualified Data.Text as T
import Data.Time (ZonedTime, defaultTimeLocale, formatTime, parseTimeM)
import IDM.Modbus.TCP (Address (..), BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..), TransactionId (..), UnitId (..), exceptionByte, exceptionCode)
import IDM.Navigator.Client (OpenFailure (..), Unread)
import IDM.Navigator.Register
import IDM.Navigator.Software (Mismatch, ModbusVersion (..), mismatchText, modbusVersionText)
import qualified IDM.Navigator.Table as Table
import Numeric (showHex)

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
  deriving (Show, Eq, Functor, Foldable, Traversable)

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

-- | A register and what its read returned. A 'IDM.Navigator.Client.WidthDiffers' is an @error@,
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

-- | A failure as a line records it, as 'answerStatus' where the machine
-- answered, else the status @error@.
failureStatus :: Failure d -> Status a
failureStatus f = case f of
  BadAnswer a -> answerStatus a
  _ -> StatusError

-- | An answer as a line records it, a read's or a session's version's: the
-- machine refused it, the status @exception@, or the answer went wrong, the
-- status @error@.
answerStatus :: BadAnswer d -> Status a
answerStatus a = case a of
  DeviceException e -> StatusException e
  _ -> StatusError

-- | What was answered, or why it was not, as a line records it: @ok@, or as
-- 'answerStatus'.
answeredStatus :: Either (BadAnswer d) a -> Status a
answeredStatus = either answerStatus StatusOk

-- | The fields @status@ and @exception@.
statusOf :: Status a -> [(Key, Encoding)]
statusOf result =
  [ ("status", E.string (statusName result)),
    ("exception", maybe E.null_ (E.word8 . exceptionByte) refusal)
  ]
  where
    refusal = case result of
      StatusException e -> Just e
      _ -> Nothing

-- | The field @status@.
statusName :: Status a -> String
statusName result = case result of
  StatusOk _ -> "ok"
  StatusException _ -> "exception"
  StatusError -> "error"

-- | Read what 'statusOf' writes, and what was answered by the parser given,
-- where the status is @ok@.
parseStatus :: Object -> (Object -> Parser a) -> Parser (Status a)
parseStatus o answered = do
  name <- o .: "status"
  code <- o .:? "exception"
  status <- parseSpelled ("a status with the exception " <> show code) statusName (statusesWith code) name
  traverse (const (answered o)) status
  where
    -- the statuses a line with the exception given may hold
    statusesWith code = maybe [StatusOk (), StatusError] (pure . StatusException . exceptionCode) code

-- | Whether a read of the register takes in the myiDM identifier.
namesMachine :: Register -> Bool
namesMachine reg = Table.readsMyIdm (registerAddress reg) (registerWidth (registerDatatype reg))

-- | Why a connection ended, as a capture or a person reads it.
endingText :: Ending -> String
endingText e = case e of
  NoAnswer -> noAnswerText
  UnexpectedTransaction (TransactionId t) -> "an answer to another request, transaction " <> show t
  -- its bytes could hold the myiDM identifier, as an answer to a read of it
  Malformed frame -> "a malformed frame of " <> show (B.length frame) <> " bytes"
  ConnectionClosed -> "connection closed"
  Lost why -> why
  Abandoned -> abandonedText
  Closed -> closedText

-- | The ending @NoAnswer@ of either channel, as a capture or a person reads
-- it.
noAnswerText :: String
noAnswerText = "no answer in time"

-- | The ending @Abandoned@ of either channel, as a capture or a person
-- reads it.
abandonedText :: String
abandonedText = "the request was interrupted"

-- | The ending @Closed@ of either channel, as a capture or a person reads
-- it.
closedText :: String
closedText = "closed at this end"

-- | Why no session was opened, as a capture or a person reads it.
openFailureText :: OpenFailure -> String
openFailureText f = case f of
  CouldNotConnect e -> show e
  VersionReadEnded e -> "the connection ended while the software was read: " <> endingText e

-- | Why a request was not sent, given why its session had ended, as a
-- capture or a person reads it, of either channel.
endedBeforeText :: String -> String
endedBeforeText why = "not sent, the session had ended: " <> why

-- | Why a request did not produce its answer, as a drive file's @write@
-- line and @idm-write@ say it: in Haskell's syntax, as the derived 'Show'
-- spelled it.
failureText :: Failure d -> String
failureText f = failureTerm f 0

-- | Why a session's version was not read, as 'failureText' spells the
-- answer of a failure.
unreadText :: Unread -> String
unreadText a = answerTerm a 0

-- | Whether a failed request went out.
data Delivery
  = NothingSent
  | -- | it may have taken effect
    WentOut
  deriving (Show, Eq)

delivery :: Failure d -> Delivery
delivery f = case f of
  Unsent _ -> NothingSent
  _ -> WentOut

-- | Whether a failed write went out, as the end of a drive file's @write@
-- line and of @idm-write@'s say it.
deliveryText :: Delivery -> String
deliveryText d = case d of
  NothingSent -> "; nothing was sent"
  WentOut -> "; the request went out and may have taken effect"

-- | Why 'encode' refused a value, as a drive file's @write@ line and
-- @idm-write@ say it, spelled as 'failureText' spells a failure.
refusalText :: Refusal -> String
refusalText r = refusalTerm r 0

-- | Both versions, for a person, where a Modbus session read other software
-- than the table describes.
mismatchLine :: Mismatch Unread ModbusVersion -> String
mismatchLine = T.unpack . mismatchText (T.pack . unreadText) modbusVersionText Table.navigator10Software

-- | Why the link refused a session, of either channel: its mismatch, as
-- the channel's @mismatchLine@ given says it.
unwritableLine :: (m -> String) -> Either m () -> String
unwritableLine line = either line (const "the session runs other software than the table describes")

-- | A value spelled in Haskell's syntax at the precedence given, in
-- parentheses where it is an argument, as a derived 'Show' spells it.
type Term = Int -> String

-- | A constructor applied to its arguments.
applied :: String -> [Term] -> Term
applied name args d
  | null args = name
  | otherwise = parenthesized (d > 10) (unwords (name : map ($ 11) args))

-- | A value of a type the package does not define, by its own 'Show'.
literal :: (Show a) => a -> Term
literal x d = showsPrec d x ""

parenthesized :: Bool -> String -> String
parenthesized p s = if p then "(" <> s <> ")" else s

-- | A 'BadAnswer' as its answer alone, as the derived 'Show' spelled it
-- before the answer had a type of its own.
failureTerm :: Failure d -> Term
failureTerm f = case f of
  Ended e -> applied "Ended" [endingTerm e]
  Unsent e -> applied "Unsent" [endingTerm e]
  BadAnswer a -> answerTerm a

answerTerm :: BadAnswer d -> Term
answerTerm a = case a of
  DeviceException e -> applied "DeviceException" [exceptionTerm e]
  ShortResponse n -> applied "ShortResponse" [literal n]
  UnexpectedFunctionCode c -> applied "UnexpectedFunctionCode" [literal c]
  UnexpectedUnit (UnitId u) -> applied "UnexpectedUnit" [applied "UnitId" [literal u]]
  UnexpectedCount n -> applied "UnexpectedCount" [literal n]
  UnexpectedEcho bytes -> applied "UnexpectedEcho" [literal bytes]

exceptionTerm :: ExceptionCode -> Term
exceptionTerm e = case e of
  IllegalFunction -> applied "IllegalFunction" []
  IllegalDataAddress -> applied "IllegalDataAddress" []
  IllegalDataValue -> applied "IllegalDataValue" []
  ServerDeviceFailure -> applied "ServerDeviceFailure" []
  OtherException n -> applied "OtherException" [literal n]

endingTerm :: Ending -> Term
endingTerm e = case e of
  NoAnswer -> applied "NoAnswer" []
  UnexpectedTransaction (TransactionId t) -> applied "UnexpectedTransaction" [applied "TransactionId" [literal t]]
  Malformed frame -> applied "Malformed" [literal frame]
  ConnectionClosed -> applied "ConnectionClosed" []
  Lost why -> applied "Lost" [literal why]
  Abandoned -> applied "Abandoned" []
  Closed -> applied "Closed" []

refusalTerm :: Refusal -> Term
refusalTerm r = case r of
  Mismatch t v -> applied "Mismatch" [datatypeTerm t, valueTerm v]
  OutOfRange range x -> applied "OutOfRange" [rangeTerm range, literal x]
  Unrepresentable t n -> applied "Unrepresentable" [datatypeTerm t, literal n]
  NotFinite x -> applied "NotFinite" [literal x]
  NotWritable a -> applied "NotWritable" [accessTerm a]
  where
    -- a record's fields are spelled as no argument is
    rangeTerm (Range lo hi) d = parenthesized (d > 10) ("Range {rangeMinimum = " <> literal lo 0 <> ", rangeMaximum = " <> literal hi 0 <> "}")

datatypeTerm :: Datatype -> Term
datatypeTerm t = applied name []
  where
    name = case t of
      Float32 -> "Float32"
      UChar -> "UChar"
      Word -> "Word"
      Boolean -> "Boolean"
      DWord -> "DWord"
      OneRegister -> "OneRegister"

accessTerm :: Access -> Term
accessTerm a = applied name []
  where
    name = case a of
      ReadOnly -> "ReadOnly"
      ReadWrite -> "ReadWrite"
      WriteOnly -> "WriteOnly"
      Supplied -> "Supplied"

valueTerm :: Value -> Term
valueTerm v = case v of
  Real x -> applied "Real" [literal x]
  Count n -> applied "Count" [literal n]
  Code n -> applied "Code" [literal n]
  Flag b -> applied "Flag" [literal b]
  Undocumented n -> applied "Undocumented" [literal n]
  DriveSignal NotDriven -> applied "DriveSignal" [applied "NotDriven" []]
  DriveSignal (Driven n) -> applied "DriveSignal" [applied "Driven" [literal n]]

-- | Read back what a writer spells by the function given: the one of the
-- values given that it spells as read, where @what@ says what was expected.
parseSpelled :: (Eq s, Show s) => String -> (a -> s) -> [a] -> s -> Parser a
parseSpelled what spelling known s = maybe (fail (show s <> ": not " <> what)) pure (find ((== s) . spelling) known)

-- | The marker that stands for what was read, where it names the machine.
redactedJSON :: Encoding
redactedJSON = E.text Table.redacted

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
