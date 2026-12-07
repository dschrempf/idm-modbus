-- |
-- Module      :  IDM.Navigator.Rounds
-- Description :  Reading what every part of a program needs, round after round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A part of a program names its 'Need', the registers it reads and how
-- often. A round reads the union of the needs due in it once, through a
-- link ("IDM.Navigator.Link"), and hands each part the reads it named, so
-- the controller has one client however many parts there are.
--
-- Rounds start every 'Period', and a need is due 'Every' so many of them:
-- at a period of 10 s, a need of @Every 6@ is read every 60 s, and one of
-- 'need' every 10 s.
--
-- A round holds reads only, each with its own time and session. Each read
-- takes the link's lock for itself, so another part of the program may ask
-- between two of them. The link opens, retires and drops the session; a
-- round whose read found none, or lost it, asks nothing more, and the next
-- round's first read opens a new one, which reads the software anew.
--
-- Nothing here prints. What a round does as it goes, a read, an opening, a
-- loss, is a 'RoundEvent', handed to a callback as it happens.
module IDM.Navigator.Rounds
  ( -- * A round
    AskedOn (..),
    Asked,
    RoundOn (..),
    Round,
    roundSample,
    restrict,
    RoundEventOn (..),
    RoundEvent,

    -- * Reading one round
    RoundRequests (..),
    roundRequestsOn,
    fromLink,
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
import Data.Function (on)
import Data.List (find, nubBy)
import Data.Text (Text)
import Data.Time (ZonedTime, getZonedTime)
import GHC.Clock (getMonotonicTime)
import IDM.Modbus.TCP (Address, Ending)
import IDM.Navigator.Client (Sample (..), Session, SessionView)
import IDM.Navigator.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SentAt (..), readAt, withLink)
import IDM.Navigator.Register (Register (..))

-- | One read of a round: what was asked, when, on which session, and what
-- came back. A session is seen as its view, of type @v@, a parameter so that
-- the test suite can read a round off a fake controller; a program reads
-- it as a 'SessionView'.
data AskedOn v = Asked
  { askedRegister :: Register,
    -- | the local time the link sent the read, after its wait for another
    -- request and the pause after it, 'sentLocal'; where it sent nothing,
    -- the time the read was asked of it. The stamp of its capture line;
    -- 'Data.Time.zonedTimeToUTC' compares two across processes.
    askedAt :: ZonedTime,
    -- | the same moment on the monotonic clock, in seconds, for durations
    -- within the process
    askedMonotonic :: Double,
    -- | the session the read went out on; 'Nothing' where no session was
    -- open
    askedSession :: Maybe v,
    -- | 'Nothing' where no session was open, so nothing was sent
    askedSample :: Maybe Sample
  }

type Asked = AskedOn SessionView

data RoundOn v = Round
  { -- | every register asked, each once, in the order given
    roundReads :: [AskedOn v],
    -- | the session the round's last read went out on, where that read did
    -- not end it; 'Nothing' if it was lost or none could be opened, and
    -- where the round asked nothing
    roundSession :: Maybe v
  }

type Round = RoundOn SessionView

-- | The sample of an address, where the round asked it on a session: an
-- answer or a failure.
roundSample :: RoundOn v -> Address -> Maybe Sample
roundSample r a = find ((== a) . registerAddress . askedRegister) (roundReads r) >>= askedSample

-- | The round with the reads of the registers given only.
restrict :: [Register] -> RoundOn v -> RoundOn v
restrict named r =
  r {roundReads = filter ((`elem` map registerAddress named) . registerAddress . askedRegister) (roundReads r)}

-- | What a round reports as it goes, so that a capture can print each read
-- when it is made, and a session's opening and loss are in the stream.
data RoundEventOn v
  = ReadDone (AskedOn v)
  | -- | a session was opened, and read the software
    Opened v
  | -- | why no session could be opened; the round asks nothing
    NotOpened Text
  | -- | why the session ended; it is closed, and the round asks nothing more
    Dropped Ending
  | -- | the session had been idle the seconds given, past its limit, and is
    -- closed before it is asked anything; a new one is opened in its place
    Retired v Double

type RoundEvent = RoundEventOn SessionView

-- | What a link did, as a round reports it.
fromLink :: LinkEventOn v Ending -> RoundEventOn v
fromLink e = case e of
  SessionOpened s -> Opened s
  SessionNotOpened why -> NotOpened why
  SessionDropped why -> Dropped why
  SessionRetired s idle -> Retired s idle

