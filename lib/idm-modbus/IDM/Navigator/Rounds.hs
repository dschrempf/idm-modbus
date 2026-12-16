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
-- Every round reads the alarm codes 1950 to 1958 first, besides the needs,
-- and says by its 'Outage' whether one of them read 20101, the display's
-- notice that it has lost the central unit. While that notice stands, the
-- display answers every read with what it last had of the central unit,
-- status @ok@, for 270 to 280 s
-- (@doc\/verification\/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md@),
-- so a round's values are not the moment's, and only the alarm codes say
-- so. A need is handed the mark, and the alarm codes' reads only where it
-- names them.
--
-- Nothing here prints. What a round does as it goes, a read, and what the
-- link did with its session, an opening, a loss, is a 'RoundEvent', handed
-- to a callback as it happens.
--
-- The needs and the loop of rounds are those of the web backend's rounds,
-- "IDM.Navigator.Web.Rounds", which share them and the names of their
-- events with this module: import one of the two qualified where both are
-- in scope.
module IDM.Navigator.Rounds
  ( -- * A round
    AskedOn (..),
    Asked,
    RoundOn (..),
    Round,
    Outage (..),
    alarmCodes,
    outageFrom,
    roundSample,
    restrict,
    RoundEventOn (..),
    RoundEvent,

    -- * Reading one round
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

import Data.Function (on)
import Data.List (find, nubBy)
import Data.Maybe (isJust)
import Data.Time (NominalDiffTime, ZonedTime, getZonedTime)
import IDM.Modbus.TCP (Address, Ending)
import IDM.Navigator.Client (Answer (..), OpenFailure, Sample (..), SessionView)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Link (Exchange (..), LinkEventOn (..), LinkOn, LinkReply, Reply (..), SentAt (..), readAt)
import IDM.Navigator.Register (Register (..), Value (..))
import IDM.Navigator.Rounds.Core (Every (..), Period (..))
import qualified IDM.Navigator.Rounds.Core as Core
import qualified IDM.Navigator.Table as Table

-- | One read of a round: what was asked, when, on which session, and what
-- came back. A session is seen as its view, of type @v@, a parameter so that
-- the test suite can read a round off a fake controller; a program reads
-- it as a 'SessionView'.
data AskedOn v = Asked
  { askedRegister :: Register,
    -- | when the link sent the read, after its wait for another request
    -- and the pause after it; where it sent nothing, when the read was
    -- asked of it. Its 'sentLocal' is the stamp of its capture line.
    askedTime :: SentAt,
    -- | the session the read went out on, and what came back; 'Nothing'
    -- where no session was open, so nothing was sent
    askedSent :: Maybe (v, Sample)
  }
  deriving (Show, Eq)

type Asked = AskedOn SessionView

data RoundOn v = Round
  { -- | every register asked, each once: the 'alarmCodes', then the
    -- registers given in their order
    roundReads :: [AskedOn v],
    -- | the session the round's last read went out on, where that read did
    -- not end it; 'Nothing' if it was lost or none could be opened
    roundSession :: Maybe v,
    -- | what the round's reads of the 'alarmCodes' say of its values
    roundOutage :: Outage
  }
  deriving (Show, Eq)

type Round = RoundOn SessionView

-- | Whether a round was read while the display had lost the central unit,
-- notice 20101 @N2_ZENOTCONN@, by the round's reads of the 'alarmCodes'.
--
-- The mark lags the outage: in the one outage read, 1952 read 20101 from
-- 20 s after the values froze, so at a period of 10 s the first one or two
-- rounds of an outage are marked 'NoOutage'
-- (@doc\/verification\/2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice.md@).
-- A round reads the alarm codes first, so that where an outage ends between
-- them and its other reads, the round is marked with its values fresh,
-- rather than unmarked with them frozen.
-- Whether every outage lands in one of the alarm codes is open: that one
-- outage put it in 1952, beside a notice in 1950.
data Outage
  = -- | every alarm code answered, and none with 20101
    NoOutage
  | -- | an alarm code answered 20101: the display has lost the central
    -- unit, and the round's values are those of the moment it did
    InOutage
  | -- | none answered 20101, and one did not answer: it was not sent, as
    -- where no session opened or one was lost before it, or it failed
    OutageUnknown
  deriving (Show, Eq)

-- | The registers every round reads besides the needs: 1950 to 1958,
-- \"Alarm Code 1\" to \"5\", which hold the numbers of the notices that
-- stand, the web backend's @N2_…@, and 0 where a slot holds none.
alarmCodes :: [Register]
alarmCodes = [r | Right r <- map Table.readableAt [1950, 1952 .. 1958]]

-- | The notice of a display that has lost the central unit.
centralUnitLost :: Int
centralUnitLost = 20101

-- | The mark of a round of the reads given.
outageOf :: [AskedOn v] -> Outage
outageOf asked = outageFrom codeAt
  where
    codeAt r = case find ((== registerAddress r) . registerAddress . askedRegister) asked >>= askedSent of
      Just (_, sample) | Right a <- sampleResult sample, Count n <- answerWritten a -> Just n
      _ -> Nothing

-- | The mark of the 'alarmCodes' as the function given reads each:
-- 'Nothing' where it did not answer a number. A round's mark, and what a
-- capture's reads of the alarm codes say of their round.
outageFrom :: (Register -> Maybe Int) -> Outage
outageFrom codeAt
  | Just centralUnitLost `elem` codes = InOutage
  | all isJust codes = NoOutage
  | otherwise = OutageUnknown
  where
    codes = map codeAt alarmCodes

-- | The sample of an address, where the round asked it on a session: an
-- answer or a failure.
roundSample :: RoundOn v -> Address -> Maybe Sample
roundSample r a = snd <$> (find ((== a) . registerAddress . askedRegister) (roundReads r) >>= askedSent)

-- | The round with the reads of the registers given only, and its mark.
restrict :: [Register] -> RoundOn v -> RoundOn v
restrict named r =
  r {roundReads = filter ((`elem` map registerAddress named) . registerAddress . askedRegister) (roundReads r)}

-- | What a round reports as it goes, so that a capture can print each read
-- when it is made, and a session's opening and loss are in the stream.
-- The web backend's rounds report theirs alike
-- ("IDM.Navigator.Web.Rounds").
data RoundEventOn v
  = -- | a read, as the round made it
    ReadDone (AskedOn v)
  | -- | what the link did with its session: before a read, or, as a
    -- 'SessionDropped', after the read that ended it. A round whose read
    -- found no session, or lost it, asks nothing more.
    LinkDid (LinkEventOn v OpenFailure Ending)
  deriving (Show, Eq)

type RoundEvent = RoundEventOn SessionView

-- | The requests a round is made of.
data RoundRequests m v = RoundRequests
  { -- | a read through the link
    readThrough :: Register -> m (LinkReply v Sample),
    localClock :: m ZonedTime,
    monotonicClock :: m NominalDiffTime,
    -- | wait the time given, until the next round is due
    sleepUntilDue :: NominalDiffTime -> m ()
  }

-- | The requests of a round through the link given.
roundRequestsOn :: LinkOn s v -> RoundRequests IO v
roundRequestsOn link = RoundRequests (readAt link) getZonedTime monotonicNow delayFor

-- | One round: read the 'alarmCodes', then every register given in order,
-- each once, through the link, report each read as it is made, after what
-- the link did before it, and before a loss it caused, and mark the round
-- by the alarm codes' reads.
--
-- A read that found no session, or whose failure ended the connection,
-- leaves the reads after it unasked.
readRound :: (Monad m) => RoundRequests m v -> (RoundEventOn v -> m ()) -> [Register] -> m (RoundOn v)
readRound requests report = go True Nothing [] . nubBy ((==) `on` registerAddress) . (alarmCodes <>)
  where
    go _ held done [] = let asked = reverse done in pure (Round asked held (outageOf asked))
    go False _ done (r : rs) = do
      a <- now >>= \t -> reported (Asked r t Nothing)
      go False Nothing (a : done) rs
    go True _ done (r : rs) = do
      t <- now
      reply <- readThrough requests r
      mapM_ (report . LinkDid) (replyBefore reply)
      case replyResult reply of
        Left _ -> do
          a <- reported (Asked r t Nothing)
          go False Nothing (a : done) rs
        Right x -> do
          a <- reported (Asked r (exchangeSent x) (Just (exchangeSession x, exchangeResult x)))
          case exchangeEnded x of
            Just why -> report (LinkDid (SessionDropped why)) >> go False Nothing (a : done) rs
            Nothing -> go True (Just (exchangeSession x)) (a : done) rs
    now = SentAt <$> localClock requests <*> monotonicClock requests
    reported a = a <$ report (ReadDone a)

-- | A part of a program: the registers it reads, how often, and what it
-- does with them.
type NeedOn v = Core.NeedOver Register (RoundOn v)

type Need = NeedOn SessionView

-- | A need of the registers given, due in every round, which a round hands
-- the reads of those registers, and of no others, and the round's mark.
need :: [Register] -> (RoundOn v -> IO ()) -> NeedOn v
need = needEvery (Every 1)

-- | 'need', due in every so many rounds only.
needEvery :: Every -> [Register] -> (RoundOn v -> IO ()) -> NeedOn v
needEvery = Core.needEvery

-- | The needs due in the round of the number given, the first round being
-- 0.
dueAt :: Int -> [NeedOn v] -> [NeedOn v]
dueAt = Core.dueAt

-- | The registers a round of the needs reads: every one some need names,
-- each once, in the order of first mention.
needed :: [NeedOn v] -> [Register]
needed = Core.needed registerAddress

-- | Hand a need the reads of a round that it named.
handOver :: RoundOn v -> NeedOn v -> IO ()
handOver = Core.handOver restrict

-- | Round after round, every period, through the link, until an exception.
rounds :: LinkOn s v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
rounds link = roundsWith (roundRequestsOn link)

-- | Round after round, every period, until an exception, each reading what
-- the needs due in it name.
--
-- The first round begins at once. A round that overran its period starts the
-- next at once, without catching up.
roundsWith :: RoundRequests IO v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
roundsWith requests report period needs =
  Core.everyPeriod (monotonicClock requests) (sleepUntilDue requests) period () $ \n () -> do
    let ns = dueAt n needs
    r <- readRound requests report (needed ns)
    Right () <$ mapM_ (handOver r) ns
