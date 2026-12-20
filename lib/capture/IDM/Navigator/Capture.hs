{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Capture
-- Description :  The lines a capture records of what the controller answered over Modbus
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The formats of @captures\/navigator-10-watch-*.jsonl@, a line per read,
-- and of the scan and widths captures; the fields they share with the
-- drive log and the webwatch are "IDM.Navigator.Capture.Fields".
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
-- An older form a capture holds is a constructor of its record. The test
-- suite checks every line of @tools\/fixtures\/@ against its writer.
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
  )
where

import Data.Aeson (Key, Object, (.:))
import qualified Data.Aeson as A
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import Data.Aeson.Types (Parser)
import Data.Bifunctor (first)
import qualified Data.ByteString as B
import Data.List (intersperse)
import Data.Maybe (fromMaybe)
import qualified Data.Text as T
import Data.Time (ZonedTime)
import IDM.Modbus.TCP (Address (..), Direction (..), Ending (..), Failure (..), ReadRequest (..), addressOf, quantityCount)
import IDM.Navigator.Capture.Fields
import IDM.Navigator.Capture.Tenacity (Captured (..), Incomplete (..), Texts (..), Try (..), Unsent (..), causeText, requests, skipped)
import IDM.Navigator.Client (Answer (..), OpenFailure (..), ReadFailure (..), Sample (..), SessionView, SessionViewOn (..), Unread)
import IDM.Navigator.Link (Exchange (..), Reply (..), SentAt (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds (AskedOn, AskedOver (..))
import IDM.Navigator.Software (ModbusVersion (..), modbusVersionText)
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web.Redact (redacted)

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

-- | The line of a read on any view of a session, given the software it says
-- the session read.
watchRead :: (v -> Either Unread ModbusVersion) -> AskedOn v -> WatchLine
watchRead softwareOf a =
  WatchLine
    { watchTime = sentLocal (askedTime a),
      watchSoftware = maybe NoSessionSoftware (SessionSoftware . either answerStatus StatusOk . softwareOf . fst) (askedSent a),
      watchReading = Listed (askedKey a) (maybe StatusError (sampleStatus (askedKey a) . sampleResult . snd) (askedSent a))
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
    Left Table.Unlisted | Just a <- addressOf n -> Unlisted a <$> parseStatus o (const ((,) <$> (o .: "raw" >>= parseHex) <*> o .: "value"))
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
      <> field ("software", maybe E.null_ (software . either answerStatus StatusOk . viewSoftware) (capturedSession c))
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
