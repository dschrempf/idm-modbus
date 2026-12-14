{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  Capture
-- Description :  Checks of the lines the executables print, and of the fixtures of @tools/@
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture (captureChecks) where

import Check (Check, expect, inCase, that)
import Control.Exception (toException)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseEither, (.:))
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.List (find)
import qualified Data.Text as T
import FakeController (FakeSession (..))
import IDM.Modbus.TCP.Internal (Address (..), Direction (..), Ending (..), ExceptionCode (..), Failure (..), UnitId (..), exceptionCode, registerPair, singleRegister)
import IDM.Navigator.Capture (WidthRead (..), scanCapture, value, watchLineOn, widthsCapture)
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Client (Sample, SessionView (..), Unread (..), sampleOf)
import IDM.Navigator.Drive (DriveEventOn (RoundEvent, Skipped, Wrote), Finish (..), SkipReason (..))
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Link (LinkEventOn (..))
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Drive (Steered (..))
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Schedule.Parse (parseSteer)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Signals (Interruption (..))
import IDM.Navigator.Software
import IDM.Navigator.Target
import IDM.Navigator.Web
import IDM.Navigator.Web.Installer hiding (HoldEventOn (..))
import qualified IDM.Navigator.Web.Session as Web
import IDM.Navigator.Write.Core
import Link (tableView)
import Support (limitOf, refusedConnect, register, rendered, surplusOf, targetOf, zoned)
import Text.Read (readMaybe)

-- | The checks of the lines the executables print, and of the fixtures of
-- @tools/@.
captureChecks :: IO [Check]
captureChecks = do
  logs <- logChecks
  fixtures <- fixtureChecks
  pure (lineChecks <> logs <> fixtures)

