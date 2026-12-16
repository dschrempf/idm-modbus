-- |
-- Module      :  IDM.Navigator.Duration
-- Description :  Durations where the base library takes microseconds, and the monotonic clock
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Every duration of the package is a 'NominalDiffTime'. 'threadDelay' and
-- 'timeout' take microseconds instead, and this module is the one place
-- that converts. An instant on the monotonic clock is a 'NominalDiffTime'
-- too, since an unspecified origin, as 'Data.Time.Clock.POSIX.POSIXTime' is
-- since the epoch, so that the difference of two is a duration and an
-- instant plus a duration an instant.
module IDM.Navigator.Duration
  ( microseconds,
    delayFor,
    timeoutAfter,
    monotonicNow,
  )
where

import Control.Concurrent (threadDelay)
import Data.Fixed (Fixed (..))
import Data.Time (NominalDiffTime, secondsToNominalDiffTime)
import GHC.Clock (getMonotonicTimeNSec)
import System.Timeout (timeout)

-- | The microseconds of a duration, rounded up, so that a wait is never
-- shorter than asked, and held within 'Int', so that a long one is not
-- wrapped into a short or a negative one.
microseconds :: NominalDiffTime -> Int
microseconds d = fromInteger (max (toInteger (minBound :: Int)) (min (toInteger (maxBound :: Int)) (ceiling (d * 1000000))))

-- | 'threadDelay' for the duration given; none for one not positive.
delayFor :: NominalDiffTime -> IO ()
delayFor = threadDelay . microseconds

-- | 'timeout' after the duration given. As 'timeout', a negative duration
-- waits forever and a zero one not at all.
timeoutAfter :: NominalDiffTime -> IO a -> IO (Maybe a)
timeoutAfter = timeout . microseconds

-- | The monotonic clock, to the nanosecond.
monotonicNow :: IO NominalDiffTime
monotonicNow = secondsToNominalDiffTime . MkFixed . (* 1000) . toInteger <$> getMonotonicTimeNSec
