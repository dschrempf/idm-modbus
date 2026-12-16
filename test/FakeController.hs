{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  FakeController
-- Description :  A fake controller in State, for rounds and drives
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- "Rounds" reads through a link to it, and "Drive" drives through one. It
-- records each request made of it and each report it was handed, for a
-- check to state in order.
module FakeController
  ( FakeSession (..),
    RoundRequest (..),
    Seen (..),
    Controller (..),
    roundsAgainst,
    roundsIdle,
    roundsAlarmed,
    isAlarmCode,
    besideAlarms,
    requestedBesideAlarms,
    fakeLink,
    fakeLocalClock,
    fakeMonotonicClock,
    requested,
    saw,
    seenRound,
    endingOf,
    endedWith,
    requestsOf,
    seenOf,
  )
where

import Control.Monad (foldM)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (State, StateT (..), gets, modify, runState, state)
import qualified Data.ByteString as B
import Data.Time (NominalDiffTime, ZonedTime)
import IDM.Modbus.TCP.Internal (Address, Direction (..), Ending (..), Failure (..), ReadRequest (..))
import IDM.Navigator.Client (Answer (..), OpenFailure, ReadFailure, Sample (..), sampleOf)
import IDM.Navigator.Drive (Command, SkipReason, WrittenOn)
import IDM.Navigator.Link (LinkEventOn (..), LinkRequests (..), Sessions (..))
import IDM.Navigator.Link.Core (LinkState, holding, step)
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Write.Core
import Link (tableView)
import Support (zoned)

-- | A session of the fake controller: the how-manyth opening made it. A
-- round given a session at the start is given the 0th.
newtype FakeSession = FakeSession Int
  deriving (Show, Eq)

-- | A request a round made of the fake controller.
data RoundRequest
  = Opening
  | ReadOn FakeSession Address
  | Closing FakeSession
  | -- | a drive's write
    WriteOn FakeSession Address Value
  | -- | a drive's wait
    SleepFor NominalDiffTime
  deriving (Show, Eq)

-- | What a round or a drive reported, as far as the checks look.
data Seen
  = SawRead Address (Maybe FakeSession) (Maybe (Either ReadFailure B.ByteString))
  | SawOpened FakeSession
  | SawNotOpened OpenFailure
  | SawOpeningThrew String
  | SawDropped Ending
  | SawRetired FakeSession NominalDiffTime
  | SawWrote Command (Outcome 'Free)
  | SawSkipped Command (SkipReason FakeSession)
  | SawFinals
  | -- | a round the step was not called for, and its mark
    SawUnstepped Outage
  | -- | what the step was handed of the commands before
    SawHanded [WrittenOn FakeSession]
  deriving (Show, Eq)

-- | A controller that answers each opening and each read with the next of
-- its answers: once they run out, an opening succeeds and a read is not
-- answered. A read of an alarm code takes the next of the alarm codes'
-- answers instead, and reads 0 once they run out.
data Controller = Controller
  { controllerAlarms :: [Either (Failure 'Reading) B.ByteString],
    controllerOpenings :: [Either OpenFailure ()],
    controllerAnswers :: [Either (Failure 'Reading) B.ByteString],
    controllerSessions :: Int,
    -- | the sessions idle past their limit
    controllerIdle :: [FakeSession],
    -- | a quarter of a second more at every look
    controllerClock :: NominalDiffTime,
    -- | latest first
    controllerRequests :: [RoundRequest],
    -- | latest first
    controllerSeen :: [Seen],
    -- | the sessions whose connection a request ended, as a connection
    -- records it
    controllerEnded :: [(FakeSession, Ending)]
  }

-- | Rounds read one after another off the fake controller, each from the
-- session the one before it ended with, its alarm codes reading 0.
roundsAgainst :: [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsAgainst = roundsIdle []

-- | 'roundsAgainst', with the sessions given idle past their limit.
roundsIdle :: [FakeSession] -> [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsIdle = roundsOn []

-- | 'roundsAgainst', with the alarm codes' reads answered as given, in
-- order, and with 0 once they run out.
roundsAlarmed :: [Either (Failure 'Reading) B.ByteString] -> [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsAlarmed alarms = roundsOn alarms []

roundsOn :: [Either (Failure 'Reading) B.ByteString] -> [FakeSession] -> [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsOn alarms idle openings answers held regss =
  let ((done, _), c) = runState (foldM next ([], holding held) regss) (Controller alarms openings answers 0 idle 0 [] [] [])
   in (reverse done, c)
  where
    next (done, st) regs = do
      (r, st') <- runStateT (readRound fakeRounds (lift . saw . seenRound) regs) st
      pure (r : done, st')

-- | The requests of a round of the fake controller, through a link to it.
fakeRounds :: RoundRequests (StateT (LinkState FakeSession OpenFailure Ending) (State Controller)) FakeSession
fakeRounds =
  RoundRequests
    { readThrough = \r -> StateT (\st -> (\(st', reply) -> (reply, st')) <$> step (linkSessions fakeLink) st (\s -> Just (readSample fakeLink s r))),
      localClock = lift fakeLocalClock,
      monotonicClock = lift fakeMonotonicClock,
      sleepUntilDue = lift . requested . SleepFor
    }

-- | The controller's wall clock, which stands still.
fakeLocalClock :: State Controller ZonedTime
fakeLocalClock = pure (zoned "2026-11-10T12:00:00.000+01:00")

-- | The controller's monotonic clock, a quarter of a second on at every
-- look.
fakeMonotonicClock :: State Controller NominalDiffTime
fakeMonotonicClock = state (\c -> (controllerClock c, c {controllerClock = controllerClock c + 0.25}))

-- | A link's requests of the fake controller, which writes nowhere and
-- does not pause.
fakeLink :: LinkRequests (State Controller) FakeSession FakeSession
fakeLink =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = requested Opening >> state opening,
            closeSession = requested . Closing,
            viewOf = id,
            endedOf = \s -> gets (lookup s . controllerEnded),
            idleFor = \s -> gets (\c -> if s `elem` controllerIdle c then 11 else 0),
            idleLimit = const (Just 10),
            pauseBetween = const 0,
            pacingClock = fakeMonotonicClock,
            pacingSleep = requested . SleepFor,
            wallClock = fakeLocalClock
          },
      readSample = \s r -> do
        requested (ReadOn s (registerAddress r))
        a <- state (if isAlarmCode (registerAddress r) then alarm else answer)
        either (mapM_ (endedWith s) . endingOf) (const (pure ())) a
        pure (sampleOf tableView r a),
      readRaw = \s rq -> do
        requested (ReadOn s (readAddress rq))
        r <- state answer
        either (mapM_ (endedWith s) . endingOf) (const (pure ())) r
        pure r,
      writerOn = const Nothing
    }
  where
    opening c = case controllerOpenings c of
      Left why : rest -> (Left why, c {controllerOpenings = rest})
      rest -> let n = controllerSessions c + 1 in (Right (FakeSession n), c {controllerOpenings = drop 1 rest, controllerSessions = n})
    answer c = case controllerAnswers c of
      a : rest -> (a, c {controllerAnswers = rest})
      [] -> (Left (Ended NoAnswer), c)
    alarm c = case controllerAlarms c of
      a : rest -> (a, c {controllerAlarms = rest})
      [] -> (Right (B.pack [0, 0]), c)

-- | Whether a round reads the address as an alarm code, besides the needs.
isAlarmCode :: Address -> Bool
isAlarmCode = (`elem` map registerAddress alarmCodes)

-- | The reports but for the reads of the alarm codes.
besideAlarms :: [Seen] -> [Seen]
besideAlarms = filter (\e -> case e of SawRead a _ _ -> not (isAlarmCode a); _ -> True)

-- | The requests made of the controller, in order, but for the reads of the
-- alarm codes.
requestedBesideAlarms :: Controller -> [RoundRequest]
requestedBesideAlarms = filter (\q -> case q of ReadOn _ a -> not (isAlarmCode a); _ -> True) . requestsOf

-- | Why a failure ended the connection, where it did.
endingOf :: Failure d -> Maybe Ending
endingOf f = case f of
  Ended why -> Just why
  Unsent why -> Just why
  _ -> Nothing

-- | Records that a request ended the session's connection, and why.
endedWith :: FakeSession -> Ending -> State Controller ()
endedWith s why = modify (\c -> c {controllerEnded = (s, why) : controllerEnded c})

-- | Records a request made of the controller.
requested :: RoundRequest -> State Controller ()
requested q = modify (\c -> c {controllerRequests = q : controllerRequests c})

-- | Records a report.
saw :: Seen -> State Controller ()
saw e = modify (\c -> c {controllerSeen = e : controllerSeen c})

-- | A round's report, as far as the checks look.
seenRound :: RoundEventOn FakeSession -> Seen
seenRound e = case e of
  ReadDone a -> SawRead (registerAddress (askedRegister a)) (fst <$> askedSent a) (fmap answerRaw . sampleResult . snd <$> askedSent a)
  LinkDid (SessionOpened s) -> SawOpened s
  LinkDid (SessionNotOpened why) -> SawNotOpened why
  LinkDid (SessionOpeningThrew what) -> SawOpeningThrew what
  LinkDid (SessionDropped why) -> SawDropped why
  LinkDid (SessionRetired s idle) -> SawRetired s idle

-- | The requests made of the controller, in order.
requestsOf :: Controller -> [RoundRequest]
requestsOf = reverse . controllerRequests

-- | The reports the controller was handed, in order.
seenOf :: Controller -> [Seen]
seenOf = reverse . controllerSeen