-- | The checks of a watch line, and of a drive log's line of a retirement.
lineChecks :: [Check]
lineChecks =
  [ ( "a drive capture records a retired session with the seconds it had been idle",
      expect
        (Log.driveEntry (const (Left UnreadShort)) (const False) (RoundEvent (LinkDid (SessionRetired (FakeSession 1) 11))))
        (Right (entryOf "retired" [("idle", "11.0")]))
    ),
    ( "a watch line is the line of a capture, byte for byte",
      -- lines of captures/navigator-10-watch-20.24-2608-2026-11-09-1235.jsonl
      -- and -2026-11-07-2120.jsonl, which the watch wrote before it read in
      -- rounds
      let ok = Just (Right (ModbusVersion 24 2608 0))
          okText = "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"
       in do
            expect
              (watchLineAt "2026-11-09T12:38:34.026+01:00" ok 4122 (Just (Right (B.pack [0x3d, 0x65, 0x3e, 0x0a]))))
              ("{\"time\": \"2026-11-09T12:38:34.026+01:00\", \"software\": " <> okText <> ", \"address\": 4122, \"status\": \"ok\", \"exception\": null, \"raw\": \"3d653e0a\", \"value\": 0.1349998265504837}")
            expect
              (watchLineAt "2026-11-09T12:38:33.709+01:00" ok 1100 (Just (Right (B.pack [0, 1]))))
              ("{\"time\": \"2026-11-09T12:38:33.709+01:00\", \"software\": " <> okText <> ", \"address\": 1100, \"status\": \"ok\", \"exception\": null, \"raw\": \"0001\", \"value\": 1}")
            expect
              (watchLineAt "2026-11-07T21:20:51.605+01:00" ok 1074 (Just (Right (B.pack [0xff, 0xff]))))
              ("{\"time\": \"2026-11-07T21:20:51.605+01:00\", \"software\": " <> okText <> ", \"address\": 1074, \"status\": \"ok\", \"exception\": null, \"raw\": \"ffff\", \"value\": 65535}")
            expect
              (watchLineAt "2026-11-07T21:39:39.960+01:00" ok 74 (Just (Left (Ended NoAnswer))))
              ("{\"time\": \"2026-11-07T21:39:39.960+01:00\", \"software\": " <> okText <> ", \"address\": 74, \"status\": \"error\", \"exception\": null, \"raw\": null, \"value\": null}")
            expect
              (watchLineAt "2026-11-07T21:39:41.735+01:00" Nothing 88 Nothing)
              "{\"time\": \"2026-11-07T21:39:41.735+01:00\", \"software\": null, \"address\": 88, \"status\": \"error\", \"exception\": null, \"raw\": null, \"value\": null}"
    ),
    ( "a watch line states a refusal's code, a software not read, and hides the myiDM identifier",
      do
        expect
          (watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadRefused IllegalDataAddress))) 1110 (Just (Left (DeviceException IllegalDataAddress))))
          "{\"time\": \"2026-10-15T14:18:57.571+02:00\", \"software\": {\"status\": \"exception\", \"exception\": 2}, \"address\": 1110, \"status\": \"exception\", \"exception\": 2, \"raw\": null, \"value\": null}"
        expect
          (watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadUnit (UnitId 2)))) 500 (Just (Right (B.pack [0, 0, 0x42, 0x34]))))
          "{\"time\": \"2026-10-15T14:18:57.571+02:00\", \"software\": {\"status\": \"error\", \"exception\": null}, \"address\": 500, \"status\": \"ok\", \"exception\": null, \"raw\": \"<redacted>\", \"value\": \"<redacted>\"}"
    ),
    ( "every watch line is JSON, and a NaN or an infinity is a null value with its raw bytes",
      -- a FLOAT arrives low word first: 7fc00000, 7f800000, ff800000, ffc00001
      let ok = Just (Right (ModbusVersion 24 2608 0))
          lineOf raw = watchLineAt "2026-11-09T12:38:34.026+01:00" ok 1000 (Just (Right (B.pack raw)))
          nonFinite = [[0, 0, 0x7f, 0xc0], [0, 0, 0x7f, 0x80], [0, 0, 0xff, 0x80], [0, 1, 0xff, 0xc0]]
          others =
            [ lineOf [0x3d, 0x65, 0x3e, 0x0a],
              watchLineAt "2026-11-07T21:39:39.960+01:00" ok 74 (Just (Left (Ended NoAnswer))),
              watchLineAt "2026-11-07T21:39:41.735+01:00" Nothing 88 Nothing,
              watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadRefused IllegalDataAddress))) 1110 (Just (Left (DeviceException IllegalDataAddress))),
              watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadUnit (UnitId 2)))) 500 (Just (Right (B.pack [0, 0, 0x42, 0x34])))
            ]
          fieldOf k l = case A.decode (BL.pack l) of
            Just (A.Object o) -> KM.lookup (K.fromString k) o
            _ -> Nothing
       in do
            mapM_ (\l -> that ("not JSON: " <> l) ((A.decode (BL.pack l) :: Maybe A.Value) /= Nothing)) (others <> map lineOf nonFinite)
            mapM_
              ( \raw -> inCase (lineOf raw) $ do
                  expect (fieldOf "value" (lineOf raw)) (Just A.Null)
                  expect (fieldOf "status" (lineOf raw)) (Just (A.String (T.pack "ok")))
              )
              nonFinite
            expect (map (fieldOf "raw" . lineOf) nonFinite) (map (Just . A.String . T.pack) ["00007fc0", "00007f80", "0000ff80", "0001ffc0"])
            expect (map (rendered . value) [Real (0 / 0), Real (1 / 0), Real (-1 / 0), Real 0.5]) ["null", "null", "null", "0.5"]
    )
  ]

