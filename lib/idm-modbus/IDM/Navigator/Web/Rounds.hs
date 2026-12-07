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
-- program, the hold of the Fachmann level among them, may ask between two
-- of them. A round whose query found no session, as where the backend is
-- unreachable, asks nothing more, and each query it cost is in the round,
-- unasked; the next round's first query has the link open a new one. Unlike
-- a Modbus round, a round goes on after a query that lost its session: the
-- link opens a new one for the next query. A query refused or not
-- recognized lets it go on as well.
--
-- Nothing here prints. What a round does as it goes, a query, and what the
-- link did with its session, is a 'RoundEvent', handed to a callback as it
-- happens.
--
-- Its names are those of "IDM.Navigator.Rounds", whose needs and loop of
-- rounds it shares: import one of the two qualified where both are in
-- scope.
module IDM.Navigator.Web.Rounds
  ( -- * A round
    AskedOn (..),
    Asked,
    RoundOn (..),
    Round,
    restrict,
    RoundEventOn (..),
    RoundEvent,

    -- * Asking one round
    RoundRequests (..),
    roundRequestsOn,
    readRound,

    -- * Round after round
    Period (..),
    Every (..),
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

import Control.Concurrent (threadDelay)
import Data.Aeson (Value)
import Data.Time (ZonedTime, getZonedTime)
import GHC.Clock (getMonotonicTime)
import IDM.Navigator.Rounds.Core (Every (..), Period (..))
import qualified IDM.Navigator.Rounds.Core as Core
import IDM.Navigator.Web (Query)
import IDM.Navigator.Web.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SentAt (..), WebReply, ask)
import IDM.Navigator.Web.Session (Ending, Failure, SessionView)

-- | One query of a round: what was asked, when, on which session, and what
-- came back. The session's view is a parameter so that the test suite can
-- ask a round of a fake backend.
data AskedOn v = Asked
  { askedQuery :: Query,
    -- | the local time the link sent the query, the stamp of its capture
    -- line; where nothing was sent, the time it was asked of the link
    askedAt :: ZonedTime,
    -- | the same moment on the monotonic clock, in seconds, for durations
    askedMonotonic :: Double,
    -- | 'Nothing' where no session was open
    askedSession :: Maybe v,
    -- | every message that arrived until the answer, as
    -- 'IDM.Navigator.Web.Session.ask' returns them; 'Nothing' where no
    -- session was open, so nothing was sent
    askedResult :: Maybe (Either Failure [Value])
  }

type Asked = AskedOn SessionView

-- | Every query asked, each once, in the order given.
newtype RoundOn v = Round {roundAsked :: [AskedOn v]}

type Round = RoundOn SessionView

-- | The round with the answers to the queries given only.
restrict :: [Query] -> RoundOn v -> RoundOn v
restrict named (Round as) = Round (filter ((`elem` named) . askedQuery) as)

-- | What a round reports as it goes, so that a capture can print each query
-- when it is answered, and a session's opening and loss are in the stream.
data RoundEventOn v
  = -- | a query, as the round asked it
    ReadDone (AskedOn v)
  | -- | what the link did with its session: before a query, or, as a
    -- 'SessionDropped', after the query that ended it. A round whose query
    -- found no session asks nothing more; one that lost its session goes
    -- on, on a new one.
    LinkDid (LinkEventOn v Failure Ending)

type RoundEvent = RoundEventOn SessionView

-- | The requests a round is made of.
data RoundRequests m v = RoundRequests
  { -- | a query through the link
    askThrough :: Query -> m (WebReply v (Either Failure [Value])),
    localClock :: m ZonedTime,
    -- | seconds
    monotonicClock :: m Double,
    -- | wait the seconds given, until the next round is due
    sleepSeconds :: Double -> m ()
  }

-- | The requests of a round through the link given.
roundRequestsOn :: LinkOn s v -> RoundRequests IO v
roundRequestsOn link = RoundRequests (ask link) getZonedTime getMonotonicTime (threadDelay . round . (* 1e6))

-- | One round: ask every query given in order through the link, and report
-- each as it is answered, after what the link did before it, and before a
-- loss it caused.
--
-- A query that found no session leaves the queries after it unasked.
readRound :: (Monad m) => RoundRequests m v -> (RoundEventOn v -> m ()) -> [Query] -> m (RoundOn v)
readRound requests report = fmap Round . go True
  where
    go _ [] = pure []
    go False (q : qs) = do
      t <- localClock requests
      m <- monotonicClock requests
      a <- reported (Asked q t m Nothing Nothing)
      (a :) <$> go False qs
    go True (q : qs) = do
      t <- localClock requests
      m <- monotonicClock requests
      reply <- askThrough requests q
      mapM_ (report . LinkDid) (replyBefore reply)
      case replyResult reply of
        Left _ -> do
          a <- reported (Asked q t m Nothing Nothing)
          (a :) <$> go False qs
        Right x -> do
          let SentAt sent sentM = exchangeSent x
          a <- reported (Asked q sent sentM (Just (exchangeSession x)) (Just (exchangeResult x)))
          mapM_ (report . LinkDid . SessionDropped) (exchangeEnded x)
          (a :) <$> go True qs
    reported a = a <$ report (ReadDone a)

-- | A part of a program: the queries it asks, how often, and what it does
-- with the answers.
type NeedOn v = Core.NeedOver Query (RoundOn v)

type Need = NeedOn SessionView

-- | A need of the queries given, due in every round, which a round hands
-- the answers to those queries, and to no others.
need :: [Query] -> (RoundOn v -> IO ()) -> NeedOn v
need = needEvery (Every 1)

-- | 'need', due in every so many rounds only.
needEvery :: Every -> [Query] -> (RoundOn v -> IO ()) -> NeedOn v
needEvery = Core.needEvery

-- | The needs due in the round of the number given, the first round being
-- 0.
dueAt :: Int -> [NeedOn v] -> [NeedOn v]
dueAt = Core.dueAt

-- | The queries a round of the needs asks: every one some need names, each
-- once, in the order of first mention.
needed :: [NeedOn v] -> [Query]
needed = Core.needed id

-- | Hand a need the answers of a round to the queries it named.
handOver :: RoundOn v -> NeedOn v -> IO ()
handOver = Core.handOver restrict

-- | Round after round, every period, through the link, until an exception.
rounds :: LinkOn s v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
rounds link = roundsWith (roundRequestsOn link)

-- | Round after round, every period, until an exception, each asking what
-- the needs due in it name.
--
-- The first round begins at once. A round that overran its period starts the
-- next at once, without catching up.
roundsWith :: RoundRequests IO v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
roundsWith requests report period needs =
  Core.everyPeriod (monotonicClock requests) (sleepSeconds requests) period () $ \n () -> do
    let ns = dueAt n needs
    r <- readRound requests report (needed ns)
    Right () <$ mapM_ (handOver r) ns
