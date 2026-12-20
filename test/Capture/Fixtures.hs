{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture.Fixtures
-- Description :  Checks of the fixtures of @tools/@ against what the executables print, and of the older forms of a line
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture.Fixtures
  ( fixtureChecks,
  )
where

import Check (Check, Outcome, expect, inCase)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseEither, parseMaybe, (.:))
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import qualified Data.Text as T
import IDM.Modbus.TCP.Internal (Address (..), BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..), ReadRequest (..), registerPair, singleRegister)
import IDM.Navigator.Capture (LineRead (..), LineSoftware (..), Status (..), WatchLine (..), WidthRead (..), scanCapture, widthsCapture)
import IDM.Navigator.Capture.Tenacity
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Client (Sample, sampleOf)
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Software
import IDM.Navigator.Web
import Support (json, register, rendered, zoned)

-- | The checks of the fixtures of @tools/@, which @idm-runtable@ and
-- @tools/transcribe.py@ are tested on, against what the executables print:
-- each line of a watch, a drive file and a webwatch reads as its record,
-- which writes it back, as JSON, and a scan and a widths capture are the
-- capture of the reads they were written from. The redaction fixture holds every kind
-- of thing that names the machine, and its redacted form.
fixtureChecks :: IO [Check]
fixtureChecks = do
  watch <- fixture "watch.jsonl"
  drive <- fixture "drive.jsonl"
  web <- fixture "webwatch.jsonl"
  notices <- fixture "notices.jsonl"
  notification <- BL.readFile "tools/fixtures/notification.json"
  scan <- BL.readFile "tools/fixtures/scan.json"
  widths <- BL.readFile "tools/fixtures/widths.json"
  redaction <- BL.readFile "tools/fixtures/redaction.json"
  pure
    [ ( "every line of the watch and the drive fixture reads, and its record writes it back",
        mapM_ (writtenBack Log.parseDriveLine Log.driveLine) (watch <> drive)
      ),
      ( "every line of the webwatch fixture reads, and its record writes it back",
        mapM_ (writtenBack CaptureWeb.parseWebLine CaptureWeb.webLine) web
      ),
      ( "every line of the notices fixture reads, and its record writes it back",
        mapM_ (writtenBack CaptureWeb.parseNoticesLine CaptureWeb.noticesLine) notices
      ),
      ( "the notices fixture's notices are the lines of the display's log in its notification answer, of the walk of 2026-12-15 08:20, newest first",
        do
          answer <- A.eitherDecode notification
          payload <- maybe (Left "no notification payload") Right (parseMaybe (A.withObject "answer" (.: K.fromString "notification")) answer)
          logged <- maybe (Left "the log does not read") Right (noticeLog payload)
          sw <- maybe (Left "not a version") (Right . Right) (webVersion (T.pack "T_NAV10_20.24-2608-g0c686ed41"))
          case logged of
            LogWithheld -> Left "the answer holds no history"
            Logged ns -> do
              let written = [E.encodingToLazyByteString (CaptureWeb.noticeLine (CaptureWeb.NoticeLine (zoned "2026-12-15T08:21:33.000+01:00") sw n)) | n <- ns]
                  isNotice l = either (const True) (not . KM.member (K.fromString "level")) (A.eitherDecode l :: Either String A.Object)
              expect (length ns) 100
              expect (map decoded written) (map decoded (filter isNotice notices))
      ),
      ( "a line in a form older than its writer's reads: a read without software of an address the table no longer lists, a begin without a socket, a leave, a level spelled in German, and a request whose responses hold its reply last",
        olderForms
      ),
      ( "the scan fixture is the scan capture of its reads: a value, a code, the redacted myiDM identifier, a refusal, a NaN and an error",
        sameJSON (scanCapture (Captured (Just (SessionView (Right fixtureVersion))) scanReads 0 Nothing)) scan
      ),
      ( "the widths fixture is the widths capture of its reads, on a software that was not read",
        sameJSON (widthsCapture (Captured (Just (SessionView (Left (DeviceException IllegalDataAddress)))) widthReads 0 Nothing)) widths
      ),
      ( "the redaction fixture's message redacts to its redacted form",
        do
          pair <- A.eitherDecode redaction
          (message, expected) <- parseEither (\o -> (,) <$> o .: K.fromString "message" <*> o .: K.fromString "redacted") pair
          expect (redact message) expected
      )
    ]
  where
    fixture name = BL.lines <$> BL.readFile ("tools/fixtures/" <> name)
    decoded l = A.eitherDecode l :: Either String A.Value
    sameJSON e file = expect (A.eitherDecode (E.encodingToLazyByteString e) :: Either String A.Value) (A.eitherDecode file)
    writtenBack parse write l = inCase (BL.unpack l) $ do
      v <- A.eitherDecode l
      r <- parseEither parse v
      expect (A.eitherDecode (E.encodingToLazyByteString (write r))) (Right (v :: A.Value))

