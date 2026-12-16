{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  WebProtocol
-- Description :  Checks of the web protocol's vocabulary, and of a web session against fake backends
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module WebProtocol (webProtocolChecks) where

import Check (Check, expect, inCase, that, timedOut)
import Control.Concurrent (forkIO, killThread, newEmptyMVar, putMVar, takeMVar, threadDelay, throwTo)
import Control.Exception (SomeException, bracket, finally, fromException, try)
import Control.Monad (forever, void, when)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (parseMaybe)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.List (group, intercalate, nub, sort)
import Data.Maybe (fromMaybe, isJust)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (LocalTime (..), TimeOfDay (..), defaultTimeLocale, fromGregorian, parseTimeOrError)
import IDM.Modbus.TCP.Internal (Host (..), Port (..))
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Duration (monotonicNow, timeoutAfter)
import IDM.Navigator.Named (NoticeCode (..))
import IDM.Navigator.Register
import IDM.Navigator.Web
import IDM.Navigator.Web.Clock
import IDM.Navigator.Web.Level (InstallerCode (..), codeRequest, installerCode, leaveRequest)
import qualified IDM.Navigator.Web.Session as Web
import qualified Network.Socket as N
import qualified Network.WebSockets as WS
import Support (Signalled (..), json, spanOf)
import System.Timeout (timeout)

-- | The checks of the protocol's vocabulary and of a web session.
webProtocolChecks :: IO [Check]
webProtocolChecks = (protocolChecks <>) <$> webChecks

-- | The checks of the protocol's vocabulary, which need no session.
protocolChecks :: [Check]
protocolChecks =
  [ ( "the clock is saved as the web interface's date picker sends it, the local time with a literal Z",
      expect
        (clockRequest (localAt "2026-12-10 12:54:41"))
        (json "{\"controller\":\"setting\",\"command\":\"save\",\"data\":{\"settingId\":\"4537\",\"value\":\"2026-12-10T12:54:41.000Z\"}}")
    ),
    ( "the code is saved into N2_CODE_ENTRY_EXPERT as a number",
      expect
        (codeRequest (InstallerCode 1294))
        (json "{\"controller\":\"setting\",\"command\":\"save\",\"data\":{\"settingId\":\"12503\",\"value\":1294}}")
    ),
    ( "a notice is acknowledged by its code, with remindMeLater set for quitType 2 only",
      do
        expect
          (leaveRequest (Notification (NotificationCode (T.pack "20005")) userLevelNotice RemindMeLater))
          (json "{\"controller\":\"notification\",\"command\":\"save\",\"data\":{\"code\":\"20005\",\"remindMeLater\":true}}")
        expect
          (leaveRequest (Notification (NotificationCode (T.pack "20005")) userLevelNotice (OtherQuitType 4)))
          (json "{\"controller\":\"notification\",\"command\":\"save\",\"data\":{\"code\":\"20005\",\"remindMeLater\":false}}")
        expect
          (fmap (map notificationQuitType) (notifications (json "{\"current\":[{\"code\":\"1\",\"quitType\":4,\"textEnum\":\"X\"}]}")))
          (Just [OtherQuitType 4])
    ),
    ( "a status read bounds the offset between its second less the answer's time and the next second less the request's",
      expect
        (offsetOf (clockRead "2026-12-10 12:00:45" "2026-12-10 12:00:00.2" "2026-12-10 12:00:00.4"))
        (Offset 44.6 45.8)
    ),
    ( "the clock is written where the offset is surely past the threshold and within the bound, or forced",
      do
        expect (judged Judged (Offset 44.6 45.8)) Nothing
        expect (judged Judged (Offset (-6.2) (-5.2))) Nothing
        expect (judged Judged (Offset 4.5 5.5)) (Just (ClockWithin (Offset 4.5 5.5)))
        expect (judged Judged (Offset (-5.5) (-4.5))) (Just (ClockWithin (Offset (-5.5) (-4.5))))
        expect (judged Judged (Offset 2099.5 2100.5)) (Just (ClockBeyond (Offset 2099.5 2100.5)))
        expect (judged Judged (Offset (-3601) (-3600))) (Just (ClockBeyond (Offset (-3601) (-3600))))
        expect (judged Forced (Offset 3600 3601)) Nothing
        expect (judged Forced (Offset 0 1)) Nothing
    ),
    ( "a write of the clock waits where the two clocks stand in different hours, or either nears the next, until the one behind turns it",
      let wait ctrl host = hourWait 10.5 (clockRead ctrl host host)
       in do
            -- the write lands up to 6.5 s after the read, and a code may
            -- take the 10.5 s an entry keeps after that
            expect (clockMargin Web.defaultPace) 17
            expect (wait "2026-12-10 10:30:45" "2026-12-10 10:30:00") Nothing
            expect (wait "2026-12-10 10:59:30" "2026-12-10 10:59:45") Nothing
            inCase "the controller ahead, near the hour" $ expect (wait "2026-12-10 10:59:55" "2026-12-10 10:59:10") (Just 50)
            inCase "the controller past the hour" $ expect (wait "2026-12-10 11:00:20" "2026-12-10 10:59:40") (Just 20)
            inCase "the host near the hour" $ expect (wait "2026-12-10 10:59:30" "2026-12-10 10:59:52") (Just 30)
            inCase "the host past the hour, at midnight" $ expect (wait "2026-12-10 23:59:30" "2026-12-11 00:00:10") (Just 30)
            inCase "past the bound, only near the hour" $ do
              expect (wait "2026-12-10 11:30:00" "2026-12-10 10:30:00") Nothing
              expect (wait "2026-12-10 11:59:55" "2026-12-10 10:59:30") (Just 5)
    ),
    ( "a setting is asked for by its id as a string",
      do
        expect
          (queryJSON (SettingDetail (SettingId (T.pack "4768"))))
          (json "{\"controller\":\"setting\",\"command\":\"detail\",\"data\":{\"settingId\":\"4768\"}}")
        expect (queryJSON StatusOverview) (json "{\"controller\":\"status\",\"command\":\"overview\"}")
    ),
    ( "an answer is found under its key",
      do
        expect (replyTo (SettingDetail settingsRoot) (json "{\"settingDetail\":{\"id\":\"-1\"}}")) (Just (Answered (json "{\"id\":\"-1\"}")))
        expect (replyTo (SettingDetail settingsRoot) (json "{\"setting\":{\"id\":\"-1\"}}")) Nothing
        expect (replyTo StatusOverview (json "{\"status\":{}}")) (Just (Answered (json "{}")))
    ),
    ( "a refusal replies to the setting it names, a detail or an overview",
      let refusal n =
            json $
              "{\"setting\":{\"note\":{\"text\":\"setting item ["
                <> n
                <> "] is not accessible!\",\"type\":\"danger\"},\"redirect\":{\"command\":\"overview\",\"controller\":\"setting\",\"data\":{\"settingId\":\"10508\"}}}}"
          glt = SettingId (T.pack "12763")
       in do
            expect (replyTo (SettingDetail glt) (refusal "12763")) (Just (Inaccessible glt))
            expect (replyTo (SettingOverview glt) (refusal "12763")) (Just (Inaccessible glt))
            expect (replyTo (SettingDetail glt) (refusal "10564")) Nothing
            expect (replyTo StatusOverview (refusal "12763")) Nothing
    ),
    ( "a graph's answer is its own only if it names the graph and the span",
      let detail name from to =
            json $
              "{\"graphDetail\":{\"name\":\""
                <> name
                <> "\",\"graphs\":[{\"id\":1,\"name\":\"System\"},{\"id\":100,\"name\":\"WW\"}],\"navigation\":{\"from\":"
                <> show (from :: Int)
                <> ",\"to\":"
                <> show (to :: Int)
                <> ",\"step\":0}}}"
          asked = GraphDetail (GraphId 1) (spanOf 108000 0 Nothing)
       in do
            that "the graph's own answer is no reply" (replyTo asked (detail "System" 844063227 844171227) /= Nothing)
            expect (replyTo asked (detail "WW" 844063227 844171227)) Nothing
            expect (replyTo asked (detail "System" 843480027 844171227)) Nothing
    ),
    ( "a graph's answer is taken on its span where its list does not name it, and by id where it names it twice",
      -- the shape of graph 2 at customer level, which answers as Kältewerte,
      -- a name its own list leaves out
      let detail name graphs to =
            json $
              "{\"graphDetail\":{\"channels\":[],\"graphs\":["
                <> intercalate "," ["{\"id\":" <> show (i :: Int) <> ",\"name\":\"" <> n <> "\",\"userLevel\":0}" | (i, n) <- graphs]
                <> "],\"name\":\""
                <> name
                <> "\",\"navigation\":{\"from\":847658257,\"step\":0,\"to\":"
                <> show (to :: Int)
                <> "},\"userLevel\":2}}"
          listed = [(1, "System"), (100, "Warmwasser"), (106, "Temperatures (Installer)"), (107, "Pressures and actuators (Installer)")]
          kaeltewerte = "K\\u00e4ltewerte"
          hour g = GraphDetail (GraphId g) (spanOf 3600 0 Nothing)
       in do
            that "graph 2 answers as a name its list leaves out" (replyTo (hour 2) (detail kaeltewerte listed 847661857) /= Nothing)
            expect (replyTo (hour 2) (detail kaeltewerte listed 847665457)) Nothing
            expect (replyTo (hour 2) (detail "System" listed 847661857)) Nothing
            that "either of two graphs of one name" (all (\g -> replyTo (hour g) (detail "PV" [(1, "System"), (100, "PV"), (101, "PV")] 847661857) /= Nothing) [100, 101])
            expect (replyTo (hour 1) (detail "PV" [(1, "System"), (100, "PV"), (101, "PV")] 847661857)) Nothing
    ),
    ( "a circuit's page and a statistic are their own only if they name the circuit and the type, and a graph over a span with toSecs by its length",
      do
        let graph to = json ("{\"graphDetail\":{\"graphs\":[{\"id\":102,\"name\":\"PV\"}],\"name\":\"PV\",\"navigation\":{\"from\":847478207,\"step\":0,\"to\":" <> show (to :: Int) <> "}}}")
            ended = GraphDetail (GraphId 102) (spanOf 86400 0 (Just 79200))
        that "circuit C's page is no reply" (replyTo (HeatingCircuitDetail CircuitC) (json "{\"heatingcircuitDetail\":{\"id\":\"C\"}}") /= Nothing)
        expect (replyTo (HeatingCircuitDetail CircuitA) (json "{\"heatingcircuitDetail\":{\"id\":\"C\"}}")) Nothing
        that "statistic 6 is no reply" (replyTo (StatisticDetail (StatisticType 6)) (json "{\"statisticDetail\":{\"type\":6}}") /= Nothing)
        expect (replyTo (StatisticDetail (StatisticType 0)) (json "{\"statisticDetail\":{\"type\":6}}")) Nothing
        that "the span's own length is no reply" (replyTo ended (graph 847485407) /= Nothing)
        expect (replyTo ended (graph 847564607)) Nothing
    ),
    ( "the walk's pages are asked as the web interface asks them, by the controller's dotted name",
      do
        expect (queryJSON (HeatingCircuitDetail CircuitA)) (json "{\"controller\":\"system.heatingcircuit\",\"command\":\"detail\",\"data\":{\"hcId\":\"A\"}}")
        expect (queryJSON PerformanceDetail) (json "{\"controller\":\"system.heatpump.performance\",\"command\":\"detail\"}")
        expect (queryJSON (StatisticDetail (StatisticType 6))) (json "{\"controller\":\"statistic\",\"command\":\"detail\",\"data\":{\"statisticType\":6,\"periodType\":0,\"statisticSubType\":null}}")
        expect (queryJSON (GraphDetail (GraphId 102) (spanOf 86400 0 (Just 79200)))) (json "{\"controller\":\"graph\",\"command\":\"detail\",\"data\":{\"id\":102,\"fromSecs\":86400,\"toSecs\":79200,\"stepSecs\":0}}")
    ),
    ( "every query reads back from the request it renders, and a request it does not render reads as none",
      do
        mapM_ (\q -> inCase (show q) (expect (parseMaybe parseQuery (queryJSON q)) (Just q))) everyQuery
        expect (parseMaybe parseQuery (json "{\"controller\":\"status\",\"command\":\"detail\"}")) Nothing
        expect (parseMaybe parseQuery (json "{\"controller\":\"setting\",\"command\":\"save\",\"data\":{\"settingId\":\"4537\"}}")) Nothing
        expect (parseMaybe parseQuery (json "{\"controller\":\"system.heatingcircuit\",\"command\":\"detail\",\"data\":{\"hcId\":\"X\"}}")) Nothing
        inCase "a field the query does not write" $
          expect (parseMaybe parseQuery (json "{\"controller\":\"setting\",\"command\":\"detail\",\"data\":{\"settingId\":\"4768\",\"extra\":1}}")) Nothing
        inCase "a statistic of another period" $
          expect (parseMaybe parseQuery (json "{\"controller\":\"statistic\",\"command\":\"detail\",\"data\":{\"statisticType\":6,\"periodType\":1,\"statisticSubType\":null}}")) Nothing
        inCase "a span that reaches back 0 s, or with a step or an end below 0" $
          mapM_
            (\d -> expect (parseMaybe parseQuery (json ("{\"controller\":\"graph\",\"command\":\"detail\",\"data\":{\"id\":102," <> d <> "}}"))) Nothing)
            ["\"fromSecs\":0,\"stepSecs\":0", "\"fromSecs\":3600,\"stepSecs\":-1", "\"fromSecs\":3600,\"toSecs\":-1,\"stepSecs\":0"]
    ),
    ( "a query's answer arrives under the controller's last dotted segment and the command, capitalized unless it is overview",
      expect
        (map (K.toString . answerKey) everyQuery)
        [ "status",
          "notification",
          "setting",
          "settingDetail",
          "graph",
          "graphTraverse",
          "graphDetail",
          "graphDetail",
          "system",
          "heatingcircuitDetail",
          "home",
          "homeDetail",
          "freshwaterDetail",
          "performanceDetail",
          "energyflow",
          "statistic",
          "statisticDetail",
          "weatherDetail"
        ]
    ),
    ( "a setting's answer is its own only if it names the setting",
      do
        expect (replyTo (SettingDetail (SettingId (T.pack "4768"))) (json "{\"settingDetail\":{\"id\":\"5888\"}}")) Nothing
        expect (replyTo (SettingOverview settingsRoot) (json "{\"setting\":{}}")) Nothing
    ),
    ( "the status carries the level and the controller's clock",
      -- the controller sends its wall clock as if it were UTC
      expect
        (fmap (\st -> (statusUserLevel st, show (statusClock st), statusProtocol st)) (status statusPayload))
        (Just (Installer, "2026-09-29 13:34:38", 11))
    ),
    ( "a status without a level is not read as one",
      expect (status (json "{\"jsonVersion\":11,\"timestamp\":1790688878000}")) Nothing
    ),
    ( "the code is spelled from the controller's clock",
      do
        -- the two examples of the house document, and the code of 2026-09-29 15:52
        expect (map (fmap (installerCode . statusClock) . status . clockedAt) [1700832180000, 1790697120000]) (map (Just . InstallerCode) [31314, 51699])
        -- a number, as the web interface sends it: 01294
        expect (installerCode . statusClock <$> status (clockedAt 1663150560000)) (Just (InstallerCode 1294))
    ),
    ( "the notice of an open level is found by its text",
      expect
        (notifications (json "{\"current\":[{\"code\":\"20005\",\"dateTime\":\"2026-09-29 13:34:19\",\"index\":0,\"level\":1,\"quitType\":2,\"textEnum\":\"N2_USERLEVELACTIVE\",\"textEnum2\":\"\"}]}"))
        (Just [Notification (NotificationCode (T.pack "20005")) userLevelNotice RemindMeLater])
    ),
    ( "an answer without a history withholds the display's log, which is not an empty one, and a logged notice gives its second text and its info where it has them",
      do
        let current = "\"current\":[]"
        expect (noticeLog (json ("{" <> current <> "}"))) (Just LogWithheld)
        expect (noticeLog (json ("{" <> current <> ",\"history\":[]}"))) (Just (Logged []))
        expect
          (noticeLog (json ("{" <> current <> ",\"history\":[{\"code\":20999,\"dateTime\":\"2026-12-15 01:52:40\",\"idx\":0,\"info\":\"20101\",\"textEnum\":\"N2_ERR_999\"},{\"code\":33,\"dateTime\":\"2026-12-08 12:05:52\",\"idx\":1,\"textEnum\":\"T31ERR_DEFROST_TEMP\",\"textEnum2\":\"T20ERR_DEFROST_TEMP_2\"}]}")))
          ( Just
              ( Logged
                  [ LoggedNotice (NoticeCode 20999) (T.pack "N2_ERR_999") Nothing (Just (T.pack "20101")) (LocalTime (fromGregorian 2026 12 15) (TimeOfDay 1 52 40)),
                    LoggedNotice (NoticeCode 33) (T.pack "T31ERR_DEFROST_TEMP") (Just (T.pack "T20ERR_DEFROST_TEMP_2")) Nothing (LocalTime (fromGregorian 2026 12 8) (TimeOfDay 12 5 52))
                  ]
              )
          )
        expect (noticeTimeText (LocalTime (fromGregorian 2026 12 8) (TimeOfDay 12 5 52))) (T.pack "2026-12-08 12:05:52")
    ),
    ( "the system overview names a PV request, and keeps the bit it does not name",
      -- the heat pump of the system overview during the PV run of 2026-11-09
      let hp = "\"heatpump\":{\"active\":true,\"info\":33,\"operationMode\":1,\"systemMode\":1}"
       in do
            expect (fmap (replyTo SystemOverview) [json ("{\"system\":{" <> hp <> "}}")]) [Just (Answered (json ("{" <> hp <> "}")))]
            expect (operation (json ("{" <> hp <> "}"))) (Just (Operation Heating [Unnamed 1, PV]))
    ),
    ( "a heat pump at rest sends no reason, and a circuit's request is lettered",
      do
        expect (operation (json "{\"heatpump\":{\"active\":false,\"operationMode\":0,\"systemMode\":1}}")) (Just (Operation Ready []))
        -- 2026-11-05 16:24
        expect (operation (json "{\"heatpump\":{\"active\":true,\"info\":513,\"operationMode\":1}}")) (Just (Operation Heating [Unnamed 1, CircuitRequest CircuitC]))
        expect
          (fmap (map reasonKey . operationReasons) (operation (json "{\"heatpump\":{\"info\":513,\"operationMode\":1}}")))
          (Just [Nothing, Just (T.pack "RD_REQ_HK_C")])
    ),
    ( "a bit names a reason by the mode, and none in a mode without a table",
      let reasons mode info = operationReasons <$> operation (json ("{\"heatpump\":{\"info\":" <> show (info :: Int) <> ",\"operationMode\":" <> show (mode :: Int) <> "}}"))
       in do
            expect (reasons 2 16) (Just [PV])
            expect (reasons 4 32) (Just [PV])
            expect (reasons 4 16) (Just [ExternalBus])
            expect (reasons 2 64) (Just [Unnamed 64])
            expect (reasons 8 32) (Just [Unnamed 32])
            expect (fmap operationMode (operation (json "{\"heatpump\":{\"operationMode\":3}}"))) (Just (OtherMode 3))
    ),
    ( "each mode names a bit once, each a single bit, by a key of its own",
      let modes = [Ready, Heating, Cooling, HotWater, Defrost]
          single b = b > 0 && (b :: Int) `elem` takeWhile (<= b) (iterate (* 2) 1)
          reasons = [r | m <- modes, (_, r) <- reasonBits m]
          keys = map reasonKey reasons
       in do
            mapM_
              ( \m ->
                  let bits = map fst (reasonBits m)
                   in inCase (show m) $ do
                        mapM_ (\b -> that (show b <> " is not a single bit") (single b)) bits
                        that "a bit is named twice" (unique bits)
                        that "a reason is named twice" (unique (map snd (reasonBits m)))
              )
              modes
            mapM_ (\r -> that (show r <> " has no key") (reasonKey r /= Nothing)) reasons
            expect (length (group (sort keys))) (length (group (sort (map show reasons))))
    ),
    ( "a setting carries the parameter identifier and the double as sent",
      expect
        (fmap (\st -> (settingParameter st, settingValue st)) (setting (json "{\"id\":\"6784\",\"name\":\"N2_HEATCURVE\",\"param\":\"HKA10\",\"type\":\"float\",\"value\":0.4000000059604645}")))
        (Just (Just (ParameterId (T.pack "HKA10")), SettingFloat 0.4000000059604645))
    ),
    ( "a choice is a number or, for the language, a key",
      do
        expect (fmap settingValue (setting (json "{\"id\":\"1\",\"name\":\"N2_X\",\"type\":\"chooselist\",\"value\":3}"))) (Just (SettingChoice (ChoiceIndex 3)))
        expect
          (fmap settingValue (setting (json "{\"id\":\"4530\",\"name\":\"N2_LANGUAGE\",\"type\":\"chooselist\",\"value\":\"de\"}")))
          (Just (SettingChoice (ChoiceKey (T.pack "de"))))
    ),
    ( "a setting of a type not known keeps the whole detail",
      case setting (json "{\"id\":\"4537\",\"name\":\"N2_SETDATETIME\",\"type\":\"setdt\",\"value\":\"2026-09-29 13:35:36\"}") of
        Just st | SettingOther kind (A.Object o) <- settingValue st -> do
          expect kind (T.pack "setdt")
          that "the detail has no value" (KM.member (K.fromString "value") o)
        other -> Left ("expected a setting of another type, with its detail\n      got " <> show (settingValue <$> other))
    ),
    ( "an info table reads a sensor per row",
      expect
        (infoRows sensorTable)
        [ InfoCells [T.pack "K1:"],
          InfoReading Nothing (T.pack "Überhitzung 1") (InfoNumber 20.7) (T.pack "K"),
          InfoReading (Just (T.pack "B86v")) (T.pack "Kondensationstemp. 1") (InfoNumber 22.8) (T.pack "°C"),
          InfoCells [T.pack ""]
        ]
    ),
    ( "what names the machine is redacted, and nothing else",
      expect
        (redact (json "{\"remoteSessionId\":\"x\",\"a\":{\"param\":\"SSYSLPIN\",\"value\":\"1234\"},\"b\":\"MAC 00:1A:2B:3C:4D:5E, m42@0a1b idm\",\"myidmInfo\":{\"k\":1},\"c\":\"B32 21.5\"}"))
        (json "{\"a\":{\"param\":\"SSYSLPIN\",\"value\":\"<redacted>\"},\"b\":\"MAC <redacted>, <redacted> idm\",\"myidmInfo\":\"<redacted>\",\"c\":\"B32 21.5\"}")
    ),
    ( "the mainboard's serial, redacted, still reads as a setting",
      expect
        (setting (redact (json "{\"id\":\"4866\",\"name\":\"N2_MAINBOARD_SERIAL_NUMBER\",\"param\":\"SSYSHSERIAL\",\"type\":\"chooselist\",\"value\":7654321,\"types\":[{\"idx\":1,\"key\":\"7654321\",\"name\":\"7654321\"}]}")))
        ( Just
            Setting
              { settingId = SettingId (T.pack "4866"),
                settingName = T.pack "N2_MAINBOARD_SERIAL_NUMBER",
                settingParameter = Just (ParameterId (T.pack "SSYSHSERIAL")),
                settingValue = SettingChoice (ChoiceKey (T.pack "<redacted>"))
              }
        )
    ),
    ( "redaction reaches keys, any depth, and hex in either case",
      expect
        (redact (json "{\"a\":{\"remoteSessionId\":\"x\",\"00-1a-2b-3c-4d-5e\":\"m42@0A1B\"},\"b\":[\"ff:ee:dd:cc:bb:aa\",\"12:34\"]}"))
        (json "{\"a\":{\"<redacted>\":\"<redacted>\"},\"b\":[\"<redacted>\",\"12:34\"]}")
    ),
    ( "the page of the GLT values loses the value of 500, and only that",
      let page v5000 v500 =
            json $
              "{\"value\":\"<table><tr><td>5000</td><td>a </td><td>RO</td><td align=\\\"center\\\">"
                <> v5000
                <> "</td><td></td></tr><tr><td>500</td><td>myiDM-ID </td><td>RO</td><td align=\\\"center\\\">"
                <> v500
                <> "</td><td align=\\\"right\\\"></td></tr></table>\"}"
       in expect (redact (page "123456.0" "123456.0")) (page "123456.0" "<redacted>")
    ),
    ( "an info cell decodes the entities the controller writes",
      expect
        (infoRows (T.pack "<tr><td>B5</td><td>Taupunktwächter&nbsp;Heizkreis A</td><td>1</td><td></td></tr><tr><td>Laufzeit Stufe&nbsp1</td><td>39.9h</td></tr><tr><td>a &amp; b &#x41;&#66; &copy; &</td></tr>"))
        [ InfoReading (Just (T.pack "B5")) (T.pack "Taupunktwächter Heizkreis A") (InfoNumber 1) T.empty,
          InfoCells [T.pack "Laufzeit Stufe 1", T.pack "39.9h"],
          InfoCells [T.pack "a & b AB &copy; &"]
        ]
    )
  ]

-- | The checks of a web session against two fake backends on the loopback
-- interface. Both refuse the version read. The first refuses the PIN @bad@
-- and takes any other, answers a notifications overview with a message that
-- is not JSON, and nothing else; the second takes any PIN and reads nothing
-- after it.
webChecks :: IO [Check]
webChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let pace = Web.defaultPace {Web.paceInterval = 0, Web.pacePatience = 2}
        opening pin = bracket (Web.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Web.Pin pin)) (either (const (pure ())) Web.close)
        unopened e = pure (Left ("the session did not open: " <> show e))
    bracket (forkIO (backend lsock)) killThread $ \_ -> do
      interrupted <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          done <- newEmptyMVar
          asker <- forkIO (try (Web.askStatus s) >>= putMVar done)
          -- the request is out, and its answer will not come
          threadDelay 200000
          throwTo asker Signalled
          first <- takeMVar done
          lost <- Web.ended s
          second <- timeout 1000000 (Web.askStatus s)
          pure $ do
            expect (either fromException (const Nothing) first) (Just Signalled)
            expect lost (Just Web.Abandoned)
            expect second (Just (Left (Web.Unsent Web.Abandoned)))
      garbled <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          r <- Web.askNotifications s
          lost <- Web.ended s
          pure $ do
            expect r (Left (Web.Ended (Web.NotJson (length garbage))))
            expect lost (Just (Web.NotJson (length garbage)))
            expect (either CaptureWeb.failureText (const "answered") r) "a message that is not JSON, 21 bytes"
      refused <- opening "bad" $ \r ->
        pure (expect (either CaptureWeb.failureText (const "opened") r) "the PIN was refused: {\"authorized\":false,\"mac\":\"<redacted>\"}")
      unread <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> pure $ do
          expect (Web.sessionSoftware s) (Left (Web.UnreadRefused (SettingId (T.pack "4754"))))
          expect
            (E.encodingToLazyByteString (CaptureWeb.software (CaptureWeb.webSoftware (Web.sessionSoftware s))))
            (BL.pack "{\"error\":\"setting 4754 is not accessible at this user level\"}")
      closed <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          Web.close s
          why <- Web.ended s
          r <- timeout 1000000 (Web.askStatus s)
          pure $ do
            expect why (Just Web.Closed)
            expect r (Just (Left (Web.Unsent Web.Closed)))
            expect (fmap (either CaptureWeb.failureText (const "answered")) r) (Just "not sent, the session had ended: closed at this end")
      pure [interrupted, garbled, refused, unread, closed]
  closing <- timeout 30000000 $ bracket listener N.close $ \lsock -> do
    -- a small receive window, so that the client's send buffer fills soon
    N.setSocketOption lsock N.RecvBuffer 4096
    port <- N.socketPort lsock
    let patience = 0.5
        pace = Web.defaultPace {Web.paceInterval = 0, Web.pacePatience = patience}
    bracket (forkIO (deaf lsock)) killThread $ \_ ->
      Web.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Web.Pin "0000") >>= \case
        Left e -> pure (Left ("the session did not open: " <> show e))
        Right s -> do
          filled <- fill s (0 :: Int)
          lost <- Web.ended s
          started <- monotonicNow
          closed <- timeoutAfter (4 * patience) (Web.close s)
          took <- subtract started <$> monotonicNow
          pure $ do
            that ("the requests did not fill the send buffer: " <> show filled) (isJust lost)
            that ("the close took " <> show took) (isJust closed)
  pure $
    zip
      [ "an exception that interrupts a web request ends the session, and the next request fails unsent",
        "a web message that is not JSON ends the session, and only its length is kept",
        "a refused PIN keeps the controller's greeting, redacted",
        "a web version read the controller refuses opens a session whose version is unread, refused, as a capture records it",
        "a closed web session ended Closed, and a later request fails unsent with it",
        "a web session closes within its patience where the peer reads nothing"
      ]
      (fromMaybe (repeat timedOut) results <> [fromMaybe timedOut closing])
  where
    garbage = "MAC 00:1A:2B:3C:4D:5E"
    -- a setting id long enough that a few requests fill a send buffer
    long = replicate 50000 '1'
    -- ask until a request is not refused: the one whose send the full
    -- buffer cut
    fill s n
      | n > 10000 = pure (n, Nothing)
      | otherwise =
          Web.askSetting s (SettingId (T.pack long)) >>= \case
            Left (Web.Refused _) -> fill s (n + 1)
            other -> pure (n, Just (show other))
    -- Accept one connection, take the PIN, and read nothing after it, but
    -- refuse the version's setting and the long one every 10 ms, an answer
    -- to whatever was asked since.
    deaf lsock = do
      (sock, _) <- N.accept lsock
      void (try (refuseAll sock) :: IO (Either SomeException ())) `finally` N.close sock
    refuseAll sock = do
      conn <- WS.acceptRequest =<< WS.makePendingConnection sock WS.defaultConnectionOptions
      WS.sendTextData conn (BL.pack "{\"authorized\":true}")
      forever $ do
        mapM_ (WS.sendTextData conn . BL.pack . refusal) ["4754", long]
        threadDelay 10000
    refusal i = "{\"setting\":{\"note\":{\"text\":\"setting item [" <> i <> "] is not accessible!\"}}}"
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 1
      pure sock
    backend lsock = forever $ do
      (sock, _) <- N.accept lsock
      forkIO . void $ (try (serve sock) :: IO (Either SomeException ())) `finally` N.close sock
    serve sock = do
      pending <- WS.makePendingConnection sock WS.defaultConnectionOptions
      let refusing = TE.encodeUtf8 (T.pack "auth_code=bad") `B.isInfixOf` WS.requestPath (WS.pendingRequest pending)
      conn <- WS.acceptRequest pending
      if refusing
        then WS.sendTextData conn (BL.pack "{\"authorized\":false,\"mac\":\"00:1A:2B:3C:4D:5E\"}")
        else do
          WS.sendTextData conn (BL.pack "{\"authorized\":true}")
          _ <- WS.receiveDataMessage conn
          WS.sendTextData conn (BL.pack "{\"setting\":{\"note\":{\"text\":\"setting item [4754] is not accessible!\"}}}")
          forever $ do
            m <- WS.receiveData conn
            when (T.pack "\"notification\"" `T.isInfixOf` m) (WS.sendTextData conn (BL.pack garbage))
      forever (WS.receiveDataMessage conn)

