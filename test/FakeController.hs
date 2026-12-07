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
import IDM.Modbus.TCP.Internal (Address, Direction (..), Ending (..), Failure (..))
import IDM.Navigator.Client (Answer (..), OpenFailure, ReadFailure, Sample (..), sampleOf)
import IDM.Navigator.Drive (Command, SkipReason, WrittenOn)
import IDM.Navigator.Link (LinkEventOn (..), LinkRequests (..), LinkState, Sessions (..), readStep)
import IDM.Navigator.Link.Core (holding)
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
  | -- | what the step was handed of the commands before
    SawHanded [WrittenOn FakeSession]
  deriving (Show, Eq)

-- | A controller that answers each opening and each read with the next of
-- its answers: once they run out, an opening succeeds and a read is not
-- answered.
data Controller = Controller
  { controllerOpenings :: [Either OpenFailure ()],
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
-- session the one before it ended with.
roundsAgainst :: [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsAgainst = roundsIdle []

-- | 'roundsAgainst', with the sessions given idle past their limit.
roundsIdle :: [FakeSession] -> [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsIdle idle openings answers held regss =
  let ((done, _), c) = runState (foldM next ([], holding held) regss) (Controller openings answers 0 idle 0 [] [] [])
   in (reverse done, c)
  where
    next (done, st) regs = do
      (r, st') <- runStateT (readRound fakeRounds (lift . saw . seenRound) regs) st
      pure (r : done, st')

-- | The requests of a round of the fake controller, through a link to it.
fakeRounds :: RoundRequests (StateT (LinkState FakeSession OpenFailure Ending) (State Controller)) FakeSession
fakeRounds =
  RoundRequests
    { readThrough = \r -> StateT (\st -> (\(st', reply) -> (reply, st')) <$> readStep fakeLink st r),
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
        a <- state answer
        either (mapM_ (endedWith s) . endingOf) (const (pure ())) a
        pure (sampleOf tableView r a),
      writerOn = const Nothing
    }
  where
    opening c = case controllerOpenings c of
      Left why : rest -> (Left why, c {controllerOpenings = rest})
      rest -> let n = controllerSessions c + 1 in (Right (FakeSession n), c {controllerOpenings = drop 1 rest, controllerSessions = n})
    answer c = case controllerAnswers c of
      a : rest -> (a, c {controllerAnswers = rest})
      [] -> (Left (Ended NoAnswer), c)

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
