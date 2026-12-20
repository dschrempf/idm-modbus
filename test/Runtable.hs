{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  Runtable
-- Description :  Checks of idm-runtable's table, on the fixtures of @tools/@ and on @captures/@
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- @tools/fixtures/drive.jsonl@ is a drive file with an event of every kind
-- @idm-drive@ writes, its @write@ events @confirmed@, @did-not-stick@,
-- @read-back-failed@ and @failed@; @watch.jsonl@, @write.log@ and
-- @webwatch.jsonl@ are a watch, a @drivepv.py@ write log and a webwatch with
-- level lines. Where @captures/@ holds write logs, a check runs each with
-- the watch it belongs to, once as a write log and once recast as a drive
-- file's @write@ events, and asks for the same table.
module Runtable (runtableChecks) where

import Check (Check, Outcome, expect, inCase, that)
import qualified Data.Aeson as A
import Data.Aeson.Types (Parser, parseMaybe)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy as BL
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, sort, stripPrefix)
import Data.Time (Day (..), LocalTime (..), TimeOfDay (..), ZonedTime (..), addLocalTime, addUTCTime, diffUTCTime, minutesToTimeZone, utcToZonedTime, zonedTimeToUTC)
import IDM.Modbus.TCP.Internal (Address (..), ExceptionCode (..))
import IDM.Navigator.Capture (LineRead (..), LineSoftware (..), Raw (..), Status (..), WatchLine (..))
import IDM.Navigator.Capture.Web (LineReply (..), RequestLine (..), WebLine (..), parseLevelText, parseWebLine)
import IDM.Navigator.Cli (Unparsed (..))
import IDM.Navigator.Cli.Runtable (Files (..), runtableArguments)
import IDM.Navigator.Register (Register (..), Value (..), toWire)
import IDM.Navigator.Rounds (alarmCodes)
import IDM.Navigator.Runtable
import IDM.Navigator.Schedule.Log (Control (..), Delivery (..), DriveLine (..), Entry (..), WriteOutcome (..), parseDriveLine)
import IDM.Navigator.Schedule.Step (Computation (..))
import IDM.Navigator.Target (Target (..))
import IDM.Navigator.Web (Query (..), UserLevel (..), userLevel)
import Support (seconds, zoned)
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (dropExtension, (</>))