-- | A query of each constructor, a graph's with and without its end.
everyQuery :: [Query]
everyQuery =
  [ StatusOverview,
    NotificationOverview,
    SettingOverview settingsRoot,
    SettingDetail (SettingId (T.pack "4768")),
    GraphOverview,
    GraphTraverse,
    GraphDetail (GraphId 102) (spanOf 86400 0 (Just 79200)),
    GraphDetail (GraphId 1) (spanOf 3600 60 Nothing),
    SystemOverview,
    HeatingCircuitDetail CircuitC,
    HomeOverview,
    HomeDetail,
    FreshwaterDetail,
    PerformanceDetail,
    EnergyFlowOverview,
    StatisticOverview,
    StatisticDetail (StatisticType 6),
    WeatherDetail
  ]

-- | A local time, to the picosecond.
localAt :: String -> LocalTime
localAt = parseTimeOrError True defaultTimeLocale "%Y-%m-%d %H:%M:%S%Q"

-- | A status read at customer level at the controller's clock given, sent and
-- answered at the host's times given.
clockRead :: String -> String -> String -> ClockRead
clockRead ctrl sent answered = ClockRead (Status Customer (localAt ctrl) 11) (localAt sent) (localAt answered)

-- | A status at the given controller clock.
clockedAt :: Integer -> A.Value
clockedAt millis = json ("{\"userlevel\":0,\"jsonVersion\":11,\"timestamp\":" <> show millis <> "}")

statusPayload :: A.Value
statusPayload = json "{\"authenticationEnabled\":true,\"jsonVersion\":11,\"language\":\"de\",\"notificationCount\":2,\"timestamp\":1790688878000,\"userlevel\":2}"

-- | The shape of @N2_EVR_OVERVIEW@: a heading, readings with and without a
-- designator, an empty spacer row.
sensorTable :: T.Text
sensorTable =
  T.pack
    "<table id=\"idm_info\"> <tr><td colspan = \"4\" style=\"height:20px;\"><b>K1: </b></td></tr> \
    \<tr><td> </td><td>Überhitzung 1</td><td>20.7</td><td>K</td></tr> \
    \<tr><td>B86v</td><td>Kondensationstemp. 1</td><td>22.8</td><td>°C</td></tr> <tr><td></td></tr> </table>"

unique :: (Eq a) => [a] -> Bool
unique xs = length (nub xs) == length xs
