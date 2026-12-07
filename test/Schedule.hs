-- |
-- Module      :  Schedule
-- Description :  Checks of a schedule: its parser, its step and the files of @schedules/@
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Schedule (scheduleChecks, withPhases) where

import Check (Check, expect, inCase, that)
import qualified Check
import qualified Data.Aeson.Key as K
import qualified Data.ByteString as B
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.IO as T
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal (Address (..))
import IDM.Navigator.Drive (Command)
import IDM.Navigator.Register
import IDM.Navigator.Schedule
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Schedule.Parse (parseSchedule)
import IDM.Navigator.Schedule.Step
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import Support (decodeRaw, limitOf, rendered, surplusOf, targetOf)
import System.Directory (listDirectory)
import System.FilePath (takeExtension, (</>))

-- | The checks of a schedule, its step and the files of @schedules/@.
scheduleChecks :: IO [Check]
scheduleChecks = do
  files <- scheduleFiles
  written <- phasesWrittenBack
  pure (stepChecks <> files <> written)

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
              [running t c | (t, c) <- [(0, Aus), (10, Ein), (20, Ein), (30, Ein), (40, Ein), (50, Ein), (60, Ein), (70, Aus)]]
          several =
            stepping
              [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"start\""], ["surplus = 3.0", "for = 20"]]
              [running t Ein | t <- [0, 10, 20]]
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
              [running t Ein | t <- [0.3, 10.2, 19.9, 30.1, 39.8]]
       in do
            expect (map snd rs) (map (Right . pure . surplusOf) [1, 1, 1, 2, 2])
            expect (map (began . fst) rs) [[0], [], [], [1], []]
    ),
    ( "the start in a first round that reads Ein; a round without 1100 changes nothing",
      let first' = stepping [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]] [running 0 Ein]
          without =
            stepping
              [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]]
              [Observation (Instant t) c Nothing | (t, c) <- [(0, Nothing), (10, Just Ein), (20, Nothing), (30, Just Aus)]]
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
    ( "an Aus after an Ein ends the drive, and one before an Ein does not",
      expect
        (map snd (stepping [["surplus = 1.0", "until = \"stop\""]] [running t c | (t, c) <- [(0, Aus), (10, Aus), (20, Ein), (30, Aus)]]))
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
          mapM_ phasesOf (zip names texts)
      )
    ]
  where
    phasesOf (name, text) = case parseSchedule text of
      Left e -> Left (name <> ": " <> show e)
      Right sch -> mapM_ (again name) (NE.toList (schedulePhases sch))
    again name p =
      let keys = [K.toString k <> " = " <> rendered v | (k, v) <- Log.phaseKeys p]
       in case parseSchedule (T.pack (withPhases [keys])) of
            Left e -> Left (name <> ": " <> unwords keys <> ": " <> show e)
            Right sch -> expect (NE.toList (schedulePhases sch)) [p]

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
stepping ps = go notBegun
  where
    s = either (error . unlines) id (parseSchedule (T.pack (withPhases ps)))
    go _ [] = []
    go p (o : os) =
      let (p', es, r) = step s p o
       in (es, r) : either (const []) (const (go p' os)) r

-- | A round in which 1100 read this, and 4122 nothing.
running :: NominalDiffTime -> Compressor -> Observation
running t c = Observation (Instant t) (Just c) Nothing

-- | A round in which the compressor ran and drew this.
drawing :: NominalDiffTime -> Maybe Double -> Observation
drawing t = Observation (Instant t) (Just Ein)

began :: [Event] -> [Int]
began es = [i | BeganPhase i _ <- es]

constantUntilStart, constantUntilStop :: Phase
constantUntilStart = Phase (Constant 1) Nothing Nothing Nothing AtStart
constantUntilStop = Phase (Constant 2) Nothing Nothing Nothing AtStop

-- | A schedule that parses; one refused fails with the parser's reasons.
parses :: Either [String] Schedule -> Check.Outcome
parses = either (Left . unlines) (const (Right ()))

-- | A schedule refused; one that parses fails with what it parsed as.
refuses :: Either [String] Schedule -> Check.Outcome
refuses = either (const (Right ())) (\s -> Left ("parsed as " <> show s))
