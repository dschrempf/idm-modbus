{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Hour
-- Description :  Waiting for the hour to turn before a write that depends on it
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The code of the installer level is spelled from the controller's clock and
-- changes on the hour, so a write that sends it, or one that moves that
-- clock, waits where the hour turns too soon. What the writes of
-- "IDM.Navigator.Web.Level" and "IDM.Navigator.Web.Clock" share of that;
-- each exports 'HourStep'.
module IDM.Navigator.Web.Hour
  ( HourStep (..),
    hourMargin,
    untilTheHour,
    waitingForTheHour,
  )
where

import Data.Time (LocalTime (..), NominalDiffTime, TimeOfDay (..))
import IDM.Navigator.Duration (delayFor)
import IDM.Navigator.Web.Connection (Failure (..), Pace (..), andThen)

-- | What a write that waits for the hour came to without its wait.
data HourStep a
  = -- | the hour turns in the time given, too soon for the write: nothing
    -- was sent, and the write's second step sends it once the hour has
    -- turned
    HourTurnsIn NominalDiffTime
  | StepDone a
  deriving (Show, Eq)

-- | How close to the hour a status read is too close for a write it
-- decides: the request may arrive that much later, by the answer's way
-- back, the pause and the send, at most 'paceInterval' and twice
-- 'pacePatience'.
hourMargin :: Pace -> NominalDiffTime
hourMargin Pace {paceInterval = interval, pacePatience = patience} = interval + 2 * patience

-- | The time until the clock reaches the next full hour.
untilTheHour :: LocalTime -> NominalDiffTime
untilTheHour t = 3600 - realToFrac (fromIntegral (todMin tod * 60) + todSec tod)
  where
    tod = localTimeOfDay t

-- | The first step, and where the hour turns too soon, a wait and the
-- second.
waitingForTheHour :: IO (Either Failure (HourStep a)) -> IO (Either Failure a) -> IO (Either Failure a)
waitingForTheHour once afterTheHour = andThen once $ \case
  HourTurnsIn t -> delayFor t >> afterTheHour
  StepDone e -> pure (Right e)