-- | The checks of the table, and of the arguments of @idm-runtable@.
runtableChecks :: IO [Check]
runtableChecks = do
  drive <- fixture parseDriveLine "drive.jsonl"
  watch <- fixture parseDriveLine "watch.jsonl"
  web <- fixture parseWebLine "webwatch.jsonl"
  logged <- parseWriteLog <$> readFile "tools/fixtures/write.log"
  captured <- capturesCheck
  let table opts r = either (Left . refusalText) Right (runtable opts r)
      runOf ls = Run ls [] Nothing
      meanOf n = options {optionMean = seconds n}
      column i = fmap (map (!! i) . drop 1)
  pure
    [ ( "a drive file's table: a failed read shows its status, an export and its written value in the round they were computed from, and the mean unknown after a write that failed after it went out",
        -- The read of 4122 failed at 12:00:31, and every read at 12:00:51,
        -- where the session did not open. The round of 12:00:41 came late,
        -- so the link retired its idle session for a new one; its export
        -- was clamped, and its write failed after it went out, so the mean
        -- is unknown from then. The mean of 74 is of what it held: -0.50
        -- read at 12:00:01.0, 2.00 written at 01.6, 0.10 written at 11.6,
        -- -0.50 read back at 21.6 from a write of -0.03 that did not stick.
        -- 12:00:11.4: (0.2 s * -0.5 + 9.8 s * 2.0) / 10 s = 1.95;
        -- 12:00:21.4: (0.2 s * 2.0 + 9.8 s * 0.1) / 10 s = 0.14;
        -- 12:00:31.4: (0.2 s * 0.1 + 9.8 s * -0.5) / 10 s = -0.49.
        -- The round of 12:01:01 was read in an outage, and the drive paused.
        expect
          (table (meanOf 10) (runOf drive))
          ( Right
              [ words "time 74 1100 4122 mean74 export written",
                words "12:00:01 -0.50 0 0.00 - - -",
                words "12:00:11 2.00 1 1.85 1.95 0.15 0.10",
                words "12:00:21 0.10 1 2.03 0.14 -0.03 -0.03",
                words "12:00:31 -0.50 1 error -0.49 - -",
                words "12:00:41 -0.50 1 2.20 -0.50 -0.20 -0.10",
                words "12:00:51 error error error - - -",
                words "12:01:01 0.10 0 0.00 - - paused",
                words "12:01:11 0.10 0 0.00 0.10 - -"
              ]
          )
      ),
      ( "a drive's write of 74 holds the value acknowledged, the value read back where it did not stick, and nothing known where it failed after it went out",
        let failed = "Ended NoAnswer"
         in expect
              ( map
                  heldAfter
                  [ WriteLine PvSurplus (Real 0) WriteConfirmed,
                    WriteLine PvSurplus (Real 1) (WriteDidNotStick (B.pack [0, 0, 0xbf, 0])),
                    WriteLine PvSurplus (Real 2) WriteUnconfirmed,
                    WriteLine PvSurplus (Real 3) (WriteReadBackFailed "DeviceException ServerDeviceFailure"),
                    WriteLine PvSurplus (Real 4) (WriteRefused "OutOfRange"),
                    WriteLine PvSurplus (Real 5) (WriteFailed failed WentOut),
                    WriteLine PvSurplus (Real 6) (WriteFailed failed NothingSent),
                    WriteLine PvTarget (Real 9) WriteConfirmed,
                    ExportLine (Computation 2 1 1 0.1),
                    BeginLine 4242 "s.toml" NoControl mempty
                  ]
              )
              [Just (Just 0), Just (Just (-0.5)), Just (Just 2), Just (Just 3), Nothing, Just Nothing, Nothing, Nothing, Nothing, Nothing]
      ),
      ( "without the failed write, the mean takes a read of 74 that no write set, as after a restart",
        -- at 12:01:01.4: (9.6 s * -0.5 + 0.4 s * 0.1) / 10 s = -0.48; at
        -- 12:01:11.4 it holds 0.10 throughout
        let unfailed = [l | l <- drive, not (failedWrite l)]
            failedWrite l = case l of
              DriveEvent _ (WriteLine _ _ (WriteFailed _ _)) -> True
              _ -> False
         in expect (drop 4 <$> column 4 (table (meanOf 10) (runOf unfailed))) (Right ["-0.50", "-0.50", "-0.48", "0.10"])
      ),
      ( "a read the controller refused shows exception, not the value before it, and the mean takes only the reads that answered",
        let refused = [if i == (2 :: Int) then refuse l else l | (i, l) <- zip [0 ..] watch]
            refuse l = case l of
              DriveRead w | Listed reg _ <- watchReading w -> DriveRead w {watchReading = Listed reg (StatusException IllegalDataAddress)}
              _ -> l
         in do
              rows <- table (meanOf 20) (runOf refused)
              expect (take 2 (rows !! 2)) ["12:00:10", "exception"]
              expect (rows !! 3 !! 3) "-0.46"
      ),
      ( "--last keeps the newest row",
        expect (drop 1 <$> table (meanOf 10) {optionRows = LastRow} (runOf drive)) (Right [words "12:01:11 0.10 0 0.00 0.10 - -"])
      ),
      ( "--from and --to keep the rows between two times of day",
        expect (column 0 (table (meanOf 10) {optionFrom = Just (clock 12 0 11), optionTo = Just (clock 12 0 21)} (runOf drive))) (Right ["12:00:11", "12:00:21"])
      ),
      ( "--from and --to take the first time the run reaches, so that a run may pass midnight",
        -- the watch moved to begin at 23:59:40
        let moved = map (later (11 * 3600 + 59 * 60 + 40)) watch
         in expect (column 0 (table options {optionFrom = Just (clock 23 59 50), optionTo = Just (clock 0 0 10)} (runOf moved))) (Right ["23:59:50", "00:00:00", "00:00:10"])
      ),
      ( "--from and --to compare a row by what its clock showed, so that a change of daylight saving time moves no bound",
        -- the watch moved to begin at 01:59:40 +01:00 on 2027-03-28, whose
        -- clock jumps from 02:00 +01:00 to 03:00 +02:00
        let moved = map (inSummerTimeFrom (zoned "2027-03-28T03:00:00+02:00") . later (shift (zoned "2027-03-28T01:59:40+01:00"))) watch
            shift t = round (diffUTCTime (zonedTimeToUTC t) (zonedTimeToUTC (zoned "2026-11-10T12:00:00+01:00")))
         in expect (column 0 (table options {optionFrom = Just (clock 3 0 0), optionTo = Just (clock 3 0 20)} (runOf moved))) (Right ["03:00:00", "03:00:10", "03:00:20"])
      ),
      ( "where a run reads every alarm code, a column after them gives the round's mark: outage where one read 20101, unknown where none did and one did not answer",
        -- the watch with the alarm codes read first in each round: 20005 in
        -- 1950 throughout, 20101 in 1952 in the round of 12:00:10, and 1954
        -- not answered in the round of 12:00:20
        let alarmed = withAlarms 0 watch
            withAlarms :: Int -> [DriveLine] -> [DriveLine]
            withAlarms _ [] = []
            withAlarms n (l : ls) = case l of
              DriveRead w
                | Listed reg _ <- watchReading w,
                  registerAddress reg == Address 74 ->
                    [DriveRead w {watchReading = Listed a (alarm n a)} | a <- alarmCodes] <> (l : withAlarms (n + 1) ls)
              _ -> l : withAlarms n ls
            alarm n reg
              | n == 2 && registerAddress reg == Address 1954 = StatusError
              | otherwise = StatusOk (Raw (either (error . show) id (toWire reg (Count (code n (registerAddress reg))))))
            code n a
              | a == Address 1950 = 20005
              | n == 1 && a == Address 1952 = 20101
              | otherwise = 0
         in do
              rows <- table options (runOf alarmed)
              expect (take 4 rows) [words "time 1950 1952 1954 1956 1958 outage 74 4122 mean74", words "12:00:00 20005 0 0 0 0 none -0.50 1.25 -", words "12:00:10 20005 20101 0 0 0 outage 1.00 1.25 -", words "12:00:20 20005 0 error 0 0 unknown 1.00 1.25 -"]
      ),
      ( "a drive file holds its own writes, so a write log beside it is refused",
        expect (runtable options (Run drive [] (Just logged))) (Left WritesBesideDrive)
      ),
      ( "a webwatch with level lines adds the level of each round, and 6245's speed and power only at installer level",
        -- Fallen back at 12:00:22, the level unread at 12:00:32 and read
        -- again at 12:00:42, renewed at 12:00:52 where someone else
        -- entered it; fallen back at 12:01:02, a failed entry at 12:01:12,
        -- one that failed with an error at 12:01:32, entered at 12:01:42
        -- and left at 12:01:52. 10263 answers at customer level, 6245 does
        -- not.
        do
          rows <- table (meanOf 20) (Run watch web (Just logged))
          expect (take 1 rows) [words "time 74 4122 mean74 level rps motor forecast"]
          expect
            [(r !! 0, r !! 4, r !! 5, r !! 6) | r <- drop 1 rows]
            [ ("12:00:00", "-", "-", "-"),
              ("12:00:10", "Installer (2)", "30.0", "1.2"),
              ("12:00:20", "Installer (2)", "32.0", "1.3"),
              ("12:00:30", "Customer (0)", "-", "-"),
              ("12:00:40", "-", "-", "-"),
              ("12:00:50", "Customer (0)", "-", "-"),
              ("12:01:00", "Installer (2)", "34.0", "1.4"),
              ("12:01:10", "Customer (0)", "-", "-"),
              ("12:01:20", "Customer (0)", "-", "-"),
              ("12:01:30", "Customer (0)", "-", "-"),
              ("12:01:40", "-", "-", "-"),
              ("12:01:50", "Installer (2)", "36.0", "1.5"),
              ("12:02:00", "Customer (0)", "-", "-")
            ]
          expect (sort (unique [r !! 7 | r <- drop 2 rows])) ["1.5"]
      ),
      ( "a webwatch without level lines has no level column, and 6245's last answer stands",
        do
          rows <- table options (Run watch [l | l@(WebRequest _) <- web] Nothing)
          expect (take 1 rows) [words "time 74 4122 mean74 rps motor forecast"]
          expect (take 2 (drop 4 (rows !! 4))) ["32.0", "1.3"]
      ),
      ( "a request of the webwatch sets its cells from its reply alone, not from a message that arrived before it",
        -- the detail of 6245 asked at 12:00:13 arrived again before the
        -- reply to the one asked at 12:00:03
        let pushed = [lineReply x | (3, WebRequest (RequestLine {requestResult = Right x})) <- zip [0 :: Int ..] web]
            withPushed = [if i == 1 then pushBefore l else l | (i, l) <- zip [0 :: Int ..] web]
            pushBefore l = case l of
              WebRequest r -> WebRequest r {requestResult = (\x -> x {lineEarlier = pushed}) <$> requestResult r}
              _ -> l
         in do
              that "the fixture's line 3 is no reply" (not (null pushed))
              rows <- table options (Run watch [l | l@(WebRequest _) <- withPushed] Nothing)
              expect (take 1 (rows !! 2) <> take 2 (drop 4 (rows !! 2))) ["12:00:10", "30.0", "1.2"]
      ),
      ( "a request of the webwatch that failed shows error for what it asks, until the next answer",
        -- the requests of 6245 and 10263 at 12:00:13 failed, at installer
        -- level
        let failed = [if i `elem` [3, 4 :: Int] then failRequest l else l | (i, l) <- zip [0 ..] web]
            failRequest l = case l of
              WebRequest r -> WebRequest r {requestResult = Left "nothing sent: no answer in time"}
              _ -> l
         in do
              rows <- table options (Run watch failed Nothing)
              expect (take 1 (rows !! 3) <> drop 4 (rows !! 3)) ["12:00:20", "Installer (2)", "error", "error", "error"]
              expect (take 1 (rows !! 4) <> drop 4 (rows !! 4)) ["12:00:30", "Customer (0)", "-", "-", "1.5"]
      ),
      ( "a failed request of the heat pump's state leaves its mode and info unknown",
        let failed = [WebRequest (RequestLine (zoned "2026-11-10T12:00:03.000+01:00") NoSessionSoftware SystemOverview (Left "not connected"))]
         in do
              rows <- table options (Run watch failed Nothing)
              expect (take 1 rows) [words "time 74 4122 mean74 rps motor forecast mode info"]
              expect (drop 7 (rows !! 2)) ["error", "error"]
      ),
      ( "a level reads in English, and in the German of the lines before 2026-12-11",
        expect
          (map (parseMaybe parseLevelText) ["Installer (2)", "Fachmann (2)", "Customer (0)", "Kunde (0)", "1", "Meister"])
          [Just Installer, Just Installer, Just Customer, Just Customer, Just (userLevel 1), Nothing]
      ),
      ( "a write log and the same writes as a drive file's give one table",
        sameTable (Options (seconds 20) Nothing Nothing AllRows) 0 watch logged
      ),
      ( "a write log's writes past midnight fall on the next day, as a drive file's do",
        -- the run moved to begin at 23:59:40, so that all but its first
        -- write of 74 come after midnight
        sameTable (Options (seconds 20) Nothing Nothing AllRows) (11 * 3600 + 59 * 60 + 40) watch logged
      ),
      ( "the mean of 74 takes its reads where nothing writes it",
        expect (take 5 <$> column 3 (table (meanOf 20) (runOf watch))) (Right ["-", "-", "0.29", "0.99", "0.74"])
      ),
      ( "idm-runtable takes a run and its flags in any order, a flag's value after it or after =, and refuses a time of day that does not read",
        do
          expect (runtableArguments ["w.jsonl"]) (Right (Files "w.jsonl" Nothing Nothing, options))
          expect
            (runtableArguments ["--mean=10", "--web", "web.jsonl", "w.jsonl", "--last", "--from", "9:05:00", "--writes", "log", "--to=23:00:00"])
            (Right (Files "w.jsonl" (Just "web.jsonl") (Just "log"), Options (seconds 10) (Just (clock 9 5 0)) (Just (clock 23 0 0)) LastRow))
          expect (runtableArguments []) (Left Usage)
          expect (runtableArguments ["--web", "web.jsonl"]) (Left Usage)
          expect (runtableArguments ["w.jsonl", "--bogus"]) (Left Usage)
          refusedArguments ["w.jsonl", "--from", "noon"] "--from"
          refusedArguments ["w.jsonl", "--mean", "0"] "--mean"
          refusedArguments ["w.jsonl", "--to=25:00:00"] "--to"
          expect (runtableArguments ["w.jsonl", "--web"]) (Left Usage)
          expect (runtableArguments ["w.jsonl", "--webs=x"]) (Left Usage)
          expect (runtableArguments ["--web=a", "w.jsonl", "--web", "b"]) (Right (Files "w.jsonl" (Just "b") Nothing, options))
          refusedArguments ["w.jsonl", "v.jsonl"] "v.jsonl"
      ),
      captured
    ]
  where
    options = Options defaultMean Nothing Nothing AllRows
    clock h m s = TimeOfDay h m (fromIntegral (s :: Int))
    unique = foldr (\x acc -> if x `elem` acc then acc else x : acc) []
    refusedArguments args flag = case runtableArguments args of
      Left (Invalid why) -> that ("the refusal does not name " <> flag <> ": " <> why) (flag `isPrefixOf` why)
      other -> Left ("not refused: " <> show other)

