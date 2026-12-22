{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  Schedule
-- Description :  Checks of a schedule: its parser, its step and the files of @schedules/@
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Schedule (scheduleChecks, withPhases) where

import Check (Check, expect, inCase, that, timedOut)
import qualified Check
import Control.Exception (IOException, try)
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.Types as A
import qualified Data.ByteString as B
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.IO as T
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal (Address (..), BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..))
import IDM.Navigator.Drive (Command (..), SkipReason (..), WrittenOn (..))
import IDM.Navigator.Register
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Control (PathTaken, Reply (..), messageLimit, phaseDocument, steerControl, withControl)
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Schedule.Parse (parseSchedule, parseSteer)
import IDM.Navigator.Schedule.Step
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import IDM.Navigator.Write (Confirmation (..), Outcome (Failed, Sent))
import qualified IDM.Navigator.Write as Write
import Support (boundsOf, decodeRaw, json, limitOf, rendered, seconds, surplusOf, targetOf)
import System.Directory (getTemporaryDirectory, listDirectory, removeDirectoryRecursive)
import System.FilePath (takeExtension, (</>))
import System.Posix.Files (accessModes, fileExist, fileMode, getFileStatus, intersectFileModes, ownerReadMode, ownerWriteMode, unionFileModes)
import System.Posix.Temp (mkdtemp)
import System.Timeout (timeout)

-- | The checks of a schedule, its step and the files of @schedules/@.
scheduleChecks :: IO [Check]
scheduleChecks = do
  files <- scheduleFiles
  written <- phasesWrittenBack
  control <- controlChecks
  pure (stepChecks <> files <> written <> control)

