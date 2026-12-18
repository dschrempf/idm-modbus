{-# LANGUAGE AllowAmbiguousTypes #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- |
-- Module      :  IDM.Navigator.Rounds.Core
-- Description :  The part of rounds that does not depend on their channel
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A part of a program names a need: the requests it asks, each by a key of
-- its channel, how often, and what it does with the round. Rounds start
-- every 'Period', and a need is due 'Every' so many of them. This module
-- holds what the rounds of both channels share: the needs, which are due in
-- a round, the union of what they ask, and the loop that starts a round
-- every period, on any clock and any sleep. A channel's round, which asks
-- the link, and how it stops, stay in "IDM.Navigator.Rounds" for Modbus and
-- "IDM.Navigator.Web.Rounds" for the web backend, which re-export what a
-- consumer needs of this module.
module IDM.Navigator.Rounds.Core
  ( -- * Needs
    Period (..),
    Every,
    every,
    everyRounds,
    NeedOver (..),
    needEvery,
    dueAt,
    needed,
    handOver,

    -- * Round after round
    everyPeriod,
  )
where

import Data.Function (on)
import Data.List (nubBy)
import Data.Proxy (Proxy (..))
import Data.Time (NominalDiffTime)
import GHC.TypeNats (KnownNat, natVal)
import IDM.Navigator.Duration (Clocks (..), Positive, addInstant, diffInstant)
import Numeric.Natural (Natural)

-- | The time from the start of one round to the start of the next.
newtype Period = Period NominalDiffTime
  deriving (Show, Eq, Ord)

-- | How often a need is due: in every so many rounds, the first round
-- included, so every so many periods. A round that overran its period
-- delays the next, which counts as one all the same. The number is at
-- least 1.
newtype Every = Every Natural
  deriving (Show, Eq, Ord)

-- | In every so many rounds as the literal given, @every \@6@, which does
-- not compile for 0.
every :: forall n. (KnownNat (Positive n)) => Every
every = Every (natVal (Proxy :: Proxy (Positive n)))

-- | In every so many rounds as given, where that is at least 1.
everyRounds :: Integer -> Maybe Every
everyRounds n
  | n > 0 = Just (Every (fromInteger n))
  | otherwise = Nothing

-- | A part of a program: the requests it asks, by their keys of type @k@,
-- how often, and what it does with a round of type @r@.
data NeedOver k r = Need Every [k] (r -> IO ())

-- | A need of the keys given, due in every so many rounds.
needEvery :: Every -> [k] -> (r -> IO ()) -> NeedOver k r
needEvery = Need

-- | The needs due in the round of the number given, the first round being
-- 0.
dueAt :: Int -> [NeedOver k r] -> [NeedOver k r]
dueAt n = filter (\(Need (Every k) _ _) -> toInteger n `mod` toInteger k == 0)

-- | The keys a round of the needs asks: every one some need names, each
-- once by the projection given, in the order of first mention.
needed :: (Eq j) => (k -> j) -> [NeedOver k r] -> [k]
needed key needs = nubBy ((==) `on` key) (concat [ks | Need _ ks _ <- needs])

-- | Hand a need the round, restricted by the function given to the keys it
-- named.
handOver :: ([k] -> r -> r) -> r -> NeedOver k r -> IO ()
handOver restrictTo r (Need _ named handle) = handle (restrictTo named r)

-- | Round after round, every period, from the state given, until a round
-- answers 'Left'. A round is handed its number, the first being 0, and the
-- state the round before it left.
--
-- The first round begins at once. A round that overran its period starts
-- the next at once, without catching up.
everyPeriod ::
  (Monad m) =>
  -- | its 'monotonic' clock and its 'sleep'
  Clocks m ->
  Period ->
  s ->
  (Int -> s -> m (Either a s)) ->
  m a
everyPeriod c (Period period) s0 oneRound = monotonic c >>= go 0 s0
  where
    go n s due = do
      now <- monotonic c
      sleep c (max 0 (diffInstant due now))
      oneRound n s >>= \case
        Left a -> pure a
        Right s' -> monotonic c >>= go (n + 1) s' . max (addInstant period due)