-- | Lines of @captures/@ in the forms their writers no longer write: each
-- reads as the record it states, which writes it back, but for the level,
-- which it spells in English.
olderForms :: Check.Outcome
olderForms = do
  -- captures/navigator-10-watch-20.24-1574-2026-10-16-0745.jsonl
  let unlisted = "{\"time\": \"2026-10-16T07:45:42.485+02:00\", \"address\": 4112, \"status\": \"ok\", \"exception\": null, \"raw\": \"0000bf80\", \"value\": -1.0}"
  w <- line Log.parseDriveLine unlisted
  case w of
    Log.DriveRead l -> do
      expect (watchSoftware l) SoftwareUnrecorded
      case watchReading l of
        Unlisted a (StatusOk (bytes, v)) -> expect (a, bytes, v) (Address 4112, B.pack [0, 0, 0xbf, 0x80], json "-1.0")
        other -> Left ("not an unlisted read: " <> show other)
    other -> Left ("not a read: " <> show other)
  expect (rendered (Log.driveLine w)) unlisted
  -- captures/navigator-10-drive-20.24-2608-2026-11-11-2106.jsonl, its text cut
  let begin = "{\"time\": \"2026-11-11T21:06:22.485+01:00\", \"event\": \"begin\", \"pid\": 551979, \"schedule\": \"schedules/dry-run.toml\", \"text\": \"round = 10\\n\"}"
  b <- line Log.parseDriveLine begin
  case b of
    Log.DriveEvent _ (Log.BeginLine 551979 "schedules/dry-run.toml" Log.ControlUnrecorded _) -> Right ()
    other -> Left ("not a begin without a socket: " <> show other)
  expect (rendered (Log.driveLine b)) begin
  -- captures/navigator-10-webwatch-20.24-2608-2026-11-26-2110.jsonl and -11-11-0740.jsonl
  let leaving = "{\"captured\":\"2026-11-26T22:05:53.840+01:00\",\"software\":\"T_NAV10_20.24-2608-g0c686ed41\",\"level\":\"leaving\",\"userLevel\":\"Kunde (0)\",\"error\":null}"
      entered = "{\"captured\":\"2026-11-11T07:40:37.757+01:00\",\"software\":\"T_NAV10_20.24-2608-g0c686ed41\",\"level\":\"entered\",\"userLevel\":\"Fachmann (2)\",\"error\":null}"
  levels <- mapM (line CaptureWeb.parseWebLine) [leaving, entered]
  expect
    [(CaptureWeb.levelChanged l, CaptureWeb.levelUser l) | CaptureWeb.WebLevel l <- levels]
    [(CaptureWeb.ChangeLeaving, Just Customer), (CaptureWeb.ChangeEntered, Just Installer)]
  expect (map (rendered . CaptureWeb.webLine) levels) (map english [leaving, entered])
  -- a not-writable line as written before 2026-12-17, without its reason, and since
  let why = "this program changes the user level and writes only on the software its table describes: the controller runs T_NAV10_20.24-2614-g9d3f130d0; the table describes 20.24-2608, patch 0"
      unreasoned = "{\"captured\":\"2026-12-17T18:51:02.000+01:00\",\"software\":\"T_NAV10_20.24-2614-g9d3f130d0\",\"level\":\"not-writable\",\"userLevel\":\"Customer (0)\",\"error\":null}"
      reasoned = "{\"captured\":\"2026-12-17T18:51:02.000+01:00\",\"software\":\"T_NAV10_20.24-2614-g9d3f130d0\",\"level\":\"not-writable\",\"userLevel\":\"Customer (0)\",\"error\":" <> show why <> "}"
  refusals <- mapM (line CaptureWeb.parseWebLine) [unreasoned, reasoned]
  expect
    [CaptureWeb.levelChanged l | CaptureWeb.WebLevel l <- refusals]
    [CaptureWeb.ChangeNotWritable Nothing, CaptureWeb.ChangeNotWritable (Just why)]
  expect (map (rendered . CaptureWeb.webLine) refusals) [unreasoned, reasoned]
  -- a request as written before 2026-12-20, every message in its
  -- responses and the reply last:
  -- captures/navigator-10-webwatch-20.24-1574-2026-10-01-0828.jsonl, and a
  -- request of 10263 with a status that arrived before its reply
  let request = "\"request\":{\"command\":\"detail\",\"controller\":\"setting\",\"data\":{\"settingId\":\"10263\"}}"
      pushedStatus = "{\"status\":{\"jsonVersion\":11,\"timestamp\":1790697120000,\"userlevel\":2}}"
      reply = "{\"settingDetail\":{\"id\":\"10263\",\"name\":\"N2_PV_POWER\",\"type\":\"info\",\"value\":\"<table></table>\"}}"
      sw = "\"software\":\"T_NAV10_20.24-2608-g0c686ed41\""
      unanswered = "{\"captured\":\"2026-10-01T09:27:09.397+02:00\",\"error\":\"NoAnswer\",\"request\":{\"command\":\"detail\",\"controller\":\"setting\",\"data\":{\"settingId\":\"5888\"}},\"responses\":[]}"
      pushed = "{\"captured\":\"2026-11-10T12:00:03.500+01:00\",\"error\":null," <> request <> ",\"responses\":[" <> pushedStatus <> "," <> reply <> "]," <> sw <> "}"
  requestLines <- mapM (line CaptureWeb.parseWebLine) [unanswered, pushed]
  expect
    [(A.encode . CaptureWeb.lineEarlier <$> r, A.encode . CaptureWeb.lineReply <$> r) | CaptureWeb.WebRequest (CaptureWeb.RequestLine _ _ _ r) <- requestLines]
    [(Left "NoAnswer", Left "NoAnswer"), (Right (BL.pack ("[" <> pushedStatus <> "]")), Right (BL.pack reply))]
  expect
    (map (rendered . CaptureWeb.webLine) requestLines)
    [ "{\"captured\":\"2026-10-01T09:27:09.397+02:00\",\"earlier\":[],\"error\":\"NoAnswer\",\"reply\":null,\"request\":{\"command\":\"detail\",\"controller\":\"setting\",\"data\":{\"settingId\":\"5888\"}}}",
      "{\"captured\":\"2026-11-10T12:00:03.500+01:00\",\"earlier\":[" <> pushedStatus <> "],\"error\":null,\"reply\":" <> reply <> "," <> request <> "," <> sw <> "}"
    ]
  where
    line :: (A.Value -> Parser a) -> String -> Either String a
    line parse l = either (Left . ((l <> "\n") <>)) Right (A.eitherDecode (BL.pack l) >>= parseEither parse)
    english = T.unpack . T.replace (T.pack "Kunde (0)") (T.pack "Customer (0)") . T.replace (T.pack "Fachmann (2)") (T.pack "Installer (2)") . T.pack

