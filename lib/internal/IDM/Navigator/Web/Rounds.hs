-- |
-- Module      :  IDM.Navigator.Web.Rounds
-- Description :  Asking what every part of a program needs of the web backend, round after round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What "IDM.Navigator.Rounds" is for Modbus, for the web backend. A part of
-- a program names its 'Need', the queries it asks and how often, 'Every'
-- so many rounds of the 'Period'. A round asks the union of the needs due
-- in it once, through a web link ("IDM.Navigator.Web.Link"), and hands each
-- part the answers to the queries it named.
--
-- Each query takes the link's lock for itself, so another part of the
-- program, the hold of the installer level among them, may ask between two
-- of them. A round whose query found no session, as where the backend is
-- unreachable, or lost it, asks nothing more, as a Modbus round does, and
-- each query it cost is in the round, unasked; the next round's first
-- query has the link open a new one. A query refused or not recognized
-- lets it go on.
--
-- Nothing here prints. What a round does as it goes, a query, and what the
-- link did with its session, is a 'RoundEvent', handed to a callback as it
-- happens.
--
-- Its names are those of "IDM.Navigator.Rounds", whose round, events,
-- needs and loop of rounds it shares, from "IDM.Navigator.Rounds.Core",
-- named here for queries; a web round's mark is @()@. Import one of the two
-- qualified where both are in scope.
module IDM.Navigator.Web.Rounds
  ( -- * A round
    AskedOver (..),
    AskedOn,
    Asked,
    RoundOver (..),
    RoundOn,
    Round,
    restrict,
    RoundEventOver (..),
    RoundEventOn,
    RoundEvent,

    -- * Asking one round
    RoundRequestsOver (..),
    RoundRequests,
    Clocks (..),
    systemClocks,
    Instant (..),
    diffInstant,
    addInstant,
    roundRequestsOn,
    readRound,

    -- * Round after round
    Period,
    period,
    PositiveSeconds,
    positiveSeconds,
    positiveSecondsOf,
    Every,
    every,
    everyRounds,
    NeedOn,
    Need,
    need,
    needEvery,
    dueAt,
    needed,
    handOver,
    rounds,
    roundsWith,
  )
where

import Data.Aeson (Value)
import IDM.Navigator.Duration (Clocks (..), Instant (..), PositiveSeconds, addInstant, diffInstant, positiveSeconds, positiveSecondsOf, systemClocks)
import IDM.Navigator.Rounds.Core (AskedOver (..), Every, NeedOver, Period, RoundEventOver (..), RoundOver (..), RoundRequestsOver (..), dueAt, every, everyRounds, need, needEvery, period)
import qualified IDM.Navigator.Rounds.Core as Core
import IDM.Navigator.Web.Link (LinkOn, ask)
import IDM.Navigator.Web.Query (Query)
import IDM.Navigator.Web.Session (Ending, Failure, OpenFailure, SessionView)

-- | One query of a round, with every message that arrived until the
-- answer, as 'IDM.Navigator.Web.Session.ask' returns them.
type AskedOn v = AskedOver Query v (Either Failure [Value])

type Asked = AskedOn SessionView

-- | A round of queries, which the web marks by nothing.
type RoundOn v = RoundOver Query v (Either Failure [Value]) ()

type Round = RoundOn SessionView

-- | The round with the answers to the queries given only.
restrict :: [Query] -> RoundOn v -> RoundOn v
restrict = Core.restrict id

-- | What a round reports as it goes.
type RoundEventOn v = RoundEventOver Query v (Either Failure [Value]) OpenFailure Ending

type RoundEvent = RoundEventOn SessionView

-- | The requests a round is made of: a query through the link, and the
-- clocks.
type RoundRequests m v = RoundRequestsOver m Query v (Either Failure [Value]) OpenFailure Ending

-- | The requests of a round through the link given.
roundRequestsOn :: LinkOn s v -> RoundRequests IO v
roundRequestsOn link = RoundRequests (ask link) systemClocks

-- | One round: ask every query given in order, each once, through the link,
-- as 'Core.readRound' does. A query refused or not recognized lets the
-- round go on.
readRound :: (Monad m) => RoundRequests m v -> (RoundEventOn v -> m ()) -> [Query] -> m (RoundOn v)
readRound = Core.readRound id (const ())

-- | A part of a program: the queries it asks, how often, and what it does
-- with the answers.
type NeedOn v = NeedOver Query (RoundOn v)

type Need = NeedOn SessionView

-- | The queries a round of the needs asks: every one some need names, each
-- once, in the order of first mention.
needed :: [NeedOn v] -> [Query]
needed = Core.needed id

-- | Hand a need the answers of a round to the queries it named.
handOver :: RoundOn v -> NeedOn v -> IO ()
handOver = Core.handOver id

-- | Round after round, every period, through the link, until an exception.
rounds :: LinkOn s v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
rounds link = roundsWith (roundRequestsOn link)

-- | Round after round, every period, until an exception, each asking what
-- the needs due in it name.
--
-- The first round begins at once. A round that overran its period starts the
-- next at once, without catching up.
roundsWith :: RoundRequests IO v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
roundsWith requests report = Core.roundsOver id (roundClocks requests) (readRound requests report)
