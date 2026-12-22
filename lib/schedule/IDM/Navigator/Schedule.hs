{-# LANGUAGE DeriveTraversable #-}

-- |
-- Module      :  IDM.Navigator.Schedule
-- Description :  A schedule of writes to 74, 88 and 4108
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What @idm-drive@ runs: phases that write the PV surplus 74, its target 88
-- and the power limit 4108, each until a time or until the compressor
-- starts or stops, and the values all three get on every exit after a
-- write. A schedule is written before a run, and a person may change its
-- phases while it runs; it is no strategy, so it lives in a private sublibrary and the
-- package does not expose it. @IDM.Navigator.Schedule.Parse@ reads one
-- from a file, and a change, @IDM.Navigator.Schedule.Step@ runs it round
-- by round, @IDM.Navigator.Schedule.Drive@ makes it a drive, and
-- @IDM.Navigator.Schedule.Control@ is the socket a change comes on.
module IDM.Navigator.Schedule
  ( Schedule (..),
    roundPeriod,
    Finals (..),
    Phases (..),
    phaseList,
    Phase (..),
    Surplus (..),
    Bounds,
    bounds,
    boundMin,
    boundMax,
    End (..),
    LastEnd (..),
    untilEnds,
    untilText,
    untilOf,

    -- * What a schedule may write
    -- $ranges
    surplusRange,
    targetRange,
    noLimit,
    limitFloor,
    limitRange,
    isLimit,
    clampTo,
  )
where

import Data.List (find)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NE
import IDM.Navigator.Duration (PositiveSeconds)
import IDM.Navigator.Register (Range (..), Register)
import IDM.Navigator.Rounds (Period, period)

-- | A schedule is valid as 'IDM.Navigator.Schedule.Parse.parseSchedule' makes
-- it, the only thing that builds one. It holds a rule the types allow a
-- schedule to break: a phase's 'phaseEvery' is at least 'scheduleRound'.
--
-- Its numbers in kW are finite too, and each lies in the 'Range' of its
-- register: a value of 74 in 'surplusRange', and an export's PV and bounds
-- too, a value of 88 in 'targetRange'. One of 4108 is 'noLimit' or lies in
-- 'limitRange', as 'isLimit' says.
data Schedule = Schedule
  { -- | the period of the rounds, shared by the watch and the driver
    scheduleRound :: PositiveSeconds,
    -- | the registers recorded each round, beside those the driver reads
    -- itself, @IDM.Navigator.Schedule.Drive.observedRegisters@
    scheduleWatch :: [Register],
    scheduleFinal :: Finals,
    schedulePhases :: Phases
  }
  deriving (Show, Eq)

-- | A schedule's phases, in the file's order. Only the last may end with
-- the run, 'AtStop': @IDM.Navigator.Schedule.Step@ never moves past such a
-- phase, so one after it would never run.
data Phases = Phases
  { -- | every phase but the last
    phasesBefore :: [Phase End],
    phasesLast :: Phase LastEnd
  }
  deriving (Show, Eq)

-- | The phases in order, each with its end as the last's may be.
phaseList :: Phases -> NonEmpty (Phase LastEnd)
phaseList (Phases before final) = NE.prependList (map (fmap Ends) before) (final :| [])

-- | The period of the rounds.
roundPeriod :: Schedule -> Period
roundPeriod = period . scheduleRound

-- | The values written on every exit after a write, in the order of
-- @IDM.Navigator.Schedule.Step.finalCommands@.
data Finals = Finals
  { -- | to 74, in kW
    finalSurplus :: Double,
    -- | to 88, in kW
    finalTarget :: Double,
    -- | to 4108, in kW
    finalLimit :: Double
  }
  deriving (Show, Eq)

-- | A phase, ended by an @e@: an 'End', or a 'LastEnd' for the last one.
data Phase e = Phase
  { -- | what goes to 74
    phaseSurplus :: Surplus,
    -- | the time between writes of 74; the round's where absent
    phaseEvery :: Maybe PositiveSeconds,
    -- | to 88 in the phase's first round, and again in each after it until
    -- a write of it went out, in kW; absent, 88 is left as it stands
    phaseTarget :: Maybe Double,
    -- | to 4108 before every write of 74, in kW; absent, 4108 is not written
    phaseLimit :: Maybe Double,
    phaseEnd :: e
  }
  deriving (Show, Eq, Functor, Foldable, Traversable)

data Surplus
  = -- | the same value every time, in kW
    Constant Double
  | -- | the export a meter would see with this PV and the pump as the only
    -- load: 'exportPv' less the round's 4122, rounded to 0.01 kW and then
    -- bounded, by 'exportBounds' and by 'surplusRange', so a bound holds
    -- exactly
    Export
      { -- | in kW
        exportPv :: Double,
        exportBounds :: Bounds
      }
  deriving (Show, Eq)

-- | Bounds of an export, in kW, the lower at most the upper; @min = 0@
-- alone is evcc's @max(0, ·)@. 'bounds' builds them.
data Bounds = MkBounds (Maybe Double) (Maybe Double)
  deriving (Show, Eq)

-- | The bounds from a lower and an upper one, each where given; 'Nothing'
-- where the lower lies above the upper.
bounds :: Maybe Double -> Maybe Double -> Maybe Bounds
bounds lo hi = case (lo, hi) of
  (Just l, Just h) | not (l <= h) -> Nothing
  _ -> Just (MkBounds lo hi)

-- | The lower bound, where there is one.
boundMin :: Bounds -> Maybe Double
boundMin (MkBounds lo _) = lo

-- | The upper bound, where there is one.
boundMax :: Bounds -> Maybe Double
boundMax (MkBounds _ hi) = hi

-- | When a phase ends that is not the last.
data End
  = -- | in the round the compressor starts, or at once after it has
    AtStart
  | -- | so long after the run's start
    AfterStart PositiveSeconds
  | -- | so long after the phase's first round
    For PositiveSeconds
  deriving (Show, Eq)

-- | When the last phase ends.
data LastEnd
  = -- | as any other phase may
    Ends End
  | -- | with the run, when the compressor stops
    AtStop
  deriving (Show, Eq)

-- | The ends a phase states by its @until@.
untilEnds :: [LastEnd]
untilEnds = [Ends AtStart, AtStop]

-- | An end as a phase's @until@ spells it, in a schedule and a drive file,
-- where the phase states it so.
untilText :: LastEnd -> Maybe String
untilText e = case e of
  Ends AtStart -> Just "start"
  AtStop -> Just "stop"
  Ends (AfterStart _) -> Nothing
  Ends (For _) -> Nothing

-- | The end a phase's @until@ states, as 'untilText' spells it.
untilOf :: String -> Maybe LastEnd
untilOf s = find ((== Just s) . untilText) untilEnds

-- $ranges
-- The values a schedule may write to a register, in kW, both ends
-- included. None of 74, 88 and 4108 has a range in the table, so a write
-- enforces none; these are a choice, wide enough for any run so far and
-- narrow enough to refuse a slip such as @100@ for @1.00@.

-- | 74's: -1 ends a charge as any value below 0 does, and 4 lies above the
-- highest draw measured, 3.9 kW
-- (@doc\/verification\/2026-11-06-pv-surplus-own-draw.md@).
surplusRange :: Range
surplusRange = Range (-1) 4

-- | 88's: the values tried, -1 to 0, had no effect on a PV run.
targetRange :: Range
targetRange = Range (-1) 1

-- | 4108's default, which sets no limit.
noLimit :: Double
noLimit = -1

-- | The lowest limit a schedule may write to 4108: one below it ends the
-- run at once (@doc\/pv-control.md@, "The power limit at 4108").
limitFloor :: Double
limitFloor = 1

-- | The limits a schedule may write to 4108, beside 'noLimit': 4 lies above
-- the highest draw measured, as 74's does.
limitRange :: Range
limitRange = Range limitFloor 4

-- | Whether a schedule may write the value to 4108: 'noLimit', or a limit
-- in 'limitRange'.
isLimit :: Double -> Bool
isLimit x = x == noLimit || (x >= rangeMinimum limitRange && x <= rangeMaximum limitRange)

-- | The value brought into the range.
clampTo :: Range -> Double -> Double
clampTo (Range lo hi) = min hi . max lo
