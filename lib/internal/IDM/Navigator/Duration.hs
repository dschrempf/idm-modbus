{-# LANGUAGE AllowAmbiguousTypes #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE UndecidableInstances #-}

-- |
-- Module      :  IDM.Navigator.Duration
-- Description :  Durations where the base library takes microseconds, and the monotonic clock
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Every duration of the package is a 'NominalDiffTime'. 'threadDelay' and
-- 'timeout' take microseconds instead, and this module is the one place
-- that converts. An instant on the monotonic clock is an 'Instant', a time
-- since an unspecified origin: the duration between two is 'diffInstant',
-- and an instant a duration later 'addInstant', as 'Data.Time.diffUTCTime'
-- and 'Data.Time.addUTCTime' are for 'Data.Time.UTCTime'. It has no 'Num',
-- so that an instant is never taken for a duration. A requests record
-- takes the clocks it reads and the sleep it waits by as one 'Clocks',
-- which the test suite fakes, and 'systemClocks' are the host's.
-- 'pausedAfter' is the pause a connection waits after each request it sent,
-- which no exception cuts short or skips.
--
-- Where a person or a file states a duration, or the web backend takes
-- one, it is a whole number of seconds, positive or not negative as the
-- place requires: a 'PositiveSeconds' or a 'NonNegativeSeconds', built
-- only checked, and a 'NominalDiffTime' by 'toDuration' where it is used.
-- A 'PositiveNatural', built checked or from a literal that is not 0, is
-- what a 'PositiveSeconds' wraps, and what counts the rounds of an
-- 'IDM.Navigator.Rounds.Core.Every'.
module IDM.Navigator.Duration
  ( -- * Microseconds
    microseconds,
    delayFor,
    timeoutAfter,

    -- * A pause no exception cuts short
    pausedAfter,

    -- * The monotonic clock
    Instant (..),
    diffInstant,
    addInstant,
    monotonicNow,

    -- * The clocks of a requests record
    Clocks (..),
    systemClocks,
    hoistClocks,

    -- * Positive whole numbers
    PositiveNatural,
    positiveNatural,
    positiveNaturalOf,
    fromPositiveNatural,
    Positive,

    -- * Whole seconds
    PositiveSeconds,
    positiveSeconds,
    positiveSecondsOf,
    NonNegativeSeconds,
    nonNegativeSeconds,
    nonNegativeSecondsOf,
    WholeSeconds (..),
    toDuration,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (finally, uninterruptibleMask_)
import Data.Fixed (Fixed (..))
import Data.Proxy (Proxy (..))
import Data.Time (NominalDiffTime, ZonedTime, getZonedTime, secondsToNominalDiffTime)
import GHC.Clock (getMonotonicTimeNSec)
import GHC.TypeLits (ErrorMessage (..), TypeError)
import GHC.TypeNats (KnownNat, Nat, natVal)
import Numeric.Natural (Natural)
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

-- | Run the action, then wait the duration given by the sleep given, also
-- where the action throws, so that whatever follows, the exception's
-- handler among it, comes the duration later. The wait is uninterruptible:
-- an asynchronous exception thrown into it, as a signal's, is raised only
-- after it, and its thrower waits as long. A connection waits its pause so
-- after each request that may have gone out (@doc\/modbus.md@).
pausedAfter :: (NominalDiffTime -> IO ()) -> NominalDiffTime -> IO a -> IO a
pausedAfter sleepFor pause action = action `finally` uninterruptibleMask_ (sleepFor pause)

-- | An instant on the monotonic clock: the time since an unspecified
-- origin, which a fake clock may put where it likes. Only the difference of
-- two instants of one clock means anything.
newtype Instant = Instant NominalDiffTime
  deriving (Show, Eq, Ord)

-- | The duration from the second instant to the first, as
-- 'Data.Time.diffUTCTime': negative where the first is the earlier.
diffInstant :: Instant -> Instant -> NominalDiffTime
diffInstant (Instant a) (Instant b) = a - b

-- | The instant the duration after the one given, as 'Data.Time.addUTCTime'.
addInstant :: NominalDiffTime -> Instant -> Instant
addInstant d (Instant a) = Instant (a + d)

-- | The monotonic clock, to the nanosecond.
monotonicNow :: IO Instant
monotonicNow = Instant . secondsToNominalDiffTime . MkFixed . (* 1000) . toInteger <$> getMonotonicTimeNSec

-- | The clocks a requests record reads, and the sleep it waits by.
data Clocks m = Clocks
  { -- | the monotonic clock, for durations within the process
    monotonic :: m Instant,
    -- | wait the duration given; none for one not positive
    sleep :: NominalDiffTime -> m (),
    -- | the local time, for a stamp a person or another process reads
    local :: m ZonedTime
  }

-- | The host's: 'monotonicNow', 'delayFor' and 'getZonedTime'.
systemClocks :: Clocks IO
systemClocks = Clocks monotonicNow delayFor getZonedTime

-- | The same clocks in another monad.
hoistClocks :: (forall a. m a -> n a) -> Clocks m -> Clocks n
hoistClocks f c = Clocks (f (monotonic c)) (f . sleep c) (f (local c))

-- | A whole number, at least 1.
newtype PositiveNatural = PositiveNatural Natural
  deriving (Show, Eq, Ord)

-- | The number given, where it is positive.
positiveNatural :: Integer -> Maybe PositiveNatural
positiveNatural n
  | n > 0 = Just (PositiveNatural (fromInteger n))
  | otherwise = Nothing

-- | The literal given, @positiveNaturalOf \@6@, which does not compile for
-- 0.
positiveNaturalOf :: forall n. (KnownNat (Positive n)) => PositiveNatural
positiveNaturalOf = PositiveNatural (natVal (Proxy :: Proxy (Positive n)))

-- | The number, as a natural.
fromPositiveNatural :: PositiveNatural -> Natural
fromPositiveNatural (PositiveNatural n) = n

-- | A whole number of seconds, at least 1.
newtype PositiveSeconds = PositiveSeconds PositiveNatural
  deriving (Show, Eq, Ord)

-- | The seconds given, where they are positive.
positiveSeconds :: Integer -> Maybe PositiveSeconds
positiveSeconds = fmap PositiveSeconds . positiveNatural

-- | The seconds of the literal given, @positiveSecondsOf \@120@, which
-- does not compile for 0.
positiveSecondsOf :: forall n. (KnownNat (Positive n)) => PositiveSeconds
positiveSecondsOf = PositiveSeconds (positiveNaturalOf @n)

-- | A whole number of seconds, 0 or more.
newtype NonNegativeSeconds = NonNegativeSeconds Natural
  deriving (Show, Eq, Ord)

-- | The seconds given, where they are not negative.
nonNegativeSeconds :: Integer -> Maybe NonNegativeSeconds
nonNegativeSeconds n
  | n >= 0 = Just (NonNegativeSeconds (fromInteger n))
  | otherwise = Nothing

-- | The seconds of the literal given, @nonNegativeSecondsOf \@0@.
nonNegativeSecondsOf :: forall n. (KnownNat n) => NonNegativeSeconds
nonNegativeSecondsOf = NonNegativeSeconds (natVal (Proxy :: Proxy n))

-- | A whole number of seconds.
class WholeSeconds a where
  wholeSeconds :: a -> Natural

instance WholeSeconds PositiveSeconds where
  wholeSeconds (PositiveSeconds n) = fromPositiveNatural n

instance WholeSeconds NonNegativeSeconds where
  wholeSeconds (NonNegativeSeconds n) = n

-- | The seconds as a duration.
toDuration :: (WholeSeconds a) => a -> NominalDiffTime
toDuration = fromIntegral . wholeSeconds

-- | The literal given, where it is positive, and a type error for 0: a
-- constraint @KnownNat (Positive n)@ admits a positive literal only.
type family Positive (n :: Nat) :: Nat where
  Positive 0 = TypeError ('Text "0 is not positive")
  Positive n = n