-- | The software the scan fixture was read on.
fixtureVersion :: ModbusVersion
fixtureVersion = ModbusVersion 24 2608 0

-- | The reads of @tools/fixtures/scan.json@, which @tools/test_transcribe.py@
-- hands to @transcribe.py@. 500 takes in the myiDM identifier; its bytes are
-- invented, and the capture does not show them.
scanReads :: [Sample]
scanReads =
  [ at 1000 (Right (B.pack [0x00, 0x00, 0x41, 0x48])),
    at 1005 (Right (B.pack [0xff, 0xff])),
    at 500 (Right (B.pack [0x12, 0x34, 0x56, 0x78])),
    at 1010 (Left (BadAnswer (DeviceException IllegalDataAddress))),
    at 1012 (Right (B.pack [0x00, 0x00, 0x7f, 0xc0])),
    at 1014 (Left (Ended NoAnswer))
  ]
  where
    at a = sampleOf (SessionView (Right fixtureVersion)) (register a)

-- | The reads of @tools/fixtures/widths.json@: 1000 two registers wide, 1074
-- one, and 500, the myiDM identifier, of a width a read that failed after it
-- leaves unmeasured.
widthReads :: [WidthRead]
widthReads =
  [ WidthRead (ReadRequest (Address 1000) singleRegister) (Left (BadAnswer (DeviceException IllegalDataAddress))),
    WidthRead (ReadRequest (Address 1000) registerPair) (Right (B.pack [0x00, 0x00, 0x41, 0x48])),
    WidthRead (ReadRequest (Address 1001) singleRegister) (Left (BadAnswer (DeviceException IllegalDataAddress))),
    WidthRead (ReadRequest (Address 1074) singleRegister) (Right (B.pack [0x00, 0x2d])),
    WidthRead (ReadRequest (Address 1074) registerPair) (Left (BadAnswer (DeviceException IllegalDataAddress))),
    WidthRead (ReadRequest (Address 1075) singleRegister) (Left (BadAnswer (DeviceException IllegalDataAddress))),
    WidthRead (ReadRequest (Address 500) singleRegister) (Right (B.pack [0x12, 0x34])),
    WidthRead (ReadRequest (Address 500) registerPair) (Right (B.pack [0x12, 0x34, 0x56, 0x78])),
    WidthRead (ReadRequest (Address 501) singleRegister) (Left (Ended NoAnswer))
  ]