-- | The requests a round is made of.
data RoundRequests m v = RoundRequests
  { -- | a read through the link
    readThrough :: Register -> m (Reply v Ending Sample),
    localClock :: m ZonedTime,
    -- | seconds
    monotonicClock :: m Double
  }

-- | The requests of a round through the link given.
roundRequestsOn :: LinkOn s v -> RoundRequests IO v
roundRequestsOn link = RoundRequests (readAt link) getZonedTime getMonotonicTime

-- | One round: read every register given in order through the link, and
-- report each read as it is made, after what the link did before it, and
-- before a loss it caused.
--
-- A read that found no session, or whose failure ended the connection,
-- leaves the reads after it unasked.
readRound :: (Monad m) => RoundRequests m v -> (RoundEventOn v -> m ()) -> [Register] -> m (RoundOn v)
readRound requests report = go True Nothing []
  where
    go _ held done [] = pure (Round (reverse done) held)
    go False _ done (r : rs) = do
      a <- asked r Nothing Nothing
      go False Nothing (a : done) rs
    go True _ done (r : rs) = do
      t <- localClock requests
      m <- monotonicClock requests
      reply <- readThrough requests r
      mapM_ (report . fromLink) (replyBefore reply)
      case replyResult reply of
        Left _ -> do
          a <- reported (Asked r t m Nothing Nothing)
          go False Nothing (a : done) rs
        Right x -> do
          let SentAt t' m' = exchangeSent x
          a <- reported (Asked r t' m' (Just (exchangeSession x)) (Just (exchangeResult x)))
          case exchangeEnded x of
            Just why -> report (Dropped why) >> go False Nothing (a : done) rs
            Nothing -> go True (Just (exchangeSession x)) (a : done) rs
    asked r session sample = do
      t <- localClock requests
      m <- monotonicClock requests
      reported (Asked r t m session sample)
    reported a = a <$ report (ReadDone a)

-- | Seconds from the start of one round to the start of the next.
newtype Period = Period Int
  deriving (Show, Eq, Ord)

-- | How often a need is due: in every so many rounds, the first round
-- included, so every so many periods. A round that overran its period
-- delays the next, which counts as one all the same. A number below 1
-- counts as 1.
newtype Every = Every Int
  deriving (Show, Eq, Ord)

-- | A part of a program: the registers it reads, how often, and what it
-- does with them.
data NeedOn v = Need Every [Register] (RoundOn v -> IO ())

type Need = NeedOn SessionView

-- | A need of the registers given, due in every round, which a round hands
-- the reads of those registers, and of no others.
need :: [Register] -> (RoundOn v -> IO ()) -> NeedOn v
need = needEvery (Every 1)

-- | 'need', due in every so many rounds only.
needEvery :: Every -> [Register] -> (RoundOn v -> IO ()) -> NeedOn v
needEvery = Need

-- | The needs due in the round of the number given, the first round being
-- 0.
dueAt :: Int -> [NeedOn v] -> [NeedOn v]
dueAt n = filter (\(Need (Every k) _ _) -> n `mod` max 1 k == 0)

-- | The registers a round of the needs reads: every one some need names,
-- each once, in the order of first mention.
needed :: [NeedOn v] -> [Register]
needed needs = nubBy ((==) `on` registerAddress) (concat [regs | Need _ regs _ <- needs])

-- | Hand a need the reads of a round that it named.
handOver :: RoundOn v -> NeedOn v -> IO ()
handOver r (Need _ named handle) = handle (restrict named r)

-- | Round after round, every period, on a link of its own, until an
-- exception, which closes the session open at the time.
rounds :: IO Session -> (RoundEvent -> IO ()) -> Period -> [Need] -> IO a
rounds opening report period needs = withLink opening (\link -> roundsWith (roundRequestsOn link) report period needs)

-- | Round after round, every period, until an exception, each reading what
-- the needs due in it name.
--
-- The first round begins at once. A round that overran its period starts the
-- next at once, without catching up.
roundsWith :: RoundRequests IO v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
roundsWith requests report (Period seconds) needs = monotonicClock requests >>= go 0
  where
    go n due = do
      now <- monotonicClock requests
      threadDelay (round (max 0 (due - now) * 1e6))
      let ns = dueAt n needs
      r <- readRound requests report (needed ns)
      mapM_ (handOver r) ns
      monotonicClock requests >>= go (n + 1) . max (due + fromIntegral seconds)
