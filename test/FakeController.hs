{-# LANGUAGE DataKinds #-}
{-# LANGUAGE RankNTypes #-}

-- |
-- Module      :  FakeController
-- Description :  The fake controller, in State or in IO, for links, rounds and drives
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- "Rounds" reads through a link to it in 'State', and "Drive" drives and
-- "Link" asks from several threads through one in IO. It records each
-- request made of it and each report it was handed, for a check to state
-- in order.
module FakeController
  ( FakeSession (..),
    RoundRequest (..),
    Seen (..),
    Controller (..),
    controller,
    roundsAgainst,
    roundsIdle,
    roundsAlarmed,
    isAlarmCode,
    besideAlarms,
    requestedBesideAlarms,
    fakeLinkIO,
    inIO,
    askedOn,
    fakeClocks,
    saw,
    seenRound,
    requestsOf,
    seenOf,
  )
where

import Control.Exception (onException)
import Control.Monad (foldM)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (State, StateT (..), gets, modify, runState, state)
import qualified Data.ByteString as B
import Data.IORef (IORef, atomicModifyIORef')
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP (Address, Direction (..), Ending (..), Failure (..), ReadRequest (..), failureEnding)
import IDM.Navigator.Client (Answer (..), OpenFailure, ReadFailure, Sample (..), sampleOf)
import IDM.Navigator.Drive (Command, SkipReason, WrittenOn)
import IDM.Navigator.Duration (hoistClocks)
import IDM.Navigator.Link (LinkEventOn (..), LinkRequests, LinkRequestsOn (..), ModbusRequests (..), Sessions (..), Writer (..))
import IDM.Navigator.Link.Core (LinkState, holding, step)
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Target (targetRegister)
import IDM.Navigator.Write.Core
import Support (tableView, zoned)

-- | A session of the fake controller: the how-manyth opening made it. A
-- round given a session at the start is given the 0th.
newtype FakeSession = FakeSession Int
  deriving (Show, Eq)

-- | A request made of the fake controller.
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

-- | A controller that answers each opening, each read and each write with
-- the next of its answers: once they run out, an opening succeeds, a read
-- is not answered, and a write is confirmed. A read of an alarm code takes
-- the next of the alarm codes' answers instead, and reads 0 once they run
-- out.
data Controller = Controller
  { controllerAlarms :: [Either (Failure 'Reading) B.ByteString],
    controllerOpenings :: [Either OpenFailure ()],
    controllerAnswers :: [Either (Failure 'Reading) B.ByteString],
    controllerWrites :: [Outcome 'Free],
    -- | how many sessions it opened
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

-- | A controller that has seen nothing and has no answers.
controller :: Controller
controller = Controller [] [] [] [] 0 [] 0 [] [] []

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
  let ((done, _), c) = runState (foldM next ([], holding held) regss) controller {controllerAlarms = alarms, controllerOpenings = openings, controllerAnswers = answers, controllerIdle = idle}
   in (reverse done, c)
  where
    next (done, st) regs = do
      (r, st') <- runStateT (readRound fakeRounds (lift . saw . seenRound) regs) st
      pure (r : done, st')

-- | The requests of a round of the fake controller, through a link to it.
fakeRounds :: RoundRequests (StateT (LinkState FakeSession OpenFailure Ending) (State Controller)) FakeSession
fakeRounds =
  RoundRequests
    { askThrough = \r -> StateT (\st -> (\(st', reply) -> (reply, st')) <$> step (linkSessions fakeLink) st (\s -> Just (readSample (linkRequests fakeLink) s r))),
      roundClocks = hoistClocks lift fakeClocks
    }

-- | The controller's clocks: a monotonic one a quarter of a second on at
-- every look, a sleep it records, and a local time that stands still.
fakeClocks :: Clocks (State Controller)
fakeClocks =
  Clocks
    { monotonic = state (\c -> (Instant (controllerClock c), c {controllerClock = controllerClock c + 0.25})),
      sleep = requested . SleepFor,
      local = pure (zoned "2026-11-10T12:00:00.000+01:00")
    }

-- | A link's requests of the fake controller in 'State', which writes
-- nowhere.
fakeLink :: LinkRequests (State Controller) FakeSession FakeSession
fakeLink = fakeLinkIn id (const id) (const False)

-- | A link's requests of the fake controller in IO, its state in the
-- reference given. An exception in a read or write ends its session's
-- connection 'Abandoned', as a connection does.
fakeLinkIO ::
  IORef Controller ->
  -- | what an opening, a read or a write goes through, after it is
  -- recorded and before it is answered
  (forall a. RoundRequest -> IO a -> IO a) ->
  -- | the sessions a write may go out on
  (FakeSession -> Bool) ->
  LinkRequests IO FakeSession FakeSession
fakeLinkIO ref around = fakeLinkIn (inIO ref) (\q act -> around q act `onException` mapM_ abandon (askedOn q))
  where
    abandon s = inIO ref (endedWith s Abandoned)

-- | The fake controller's state in IO, in the reference given.
inIO :: IORef Controller -> State Controller a -> IO a
inIO ref m = atomicModifyIORef' ref (\c -> let (a, c') = runState m c in (c', a))

-- | A link's requests of the fake controller in a monad that holds its
-- state. A request ends its session's connection where its failure did.
fakeLinkIn ::
  (Monad m) =>
  -- | the controller's state in the monad
  (forall a. State Controller a -> m a) ->
  -- | what an opening, a read or a write goes through, after it is
  -- recorded and before it is answered
  (forall a. RoundRequest -> m a -> m a) ->
  -- | the sessions a write may go out on
  (FakeSession -> Bool) ->
  LinkRequests m FakeSession FakeSession
fakeLinkIn run around writable =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = asking Opening opening (const Nothing),
            closeSession = run . requested . Closing,
            viewOf = id,
            endedOf = \s -> run (gets (lookup s . controllerEnded)),
            idlePast = \s -> run (gets (\c -> if s `elem` controllerIdle c then Just 11 else Nothing)),
            sessionClocks = hoistClocks run fakeClocks
          },
      linkRequests =
        ModbusRequests
          { readSample = \s r ->
              let a = registerAddress r
               in sampleOf tableView r <$> asking (ReadOn s a) (if isAlarmCode a then alarm else answer) readEnding,
            readRaw = \s rq -> asking (ReadOn s (readAddress rq)) answer readEnding,
            writerOn = \s ->
              if writable s
                then Just (Writer (\t v -> widened <$> asking (WriteOn s (registerAddress (targetRegister t)) v) writing writeEnding))
                else Nothing
          }
    }
  where
    asking q answering ending = do
      run (requested q)
      a <- around q (run (state answering))
      mapM_ (\s -> run (mapM_ (endedWith s) (ending a))) (askedOn q)
      pure a
    readEnding = either failureEnding (const Nothing)
    writeEnding o = case o of
      Failed f -> failureEnding f
      _ -> Nothing
    widened :: Outcome 'Free -> Outcome c
    widened o = case o of
      Sent c -> Sent c
      Refused r -> Refused r
      Failed f -> Failed f
    opening c = case controllerOpenings c of
      Left why : rest -> (Left why, c {controllerOpenings = rest})
      rest -> let n = controllerSessions c + 1 in (Right (FakeSession n), c {controllerOpenings = drop 1 rest, controllerSessions = n})
    answer c = case controllerAnswers c of
      a : rest -> (a, c {controllerAnswers = rest})
      [] -> (Left (Ended NoAnswer), c)
    alarm c = case controllerAlarms c of
      a : rest -> (a, c {controllerAlarms = rest})
      [] -> (Right (B.pack [0, 0]), c)
    writing c = case controllerWrites c of
      o : rest -> (o, c {controllerWrites = rest})
      [] -> (Sent Confirmed, c)

-- | The session a read or a write goes out on.
askedOn :: RoundRequest -> Maybe FakeSession
askedOn q = case q of
  ReadOn s _ -> Just s
  WriteOn s _ _ -> Just s
  _ -> Nothing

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
  ReadDone a -> SawRead (registerAddress (askedKey a)) (fst <$> askedSent a) (fmap answerRaw . sampleResult . snd <$> askedSent a)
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
