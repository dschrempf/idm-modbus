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
-- at a period of 10 s, a need of @every \@6@ is read every 60 s, and one of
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
-- A round, its reads, its events, the needs and the loop of rounds are
-- those of the web backend's rounds, "IDM.Navigator.Web.Rounds", which
-- share them, from "IDM.Navigator.Rounds.Core", with this module: this one
-- names them for registers, keyed by their address, and the web's for
-- queries. Import one of the two qualified where both are in scope.
module IDM.Navigator.Rounds
  ( -- * A round
    AskedOver (..),
    AskedOn,
    Asked,
    RoundOver (..),
    RoundOn,
    Round,
    Outage (..),
    alarmCodes,
    outageFrom,
    askedAt,
    roundSample,
    restrict,
    RoundEventOver (..),
    RoundEventOn,
    RoundEvent,

    -- * Reading one round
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
    neededRound,
    rounds,
    roundsWith,
  )
where

import Data.Maybe (isJust)
import IDM.Modbus.TCP (Address, Ending)
import IDM.Navigator.Client (Answer (..), OpenFailure, Sample (..), SessionView)
import IDM.Navigator.Duration (Clocks (..), Instant (..), PositiveSeconds, addInstant, diffInstant, positiveSeconds, positiveSecondsOf, systemClocks)
import IDM.Navigator.Link (LinkOn, readAt)
import IDM.Navigator.Named (NoticeCode (..), alarmCodes, centralUnitLost)
import IDM.Navigator.Register (Register (..), Value (..))
import IDM.Navigator.Rounds.Core (AskedOver (..), Every, NeedOver, Period, RoundEventOver (..), RoundOver (..), RoundRequestsOver (..), dueAt, every, everyRounds, need, needEvery, period)
import qualified IDM.Navigator.Rounds.Core as Core

-- | One read of a round. A program sees its session as a 'SessionView'.
type AskedOn v = AskedOver Register v Sample

type Asked = AskedOn SessionView

-- | A round of reads, marked by its 'Outage'.
type RoundOn v = RoundOver Register v Sample Outage

type Round = RoundOn SessionView

-- | Whether a round was read while the display had lost the central unit,
-- notice 20101 @N2_ZENOTCONN@, by the round's reads of the 'alarmCodes':
-- the 'roundMark' of a Modbus round.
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

-- | The mark of a round by its reads.
outageOf :: RoundOver Register v Sample mark -> Outage
outageOf r = outageFrom codeAt
  where
    codeAt c = case roundSample r (registerAddress c) of
      Just sample | Right a <- sampleResult sample, Count n <- answerWritten a -> Just (NoticeCode n)
      _ -> Nothing

-- | The mark of the 'alarmCodes' as the function given reads each:
-- 'Nothing' where it did not answer a number. A round's mark, and what a
-- capture's reads of the alarm codes say of their round.
outageFrom :: (Register -> Maybe NoticeCode) -> Outage
outageFrom codeAt
  | Just centralUnitLost `elem` codes = InOutage
  | all isJust codes = NoOutage
  | otherwise = OutageUnknown
  where
    codes = map codeAt alarmCodes

-- | The read of the address given, where the round asked it.
askedAt :: RoundOver Register v a mark -> Address -> Maybe (AskedOver Register v a)
askedAt = Core.askedAt registerAddress

-- | What came back for an address, where the round asked it on a session.
roundSample :: RoundOver Register v a mark -> Address -> Maybe a
roundSample r a = snd <$> (askedAt r a >>= askedSent)

-- | The round with the reads of the registers given only, and its mark.
restrict :: [Register] -> RoundOn v -> RoundOn v
restrict = Core.restrict registerAddress

-- | What a round reports as it goes. A read whose session is lost reports
-- the loss as the 'LinkDid' of a 'IDM.Navigator.Link.SessionDropped'.
type RoundEventOn v = RoundEventOver Register v Sample OpenFailure Ending

type RoundEvent = RoundEventOn SessionView

-- | The requests a round is made of: a read through the link, and the
-- clocks.
type RoundRequests m v = RoundRequestsOver m Register v Sample OpenFailure Ending

-- | The requests of a round through the link given.
roundRequestsOn :: LinkOn s v -> RoundRequests IO v
roundRequestsOn link = RoundRequests (readAt link) systemClocks

-- | One round: read the 'alarmCodes', then every register given in order,
-- each once, through the link, as 'Core.readRound' does, and mark the round
-- by the alarm codes' reads.
readRound :: (Monad m) => RoundRequests m v -> (RoundEventOn v -> m ()) -> [Register] -> m (RoundOn v)
readRound requests report = Core.readRound registerAddress outageOf requests report . (alarmCodes <>)

-- | A part of a program: the registers it reads, how often, and what it
-- does with them.
type NeedOn v = NeedOver Register (RoundOn v)

type Need = NeedOn SessionView

-- | The registers a round of the needs reads: every one some need names,
-- each once, in the order of first mention.
needed :: [NeedOn v] -> [Register]
needed = Core.needed registerAddress

-- | Hand a need the reads of a round that it named, and the round's mark.
handOver :: RoundOn v -> NeedOn v -> IO ()
handOver = Core.handOver registerAddress

-- | The round of the number given, the first being 0: read what the needs
-- due in it name, then the registers given, and hand each of those needs
-- its reads.
neededRound :: RoundRequests IO v -> (RoundEventOn v -> IO ()) -> [NeedOn v] -> [Register] -> Int -> IO (RoundOn v)
neededRound requests report = Core.neededRound registerAddress (readRound requests report)

-- | Round after round, every period, through the link, until an exception.
rounds :: LinkOn s v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
rounds link = roundsWith (roundRequestsOn link)

-- | Round after round, every period, until an exception, each reading what
-- the needs due in it name.
--
-- The first round begins at once. A round that overran its period starts the
-- next at once, without catching up.
roundsWith :: RoundRequests IO v -> (RoundEventOn v -> IO ()) -> Period -> [NeedOn v] -> IO a
roundsWith requests report = Core.roundsOver registerAddress (roundClocks requests) (readRound requests report)