-- | The watch line of a read at the stamp given, on a session that read the
-- software given, of the register at the address given: its bytes or its
-- failure, or 'Nothing' where it was not asked.
watchLineAt :: String -> Maybe (Either Unread ModbusVersion) -> Int -> Maybe (Either (Failure 'Reading) B.ByteString) -> String
watchLineAt t version a result =
  rendered . watchLineOn id $
    Asked
      { askedRegister = register a,
        askedTime = ML.SentAt (zoned t) 0,
        askedSent = (\v r -> (v, sampleOf (SessionView v) (register a) r)) <$> version <*> result
      }

-- | An entry of the drive log, its fields given as the JSON they are
-- written as.
entryOf :: String -> [(String, String)] -> Log.Entry
entryOf name fields = Log.Entry name [(K.fromString k, E.unsafeToEncoding (BB.stringUtf8 v)) | (k, v) <- fields]

-- | The checks of the fixtures of @tools/@, which @tools/runtable.py@ and
-- @tools/transcribe.py@ are tested on, against what the executables print:
-- each line of a watch, rebuilt from the values it states and printed again,
-- is the line, as JSON, and a scan and a widths capture are the capture of
-- the reads they were written from. The redaction fixture, which
-- @tools/test_webprobe.py@ checks too, keeps the two redactions in step.
fixtureChecks :: IO [Check]
fixtureChecks = do
  watch <- fixture "watch.jsonl"
  drive <- fixture "drive.jsonl"
  web <- fixture "webwatch.jsonl"
  scan <- BL.readFile "tools/fixtures/scan.json"
  widths <- BL.readFile "tools/fixtures/widths.json"
  redaction <- BL.readFile "tools/fixtures/redaction.json"
  let driveReads = [l | l <- drive, either (const True) (not . KM.member (K.fromString "event")) (A.eitherDecode l :: Either String A.Object)]
  pure
    [ ( "every line of the watch fixture, and every read of the drive fixture, is the watch line of what it states",
        mapM_ (againstFixture watchLineIn) (watch <> driveReads)
      ),
      ( "every line of the webwatch fixture is the line of what it states",
        mapM_ (againstFixture webLineIn) web
      ),
      ( "the scan fixture is the scan capture of its reads: a value, a code, the redacted myiDM identifier, a refusal, a NaN and an error",
        sameJSON (scanCapture (Right fixtureVersion) scanReads) scan
      ),
      ( "the widths fixture is the widths capture of its reads, on a software that was not read",
        sameJSON (widthsCapture (Left (UnreadRefused IllegalDataAddress)) widthReads) widths
      ),
      ( "the redaction fixture's message redacts to its redacted form, as tools/webprobe.py redacts it",
        do
          pair <- A.eitherDecode redaction
          (message, expected) <- parseEither (\o -> (,) <$> o .: K.fromString "message" <*> o .: K.fromString "redacted") pair
          expect (redact message) expected
      )
    ]
  where
    fixture name = BL.lines <$> BL.readFile ("tools/fixtures/" <> name)
    sameJSON e file = expect (A.eitherDecode (E.encodingToLazyByteString e) :: Either String A.Value) (A.eitherDecode file)
    againstFixture rebuild l = inCase (BL.unpack l) $ do
      o <- A.eitherDecode l
      e <- parseEither rebuild o
      expect (A.eitherDecode (E.encodingToLazyByteString e)) (Right (A.Object o))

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
    at 1010 (Left (DeviceException IllegalDataAddress)),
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
  [ WidthRead (Address 1000) singleRegister (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 1000) registerPair (Right (B.pack [0x00, 0x00, 0x41, 0x48])),
    WidthRead (Address 1001) singleRegister (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 1074) singleRegister (Right (B.pack [0x00, 0x2d])),
    WidthRead (Address 1074) registerPair (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 1075) singleRegister (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 500) singleRegister (Right (B.pack [0x12, 0x34])),
    WidthRead (Address 500) registerPair (Right (B.pack [0x12, 0x34, 0x56, 0x78])),
    WidthRead (Address 501) singleRegister (Left (Ended NoAnswer))
  ]

-- | A watch line's read, on a session whose software is what it read.
watchLineIn :: A.Object -> Parser E.Encoding
watchLineIn o = do
  t <- o .: K.fromString "time"
  a <- o .: K.fromString "address"
  version <- o .: K.fromString "software" >>= traverse softwareIn
  result <- failureIn o >>= either (pure . Left) (const (Right <$> (o .: K.fromString "raw" >>= unhex)))
  pure (watchLineOn id (Asked (register a) (ML.SentAt (zoned t) 0) ((\v -> (v, sampleOf (SessionView v) (register a) result)) <$> version)))
  where
    -- a software not read is a refusal where the line states one, and
    -- otherwise any other answer; the line does not say which
    softwareIn v =
      failureIn v
        >>= either
          (pure . Left . \f -> case f of DeviceException e -> UnreadRefused e; _ -> UnreadShort)
          (const (fmap Right (ModbusVersion <$> v .: K.fromString "major" <*> v .: K.fromString "minor" <*> v .: K.fromString "patch")))
    unhex = maybe (fail "raw: not hex") (pure . B.pack) . pairs
    pairs (x : y : rest) = (:) <$> byte x y <*> pairs rest
    pairs [] = Just []
    pairs _ = Nothing
    byte x y = (\h l -> fromIntegral (h * 16 + l)) <$> digit x <*> digit y
    digit c = lookup c (zip "0123456789abcdef" [0 :: Int ..])

-- | The failure a status and its exception state, 'Right' for @ok@. Where
-- the status is @error@ it is any failure but a refusal; the line does not
-- say which.
failureIn :: A.Object -> Parser (Either (Failure d) ())
failureIn o = do
  st <- o .: K.fromString "status"
  code <- o .: K.fromString "exception"
  case (st :: String, code) of
    ("ok", Nothing) -> pure (Right ())
    ("exception", Just n) -> pure (Left (DeviceException (exceptionCode n)))
    ("error", Nothing) -> pure (Left (Ended NoAnswer))
    _ -> fail "a status and an exception that do not go together"

-- | A webwatch line: a change of level, or a request with its responses.
webLineIn :: A.Object -> Parser E.Encoding
webLineIn o = do
  t <- zoned <$> o .: K.fromString "captured"
  version <- fmap Web.SessionView <$> (o .: K.fromString "software" >>= traverse softwareIn)
  e <- o .: K.fromString "error"
  if KM.member (K.fromString "level") o
    then do
      name <- o .: K.fromString "level"
      level <- o .: K.fromString "userLevel" >>= traverse levelIn
      let -- a failure the line spells only as text, of those without an argument
          failures = [LevelFailed (AnsweredAt l) | Just l <- [level]] <> [LevelFailed (Declined other) | Just (OtherLevel other) <- [level]] <> [LevelFailed (failed (Web.Ended Web.NoAnswer)) | failed <- [FailedWith, UnreadAfter]]
          changes = [LevelEntered, LevelLeaving, LevelRenewed, LevelFellBack, LevelGaveUp, LevelNotWritable, LevelLeft] <> failures
      change <- maybe (fail (name <> ": not a change, or an error the check cannot rebuild")) pure (find (\c -> CaptureWeb.changeText c == name && CaptureWeb.changeError c == e) changes)
      pure (CaptureWeb.levelLine t version change level)
    else do
      request <- o .: K.fromString "request"
      responses <- o .: K.fromString "responses"
      q <- maybe (fail "a request the watch does not ask") pure (find ((== request) . queryJSON) (queries request))
      pure (CaptureWeb.watchLine t version q (maybe (Right responses) Left e))
  where
    softwareIn v = case v of
      A.String s -> maybe (fail "software: not a version") (pure . Right) (webVersion s)
      _ -> fail "software: not read, which the check cannot rebuild"
    levelIn s = maybe (maybe (fail (s <> ": not a level")) pure (find ((== s) . CaptureWeb.levelText) [Customer, Installer])) (pure . userLevel) (readMaybe s)
    queries request =
      [StatusOverview, NotificationOverview, GraphOverview, GraphTraverse, SystemOverview]
        <> concat [[SettingOverview (SettingId i), SettingDetail (SettingId i)] | Just i <- [settingIdIn request]]
    settingIdIn = either (const Nothing) Just . parseEither (A.withObject "request" (\r -> r .: K.fromString "data" >>= (.: K.fromString "settingId")))

-- | The checks of the lines idm-drive writes: each event kind built from
-- literal values, against the line of @tools/fixtures/drive.jsonl@ that
-- @tools/runtable.py@ is tested on, where it has one.
logChecks :: IO [Check]
logChecks = do
  fixture <- lines <$> readFile "tools/fixtures/drive.jsonl"
  let at t name = [l | l <- fixture, ("{\"time\": \"" <> t <> "\", \"event\": \"" <> name <> "\"") `isPrefixOf'` l]
      -- the line, as the fixture has it
      exactly t e = expect (at t (Log.entryName e)) [rendered (Log.eventLine (zoned t) e)]
      -- the line, as JSON, where a number is spelled otherwise
      asJSON t e = expect (map parsed (at t (Log.entryName e))) [parsed (rendered (Log.eventLine (zoned t) e))]
      t' = ("2026-11-10T12:" <>) . (<> "+01:00")
      version = Right (ModbusVersion 24 2608 0)
      entry = Log.driveEntry (const version) (const True)
      event e = either (Left . ("a watch line, not an entry: " <>) . rendered) Right (entry e)
      writeOf c o = event (Wrote c o)
      phase0 = Phase (Constant 2.0) Nothing (Just 0.0) Nothing AtStart
      phase1 = Phase (Export 2.0 (Bounds (Just (-0.1)) (Just 0.1))) Nothing Nothing Nothing AtStop
      readOf = Asked (register 74) (ML.SentAt (zoned (t' "00:01.000")) 0) (Just (FakeSession 1, sampleOf tableView (register 74) (Right (B.pack [0, 0, 0xbf, 0]))))
      line' t name fields = Log.eventLine (zoned t) (entryOf name fields)
      text =
        "round = 10\nwatch = [74]\n\n[final]\nsurplus = -0.5\ntarget = 0.0\nlimit = -1.0\n\n\
        \[[phase]]\nsurplus = 2.0\ntarget = 0.0\nuntil = \"start\"\n\n\
        \[[phase]]\npv = 2.0\nmin = -0.1\nmax = 0.1\nuntil = \"stop\"\n"
      escaped = "a\"b\\c\n\t\r\x01\x7f é ∑ 😀"
      -- every kind Log writes, by hand, since nothing enumerates the events'
      -- constructors; the last check asks the fixture for a line of each
      kinds = ["begin", "session", "unopened", "lost", "retired", "phase", "start", "stop", "export", "skip", "write", "unstepped", "steer", "signal", "final", "end"]
      unended = "phase = [{surplus = 1.0}]\n"
  pure
    [ ( "idm-drive's begin, session, unopened, lost and retired lines are the fixture's",
        do
          exactly (t' "00:00.000") (Log.beginEntry 4242 "schedules/example.toml" (Just "drive.sock") (T.pack text))
          event (RoundEvent (LinkDid (SessionOpened (FakeSession 1)))) >>= exactly (t' "00:00.100")
          event (RoundEvent (LinkDid (SessionNotOpened refusedConnect))) >>= exactly (t' "00:51.000")
          event (RoundEvent (LinkDid (SessionDropped NoAnswer))) >>= exactly (t' "00:46.950")
          event (RoundEvent (LinkDid (SessionRetired (FakeSession 1) 10.05))) >>= exactly (t' "00:41.500")
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.100"))) (Log.driveEntry (const version) (const False) (RoundEvent (LinkDid (SessionOpened (FakeSession 1))))))
            (Right (line' (t' "00:00.100") "session" [("software", "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"), ("writable", "false")]))
      ),
      ( "idm-drive writes a read as the watch line, and it is the fixture's",
        either
          (\l -> that ("not in the fixture: " <> rendered l) (rendered l `elem` fixture))
          (\e -> Left ("expected a watch line\n      got " <> show e))
          (entry (RoundEvent (ReadDone readOf)))
      ),
      ( "idm-drive's phase, start, stop, export and skip lines of the step are the fixture's",
        do
          exactly (t' "00:01.450") (Log.stepEntry (BeganPhase 0 phase0))
          exactly (t' "00:11.500") (Log.stepEntry (BeganPhase 1 phase1))
          exactly (t' "00:11.200") (Log.stepEntry CompressorStarted)
          exactly (t' "01:11.200") (Log.stepEntry CompressorStopped)
          exactly (t' "00:11.500") (Log.stepEntry (Exported (Computation 2.0 1.85 0.15 0.1)))
          asJSON (t' "00:21.500") (Log.stepEntry (Exported (Computation 2.0 2.03 (-0.03) (-0.03))))
          exactly (t' "00:31.500") (Log.stepEntry (NoDraw PvSurplus))
      ),
      ( "idm-drive's write lines of each outcome in the fixture are the fixture's",
        do
          writeOf (targetOf 0) (Sent Confirmed) >>= exactly (t' "00:01.500")
          writeOf (surplusOf 2) (Sent Confirmed) >>= exactly (t' "00:01.600")
          writeOf (surplusOf (-0.03)) (Sent (DidNotStick (B.pack [0, 0, 0xbf, 0]))) >>= asJSON (t' "00:21.600")
          writeOf (surplusOf (-0.1)) (Failed (Ended NoAnswer)) >>= exactly (t' "00:41.950")
          writeOf (limitOf (-1)) (Sent Confirmed) >>= exactly (t' "01:11.700")
          writeOf (surplusOf (-0.5)) (Sent (ReadBackFailed (DeviceException ServerDeviceFailure))) >>= exactly (t' "01:11.800")
      ),
      ( "idm-drive's write lines of the outcomes the fixture lacks have its fields, and the outcomes tools/runtable.py reads",
        do
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.000"))) (writeOf (surplusOf 1) (Sent Unconfirmed)))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"unconfirmed\""), ("detail", "null")]))
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.000"))) (writeOf (surplusOf (1 / 0)) (Refused (NotFinite (1 / 0)))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "null"), ("outcome", "\"refused\""), ("detail", "\"NotFinite Infinity\"")]))
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.000"))) (writeOf (surplusOf 1) (Failed (Unsent ConnectionClosed))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"failed\""), ("detail", "\"Unsent ConnectionClosed; nothing was sent\"")]))
      ),
      ( "idm-drive's skip lines name the target and why",
        do
          expect (event (Skipped (surplusOf 1) NoSession)) (Right (entryOf "skip" [("address", "74"), ("why", "\"no-session\"")]))
          expect (event (Skipped (limitOf 1) (NotWritableOn (FakeSession 1)))) (Right (entryOf "skip" [("address", "4108"), ("why", "\"not-writable\"")]))
      ),
      ( "idm-drive's unstepped line of an outage is the fixture's, and one of an unknown mark has its field",
        do
          event (Drive.Unstepped InOutage) >>= exactly (t' "01:01.450")
          expect (event (Drive.Unstepped OutageUnknown)) (Right (entryOf "unstepped" [("outage", "\"unknown\"")]))
      ),
      ( "idm-drive's steer line of a refusal is the fixture's, and one of an acceptance, of an ending drive or of phases that would end on arrival has its fields",
        do
          case parseSteer (Seconds 10) (T.pack unended) of
            Right ps -> Left ("parsed as " <> show ps)
            Left why -> exactly (t' "00:35.000") (Log.steerEntry (T.pack unended) (Left why))
          expect
            (Log.steerEntry (T.pack "phase = [{surplus = 1.0, until = \"stop\"}]\n") (Right Accepted))
            (entryOf "steer" [("text", "\"phase = [{surplus = 1.0, until = \\\"stop\\\"}]\\n\""), ("outcome", "\"accepted\""), ("detail", "null")])
          expect
            (Log.steerEntry (T.pack unended) (Right Ending))
            (entryOf "steer" [("text", "\"phase = [{surplus = 1.0}]\\n\""), ("outcome", "\"refused\""), ("detail", "\"the drive is ending\"")])
          expect
            (Log.steerEntry (T.pack unended) (Right (EndsOnArrival AtStart)))
            (entryOf "steer" [("text", "\"phase = [{surplus = 1.0}]\\n\""), ("outcome", "\"refused\""), ("detail", "\"the compressor has started, so until = \\\"start\\\" ends the last phase in the round that begins it, and the schedule with it, which writes the finals\"")])
          expect
            (fmap parsed (lines (rendered (Log.eventLine (zoned (t' "00:00.000")) (Log.beginEntry 4242 "s.toml" Nothing (T.pack ""))))))
            [parsed "{\"time\": \"2026-11-10T12:00:00.000+01:00\", \"event\": \"begin\", \"pid\": 4242, \"schedule\": \"s.toml\", \"control\": null, \"text\": \"\"}"]
      ),
      ( "idm-drive's signal, final and end lines are the fixture's, and an end names a signal or an error",
        do
          exactly (t' "01:11.450") (Log.signalEntry "SIGTERM")
          event Drive.Finals >>= exactly (t' "01:11.500")
          exactly (t' "01:11.900") (Log.endEntry (Finished Stopped))
          expect (Log.endEntry (Finished ScheduleDone)) (entryOf "end" [("why", "\"schedule\""), ("detail", "null")])
          expect (Log.endEntry (Interrupted (toException (Interruption 15)))) (entryOf "end" [("why", "\"signal\""), ("detail", "null")])
          expect (Log.endEntry (Interrupted (toException (userError "step")))) (entryOf "end" [("why", "\"error\""), ("detail", "\"user error (step)\"")])
      ),
      ( "a capture's and idm-drive's JSON strings read back as the text they escape",
        let line = E.encodingToLazyByteString (Log.eventLine (zoned (t' "00:00.000")) (Log.beginEntry 4242 escaped Nothing (T.pack escaped)))
            field k = parseEither (\o -> o .: K.fromString k) =<< A.eitherDecode line
         in expect (map field ["schedule", "text"]) (replicate 2 (Right (T.pack escaped)))
      ),
      ( "the drive fixture has a line of every kind IDM.Navigator.Schedule.Log writes, and of no other",
        let written = [T.unpack k | Just (A.Object o) <- map parsed fixture, Just (A.String k) <- [KM.lookup (K.fromString "event") o]]
         in do
              mapM_ (\k -> that ("a line of the kind " <> show k <> ", which the log does not write") (k `elem` kinds)) written
              mapM_ (\k -> that ("no line of the kind " <> show k) (k `elem` written)) kinds
      )
    ]
  where
    parsed :: String -> Maybe A.Value
    parsed = A.decode . BL.pack
    isPrefixOf' p l = take (length p) l == p
