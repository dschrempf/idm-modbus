{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  IDM.Navigator.Schedule.Step
-- Description :  One round of a schedule: what it writes, and whether it ends
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- 'step' is pure, so the test suite runs a schedule without a machine. It
-- sees of a round only what the schedule reads, the 'Observation', and
-- answers with the commands to send after the round, or why the schedule
-- ended. What those commands came to reaches it by 'settle', before the
-- next round is stepped. "IDM.Navigator.Schedule.Drive" makes the
-- observation, settles the commands and decides which rounds are stepped:
-- none before 'signsOf' found no sign of a run already going.
module IDM.Navigator.Schedule.Step
  ( -- * A round as the schedule sees it
    Observation (..),
    SinceBegun (..),
    Compressor (..),
    compressorOf,
    drawOf,
    heldOf,

    -- * A run already going
    Sign (..),
    signsOf,

    -- * The step
    Progress,
    notBegun,
    settle,
    step,
    steer,
    finalCommands,
    Event (..),
    Computation (..),
    Done (..),
  )
where

import Data.Bifunctor (first)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
import Data.Maybe (fromMaybe, isJust)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Drive (Command (..), WrittenOn (..))
import IDM.Navigator.Duration (PositiveSeconds, wholeSeconds)
import IDM.Navigator.Register (Cost (..), Reading (..), Value (..))
import IDM.Navigator.Schedule
import IDM.Navigator.Target (Target (..))
import IDM.Navigator.Write (Outcome (..))

-- | What a round read of the registers the schedule observes.
data Observation = Observation
  { -- | the time the read of 1100 went out
    observedAt :: SinceBegun,
    -- | 1100, where it gave a value this round
    observedCompressor :: Maybe Compressor,
    -- | 4122, in kW, where it gave a value this round
    observedDraw :: Maybe Double,
    -- | 74, in kW, where it was read this round
    observedSurplus :: Maybe Double,
    -- | 4108, in kW, where it was read this round
    observedLimit :: Maybe Double
  }
  deriving (Show, Eq)

-- | The time since the drive began, on the monotonic clock.
newtype SinceBegun = SinceBegun NominalDiffTime
  deriving (Show, Eq, Ord)

-- | 1100, @Status Verdichter 1@, by the codes it reads.
data Compressor
  = -- | code 1, "Ein"
    CompressorOn
  | -- | code 0, "Aus"
    CompressorOff
  deriving (Show, Eq)

-- | 1100's reading: anything but code 1 or 0 is no value.
compressorOf :: Reading Value -> Maybe Compressor
compressorOf r = case r of
  Measured (Code 1) -> Just CompressorOn
  Measured (Code 0) -> Just CompressorOff
  _ -> Nothing

-- | 4122's reading, in kW, where it gave one.
drawOf :: Reading Value -> Maybe Double
drawOf r = case r of
  Measured (Real x) -> Just x
  _ -> Nothing

-- | What 74 or 4108 holds, in kW. Neither has a range that rules -1 out, so
-- the -1.0 4108 holds at rest reads as 'NoValueOr', and is its value.
heldOf :: Reading Value -> Maybe Double
heldOf r = case r of
  Measured (Real x) -> Just x
  NoValueOr (Real x) -> Just x
  _ -> Nothing

-- | A sign, before the drive wrote anything, of a run it did not start.
data Sign
  = -- | 1100 reads 'CompressorOn'
    CompressorRuns
  | -- | 74 stands above 0, at this value, in kW: it requests a run, or will
    -- again. One at or below 0 starts nothing.
    SurplusStands Double
  | -- | 4108 stands at this value, in kW, not at 'noLimit'
    LimitStands Double
  deriving (Show, Eq)

-- | The signs a round shows of a run already going; 'Nothing' where it did
-- not read all of 1100, 74 and 4108, and so cannot tell.
signsOf :: Observation -> Maybe [Sign]
signsOf o = do
  compressor <- observedCompressor o
  surplus <- observedSurplus o
  limit <- observedLimit o
  pure $
    [CompressorRuns | compressor == CompressorOn]
      <> [SurplusStands surplus | surplus > 0]
      <> [LimitStands limit | limit /= noLimit]

-- | Where a schedule stands between rounds.
data Progress = Progress
  { -- | the run's start: the round in which 1100 first read 'CompressorOn'
    progressStart :: Maybe SinceBegun,
    -- | Nothing before the first round
    progressPhase :: Maybe Current,
    -- | the last round stepped, whose commands 'settle' is handed
    progressLast :: Maybe SinceBegun,
    -- | the phases a person gave while the schedule ran, which the next
    -- round begins in place of the current phase and the later ones
    progressSteered :: Maybe Phases
  }

data Current = Current
  { -- | from 0, in the file's order
    currentIndex :: Int,
    currentPhase :: Phase LastEnd,
    currentLater :: [Phase LastEnd],
    -- | the phase's first round
    currentBegan :: SinceBegun,
    currentTarget :: TargetWrite,
    -- | the last round whose 74 went out in this phase
    currentWrote :: Maybe SinceBegun
  }

-- | Where the phase's 88 stands.
data TargetWrite
  = -- | no write of it went out: it goes in the next round stepped
    TargetDue
  | -- | a write of it went out
    TargetWent

-- | Before the first round.
notBegun :: Progress
notBegun = Progress Nothing Nothing Nothing Nothing

-- | What the commands of the last round stepped came to, before the next
-- round is stepped: a phase's 88 is sent until a write of it went out, and
-- its 74 stays due until one went out. A write went out where the
-- controller acknowledged it, 'Sent', whatever its read back showed; one
-- that failed, was refused or was skipped goes again in the next round
-- stepped, with the 4108 before it.
--
-- The commands are those of the last round stepped and only those, each
-- with what came of it, in any order; settling the same ones twice, or
-- none, changes nothing.
settle :: [WrittenOn v] -> Progress -> Progress
settle ws p = p {progressPhase = settled <$> progressPhase p}
  where
    went = [t | Written (Command t _) (Right (Sent _)) <- ws]
    settled c =
      c
        { currentTarget = if PvTarget `elem` went then TargetWent else currentTarget c,
          currentWrote = if PvSurplus `elem` went then progressLast p else currentWrote c
        }

-- | Replace the current phase and every later one with these, from the next
-- round stepped: it begins the first of them, numbered on from the current phase,
-- and checks its end as any phase's. A second call before that round
-- replaces the first one's phases.
--
-- Refused, with the end of the last of them, where they would all end in
-- the round that begins them, as an @until = "start"@ after the start or
-- an @after-start@ that has passed: that round would end the schedule,
-- and the drive write its finals, which a change of phases is there to
-- avoid. It is judged by the step's own rule, on the last round stepped,
-- or the drive's beginning before the first, so a phase whose end comes
-- with a later round, the next one included, is taken, and so are phases
-- whose last ends with the run.
--
-- The phases keep the rules of a 'Schedule'.
steer :: Schedule -> Phases -> Progress -> Either End Progress
steer s ps p = case phaseEnd (phasesLast ps) of
  AtStop -> Right steered
  Ends e -> case advance (scheduleRound s) (progressStart p) at (Current 0 (NE.head listed) (NE.tail listed) at TargetDue Nothing) of
    (_, Nothing) -> Left e
    (_, Just _) -> Right steered
  where
    listed = phaseList ps
    steered = p {progressSteered = Just ps}
    at = fromMaybe (SinceBegun 0) (progressLast p)

-- | What a round did, besides its commands.
data Event
  = -- | the phase of this index began
    BeganPhase Int (Phase LastEnd)
  | -- | the run's start: 1100 read 'CompressorOn', for the first time
    CompressorStarted
  | -- | the run's stop: 1100 read 'CompressorOff', after the start
    CompressorStopped
  | -- | an export, and the value that goes to 74
    Exported Computation
  | -- | the target is due but not written: 4122 gave no value
    NoDraw (Target 'Free)
  deriving (Show, Eq)

-- | An export and the value it comes to, in kW.
data Computation = Computation
  { computationPv :: Double,
    -- | 4122
    computationDraw :: Double,
    -- | 'computationPv' less 'computationDraw'
    computationExport :: Double,
    -- | the export rounded to 0.01 kW, a half to the even hundredth, then
    -- bounded by the phase's bounds and by 'surplusRange'
    computationWritten :: Double
  }
  deriving (Show, Eq)

-- | Why the schedule ended.
data Done
  = -- | its last phase did
    ScheduleDone
  | -- | the compressor stopped
    Stopped
  | -- | it never began: the controller showed these signs of a run already
    -- going. 'step' does not answer it, "IDM.Navigator.Schedule.Drive" does.
    GaveWay (NonEmpty Sign)
  deriving (Show, Eq)

-- | One round, in this order:
--
-- 1. 1100 updates the run's start and stop. The start is the first round in
--    which 1100 reads 'CompressorOn', whether or not it read 'CompressorOff'
--    before; the stop is the first round after the start in which it reads
--    'CompressorOff'. A round without
--    1100 changes neither.
-- 2. The stop ends the schedule.
-- 3. The phases 'steer' gave, where it gave any, begin in place of the
--    current phase and the later ones. The current phase's end is checked;
--    where it is reached, the next phase begins and is checked in turn, so
--    several can end in one round. The end of the last ends the schedule.
--    The first phase begins in the first round.
-- 4. The current phase's commands: 88 until a write of it went out, then,
--    where 74 is due, 4108 and 74, or a 'NoDraw' where a @pv@ phase has no
--    draw. A phase writes 74 in its first round; a 74 that did not go out,
--    by 'settle', stays due.
--
-- A span, @every@, @for@ or @after-start@, passes at the first round at or
-- after its end, so it rounds up to whole periods. The rounds do not come
-- exactly a period apart, as 1100 is asked a moment earlier or later in
-- each, so the span counts as passed half a period before those whole
-- periods are up: otherwise an @every@ of one period would write in every
-- other round whenever 1100 came a moment early.
--
-- After a 'Left' the schedule is over, and the step is not called again.
step :: Schedule -> Progress -> Observation -> (Progress, [Event], Either Done [Command])
step s p o = case (progressStart p, observedCompressor o) of
  (Just _, Just CompressorOff) -> (p, [CompressorStopped], Left Stopped)
  (Nothing, Just CompressorOn) -> prepend CompressorStarted (phases (Just now))
  (start, _) -> phases start
  where
    now = observedAt o
    prepend e (p', es, r) = (p', e : es, r)
    phases start =
      let beginning i given =
            let ps = phaseList given
             in ([BeganPhase i (NE.head ps)], Current i (NE.head ps) (NE.tail ps) now TargetDue Nothing)
          (begun, c0) = case (progressSteered p, progressPhase p) of
            (Just ps, c) -> beginning (maybe 0 ((+ 1) . currentIndex) c) ps
            (Nothing, Just c) -> ([], c)
            (Nothing, Nothing) -> beginning 0 (schedulePhases s)
          (advanced, current) = advance (scheduleRound s) start now c0
       in case current of
            Nothing -> (Progress start Nothing (Just now) Nothing, begun <> advanced, Left ScheduleDone)
            Just c ->
              let (es, cs) = commands (scheduleRound s) o c
               in (Progress start (Just c) (Just now) Nothing, begun <> advanced <> es, Right cs)

-- | Ends phases until one runs on; Nothing where the last ended.
advance :: PositiveSeconds -> Maybe SinceBegun -> SinceBegun -> Current -> ([Event], Maybe Current)
advance r start now c
  | ended = case currentLater c of
      next : later ->
        let i = currentIndex c + 1
         in first (BeganPhase i next :) (advance r start now (Current i next later now TargetDue Nothing))
      [] -> ([], Nothing)
  | otherwise = ([], Just c)
  where
    ended = case phaseEnd (currentPhase c) of
      Ends AtStart -> isJust start
      Ends (AfterStart span') -> maybe False (\t -> passed r span' t now) start
      Ends (For span') -> passed r span' (currentBegan c) now
      AtStop -> False

-- | The current phase's commands, in the order they go out.
commands :: PositiveSeconds -> Observation -> Current -> ([Event], [Command])
commands r o c = (es, target <> surplus)
  where
    ph = currentPhase c
    now = observedAt o
    target = [Command PvTarget (Real t) | TargetDue <- [currentTarget c], Just t <- [phaseTarget ph]]
    limit = [Command HeatPumpPowerLimit (Real l) | Just l <- [phaseLimit ph]]
    every = fromMaybe r (phaseEvery ph)
    due = maybe True (\t -> passed r every t now) (currentWrote c)
    (es, surplus)
      | not due = ([], [])
      | otherwise = case phaseSurplus ph of
          Constant x -> ([], limit <> [Command PvSurplus (Real x)])
          Export pv b -> case observedDraw o of
            Nothing -> ([NoDraw PvSurplus], [])
            Just d ->
              let w = bounded b (hundredths (pv - d))
               in ([Exported (Computation pv d (pv - d) w)], limit <> [Command PvSurplus (Real w)])

-- | The finals, in the order they go out: 88, then 4108, then 74.
--
-- 88 goes first: a negative target left standing beside the final 74 could
-- keep the pump drawing from the grid. 4108 goes before 74: a limit left
-- standing caps every run until the controller restarts, and -1 is its
-- default.
finalCommands :: Finals -> [Command]
finalCommands f =
  [ Command PvTarget (Real (finalTarget f)),
    Command HeatPumpPowerLimit (Real (finalLimit f)),
    Command PvSurplus (Real (finalSurplus f))
  ]

-- | Whether a span from one round has passed by another; see 'step'.
passed :: PositiveSeconds -> PositiveSeconds -> SinceBegun -> SinceBegun -> Bool
passed round' span' (SinceBegun from) (SinceBegun to) =
  to - from >= (fromIntegral periods - 0.5) * fromIntegral p
  where
    p = wholeSeconds round'
    periods = (wholeSeconds span' + p - 1) `div` p

-- | To the nearest 0.01, a half to the even hundredth, as 'round' does: so
-- 0.125 becomes 0.12. Rarely met, since few halves are exact in a 'Double'.
hundredths :: Double -> Double
hundredths x = fromInteger (round (x * 100)) / 100

-- | The phase's bounds, then 74's range, which a phase without a bound on
-- one side leaves the only bound there.
bounded :: Bounds -> Double -> Double
bounded b = clampTo surplusRange . maybe id min (boundMax b) . maybe id max (boundMin b)