-- | The checks of a schedule's parser and its step.
stepChecks :: [Check]
stepChecks =
  [ ( "the phases advance on each kind of end, and several in one round",
      let ends =
            stepping
              [ ["surplus = 1.0", "until = \"start\""],
                ["surplus = 2.0", "after-start = 30"],
                ["surplus = 3.0", "for = 20"],
                ["surplus = 4.0", "until = \"stop\""]
              ]
              [running t c | (t, c) <- [(0, CompressorOff), (10, CompressorOn), (20, CompressorOn), (30, CompressorOn), (40, CompressorOn), (50, CompressorOn), (60, CompressorOn), (70, CompressorOff)]]
          several =
            stepping
              [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"start\""], ["surplus = 3.0", "for = 20"]]
              [running t CompressorOn | t <- [0, 10, 20]]
       in do
            expect (map (began . fst) ends) [[0], [1], [], [], [2], [], [3], []]
            expect (map snd (drop 7 ends)) [Left Stopped]
            expect (map (began . fst) several) [[0, 1, 2], [], []]
            expect (map snd several) [Right [surplusOf 3], Right [surplusOf 3], Left ScheduleDone]
    ),
    ( "a span passes at a round that comes a moment early",
      let rs =
            stepping
              [["surplus = 1.0", "for = 30"], ["surplus = 2.0", "until = \"stop\""]]
              [running t CompressorOn | t <- [0.3, 10.2, 19.9, 30.1, 39.8]]
       in do
            expect (map snd rs) (map (Right . pure . surplusOf) [1, 1, 1, 2, 2])
            expect (map (began . fst) rs) [[0], [], [], [1], []]
    ),
    ( "the start in a first round that reads the compressor on; a round without 1100 changes nothing",
      let first' = stepping [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]] [running 0 CompressorOn]
          without =
            stepping
              [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]]
              [(running t CompressorOff) {observedCompressor = c} | (t, c) <- [(0, Nothing), (10, Just CompressorOn), (20, Nothing), (30, Just CompressorOff)]]
       in do
            expect (map fst first') [[CompressorStarted, BeganPhase 0 constantUntilStart, BeganPhase 1 constantUntilStop]]
            expect (map (filter (`elem` [CompressorStarted, CompressorStopped]) . fst) without) [[], [CompressorStarted], [], [CompressorStopped]]
            expect (map (began . fst) without) [[0], [1], [], []]
            expect (map snd without) [Right [surplusOf 1], Right [surplusOf 2], Right [surplusOf 2], Left Stopped]
    ),
    ( "88 goes before the phase's first 74, only once, and also when that 74 is skipped",
      let pv = ["pv = 2.0", "target = 0.5", "until = \"stop\""]
          skipped = stepping [pv] [drawing 0 Nothing, drawing 10 (Just 1.5), drawing 20 (Just 1.5)]
          written = stepping [pv] [drawing 0 (Just 1.5), drawing 10 (Just 1.5)]
       in do
            expect (map snd skipped) [Right [targetOf 0.5], Right [surplusOf 0.5], Right [surplusOf 0.5]]
            expect (map (elem (NoDraw PvSurplus) . fst) skipped) [True, False, False]
            expect (map snd written) [Right [targetOf 0.5, surplusOf 0.5], Right [surplusOf 0.5]]
    ),
    ( "88 goes again until a write of it went out, and 74 with 4108 until one of 74 did, whatever ended the write",
      let ps = [["surplus = 1.0", "target = 0.5", "limit = 1.0", "every = 30", "until = \"stop\""]]
          lost c = case c of
            Command PvTarget _ -> Right (Failed (Ended NoAnswer))
            _ -> Left NoSession
          standing c = case c of
            Command PvTarget _ -> Right (Write.Refused (NotFinite 0))
            Command PvSurplus _ -> Right (Failed (BadAnswer (DeviceException ServerDeviceFailure)))
            _ -> Right (Sent Confirmed)
          sticking c = case c of
            Command PvTarget _ -> Right (Sent (DidNotStick (B.pack [0, 0, 0, 0])))
            _ -> Right (Sent Confirmed)
          rs = settling ps [(drawing t (Just 1.0), came) | (t, came) <- [(0, lost), (10, standing), (20, sticking), (30, sticking), (50, sticking)]]
          all' = [targetOf 0.5, limitOf 1, surplusOf 1]
       in expect (map snd rs) [Right all', Right all', Right all', Right [], Right [limitOf 1, surplusOf 1]]
    ),
    ( "4108 goes before each 74, and not with a skipped one",
      expect
        (map snd (stepping [["pv = 2.0", "limit = 1.0", "until = \"stop\""]] [drawing 0 (Just 1.0), drawing 10 Nothing, drawing 20 (Just 1.5)]))
        [Right [limitOf 1, surplusOf 1], Right [], Right [limitOf 1, surplusOf 0.5]]
    ),
    ( "the bounds clamp the export, after it is rounded to 0.01 kW",
      let rs =
            stepping
              [["pv = 2.0", "min = -0.1", "max = 0.105", "until = \"stop\""]]
              [drawing 0 (Just 1.88), drawing 10 (Just 2.5), drawing 20 (Just 1.9667)]
       in do
            expect (map snd rs) (map (Right . pure . surplusOf) [0.105, -0.1, 0.03])
            expect [computationWritten e | (es, _) <- rs, Exported e <- es] [0.105, -0.1, 0.03]
    ),
    ( "an export without a bound on one side is bounded there by 74's range",
      let rs = stepping [["pv = 1.0", "until = \"stop\""]] [drawing 0 (Just 3.0), drawing 10 (Just 0.5)]
       in do
            expect (map snd rs) (map (Right . pure . surplusOf) [-1, 0.5])
            expect [computationExport e | (es, _) <- rs, Exported e <- es] [-2, 0.5]
    ),
    ( "4108 takes -1.0 or a limit from 1.0 up, in a phase, the finals and a change alike, and a refusal names the floor",
      let phase' l = parseSchedule (T.pack (withPhases [["surplus = 1.0", "limit = " <> l, "until = \"stop\""]]))
          final l = parseSchedule (T.pack ("round = 10\n[final]\nsurplus = -0.5\ntarget = 0.0\nlimit = " <> l <> "\n[[phase]]\nsurplus = 1.0\nuntil = \"stop\"\n"))
          change l = parseSteer (seconds 10) (T.pack ("phase = [{surplus = 1.0, limit = " <> l <> ", until = \"stop\"}]"))
          refusedAtFloor l parsed = inCase l $ case parsed of
            Left why -> that ("the refusal does not name the floor: " <> unlines why) (any (T.isInfixOf (T.pack "a limit below 1.0 ends a run") . T.pack) why)
            Right () -> Left "parsed"
       in do
            mapM_ (\l -> inCase l (parses (phase' l) >> parses (final l) >> expect (() <$ change l) (Right ()))) ["-1.0", "1.0", "2.75", "4.0"]
            mapM_
              (\l -> mapM_ (refusedAtFloor l) [() <$ phase' l, () <$ final l, () <$ change l])
              ["-1.01", "-0.9", "0.0", "0.9", "0.99", "4.01"]
    ),
    ( "74 above 0, 4108 other than -1.0 and the compressor on are each a sign of a run, and a round without one of the three reads tells nothing",
      let rest = running 0 CompressorOff
          held a bytes = heldOf =<< decodeRaw a (B.pack bytes)
       in do
            expect (signsOf rest) (Just [])
            mapM_ (\x -> expect (signsOf rest {observedSurplus = Just x}) (Just [])) [0, -1]
            expect (signsOf rest {observedCompressor = Just CompressorOn}) (Just [CompressorRuns])
            expect (signsOf rest {observedSurplus = Just 0.1}) (Just [SurplusStands 0.1])
            expect (signsOf rest {observedLimit = Just 1}) (Just [LimitStands 1])
            expect (signsOf (Observation (SinceBegun 0) (Just CompressorOn) Nothing (Just 3) (Just 2))) (Just [CompressorRuns, SurplusStands 3, LimitStands 2])
            expect
              (map signsOf [rest {observedCompressor = Nothing}, rest {observedSurplus = Nothing}, (running 0 CompressorOn) {observedLimit = Nothing}])
              [Nothing, Nothing, Nothing]
            -- -1.0 as the registers' reads give it
            expect (held 4108 [0x00, 0x00, 0xbf, 0x80]) (Just (-1))
            expect (held 74 [0x00, 0x00, 0xbf, 0x80]) (Just (-1))
            expect (held 74 [0x00, 0x00, 0x40, 0x40]) (Just 3)
    ),
    ( "the parser refuses a value outside its register's range, in a phase and in the finals, and takes either end",
      let final f = "round = 10\n[final]\n" <> f <> "\n[[phase]]\nsurplus = 1.0\nuntil = \"stop\"\n"
       in do
            mapM_
              (\ps -> inCase (show ps) (parses (parseSchedule (T.pack (withPhases [ps])))))
              [ ["surplus = -1.0", "until = \"stop\""],
                ["surplus = 4.0", "target = 1.0", "limit = 4.0", "until = \"stop\""],
                ["pv = 4.0", "min = -1.0", "max = 4.0", "target = -1.0", "limit = -1.0", "until = \"stop\""]
              ]
            mapM_
              (\ps -> inCase (show ps) (refuses (parseSchedule (T.pack (withPhases [ps <> ["until = \"stop\""]])))))
              [ ["surplus = 100"],
                ["surplus = -1.01"],
                ["pv = 4.5"],
                ["pv = 2.0", "min = -2.0"],
                ["pv = 2.0", "max = 5.0"],
                ["surplus = 1.0", "target = 1.5"],
                ["surplus = 1.0", "limit = 15"]
              ]
            mapM_
              (\f -> inCase f (refuses (parseSchedule (T.pack (final f)))))
              [ "surplus = -5\ntarget = 0.0\nlimit = -1.0",
                "surplus = -0.5\ntarget = -2\nlimit = -1.0",
                "surplus = -0.5\ntarget = 0.0\nlimit = 10"
              ]
            parses (parseSchedule (T.pack (final "surplus = -0.5\ntarget = 0.0\nlimit = -1.0")))
            expect
              (either (any (T.isInfixOf (T.pack "what a schedule may write to 74") . T.pack)) (const False) (parseSteer (seconds 10) (T.pack "phase = [{surplus = 100, until = \"stop\"}]")))
              True
    ),
    ( "a round without 4122, or with -1.0 there, writes no 74 in a pv phase, and the write stays due",
      let sentinel = drawOf =<< decodeRaw 4122 (B.pack [0x00, 0x00, 0xbf, 0x80])
          rs =
            stepping
              [["pv = 2.0", "every = 30", "until = \"stop\""]]
              [drawing 0 Nothing, drawing 10 sentinel, drawing 20 (Just 1.0), drawing 30 (Just 1.0), drawing 50 (Just 1.0)]
       in do
            expect (decodeRaw 4122 (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just NoValue)
            expect (map snd rs) [Right [], Right [], Right [surplusOf 1], Right [], Right [surplusOf 1]]
            expect (map (elem (NoDraw PvSurplus) . fst) rs) [True, True, False, False, False]
    ),
    ( "the compressor off after it was on ends the drive, and off before it was does not",
      expect
        (map snd (stepping [["surplus = 1.0", "until = \"stop\""]] [running t c | (t, c) <- [(0, CompressorOff), (10, CompressorOff), (20, CompressorOn), (30, CompressorOff)]]))
        [Right [surplusOf 1], Right [surplusOf 1], Right [surplusOf 1], Left Stopped]
    ),
    ( "the parser refuses an unknown key, two ends, a bound beside surplus, min above max, every below round, and a phase after until = \"stop\"",
      let stop = ["surplus = 1.0", "until = \"stop\""]
       in do
            parses (parseSchedule (T.pack (withPhases [stop])))
            mapM_
              (\t -> inCase t (refuses (parseSchedule (T.pack t))))
              [ "colour = 1\n" <> withPhases [stop],
                withPhases [stop <> ["colour = 1"]],
                withPhases [["surplus = 1.0", "for = 60", "until = \"stop\""]],
                withPhases [["surplus = 1.0", "min = 0", "until = \"stop\""]],
                withPhases [["pv = 2.0", "min = 0.2", "max = 0.1", "until = \"stop\""]],
                withPhases [["surplus = 1.0", "every = 5", "until = \"stop\""]],
                withPhases [stop, ["surplus = 2.0", "for = 60"]]
              ]
    ),
    ( "an export's bounds hold only with min at most max, in a file and in a drive log's phase line alike",
      do
        expect (bounds (Just 0.2) (Just 0.1)) Nothing
        expect (fmap (\b -> (boundMin b, boundMax b)) (bounds (Just 0.1) (Just 0.1))) (Just (Just 0.1, Just 0.1))
        expect (fmap (\b -> (boundMin b, boundMax b)) (bounds Nothing (Just (-1)))) (Just (Nothing, Just (-1)))
        expect (A.parseMaybe Log.parsePhase (json "{\"pv\": 2.0, \"min\": 0.2, \"max\": 0.1, \"until\": \"stop\"}")) Nothing
        expect
          (A.parseMaybe Log.parsePhase (json "{\"pv\": 2.0, \"min\": 0.1, \"max\": 0.2, \"for\": 60}"))
          (Just (Phase (Export 2 (boundsOf (Just 0.1) (Just 0.2))) Nothing Nothing Nothing (Ends (For (seconds 60)))))
    ),
    ( "phases steered in begin in the next round, numbered on, in place of the current and the later ones",
      let ps = [["surplus = 1.0", "target = 0.5", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]]
          rs =
            steering
              ps
              [ (running 0 CompressorOff, Nothing),
                (running 10 CompressorOff, Just [["surplus = 3.0", "target = 0.2", "for = 20"], ["surplus = 4.0", "until = \"stop\""]]),
                (running 20 CompressorOn, Nothing),
                (running 30 CompressorOn, Nothing),
                (running 40 CompressorOff, Nothing)
              ]
       in do
            expect (map (began . fst) rs) [[0], [1], [], [2], []]
            expect (map snd rs) [Right [targetOf 0.5, surplusOf 1], Right [targetOf 0.2, surplusOf 3], Right [surplusOf 3], Right [surplusOf 4], Left Stopped]
    ),
    ( "phases steered in before the first round replace the schedule's; the last of two steers stands",
      let ps = [["surplus = 1.0", "until = \"stop\""]]
          rs = steeringTwice ps [["surplus = 2.0", "until = \"stop\""]] [["surplus = 3.0", "until = \"stop\""]] [running 0 CompressorOff, running 10 CompressorOff]
       in do
            expect (map (began . fst) rs) [[0], []]
            expect (map snd rs) [Right [surplusOf 3], Right [surplusOf 3]]
    ),
    ( "a phase steered in checks its end in its first round, and its last end ends the schedule",
      let rs =
            steering
              [["surplus = 1.0", "until = \"stop\""]]
              [ (running 0 CompressorOn, Nothing),
                (running 10 CompressorOn, Just [["surplus = 2.0", "until = \"start\""], ["surplus = 3.0", "for = 10"]]),
                (running 20 CompressorOn, Nothing)
              ]
       in do
            expect (map (began . fst) rs) [[0], [1, 2], []]
            expect (map snd rs) [Right [surplusOf 1], Right [surplusOf 3], Left ScheduleDone]
    ),
    ( "phases steered in that would all end in the round that begins them are refused, with the end of the last; ones whose last runs on are taken",
      let ps = [["surplus = 1.0", "until = \"stop\""]]
          started = progressAfter ps [running 0 CompressorOff, running 10 CompressorOn, running 20 CompressorOn, running 30 CompressorOn]
          unstarted = progressAfter ps [running 0 CompressorOff]
          steeredOn p x = either Left (const (Right ())) (steer (schedule ps) (phasesOf x) p)
          start = ["surplus = 2.0", "until = \"start\""]
          afterStart n = ["surplus = 2.0", "after-start = " <> show (n :: Int)]
          stop = ["surplus = 3.0", "until = \"stop\""]
       in do
            expect (steeredOn started [start]) (Left AtStart)
            expect (steeredOn started [afterStart 10]) (Left (AfterStart (seconds 10)))
            expect (steeredOn started [start, afterStart 20]) (Left (AfterStart (seconds 20)))
            expect (steeredOn started [afterStart 30]) (Right ())
            expect (steeredOn started [start, stop]) (Right ())
            expect (steeredOn unstarted [start]) (Right ())
            expect (steeredOn notBegun [start]) (Right ())
    ),
    ( "the phases steered in keep a file's rules, and come as a document of the key phase alone",
      let steered t = parseSteer (seconds 10) (T.pack t)
       in do
            expect (steered "phase = [{surplus = 1.0, until = \"stop\"}]") (Right (Phases [] (Phase (Constant 1) Nothing Nothing Nothing AtStop)))
            expect (fmap (NE.length . phaseList) (steered "[[phase]]\nsurplus = 1.0\nfor = 60\n[[phase]]\npv = 2.0\nuntil = \"stop\"\n")) (Right 2)
            mapM_
              (\t -> inCase t (either (const (Right ())) (\x -> Left ("parsed as " <> show x)) (steered t)))
              [ "phase = []",
                "",
                "round = 10\nphase = [{surplus = 1.0, until = \"stop\"}]",
                "phase = [{surplus = 1.0, colour = 1, until = \"stop\"}]",
                "phase = [{surplus = 1.0, every = 5, until = \"stop\"}]",
                "phase = [{surplus = 1.0, until = \"stop\"}, {surplus = 2.0, for = 60}]",
                "phase = [{surplus = 1.0}]",
                "phase = [{surplus = nan, until = \"stop\"}]",
                "phase = [{surplus = 1.0, until = \"stop\"}"
              ]
    ),
    ( "a schedule watches only readable addresses of the parameter list",
      let watching w = parseSchedule (T.pack ("watch = " <> w <> "\n" <> withPhases [["surplus = 1.0", "until = \"stop\""]]))
       in do
            expect (fmap (map registerAddress . scheduleWatch) (watching "[74, 1100]")) (Right [Address 74, Address 1100])
            mapM_ (\w -> inCase ("watch = " <> w) (refuses (watching w))) ["[1]", "[70000]", "[-74]"]
            expect (Table.readableAt 1) (Left Table.Unlisted)
            expect (Table.readableAt 65536) (Left Table.Unlisted)
    )
  ]

-- | Each phase of the schedules in @schedules/@, as @idm-drive@'s log and
-- @--check@ write it, parses again to the same phase.
phasesWrittenBack :: IO [Check]
phasesWrittenBack = do
  names <- filter ((== ".toml") . takeExtension) <$> listDirectory "schedules"
  texts <- mapM (T.readFile . ("schedules" </>)) names
  pure
    [ ( "a phase written back as its keys parses again to the same phase",
        do
          that "schedules/ holds a schedule" (not (null names))
          mapM_ phasesIn (zip names texts)
      )
    ]
  where
    phasesIn (name, text) = case parseSchedule text of
      Left e -> Left (name <> ": " <> show e)
      Right sch -> mapM_ (again name) (NE.toList (phaseList (schedulePhases sch)))
    again name p =
      let keys = [K.toString k <> " = " <> rendered v | (k, v) <- Log.phaseKeys p]
       in case parseSchedule (T.pack (withPhases [keys])) of
            Left e -> Left (name <> ": " <> unwords keys <> ": " <> show e)
            Right sch -> expect (NE.toList (phaseList (schedulePhases sch))) [p]

-- | The checks of the socket a running drive takes its phases on, through
-- a socket in a directory of its own, each under a time limit.
controlChecks :: IO [Check]
controlChecks = do
  tmp <- getTemporaryDirectory
  dir <- mkdtemp (tmp </> "idm-drive-test-")
  let path = dir </> "drive.sock"
  heard <- newIORef []
  let handler t = do
        atomicModifyIORef' heard (\ts -> (t : ts, ()))
        pure (if T.isInfixOf (T.pack "stop") t then Took (T.pack "ok\n") else Refused (T.pack "no end\n"))
      document = phaseDocument (NE.fromList [T.pack "surplus = 1.0, until = \"stop\""])
  served <-
    timeout 10000000 . try $
      withControl path handler $ do
        mode <- fileMode <$> getFileStatus path
        took <- steerControl path document
        refused <- steerControl path (T.pack "phase = [{surplus = 1.0}]")
        long <- steerControl path (T.replicate (messageLimit + 1) (T.pack "x"))
        stale <- try (withControl path handler (pure ()))
        pure (mode, took, refused, long, stale :: Either PathTaken ())
  gone <- not <$> fileExist path
  let file = dir </> "file"
  writeFile file ""
  fileTaken <- timeout 10000000 (try (withControl file handler (pure ())))
  fileKept <- fileExist file
  removeDirectoryRecursive dir
  messages <- reverse <$> readIORef heard
  pure
    [ ( "the drive's socket has mode 0600, answers each message by the handler, refuses a long one without it, and refuses a path that exists",
        case served of
          Nothing -> timedOut
          Just (Left e) -> Left (show (e :: IOException))
          Just (Right (mode, took, refused, long, stale)) -> do
            expect (mode `intersectFileModes` accessModes) (ownerReadMode `unionFileModes` ownerWriteMode)
            expect took (Took (T.pack "ok\n"))
            expect refused (Refused (T.pack "no end\n"))
            expect long (Refused (T.pack ("longer than " <> show messageLimit <> " bytes")))
            expect messages [document, T.pack "phase = [{surplus = 1.0}]"]
            that "a second socket on the path was not refused" (either (const True) (const False) stale)
            that "the socket's file stayed after the drive" gone
      ),
      ( "the drive's socket refuses a path a file holds, by PathTaken, and leaves the file",
        case fileTaken of
          Nothing -> timedOut
          Just taken -> do
            that ("not refused by PathTaken: " <> either show (const "listened") taken) (either (const True) (const False) (taken :: Either PathTaken ()))
            that "the file was removed" fileKept
      ),
      ( "a phase document of the client parses to the phases its arguments state",
        expect
          (parseSteer (seconds 10) (phaseDocument (NE.fromList [T.pack "surplus = 1.0, for = 60", T.pack "pv = 2.0, min = 0, until = \"stop\""])))
          (Right (Phases [Phase (Constant 1) Nothing Nothing Nothing (For (seconds 60))] (Phase (Export 2 (boundsOf (Just 0) Nothing)) Nothing Nothing Nothing AtStop)))
      )
    ]

-- | The checks that read the repository's files.
scheduleFiles :: IO [Check]
scheduleFiles = do
  names <- filter ((== ".toml") . takeExtension) <$> listDirectory "schedules"
  texts <- mapM (T.readFile . ("schedules" </>)) names
  pure
    [ ( "every file in schedules/ parses",
        do
          that "schedules/ holds no schedule" (not (null names))
          mapM_ (\(name, text) -> inCase name (parses (parseSchedule text))) (zip names texts)
      )
    ]

-- | A schedule of these phases, each given by its lines, at a round of 10 s.
withPhases :: [[String]] -> String
withPhases ps =
  unlines $
    ["round = 10", "[final]", "surplus = -0.5", "target = 0.0", "limit = -1.0"]
      <> concatMap ("[[phase]]" :) ps

-- | What each round of a schedule of these phases did, up to its end.
stepping :: [[String]] -> [Observation] -> [([Event], Either Done [Command])]
stepping ps os = steeringFrom notBegun ps [(o, Nothing) | o <- os]

-- | What each round of a schedule of these phases did, up to its end, where
-- some rounds are preceded by phases steered in.
steering :: [[String]] -> [(Observation, Maybe [[String]])] -> [([Event], Either Done [Command])]
steering = steeringFrom notBegun

-- | As 'stepping', with two steers before the first round.
steeringTwice :: [[String]] -> [[String]] -> [[String]] -> [Observation] -> [([Event], Either Done [Command])]
steeringTwice ps a b os = steeringFrom (steeredIn (schedule ps) b (steeredIn (schedule ps) a notBegun)) ps [(o, Nothing) | o <- os]

-- | The progress with these phases steered in; as it was, as in the drive,
-- where they are refused.
steeredIn :: Schedule -> [[String]] -> Progress -> Progress
steeredIn s x p = either (const p) id (steer s (phasesOf x) p)

-- | Where a schedule of these phases stands after these rounds.
progressAfter :: [[String]] -> [Observation] -> Progress
progressAfter ps = foldl (\p o -> let (p', _, _) = step (schedule ps) p o in p') notBegun

-- | As 'steering', from the progress given, every command sent and
-- confirmed.
steeringFrom :: Progress -> [[String]] -> [(Observation, Maybe [[String]])] -> [([Event], Either Done [Command])]
steeringFrom p0 ps rs = settlingFrom p0 ps [(o, steered, const confirmed) | (o, steered) <- rs]
  where
    confirmed = Right (Sent Confirmed)

-- | What each round of a schedule of these phases did, up to its end, where
-- each round's commands come to what the function given says.
settling :: [[String]] -> [(Observation, Command -> Either (SkipReason ()) (Outcome 'Free))] -> [([Event], Either Done [Command])]
settling ps rs = settlingFrom notBegun ps [(o, Nothing, came) | (o, came) <- rs]

settlingFrom ::
  Progress ->
  [[String]] ->
  [(Observation, Maybe [[String]], Command -> Either (SkipReason ()) (Outcome 'Free))] ->
  [([Event], Either Done [Command])]
settlingFrom p0 ps = go p0
  where
    s = schedule ps
    go _ [] = []
    go p ((o, steered, came) : os) =
      let (p', es, r) = step s (maybe id (steeredIn s) steered p) o
          written = [Written c (came c) | c <- either (const []) id r]
       in (es, r) : either (const []) (const (go (settle written p') os)) r

schedule :: [[String]] -> Schedule
schedule ps = either (error . unlines) id (parseSchedule (T.pack (withPhases ps)))

-- | The phases of a schedule of these phases.
phasesOf :: [[String]] -> Phases
phasesOf = schedulePhases . schedule

-- | A round in which 1100 read this, 4122 nothing, and 74 and 4108 their
-- values at rest.
running :: NominalDiffTime -> Compressor -> Observation
running t c = Observation (SinceBegun t) (Just c) Nothing (Just (-0.5)) (Just (-1))

-- | A round in which the compressor ran and drew this.
drawing :: NominalDiffTime -> Maybe Double -> Observation
drawing t d = (running t CompressorOn) {observedDraw = d}

began :: [Event] -> [Int]
began es = [i | BeganPhase i _ <- es]

constantUntilStart, constantUntilStop :: Phase LastEnd
constantUntilStart = Phase (Constant 1) Nothing Nothing Nothing (Ends AtStart)
constantUntilStop = Phase (Constant 2) Nothing Nothing Nothing AtStop

-- | A schedule that parses; one refused fails with the parser's reasons.
parses :: Either [String] Schedule -> Check.Outcome
parses = either (Left . unlines) (const (Right ()))

-- | A schedule refused; one that parses fails with what it parsed as.
refuses :: Either [String] Schedule -> Check.Outcome
refuses = either (const (Right ())) (\s -> Left ("parsed as " <> show s))