-- | The line moved by the seconds given.
later :: Int -> DriveLine -> DriveLine
later d l = case l of
  DriveRead w -> DriveRead w {watchTime = moved (watchTime w)}
  DriveEvent t e -> DriveEvent (moved t) e
  where
    moved t = utcToZonedTime (zonedTimeZone t) (addUTCTime (fromIntegral d) (zonedTimeToUTC t))

-- | The line with its time in +02:00 from the instant given, and in +01:00
-- before it.
inSummerTimeFrom :: ZonedTime -> DriveLine -> DriveLine
inSummerTimeFrom change l = case l of
  DriveRead w -> DriveRead w {watchTime = zone (watchTime w)}
  DriveEvent t e -> DriveEvent (zone t) e
  where
    zone t =
      let u = zonedTimeToUTC t
       in utcToZonedTime (minutesToTimeZone (if u >= zonedTimeToUTC change then 120 else 60)) u

-- | The table of a watch with a write log, and of the watch with the log's
-- writes as a drive file's @write@ events, confirmed, are one, after both
-- are moved by the seconds given. The log's times are on the day of the
-- watch's first read before the move.
sameTable :: Options -> Int -> [DriveLine] -> [LoggedWrite] -> Outcome
sameTable opts d watch logged = case [watchTime w | DriveRead w <- watch] of
  [] -> Left "the watch holds no read"
  first : _ -> do
    let at t = first {zonedTimeToLocalTime = (zonedTimeToLocalTime first) {localTimeOfDay = t}}
        recast =
          map (later d) $
            DriveEvent first (BeginLine 4242 "schedules/example.toml" NoControl mempty)
              : watch
                <> [DriveEvent (at t) (WriteLine PvSurplus (Real v) WriteConfirmed) | LoggedWrite t v <- logged]
        movedLog = [LoggedWrite (localTimeOfDay (addLocalTime (fromIntegral d) (LocalTime (ModifiedJulianDay 0) t))) v | LoggedWrite t v <- logged]
        old = runtable opts (Run (map (later d) watch) [] (Just movedLog))
    that "the write log's table is empty" (either (const False) ((> 1) . length) old)
    expect (runtable opts (Run recast [] Nothing)) old

