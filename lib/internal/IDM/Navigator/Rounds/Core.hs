{-# LANGUAGE AllowAmbiguousTypes #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  IDM.Navigator.Rounds.Core
-- Description :  The part of rounds that does not depend on their channel
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A part of a program names a need: the requests it asks, each by a key of
-- its channel, how often, and what it does with the round. Rounds start
-- every 'Period', and a need is due 'Every' so many of them. A round asks
-- the union of the needs due in it once, through a link, each key once, and
-- hands each need what it named.
--
-- This module holds the rounds of both channels, over a channel's key, of
-- type @k@, the session's view, @v@, what a request answers, @a@, and the
-- round's mark, of type @mark@: what a round asked, the events it reports,
-- one round, the needs, and the loop that starts a round every period, on
-- any clock and any sleep. A function that compares keys takes the
-- projection, of type @k -> j@, by which a channel tells two keys the same.
-- "IDM.Navigator.Rounds" for Modbus and "IDM.Navigator.Web.Rounds" for the
-- web backend name these types for their channel, bind its projection, and
-- re-export what a consumer needs of this module; Modbus marks a round by
-- its outage.
module IDM.Navigator.Rounds.Core
  ( -- * A round
    AskedOver (..),
    RoundOver (..),
    askedAt,
    restrict,
    RoundEventOver (..),

    -- * Asking one round
    RoundRequestsOver (..),
    readRound,

    -- * Needs
    Period,
    period,
    Every,
    every,
    everyRounds,
    NeedOver (..),
    need,
    needEvery,
    dueAt,
    needed,
    handOver,

    -- * Round after round
    neededRound,
    roundsOver,
    everyPeriod,
  )
where

import Data.Function (on)
import Data.List (find, nubBy)
import Data.Maybe (isJust)
import GHC.TypeNats (KnownNat)
import IDM.Navigator.Duration (Clocks (..), Positive, PositiveNatural, PositiveSeconds, addInstant, diffInstant, fromPositiveNatural, positiveNatural, positiveNaturalOf, toDuration)
import IDM.Navigator.Link.Core (Exchange (..), LinkEventOn, Reply (..), SentAt, aroundReply, replyKept, sentNow)

-- | One request of a round: what was asked, when, on which session, and
-- what came back. A session is seen as its view, a parameter so that the
-- test suite can ask a round of a fake.
data AskedOver k v a = Asked
  { askedKey :: k,
    -- | when the link sent the request, after its wait for another request
    -- and the pause after it; where it sent nothing, when the request was
    -- asked of it. Its 'IDM.Navigator.Link.Core.sentLocal' is the stamp of
    -- its capture line.
    askedTime :: SentAt,
    -- | the session the request went out on, and what came back; 'Nothing'
    -- where no session was open, so nothing was sent
    askedSent :: Maybe (v, a)
  }
  deriving (Show, Eq)

-- | A round.
data RoundOver k v a mark = Round
  { -- | every key asked, each once, in the order given
    roundReads :: [AskedOver k v a],
    -- | the session the round's last request went out on, where that
    -- request did not end it; 'Nothing' if it was lost or none could be
    -- opened
    roundSession :: Maybe v,
    -- | what the channel says of the round by its requests, which
    -- 'restrict' keeps
    roundMark :: mark
  }
  deriving (Show, Eq)

-- | The request of the round of the key given, by the projection given,
-- where the round asked it.
askedAt :: (Eq j) => (k -> j) -> RoundOver k v a mark -> j -> Maybe (AskedOver k v a)
askedAt key r j = find ((== j) . key . askedKey) (roundReads r)

-- | The round with the requests of the keys given only, by the projection
-- given, and its mark.
restrict :: (Eq j) => (k -> j) -> [k] -> RoundOver k v a mark -> RoundOver k v a mark
restrict key named r = r {roundReads = filter ((`elem` map key named) . key . askedKey) (roundReads r)}

-- | What a round reports as it goes, so that a capture can print each
-- request when it is answered, and a session's opening and loss are in the
-- stream; on sessions that fail to open for reasons of type @o@ and end for
-- reasons of type @e@.
data RoundEventOver k v a o e
  = -- | a request, as the round asked it
    ReadDone (AskedOver k v a)
  | -- | what the link did with its session: before a request, or, as a
    -- 'IDM.Navigator.Link.Core.SessionDropped', after the request that
    -- ended it. A round whose request found no session, or lost it, asks
    -- nothing more.
    LinkDid (LinkEventOn v o e)
  deriving (Show, Eq)

-- | The requests a round is made of.
data RoundRequestsOver m k v a o e = RoundRequests
  { -- | a request through the link
    askThrough :: k -> m (Reply v o e a),
    -- | the clocks a request is stamped by, where the link sent nothing,
    -- and the rounds are timed by
    roundClocks :: Clocks m
  }

-- | One round: ask every key given in order, each once by the projection
-- given, through the link, report each request as it is answered, after
-- what the link did before it, and before a loss it caused, and mark the
-- round by the function given.
--
-- A request that found no session, or whose failure ended the connection,
-- leaves the requests after it unasked, each in the round.
readRound ::
  (Monad m, Eq j) =>
  (k -> j) ->
  (RoundOver k v a () -> mark) ->
  RoundRequestsOver m k v a o e ->
  (RoundEventOver k v a o e -> m ()) ->
  [k] ->
  m (RoundOver k v a mark)
readRound key markOf requests report = go True Nothing [] . nubBy ((==) `on` key)
  where
    go _ held done [] = let r = Round (reverse done) held () in pure r {roundMark = markOf r}
    go False _ done (k : ks) = do
      a <- now >>= \t -> reported (Asked k t Nothing)
      go False Nothing (a : done) ks
    go True _ done (k : ks) = do
      t <- now
      reply <- askThrough requests k
      a <- aroundReply (report . LinkDid) reply . reported $ case replyResult reply of
        Left _ -> Asked k t Nothing
        Right x -> Asked k (exchangeSent x) (Just (exchangeSession x, exchangeResult x))
      go (isJust (replyKept reply)) (replyKept reply) (a : done) ks
    now = sentNow (roundClocks requests)
    reported a = a <$ report (ReadDone a)

-- | The time from the start of one round to the start of the next, a
-- whole number of seconds, at least 1.
newtype Period = Period PositiveSeconds
  deriving (Show, Eq, Ord)

-- | A period of the seconds given.
period :: PositiveSeconds -> Period
period = Period

-- | How often a need is due: in every so many rounds, the first round
-- included, so every so many periods. A round that overran its period
-- delays the next, which counts as one all the same.
newtype Every = Every PositiveNatural
  deriving (Show, Eq, Ord)

-- | In every so many rounds as the literal given, @every \@6@, which does
-- not compile for 0.
every :: forall n. (KnownNat (Positive n)) => Every
every = Every (positiveNaturalOf @n)

-- | In every so many rounds as given, where that is at least 1.
everyRounds :: Integer -> Maybe Every
everyRounds = fmap Every . positiveNatural

-- | A part of a program: the requests it asks, by their keys of type @k@,
-- how often, and what it does with a round of type @r@.
data NeedOver k r = Need Every [k] (r -> IO ())

-- | A need of the keys given, due in every round, which a round hands
-- what it asked of those keys, and of no others, and its mark.
need :: [k] -> (r -> IO ()) -> NeedOver k r
need = needEvery (every @1)

-- | 'need', due in every so many rounds only.
needEvery :: Every -> [k] -> (r -> IO ()) -> NeedOver k r
needEvery = Need

-- | The needs due in the round of the number given, the first round being
-- 0.
dueAt :: Int -> [NeedOver k r] -> [NeedOver k r]
dueAt n = filter (\(Need (Every k) _ _) -> toInteger n `mod` toInteger (fromPositiveNatural k) == 0)

-- | The keys a round of the needs asks: every one some need names, each
-- once by the projection given, in the order of first mention.
needed :: (Eq j) => (k -> j) -> [NeedOver k r] -> [k]
needed key needs = nubBy ((==) `on` key) (concat [ks | Need _ ks _ <- needs])

-- | Hand a need what the round asked of the keys it named, by the
-- projection given.
handOver :: (Eq j) => (k -> j) -> RoundOver k v a mark -> NeedOver k (RoundOver k v a mark) -> IO ()
handOver key r (Need _ named handle) = handle (restrict key named r)

-- | The round of the number given, the first being 0: ask, by the function
-- given, what the needs due in it name, then the keys given, each once by
-- the projection given, and hand each of those needs its part.
neededRound ::
  (Eq j) =>
  (k -> j) ->
  ([k] -> IO (RoundOver k v a mark)) ->
  [NeedOver k (RoundOver k v a mark)] ->
  [k] ->
  Int ->
  IO (RoundOver k v a mark)
neededRound key ask needs besides n = do
  let ns = dueAt n needs
  r <- ask (needed key ns <> besides)
  r <$ mapM_ (handOver key r) ns

-- | Round after round, every period, on the clocks given, until an
-- exception, each a 'neededRound' of the needs.
roundsOver ::
  (Eq j) =>
  (k -> j) ->
  Clocks IO ->
  ([k] -> IO (RoundOver k v a mark)) ->
  Period ->
  [NeedOver k (RoundOver k v a mark)] ->
  IO b
roundsOver key c ask p needs =
  everyPeriod c p () $ \n () -> Right () <$ neededRound key ask needs [] n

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
everyPeriod c (Period p) s0 oneRound = monotonic c >>= go 0 s0
  where
    duration = toDuration p
    go n s due = do
      now <- monotonic c
      sleep c (max 0 (diffInstant due now))
      oneRound n s >>= \case
        Left a -> pure a
        Right s' -> monotonic c >>= go (n + 1) s' . max (addInstant duration due)
