-- |
-- Module      :  IDM.Navigator.Schedule
-- Description :  A schedule of writes to 74, 88 and 4108
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What @idm-drive@ runs: phases that write the PV surplus 74, its target 88
-- and the power limit 4108, each until a time or until the compressor
-- starts or stops, and the values all three get on every exit. A schedule
-- is written before a run, and a person may change its phases while it
-- runs; it is no strategy, so it lives in a private sublibrary and the
-- package does not expose it. @IDM.Navigator.Schedule.Parse@ reads one
-- from a file, and a change, @IDM.Navigator.Schedule.Step@ runs it round
-- by round, @IDM.Navigator.Schedule.Drive@ makes it a drive, and
-- @IDM.Navigator.Schedule.Control@ is the socket a change comes on.
module IDM.Navigator.Schedule
  ( Schedule (..),
    roundPeriod,
    Seconds (..),
    duration,
    Finals (..),
    Phase (..),
    Surplus (..),
    Bounds (..),
    End (..),

    -- * What a schedule may write
    Range (..),
    surplusRange,
    targetRange,
    limitRange,
    clampTo,
  )
where

import Data.List.NonEmpty (NonEmpty)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Register (Register)
import IDM.Navigator.Rounds (Period (..))

-- | A schedule is valid as 'IDM.Navigator.Schedule.Parse.parseSchedule' makes
-- it, the only thing that builds one. It holds four rules the types allow
-- a schedule to break:
--
-- * 'AtStop' ends the last phase only: a run ends with it, and
--   @IDM.Navigator.Schedule.Step@ never moves past it, so a phase after one
--   would never run;
-- * an export's 'boundMin' is at most its 'boundMax';
-- * a phase's 'phaseEvery' is at least 'scheduleRound';
-- * every 'Seconds' is positive.
--
-- Its numbers in kW are finite too, and each lies in the 'Range' of its
-- register: a value of 74 in 'surplusRange', and an export's PV and bounds
-- too, a value of 88 in 'targetRange', one of 4108 in 'limitRange'.
data Schedule = Schedule
  { -- | the period of the rounds, shared by the watch and the driver
    scheduleRound :: Seconds,
    -- | the registers recorded each round, beside those the driver reads
    -- itself, 1100 and 4122
    scheduleWatch :: [Register],
    scheduleFinal :: Finals,
    schedulePhases :: NonEmpty Phase
  }
  deriving (Show, Eq)

-- | The period of the rounds.
roundPeriod :: Schedule -> Period
roundPeriod = Period . duration . scheduleRound

-- | A span of whole seconds, positive, as a schedule states it.
newtype Seconds = Seconds Int
  deriving (Show, Eq, Ord)

-- | The span as a duration.
duration :: Seconds -> NominalDiffTime
duration (Seconds n) = fromIntegral n

-- | The values written on every exit, in the order of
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

data Phase = Phase
  { -- | what goes to 74
    phaseSurplus :: Surplus,
    -- | the time between writes of 74; the round's where absent
    phaseEvery :: Maybe Seconds,
    -- | to 88 in the phase's first round, and again in each after it until
    -- a write of it went out, in kW; absent, 88 is left as it stands
    phaseTarget :: Maybe Double,
    -- | to 4108 before every write of 74, in kW; absent, 4108 is not written
    phaseLimit :: Maybe Double,
    phaseEnd :: End
  }
  deriving (Show, Eq)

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

-- | Bounds of an export, in kW; @min = 0@ alone is evcc's @max(0, ·)@.
data Bounds = Bounds
  { boundMin :: Maybe Double,
    boundMax :: Maybe Double
  }
  deriving (Show, Eq)

-- | When a phase ends.
data End
  = -- | in the round the compressor starts, or at once after it has
    AtStart
  | -- | with the run, when the compressor stops; only the last phase
    AtStop
  | -- | so long after the run's start
    AfterStart Seconds
  | -- | so long after the phase's first round
    For Seconds
  deriving (Show, Eq)

-- | The values a schedule may write to a register, in kW, both ends
-- included. None of 74, 88 and 4108 has a range in the table, so a write
-- enforces none; these are a choice, wide enough for any run so far and
-- narrow enough to refuse a slip such as @100@ for @1.00@.
data Range = Range
  { rangeMin :: Double,
    rangeMax :: Double
  }
  deriving (Show, Eq)

-- | 74's: -1 ends a charge as any value below 0 does, and 4 lies above the
-- highest draw measured, 3.9 kW
-- (@doc\/verification\/2026-11-06-pv-surplus-own-draw.md@).
surplusRange :: Range
surplusRange = Range (-1) 4

-- | 88's: the values tried, -1 to 0, had no effect on a PV run.
targetRange :: Range
targetRange = Range (-1) 1

-- | 4108's: -1, its default, sets no limit, and 4 lies above the highest
-- draw measured, as 74's does.
limitRange :: Range
limitRange = Range (-1) 4

-- | The value brought into the range.
clampTo :: Range -> Double -> Double
clampTo (Range lo hi) = min hi . max lo