-- | Each write log of @captures/@ with the watch begun last before it on
-- its day, where @captures/@ holds write logs that wrote.
capturesCheck :: IO Check
capturesCheck = do
  present <- doesDirectoryExist captures
  files <- if present then sort <$> listDirectory captures else pure []
  let stampOf prefix f = dropExtension <$> stripPrefix prefix f
      watches = [(s, f) | f <- files, ".jsonl" `isSuffixOf` f, Just s <- [stampOf "navigator-10-watch-" f]]
      logs = [(s, f) | f <- files, ".log" `isSuffixOf` f, Just s <- [stampOf "navigator-10-write-" f]]
  outcomes <- mapM (uncurry (pairedWith watches)) logs
  let checked = [o | Just o <- outcomes]
  pure
    ( "a write log of captures/ and the same writes as a drive file's give one table, with the watch it belongs to ("
        <> show (length checked)
        <> " in captures/)",
      sequence_ checked
    )
  where
    captures = "captures"
    pairedWith watches stamp logFile = do
      text <- readFile (captures </> logFile)
      let day = reverse (drop 1 (dropWhile (/= '-') (reverse stamp)))
          before = [f | (s, f) <- watches, s <= stamp, day `isInfixOf` s]
      case reverse before of
        watchFile : _
          | "wrote" `isInfixOf` text -> do
              bytes <- BL.readFile (captures </> watchFile)
              pure . Just . inCase logFile $ case jsonLines parseDriveLine bytes of
                Left why -> Left (watchFile <> ": " <> why)
                Right watch -> sameTable (Options defaultMean Nothing Nothing AllRows) 0 watch (parseWriteLog text)
        _ -> pure Nothing

-- | The lines of a fixture of @tools/fixtures/@.
fixture :: (A.Value -> Parser a) -> FilePath -> IO [a]
fixture parse name = BL.readFile ("tools/fixtures/" <> name) >>= either (fail . ((name <> ": ") <>)) pure . jsonLines parse
