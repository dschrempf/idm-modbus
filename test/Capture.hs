{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture
-- Description :  Checks of the lines the executables print, and of the fixtures of @tools/@
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture (captureChecks) where

import Check (Check, Outcome, expect, inCase, that)
import Control.Concurrent (myThreadId, threadDelay)
import Control.Exception (finally, toException)
import Control.Monad (when)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseEither, parseMaybe, (.:))
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (intercalate)
import qualified Data.Text as T
import Data.Time (NominalDiffTime)
import FakeController (FakeSession (..))
import IDM.Modbus.TCP.Internal (Address (..), Direction (..), Ending (..), ExceptionCode (..), Failure (..), ReadRequest (..), UnitId (..), registerPair, singleRegister)
import IDM.Navigator.Capture (LineRead (..), LineSoftware (..), Status (..), WatchLine (..), WidthRead (..), modbusTexts, sampleTry, scanCapture, watchLine, watchRead, widthsCapture)
import IDM.Navigator.Capture.Fields (parseValueOf, value)
import IDM.Navigator.Capture.Tenacity
import qualified IDM.Navigator.Capture.Walk as Walk
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Client (OpenFailure (..), Sample, SessionView (..), Unread (..), sampleOf)
import IDM.Navigator.Drive (DriveEventOn (RoundEvent, Skipped, Wrote), Finish (Finished), SkipReason (..))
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
import IDM.Navigator.Signals (Interruption (..), interruptOnSignals)
import IDM.Navigator.Software
import IDM.Navigator.Target
import IDM.Navigator.Web
import qualified IDM.Navigator.Web.Session as Web
import IDM.Navigator.Writability (Writability (..))
import IDM.Navigator.Write.Core
import Link (tableView)
import Support (boundsOf, fakeWaitClock, json, limitOf, refusedConnect, register, rendered, seconds, spanOf, surplusOf, targetOf, zoned)
import System.Posix.Signals (Handler (..), installHandler, raiseSignal, sigHUP, sigINT, sigTERM)
import System.Timeout (timeout)

-- | The checks of the lines the executables print, and of the fixtures of
-- @tools/@.
captureChecks :: IO [Check]
captureChecks = do
  logs <- logChecks
  fixtures <- fixtureChecks
  walks <- walkChecks
  tenacity <- tenacityChecks
  pure (lineChecks <> logs <> fixtures <> walks <> tenacity <> failureChecks)

-- | The checks of a watch line, and of a drive log's line of a retirement.
lineChecks :: [Check]
lineChecks =
  [ ( "a drive capture records a retired session with the seconds it had been idle",
      expect
        (either (Left . rendered . watchLine) (Right . rendered . Log.eventLine (zoned "2026-11-10T12:00:41.500+01:00")) (Log.driveEntry (const (Left UnreadShort)) (const CannotWrite) (RoundEvent (LinkDid (SessionRetired (FakeSession 1) 11)))))
        (Right "{\"time\": \"2026-11-10T12:00:41.500+01:00\", \"event\": \"retired\", \"idle\": 11.0}")
    ),
    ( "a drive capture records a session lost to a malformed frame by the frame's length, not its bytes",
      expect
        (either (Left . rendered . watchLine) (Right . rendered . Log.eventLine (zoned "2026-11-10T12:00:41.500+01:00")) (Log.driveEntry (const (Left UnreadShort)) (const CannotWrite) (RoundEvent (LinkDid (SessionDropped (Malformed (B.pack [0, 7, 0, 0, 0, 7, 1, 3, 4, 0x42, 0x34, 0, 0])))))))
        (Right "{\"time\": \"2026-11-10T12:00:41.500+01:00\", \"event\": \"lost\", \"why\": \"a malformed frame of 13 bytes\"}")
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
    ),
    ( "a flag and a BOOL's undocumented number read back as the value written",
      mapM_
        (\v -> expect (A.decode (E.encodingToLazyByteString (value v)) >>= parseMaybe (parseValueOf (register 1710))) (Just v))
        [Flag False, Flag True, Undocumented 2]
    )
  ]

