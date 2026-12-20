{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture.Walk
-- Description :  Checks of a walk of a fake backend, and of the webapi capture it prints
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture.Walk
  ( walkChecks,
  )
where

import Check (Check, Outcome, expect, that)
import Control.Concurrent (myThreadId, threadDelay)
import Control.Exception (finally)
import Control.Monad (when)
import qualified Data.Aeson as A
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (intercalate)
import qualified Data.Text as T
import IDM.Navigator.Capture.Tenacity
import qualified IDM.Navigator.Capture.Walk as Walk
import IDM.Navigator.Signals (Interruption (..), interruptOnSignals)
import IDM.Navigator.Software
import IDM.Navigator.Web
import qualified IDM.Navigator.Web.Session as Web
import Support (fakeWaitClocks, json, spanOf, zoned)
import System.Posix.Signals (Handler (..), installHandler, raiseSignal, sigHUP, sigINT, sigTERM)
import System.Timeout (timeout)
import Web.Fake (collectedFor)

-- | The checks of a walk of a fake backend, whose answers are made up in
-- the shapes the controller sends, and of the capture it prints, which is
-- @tools/fixtures/webapi.json@, which @tools/test_transcribe.py@ hands to
-- @transcribe.py@.
walkChecks :: IO [Check]
walkChecks = do
  warnings <- newIORef []
  (clock, _) <- fakeWaitClocks
  let capturing = capture defaultTenacity clock (pure . fakeStep)
  walked <- capturing (Walk.walk [] (\w -> modifyIORef' warnings (w :)))
  warned <- reverse <$> readIORef warnings
  partWarnings <- newIORef []
  let settingOf = SettingId . T.pack
      partWalk below = do
        writeIORef partWarnings []
        (partClock, _) <- fakeWaitClocks
        w <- capture defaultTenacity partClock (pure . fakeStep) (Walk.walk (map settingOf below) (\x -> modifyIORef' partWarnings (x :)))
        (,) w . reverse <$> readIORef partWarnings
  (menuWalked, menuWarned) <- partWalk ["10"]
  (unwalked, unwalkedWarned) <- partWalk ["11", "12", "13", "99", "11"]
  webapi <- BL.readFile "tools/fixtures/webapi.json"
  let graphing = Walk.graphs [spanOf 7200 0 Nothing, spanOf 86400 0 (Just 79200)] [GraphId 102]
  graphed <- capturing graphing
  (installerClock, _) <- fakeWaitClocks
  graphedInstaller <- capture defaultTenacity installerClock (pure . fakeInstallerStep) graphing
  (unrepliedClock, _) <- fakeWaitClocks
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
  (clock, _) <- fakeWaitClocks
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
fakeStep :: Query -> Try Web.SessionView Web.OpenFailure Web.Failure Walk.Entry
fakeStep q = Replied (Web.SessionView (Right fakeVersion)) (Walk.Entry q t (Walk.Responses (repliedWith q t (fakeAnswer q))))
  where
    t = zoned "2026-12-16T09:30:00.250+01:00"
    fakeVersion = case webVersion (T.pack "T_NAV10_20.24-2608-g0c686ed41") of
      Just v -> v
      Nothing -> error "the version does not read"

-- | The fake backend at installer level, where the log answers.
fakeInstallerStep :: Query -> Try Web.SessionView Web.OpenFailure Web.Failure Walk.Entry
fakeInstallerStep q
  | q == SettingDetail n2LogHistory = case fakeStep q of
      Replied v (Walk.Entry _ t (Walk.Responses r)) -> Replied v (Walk.Entry q t (Walk.Responses (repliedWith q (Web.timedAnswered r) (json "{\"settingDetail\":{\"id\":\"4831\",\"name\":\"N2_LOG_HISTORY\",\"type\":\"info\",\"value\":\"<table></table>\"}}"))))
      other -> other
  | otherwise = fakeStep q

-- | The reply given to the query, as a connection hands it on.
repliedWith :: Query -> t -> A.Value -> Web.Timed t
repliedWith q t m = either (\e -> error ("the fake answer is no reply: " <> show e)) id (collectedFor q t [m])

-- | The fake backend, where the log gets no reply.
fakeUnrepliedLog :: Query -> Try Web.SessionView Web.OpenFailure Web.Failure Walk.Entry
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