-- | The watch line of a read at the stamp given, on a session that read the
-- software given, of the register at the address given: its bytes or its
-- failure, or 'Nothing' where it was not asked.
watchLineAt :: String -> Maybe (Either Unread ModbusVersion) -> Int -> Maybe (Either (Failure 'Reading) B.ByteString) -> String
watchLineAt t version a result =
  rendered . watchLine . watchRead id $
    Asked
      { askedRegister = register a,
        askedTime = ML.SentAt (zoned t) 0,
        askedSent = (\v r -> (v, sampleOf (SessionView v) (register a) r)) <$> version <*> result
      }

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
      ( "a line in a form older than its writer's reads: a read without software of an address the table no longer lists, a begin without a socket, a leave, and a level spelled in German",
        olderForms
      ),
      ( "the scan fixture is the scan capture of its reads: a value, a code, the redacted myiDM identifier, a refusal, a NaN and an error",
        sameJSON (scanCapture (Captured (Just (SessionView (Right fixtureVersion))) scanReads 0 Nothing)) scan
      ),
      ( "the widths fixture is the widths capture of its reads, on a software that was not read",
        sameJSON (widthsCapture (Captured (Just (SessionView (Left (UnreadRefused IllegalDataAddress)))) widthReads 0 Nothing)) widths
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
  where
    line :: (A.Value -> Parser a) -> String -> Either String a
    line parse l = either (Left . ((l <> "\n") <>)) Right (A.eitherDecode (BL.pack l) >>= parseEither parse)
    english = T.unpack . T.replace (T.pack "Kunde (0)") (T.pack "Customer (0)") . T.replace (T.pack "Fachmann (2)") (T.pack "Installer (2)") . T.pack

-- | The checks of a walk of a fake backend, whose answers are made up in
-- the shapes the controller sends, and of the capture it prints, which is
-- @tools/fixtures/webapi.json@, which @tools/test_transcribe.py@ hands to
-- @transcribe.py@.
walkChecks :: IO [Check]
walkChecks = do
  warnings <- newIORef []
  (clock, _) <- fakeWaitClock
  let capturing = capture defaultTenacity clock (pure . fakeStep)
  walked <- capturing (Walk.walk [] (\w -> modifyIORef' warnings (w :)))
  warned <- reverse <$> readIORef warnings
  partWarnings <- newIORef []
  let settingOf = SettingId . T.pack
      partWalk below = do
        writeIORef partWarnings []
        (partClock, _) <- fakeWaitClock
        w <- capture defaultTenacity partClock (pure . fakeStep) (Walk.walk (map settingOf below) (\x -> modifyIORef' partWarnings (x :)))
        (,) w . reverse <$> readIORef partWarnings
  (menuWalked, menuWarned) <- partWalk ["10"]
  (unwalked, unwalkedWarned) <- partWalk ["11", "12", "13", "99", "11"]
  webapi <- BL.readFile "tools/fixtures/webapi.json"
  let graphing = Walk.graphs [spanOf 7200 0 Nothing, spanOf 86400 0 (Just 79200)] [GraphId 102]
  graphed <- capturing graphing
  (installerClock, _) <- fakeWaitClock
  graphedInstaller <- capture defaultTenacity installerClock (pure . fakeInstallerStep) graphing
  (unrepliedClock, _) <- fakeWaitClock
  graphedUnreplied <- capture defaultTenacity unrepliedClock (pure . fakeUnrepliedLog) graphing
  stopped <- sigtermWalk
  let asked = map Walk.entryQuery . capturedRecords
  pure
    [ ( "a walk asks the software's page, the pages, each circuit the system page lists after it, the graphs over its spans, and the settings depth-first",
        do
          expect
            (asked walked)
            ( [SettingDetail n2SystemInfo, StatusOverview, HomeOverview, HomeDetail, SystemOverview, HeatingCircuitDetail CircuitA, HeatingCircuitDetail CircuitC]
                <> [FreshwaterDetail, PerformanceDetail, EnergyFlowOverview, StatisticOverview]
                <> map (StatisticDetail . StatisticType) [6, 0, 3]
                <> [NotificationOverview, WeatherDetail, GraphOverview, GraphTraverse]
                <> [GraphDetail (GraphId g) sp | g <- [1, 100], sp <- Walk.walkSpans]
                <> [SettingDetail n2LogHistory]
                <> [SettingOverview settingsRoot, SettingOverview (settingOf "10"), SettingDetail (settingOf "20"), SettingDetail (settingOf "21"), SettingDetail (settingOf "22"), SettingDetail (settingOf "13")]
            )
          expect warned ["the system overview lists a heating circuit X, not one of A to G: not asked"]
          expect (capturedIncomplete walked) Nothing
      ),
      ( "a walk opens a menu but those that act on the machine, reads an item of the types that hold a value, and asks nothing of any other",
        do
          let item kind name = Walk.itemStep (Walk.Item (settingOf "7") (T.pack kind) (Just (T.pack name)))
          expect (item "sub" "N2_SERVICEDATA") (Walk.OpenMenu (settingOf "7"))
          expect (map (item "sub") ["N2_RELAY_TEST", "N2_RESET_DATA"]) [Walk.LeaveUnasked, Walk.LeaveUnasked]
          expect (map (\k -> item k "N2_X") ["iparam", "hparam", "info"]) (replicate 3 (Walk.ReadValue (settingOf "7")))
          expect (map (\k -> item k "N2_X") ["action", "execute", "relaytest", "treeview", "vparam", "frwaparam", "new"]) (replicate 7 Walk.LeaveUnasked)
      ),
      ( "a walk of a part asks the status, and the settings below each menu given, found breadth-first from the root",
        do
          expect
            (asked menuWalked)
            [StatusOverview, SettingOverview settingsRoot, SettingOverview (settingOf "10"), SettingDetail (settingOf "20"), SettingDetail (settingOf "21"), SettingDetail (settingOf "22")]
          expect menuWarned []
      ),
      ( "a walk of a part opens no menu the whole walk leaves closed, reads no value and no control, and warns of each, and of an id it finds nowhere",
        do
          expect (asked unwalked) [StatusOverview, SettingOverview settingsRoot, SettingOverview (settingOf "10")]
          expect
            unwalkedWarned
            [ "11 N2_RELAY_TEST is a menu the walk does not open: not walked",
              "12 N2_SYSTEM_REBOOT is of type action, not a menu: not walked",
              "13 N2_LOGFREQ holds a value, not a menu: not walked; idm-web --show reads it",
              "no menu 99 in the settings tree at this user level: not walked"
            ]
      ),
      ( "the webapi fixture is the capture of the walk of the fake backend, an entry per line, and a walk of a part names its menus",
        do
          expect (A.eitherDecode (Walk.webapiCapture [] walked) :: Either String A.Value) (A.eitherDecode webapi)
          expect (length (BL.lines (Walk.webapiCapture [] walked))) (length (capturedRecords walked) + 2)
          expect (take 2 (lines (BL.unpack (Walk.webapiCapture [settingOf "10"] menuWalked)))) ["{\"software\":\"T_NAV10_20.24-2608-g0c686ed41\",\"below\":[\"10\"],\"entries\":[", "{\"request\":{\"command\":\"overview\",\"controller\":\"status\"},\"captured\":\"2026-12-16T09:30:00.250+01:00\",\"answered\":\"2026-12-16T09:30:00.250+01:00\",\"responses\":[{\"status\":{\"jsonVersion\":11,\"timestamp\":1797409800000,\"userlevel\":0}}]},"]
      ),
      ( "graphs date the last restart where N2_LOG_HISTORY answers, at installer level, and not where it is refused, at customer level, or gets no reply",
        do
          expect (Walk.restartDating (capturedRecords graphedInstaller)) Walk.RestartDated
          expect (Walk.restartDating (capturedRecords graphed)) Walk.LogRefused
          expect (Walk.restartDating (capturedRecords walked)) Walk.LogRefused
          expect (Walk.restartDating (capturedRecords graphedUnreplied)) Walk.LogMissing
          expect (Walk.restartDating (filter ((/= SettingDetail n2LogHistory) . Walk.entryQuery) (capturedRecords graphedInstaller))) Walk.LogMissing
          expect (Walk.restartDating (take 2 (capturedRecords graphedInstaller))) Walk.NoGraphHistory
      ),
      ( "graphs are read after the overview and the channels, each graph given over each span, toSecs where given, and then the log",
        expect
          (asked graphed)
          [GraphOverview, GraphTraverse, GraphDetail (GraphId 102) (spanOf 7200 0 Nothing), GraphDetail (GraphId 102) (spanOf 86400 0 (Just 79200)), SettingDetail n2LogHistory]
      ),
      ( "a walk SIGTERM stops keeps what it walked, names the request in flight, and ignores the signals from then on",
        stopped
      )
    ]

-- | How a capture goes on past a failed request, and when it gives up, on
-- a scripted trying and a clock only its pauses advance.
tenacityChecks :: IO [Check]
tenacityChecks = do
  let quick = Tenacity {giveUpAfter = 30, pauseAfterFailure = 10}
  neverSent <- scripted quick (repeat (NotSent (NoSessionHeld Nothing))) ["q", "p"]
  notSent <- scripted quick (Replied 1 "r" : repeat (NotSent (NoSessionHeld Nothing))) ["p", "q"]
  afterNoReply <- scripted quick [NoReply 1 "p unreplied" "no answer", NotSent (NoSessionHeld Nothing), Replied 1 "r"] ["p", "q"]
  retried <- scripted quick [Replied 1 "r", NotSent (NoSessionHeld Nothing), Replied 1 "s"] ["p", "q"]
  noReply <- scripted quick [NoReply 1 "q unreplied" "no answer", Replied 1 "r"] ["q", "p"]
  fatal <- scripted quick [Replied 1 "r", Fatal (OpeningRefused "PIN refused"), Replied 1 "never"] ["q", "p", "o"]
  silence <- scripted quick ([Replied 1 "r", NotSent (SessionHadEnded "a"), NotSent (SessionHadEnded "b"), Replied 1 "s"] <> repeat (NotSent (SessionHadEnded "c"))) ["q", "p", "o"]
  changed <- scripted quick [Replied 1 "r", Replied 2 "other"] ["q", "p"]
  threw <- do
    (clock, _) <- fakeWaitClock
    c <- capture quick clock (\q -> pure (Replied (1 :: Int) q)) (\ask -> ask "q" >> ioError (userError "body"))
    pure (c :: Captured String Int String String String)
  pure
    [ ( "a capture gives up once nothing has replied for giveUpAfter, and pauses after a failure until then",
        do
          expect (afterFailure quick 29) PauseAndGoOn
          expect (afterFailure quick 30) GiveUpNow
          expect (afterFailure quick 31) GiveUpNow
      ),
      ( "a capture whose first request does not go out stops at once, without a pause: a host down from the start is not waited for",
        do
          let (tries, pauses, c) = neverSent
          expect tries ["q"]
          expect pauses []
          expect (capturedRecords c) []
          expect (capturedSession c) Nothing
          expect (capturedIncomplete c) (Just (Incomplete (Just "q") (NeverSent (NoSessionHeld Nothing))))
      ),
      ( "after a request went out, one that did not go out is asked again after each pause, until nothing has replied for giveUpAfter",
        do
          let (tries, pauses, c) = notSent
          expect tries ["p", "q", "q", "q", "q"]
          expect pauses [10, 10, 10]
          expect (capturedRecords c) ["r"]
          expect (capturedSession c) (Just 1)
          expect (capturedIncomplete c) (Just (Incomplete (Just "q") (GaveUp 30 (FailedUnsent (NoSessionHeld Nothing)))))
      ),
      ( "a first request that got no reply went out, so one after it that did not go out is asked again",
        do
          let (tries, pauses, c) = afterNoReply
          expect tries ["p", "q", "q"]
          expect pauses [10, 10]
          expect (capturedRecords c) ["p unreplied", "r"]
          expect (capturedIncomplete c) Nothing
      ),
      ( "a request that did not go out and is then replied to is recorded once",
        do
          let (tries, pauses, c) = retried
          expect tries ["p", "q", "q"]
          expect pauses [10]
          expect (capturedRecords c) ["r", "s"]
          expect (capturedSession c) (Just 1)
          expect (capturedIncomplete c) Nothing
      ),
      ( "a request that got no reply is recorded, counted and not sent again, and the capture pauses and goes on",
        do
          let (tries, pauses, c) = noReply
          expect tries ["q", "p"]
          expect pauses [10]
          expect (capturedRecords c) ["q unreplied", "r"]
          expect (capturedUnreplied c) 1
          expect (capturedIncomplete c) Nothing
      ),
      ( "a capture the controller refuses outright stops at once, without a pause",
        do
          let (tries, pauses, c) = fatal
          expect tries ["q", "p"]
          expect pauses []
          expect (capturedRecords c) ["r"]
          expect (capturedIncomplete c) (Just (Incomplete (Just "p") (Fatally (OpeningRefused "PIN refused"))))
      ),
      ( "a reply starts the time to give up anew",
        do
          let (tries, pauses, c) = silence
          expect tries (["q", "p", "p", "p"] <> replicate 4 "o")
          expect pauses (replicate 5 10)
          expect (capturedRecords c) ["r", "s"]
          expect (capturedIncomplete c) (Just (Incomplete (Just "o") (GaveUp 30 (FailedUnsent (SessionHadEnded "c")))))
      ),
      ( "a capture stops where a session runs other software than its first, and keeps nothing of the other",
        do
          let (_, _, c) = changed
          expect (capturedRecords c) ["r"]
          expect (capturedSession c) (Just 1)
          expect (capturedIncomplete c) (Just (Incomplete (Just "p") (SessionChanged 1 2)))
      ),
      ( "a capture its body ends with an exception keeps what it captured, and names no request between two",
        do
          expect (capturedRecords threw) ["q"]
          expect (capturedIncomplete threw) (Just (Incomplete Nothing (Threw "user error (body)")))
      )
    ]
  where
    -- the requests the body asks in turn, each tried as the script's next
    -- try says: what was tried, the pauses, and what was captured
    scripted :: Tenacity -> [Try Int String String String] -> [String] -> IO ([String], [NominalDiffTime], Captured String Int String String String)
    scripted t script asks = do
      left <- newIORef script
      tried <- newIORef []
      (clock, slept) <- fakeWaitClock
      let trying q = do
            modifyIORef' tried (q :)
            atomicModifyIORef' left (\case x : xs -> (xs, x); [] -> ([], Fatal ReadRefused))
      c <- capture t clock trying (\ask -> mapM_ ask asks)
      (,,) <$> (reverse <$> readIORef tried) <*> slept <*> pure c

-- | How a capture's failures come about, and how they read where a capture
-- records them and a person reads them.
failureChecks :: [Check]
failureChecks =
  [ ( "a request the link found no session for is not sent, with the first failure to open, unless an opening failed so as to refuse the capture",
      do
        let unopened = [SessionNotOpened "down", SessionNotOpened "pin", SessionNotOpened "later"] :: [LinkEventOn Int String ()]
            skippedBy refuses events = skipped refuses events ML.NoSession :: Try Int String String ()
        expect (skippedBy (const False) unopened) (NotSent (NoSessionHeld (Just "down")))
        expect (skippedBy (== "pin") unopened) (Fatal (OpeningRefused "pin"))
        expect (skippedBy (const True) []) (NotSent (NoSessionHeld Nothing))
    ),
    ( "a read the link refuses stops a capture as a case of its own, on either channel",
      do
        expect (skipped (const True) ([] :: [LinkEventOn Int String ()]) (ML.NotWritableOn 1) :: Try Int String String ()) (Fatal ReadRefused)
        that "a scan's read the link refuses is fatal" (case sampleTry (ML.Reply [] (Left (ML.NotWritableOn (1 :: Int)))) of Fatal ReadRefused -> True; _ -> False)
    ),
    ( "a scan's and a widths probe's cause reads as a Modbus failure",
      do
        let says = causeText modbusTexts
        expect (says (NeverSent (NoSessionHeld Nothing))) "nothing went out: no session"
        expect (says (NeverSent (NoSessionHeld (Just (VersionReadEnded NoAnswer))))) "nothing went out: no session: the connection ended while the software was read: no answer in time"
        expect (says (GaveUp 30 (FailedUnsent (SessionHadEnded ConnectionClosed)))) "nothing replied for 30 s, the last failure: not sent, the connection had ended: connection closed"
        expect (says (GaveUp 300 (FailedUnreplied NoAnswer))) "nothing replied for 300 s, the last failure: no answer in time"
        expect (says (Fatally ReadRefused)) "the link refused a read"
    ),
    ( "a walk's cause, and a walk's entry that got no reply, read as a web failure",
      do
        let says = causeText Walk.webTexts
            unreplied = Walk.Entry StatusOverview (zoned "2026-12-16T09:30:00.250+01:00") (Walk.NoResponse (Web.Ended Web.NoAnswer))
            walked = Captured Nothing [unreplied] 1 (Just (Incomplete Nothing (Fatally ReadRefused))) :: Walk.Walked Web.SessionView
        expect (says (Fatally (OpeningRefused (Web.NotAuthorized Nothing)))) "the PIN was refused"
        expect (says (NeverSent (NoSessionHeld (Just (Web.Ended (Web.Lost "refused")))))) "nothing went out: no session: refused"
        expect (says (GaveUp 300 (FailedUnsent (SessionHadEnded (Web.Unsent Web.NoAnswer))))) "nothing replied for 300 s, the last failure: not sent, the session had ended: no answer in time"
        expect (says (GaveUp 300 (FailedUnreplied (Web.Ended Web.NoAnswer)))) "nothing replied for 300 s, the last failure: no answer in time"
        expect
          (lines (BL.unpack (Walk.webapiCapture [] walked)))
          [ "{\"software\":null,\"entries\":[",
            "{\"request\":{\"command\":\"overview\",\"controller\":\"status\"},\"captured\":\"2026-12-16T09:30:00.250+01:00\",\"error\":\"no answer in time\",\"responses\":[]}",
            "],\"incomplete\":{\"request\":null,\"error\":\"the link refused a read\"}}"
          ]
    )
  ]

-- | A walk the process's own SIGTERM stops at its second request; the
-- handlers are the defaults again afterwards.
sigtermWalk :: IO Check.Outcome
sigtermWalk = flip finally restore $ do
  myThreadId >>= interruptOnSignals (const (pure ()))
  count <- newIORef (0 :: Int)
  let asking q = do
        n <- atomicModifyIORef' count (\k -> (k + 1, k + 1))
        when (n == 2) (raiseSignal sigTERM >> threadDelay 2000000)
        pure (fakeStep q)
  (clock, _) <- fakeWaitClock
  walked <- timeout 3000000 (capture defaultTenacity clock asking (Walk.walk [] (const (pure ()))))
  after <- installHandler sigTERM Default Nothing
  pure $ case walked of
    Nothing -> Left "the walk was not interrupted"
    Just w -> do
      expect (map Walk.entryQuery (capturedRecords w)) [SettingDetail n2SystemInfo]
      expect (capturedIncomplete w) (Just (Incomplete (Just StatusOverview) (Interrupted (Interruption sigTERM))))
      expect (causeText Walk.webTexts (Interrupted (Interruption sigTERM))) "interrupted by SIGTERM"
      that "SIGTERM is not ignored after the walk" (case after of Ignore -> True; _ -> False)
  where
    restore = mapM_ (\signal -> installHandler signal Default Nothing) [sigINT, sigTERM, sigHUP]

-- | The answer of the fake backend, on the software the table describes,
-- at one time, to the millisecond, as the capture prints it.
fakeStep :: Query -> Try Web.SessionView Web.Failure Web.Failure Walk.Entry
fakeStep q = Replied (Web.SessionView (Right fakeVersion)) (Walk.Entry q t (Walk.Responses t [fakeAnswer q]))
  where
    t = zoned "2026-12-16T09:30:00.250+01:00"
    fakeVersion = case webVersion (T.pack "T_NAV10_20.24-2608-g0c686ed41") of
      Just v -> v
      Nothing -> error "the version does not read"

-- | The fake backend at installer level, where the log answers.
fakeInstallerStep :: Query -> Try Web.SessionView Web.Failure Web.Failure Walk.Entry
fakeInstallerStep q
  | q == SettingDetail n2LogHistory = case fakeStep q of
      Replied v (Walk.Entry _ t (Walk.Responses at _)) -> Replied v (Walk.Entry q t (Walk.Responses at [json "{\"settingDetail\":{\"id\":\"4831\",\"name\":\"N2_LOG_HISTORY\",\"type\":\"info\",\"value\":\"<table></table>\"}}"]))
      other -> other
  | otherwise = fakeStep q

-- | The fake backend, where the log gets no reply.
fakeUnrepliedLog :: Query -> Try Web.SessionView Web.Failure Web.Failure Walk.Entry
fakeUnrepliedLog q
  | q == SettingDetail n2LogHistory = case fakeStep q of
      Replied v (Walk.Entry _ t _) -> NoReply v (Walk.Entry q t (Walk.NoResponse noAnswer)) noAnswer
      other -> other
  | otherwise = fakeStep q
  where
    noAnswer = Web.Ended Web.NoAnswer

-- | The fake backend's answer to a query, at customer level: a system with
-- circuits A, C and X, two graphs, the log refused, and a settings tree of a
-- menu, a closed menu, a control and a value at its root, and in the menu
-- the register page, a page refused, and a value of the parameter list.
fakeAnswer :: Query -> A.Value
fakeAnswer q = case q of
  SettingDetail (SettingId i) -> case T.unpack i of
    "4754" -> detail "4754" "N2_SYSTEM_INFO" "\"type\":\"info\",\"value\":\"<table><tr><td>Software Version</td><td>T_NAV10_20.24-2608-g0c686ed41</td></tr></table>\""
    "13" -> detail "13" "N2_LOGFREQ" "\"type\":\"iparam\",\"value\":15"
    "20" -> detail "20" "N2_GLTMON" "\"type\":\"info\",\"value\":\"<table><tr><td>1000</td><td>Au\\u00dfentemperatur (\\u00b0C)</td><td>R</td><td>4.5</td></tr><tr><td>500</td><td>myiDM</td><td>R</td><td><redacted></td></tr></table>\""
    "21" -> json "{\"setting\":{\"note\":{\"text\":\"setting item [21] is not accessible!\"}}}"
    "4831" -> json "{\"setting\":{\"note\":{\"text\":\"setting item [4831] is not accessible!\"}}}"
    "22" -> detail "22" "N2_HEATING_LIMIT" "\"param\":\"FW030\",\"type\":\"float\",\"value\":1.5"
    other -> error ("not in the fake's tree: " <> other)
  SettingOverview (SettingId i) -> case T.unpack i of
    "-1" -> menu "-1" [("10", "N2_MENU", "sub"), ("11", "N2_RELAY_TEST", "sub"), ("12", "N2_SYSTEM_REBOOT", "action"), ("13", "N2_LOGFREQ", "iparam")]
    "10" -> menu "10" [("20", "N2_GLTMON", "info"), ("21", "N2_SERVICE_INFO", "info"), ("22", "N2_HEATING_LIMIT", "hparam")]
    other -> error ("not a menu of the fake's tree: " <> other)
  StatusOverview -> json "{\"status\":{\"jsonVersion\":11,\"timestamp\":1797409800000,\"userlevel\":0}}"
  SystemOverview -> json "{\"system\":{\"heatingcircuit\":[{\"id\":\"A\"},{\"id\":\"C\"},{\"id\":\"X\"}]}}"
  HeatingCircuitDetail c -> json ("{\"heatingcircuitDetail\":{\"id\":\"" <> T.unpack (circuitLetter c) <> "\"}}")
  StatisticDetail (StatisticType n) -> json ("{\"statisticDetail\":{\"type\":" <> show n <> "}}")
  GraphOverview -> json "{\"graph\":{\"graphs\":[{\"id\":100,\"name\":\"WW\"},{\"id\":1,\"name\":\"System\"}]}}"
  GraphDetail (GraphId g) (Span from stepSecs to) ->
    json $
      "{\"graphDetail\":{\"channels\":[{\"id\":1}],\"graphs\":[{\"id\":1,\"name\":\"System\"},{\"id\":100,\"name\":\"WW\"},{\"id\":102,\"name\":\"PV\"}],\"name\":\""
        <> (case g of 1 -> "System"; 100 -> "WW"; _ -> "PV")
        <> "\",\"navigation\":{\"from\":0,\"step\":"
        <> show (wholeSeconds stepSecs)
        <> ",\"to\":"
        <> show (wholeSeconds from - maybe 0 wholeSeconds to)
        <> "}}}"
  _ -> A.object [(answerKey q, A.object [])]
  where
    detail i name rest = json ("{\"settingDetail\":{\"id\":\"" <> i <> "\",\"name\":\"" <> name <> "\"," <> rest <> "}}")
    menu i entries =
      json $
        "{\"setting\":{\"id\":\""
          <> i
          <> "\",\"items\":["
          <> intercalate "," ["{\"id\":\"" <> j <> "\",\"name\":\"" <> n <> "\",\"type\":\"" <> k <> "\"}" | (j, n, k) <- entries]
          <> "]}}"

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
  [ WidthRead (ReadRequest (Address 1000) singleRegister) (Left (DeviceException IllegalDataAddress)),
    WidthRead (ReadRequest (Address 1000) registerPair) (Right (B.pack [0x00, 0x00, 0x41, 0x48])),
    WidthRead (ReadRequest (Address 1001) singleRegister) (Left (DeviceException IllegalDataAddress)),
    WidthRead (ReadRequest (Address 1074) singleRegister) (Right (B.pack [0x00, 0x2d])),
    WidthRead (ReadRequest (Address 1074) registerPair) (Left (DeviceException IllegalDataAddress)),
    WidthRead (ReadRequest (Address 1075) singleRegister) (Left (DeviceException IllegalDataAddress)),
    WidthRead (ReadRequest (Address 500) singleRegister) (Right (B.pack [0x12, 0x34])),
    WidthRead (ReadRequest (Address 500) registerPair) (Right (B.pack [0x12, 0x34, 0x56, 0x78])),
    WidthRead (ReadRequest (Address 501) singleRegister) (Left (Ended NoAnswer))
  ]

-- | The checks of the lines idm-drive writes: each event kind built from
-- literal values, against the line of @tools/fixtures/drive.jsonl@ that
-- @idm-runtable@ is tested on, where it has one.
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
      entry = Log.driveEntry (const version) (const CanWrite)
      event e = either (Left . ("a watch line, not an entry: " <>) . rendered . watchLine) Right (entry e)
      writeOf c o = event (Wrote c o)
      phase0 = Phase (Constant 2.0) Nothing (Just 0.0) Nothing (Ends AtStart)
      phase1 = Phase (Export 2.0 (boundsOf (Just (-0.1)) (Just 0.1))) Nothing Nothing Nothing AtStop
      readOf = Asked (register 74) (ML.SentAt (zoned (t' "00:01.000")) 0) (Just (FakeSession 1, sampleOf tableView (register 74) (Right (B.pack [0, 0, 0xbf, 0]))))
      -- the line of an event at a time, its fields given as the JSON they are
      -- written as
      line' t name fields = "{\"time\": \"" <> t <> "\", \"event\": \"" <> name <> "\"" <> concatMap (\(k, v) -> ", \"" <> k <> "\": " <> v) fields <> "}"
      renderedAt t = rendered . Log.eventLine (zoned t)
      t0 = t' "00:00.000"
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
            (either (Left . rendered . watchLine) (Right . renderedAt (t' "00:00.100")) (Log.driveEntry (const version) (const CannotWrite) (RoundEvent (LinkDid (SessionOpened (FakeSession 1))))))
            (Right (line' (t' "00:00.100") "session" [("software", "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"), ("writable", "false")]))
      ),
      ( "a session line's writable reads as whether the drive may write on the session",
        mapM_
          ( \(spelled, expected) ->
              inCase spelled $ do
                v <- A.eitherDecode (BL.pack (line' t0 "session" [("software", "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"), ("writable", spelled)]))
                l <- parseEither Log.parseDriveLine v
                case l of
                  Log.DriveEvent _ (Log.SessionLine _ w) -> expect w expected
                  other -> Left ("not a session line: " <> show other)
          )
          [("true", CanWrite), ("false", CannotWrite)]
      ),
      ( "idm-drive writes a read as the watch line, and it is the fixture's",
        either
          (\l -> that ("not in the fixture: " <> rendered (watchLine l)) (rendered (watchLine l) `elem` fixture))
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
      ( "idm-drive's write lines of the outcomes the fixture lacks have its fields, and the outcomes idm-runtable reads",
        do
          expect
            (fmap (renderedAt (t' "00:00.000")) (writeOf (surplusOf 1) (Sent Unconfirmed)))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"unconfirmed\""), ("detail", "null")]))
          expect
            (fmap (renderedAt (t' "00:00.000")) (writeOf (surplusOf (1 / 0)) (Refused (NotFinite (1 / 0)))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "null"), ("outcome", "\"refused\""), ("detail", "\"NotFinite Infinity\"")]))
          expect
            (fmap (renderedAt (t' "00:00.000")) (writeOf (surplusOf 1) (Failed (Unsent ConnectionClosed))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"failed\""), ("detail", "\"Unsent ConnectionClosed; nothing was sent\"")]))
      ),
      ( "idm-drive's skip lines name the target and why",
        do
          expect (renderedAt t0 <$> event (Skipped (surplusOf 1) NoSession)) (Right (line' t0 "skip" [("address", "74"), ("why", "\"no-session\"")]))
          expect (renderedAt t0 <$> event (Skipped (limitOf 1) (NotWritableOn (FakeSession 1)))) (Right (line' t0 "skip" [("address", "4108"), ("why", "\"not-writable\"")]))
      ),
      ( "idm-drive's unstepped line of an outage is the fixture's, and one of an unknown mark has its field",
        do
          event (Drive.Unstepped InOutage) >>= exactly (t' "01:01.450")
          expect (renderedAt t0 <$> event (Drive.Unstepped OutageUnknown)) (Right (line' t0 "unstepped" [("outage", "\"unknown\"")]))
      ),
      ( "idm-drive's steer line of a refusal is the fixture's, and one of an acceptance, of an ending drive or of phases that would end on arrival has its fields",
        do
          case parseSteer (seconds 10) (T.pack unended) of
            Right ps -> Left ("parsed as " <> show ps)
            Left why -> exactly (t' "00:35.000") (Log.steerEntry (T.pack unended) (Left why))
          expect
            (renderedAt t0 (Log.steerEntry (T.pack "phase = [{surplus = 1.0, until = \"stop\"}]\n") (Right Accepted)))
            (line' t0 "steer" [("text", "\"phase = [{surplus = 1.0, until = \\\"stop\\\"}]\\n\""), ("outcome", "\"accepted\""), ("detail", "null")])
          expect
            (renderedAt t0 (Log.steerEntry (T.pack unended) (Right Ending)))
            (line' t0 "steer" [("text", "\"phase = [{surplus = 1.0}]\\n\""), ("outcome", "\"refused\""), ("detail", "\"the drive is ending\"")])
          expect
            (renderedAt t0 (Log.steerEntry (T.pack unended) (Right (EndsOnArrival AtStart))))
            (line' t0 "steer" [("text", "\"phase = [{surplus = 1.0}]\\n\""), ("outcome", "\"refused\""), ("detail", "\"the compressor has started, so until = \\\"start\\\" ends the last phase in the round that begins it, and the schedule with it, which writes the finals\"")])
          expect
            (fmap parsed (lines (rendered (Log.eventLine (zoned (t' "00:00.000")) (Log.beginEntry 4242 "s.toml" Nothing (T.pack ""))))))
            [parsed "{\"time\": \"2026-11-10T12:00:00.000+01:00\", \"event\": \"begin\", \"pid\": 4242, \"schedule\": \"s.toml\", \"control\": null, \"text\": \"\"}"]
      ),
      ( "idm-drive's signal, final and end lines are the fixture's, and an end names a signal or an error",
        do
          exactly (t' "01:11.450") (Log.signalEntry "SIGTERM")
          event Drive.Finals >>= exactly (t' "01:11.500")
          exactly (t' "01:11.900") (Log.endEntry (Finished Stopped))
          expect (renderedAt t0 (Log.endEntry (Finished ScheduleDone))) (line' t0 "end" [("why", "\"schedule\""), ("detail", "null")])
          expect (renderedAt t0 (Log.endEntry (Drive.Interrupted (toException (Interruption 15))))) (line' t0 "end" [("why", "\"signal\""), ("detail", "null")])
          expect (renderedAt t0 (Log.endEntry (Drive.Interrupted (toException (userError "step"))))) (line' t0 "end" [("why", "\"error\""), ("detail", "\"user error (step)\"")])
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
