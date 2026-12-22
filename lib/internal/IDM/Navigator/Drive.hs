{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  IDM.Navigator.Drive
-- Description :  Writing after every round what a step decides, and final values on every exit after a write
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The part of a driver that every driver shares, whatever decides the
-- values. Round after round, 'drive' reads what the needs and the step name
-- through a link ("IDM.Navigator.Link"), hands the step its reads and what
-- its last commands came to, and writes the commands it answers with
-- through the same link; and on every exit, the step's own end or an
-- exception, it writes the final values, which nothing thrown once they
-- began stops. It writes them only where a command of its own may have
-- reached the controller: a drive that wrote nothing has nothing to
-- release, and its finals would overwrite what another writer left. The
-- step is where a strategy goes, so this module holds none.
--
-- The finals are 'release' too, for a program that writes without 'drive'
-- and calls them on its way out, as from its own
-- 'Control.Exception.bracket'.
--
-- After a round read while the display had lost the central unit, or one
-- whose alarm codes were not all read on a session that stands, the step
-- is not called and nothing is sent: the round's values may be those of
-- an outage's start ('IDM.Navigator.Rounds.Outage'). The first round or
-- two of an outage are not marked, and their step is called as any other.
--
-- A command goes to a free target only, so a loop that renews its values
-- cannot wear out an EEPROM register. It is skipped, and nothing sent,
-- after a round whose read found no session or lost it, and where the
-- link's session runs other software than the table describes.
-- Other software comes with an update, which restarts the controller and
-- resets 74 to 0 and 4108 to -1
-- (@doc\/verification\/2026-11-07-restart.md@).
--
-- Nothing here prints, and nothing installs a signal handler: a signal
-- reaches a drive as the exception its handler throws, and the program that
-- installs the handler decides which, as with
-- 'IDM.Navigator.Signals.interruptOnSignals'.
module IDM.Navigator.Drive
  ( -- * What a drive writes
    Command (..),
    WrittenOn (..),
    Written,
    DriveOn (..),
    Drive,
    Reopening (..),
    defaultReopening,

    -- * What it reports
    DriveEventOn (..),
    DriveEvent,
    SkipReason (..),
    Finish (..),

    -- * Driving
    DriveRequests (..),
    Clocks (..),
    systemClocks,
    Instant (..),
    diffInstant,
    addInstant,
    driveRequestsOn,
    driveWith,
    drive,

    -- * The finals alone
    ReleasedOn (..),
    Released,
    release,
  )
where

import Control.Exception (SomeException, mask, mask_, throwIO, try)
import Control.Monad (void)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (isNothing)
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP (Failure (..))
import IDM.Navigator.Client (OpenFailure, Session, SessionView)
import IDM.Navigator.Link (Exchange (..), LinkOn, Reply (..), SkipReason (..), aroundReply, linkOpenings, replyKept, withLink, writeTo)
import IDM.Navigator.Register (Cost (..), Register, Value)
import IDM.Navigator.Rounds
import qualified IDM.Navigator.Rounds.Core as Core
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write (Outcome (..))

-- | A write the loop may repeat.
data Command = Command (Target 'Free) Value
  deriving (Show, Eq)

-- | A command, and what came of it, on sessions viewed as @v@.
data WrittenOn v = Written
  { writtenCommand :: Command,
    -- | the outcome of its write, or why nothing was sent
    writtenResult :: Either (SkipReason v) (Outcome 'Free)
  }
  deriving (Show, Eq)

type Written = WrittenOn SessionView

-- | A driver, on sessions viewed as @v@, whose step ends for reasons of
-- type @r@.
data DriveOn v r = Drive
  { -- | read every round, beside what the needs name
    driveRegisters :: [Register],
    -- | what to write after a round, handed what the commands of the round
    -- before came to, in their order, and the reads of 'driveRegisters'
    -- only, and the round's mark; 'Left' ends the drive, for the step's own
    -- reason. The first round's step, and one after a step that answered
    -- none, is handed none; one after rounds it was not called for
    -- ('Unstepped'), what the commands of the last step called came to.
    driveStep :: [WrittenOn v] -> RoundOn v -> IO (Either r [Command]),
    -- | written in this order on every exit after a command that may have
    -- reached the controller
    driveFinal :: [Command],
    driveReopening :: Reopening
  }

type Drive r = DriveOn SessionView r

-- | What a drive reports as it goes.
data DriveEventOn v
  = -- | a read, or a session's opening, failed opening, loss or retirement;
    -- also those of the writes and the finals
    RoundEvent (RoundEventOn v)
  | Wrote Command (Outcome 'Free)
  | -- | nothing was sent: no session, as after a write that ended the one
    -- there was, or one that runs other software than the table describes
    Skipped Command (SkipReason v)
  | -- | the step was not called after the round, and nothing sent, for
    -- the round's mark: 'InOutage', or 'OutageUnknown' where the round's
    -- session stands, as after an alarm code's refusal. After an
    -- 'OutageUnknown' whose round found no session or lost it, the step is
    -- called and its commands are 'Skipped', as after any such round.
    Unstepped Outage
  | -- | the finals begin; their writes follow as 'Wrote' or 'Skipped'
    Finals

type DriveEvent = DriveEventOn SessionView

-- | How the finals open a session where the link holds none, or has lost
-- the one it held.
data Reopening = Reopening
  { -- | the sessions the finals open at most
    reopenings :: Int,
    -- | the time before each opening of the finals, and after a session
    -- they lost
    reopeningPause :: NominalDiffTime
  }
  deriving (Show, Eq)

-- | Three openings, 10 s apart.
defaultReopening :: Reopening
defaultReopening = Reopening 3 10

-- | How a drive ended: its step's reason, or an exception, a signal's among
-- them. The finals have gone out either way, where a command of the drive
-- may have reached the controller.
data Finish r
  = Finished r
  | -- | thrown before the finals, or, where the step had ended the drive,
    -- the first exception thrown in them
    Interrupted SomeException
  deriving (Show)

-- | The requests a drive is made of.
data DriveRequests s v = DriveRequests
  { -- | what the rounds read through, and the commands and the finals are
    -- written through
    driveLink :: LinkOn s v,
    -- | the clocks the rounds and the pause before a reopening go by
    driveClocks :: Clocks IO
  }

-- | The requests of a drive through the link given.
driveRequestsOn :: LinkOn s v -> DriveRequests s v
driveRequestsOn link =
  DriveRequests
    { driveLink = link,
      driveClocks = systemClocks
    }

-- | 'driveWith' on the controller, on a link of its own, whose session is
-- closed at the end.
drive :: IO (Either OpenFailure Session) -> (DriveEvent -> IO ()) -> Period -> [Need] -> Drive r -> IO (Finish r)
drive opening report p needs d = withLink opening (\link -> driveWith (driveRequestsOn link) report p needs d)

-- | Round after round, every period, read the union of what the needs due
-- in the round and the step name, hand each its reads, and write what the step answers, in
-- the order it answers, paced as 'Core.everyPeriod' says.
--
-- After a round marked 'InOutage', or 'OutageUnknown' on a session that
-- stands, the step is not called, which an 'Unstepped' reports, and the
-- drive goes on with the next round. The commands of a round whose read
-- found no session, or lost it, are skipped. A write whose failure
-- ended the connection skips the commands after it, and the next round's
-- first read opens a new session. The step of the next round is handed
-- what each command came to.
--
-- The finals go out on every exit, as in 'Control.Exception.finally', and
-- as 'release' writes them, with the drive's 'driveReopening', once a
-- command of the drive may have reached the controller: one that was
-- 'Sent', one that 'Failed' other than 'Unsent', or one an exception
-- interrupted. Before that a drive ends without them, and reports no
-- 'Finals'. A program stops its other users of the link before a drive
-- exits, so that the finals queue behind no one. The session stays with the link.
--
-- After the finals, the first exception a @report@ threw in them is thrown
-- again; otherwise the first other one turns a 'Finished' into
-- 'Interrupted'. An exception thrown to the drive while a @report@ blocks
-- is the report's failure: it is thrown again rather than returned.
--
-- The rounds and the finals wait for each @report@, and nothing interrupts
-- one in the finals once a program ignores its signals there, so a report
-- that may block, as a print to a pipe no one reads, holds the finals back
-- for as long: a program queues such a print and returns.
driveWith :: DriveRequests s v -> (DriveEventOn v -> IO ()) -> Period -> [NeedOn v] -> DriveOn v r -> IO (Finish r)
driveWith rq report p needs d = do
  -- whether a command may have reached the controller
  reached <- newIORef False
  let roundReport = report . RoundEvent
      skip why c = Written c (Left why) <$ report (Skipped c why)
      oneRound n previous = do
        r <- neededRound rr roundReport needs (driveRegisters d) n
        case unstepped r of
          Just o -> Right previous <$ report (Unstepped o)
          Nothing -> do
            stepped <- driveStep d previous (restrict (driveRegisters d) r)
            case stepped of
              Left why -> pure (Left why)
              Right cs -> Right <$> if lost r then mapM (skip NoSession) cs else sending cs
      sending [] = pure []
      sending (c@(Command t v) : cs) = do
        -- set before the write, so that an exception in it leaves it set
        before <- readIORef reached
        writeIORef reached True
        replied <- writeTo link t v
        writeIORef reached (before || either (const False) (mayHaveReached . exchangeResult) (replyResult replied))
        wrote <- aroundReply (roundReport . LinkDid) replied $ case replyResult replied of
          Left why -> pure (Left why)
          Right x -> Right (exchangeResult x) <$ report (Wrote c (exchangeResult x))
        case wrote of
          Left why -> mapM (skip why) (c : cs)
          Right o ->
            (Written c (Right o) :) <$> case replyKept replied of
              Nothing -> mapM (skip NoSession) cs
              Just _ -> sending cs
  mask $ \restore -> do
    ended <- try (restore (Core.everyPeriod (driveClocks rq) p [] oneRound))
    wrote <- readIORef reached
    thrown <- if wrote then releasedThrown <$> release rq (driveReopening d) report (driveFinal d) else pure Nothing
    pure $ case (ended, thrown) of
      (Left e, _) -> Interrupted e
      (Right _, Just e) -> Interrupted e
      (Right r, Nothing) -> Finished r
  where
    link = driveLink rq
    lost r = isNothing (roundSession r)
    unstepped r = case roundMark r of
      InOutage -> Just InOutage
      OutageUnknown | not (lost r) -> Just OutageUnknown
      _ -> Nothing
    rr = (roundRequestsOn link) {roundClocks = driveClocks rq}

-- | Whether the write may have taken effect.
mayHaveReached :: Outcome 'Free -> Bool
mayHaveReached o = case o of
  Sent _ -> True
  Refused _ -> False
  Failed (Unsent _) -> False
  Failed _ -> True

-- | What the finals came to, on sessions viewed as @v@.
data ReleasedOn v = Released
  { -- | each final, in its order, and what its last try came to
    releasedWrites :: [WrittenOn v],
    -- | the first exception thrown in the finals, other than a report's
    releasedThrown :: Maybe SomeException
  }
  deriving (Show)

type Released = ReleasedOn SessionView

-- | Write the finals, in their order, through the link of the requests,
-- reporting 'Finals' first. A program that writes without 'drive' calls it
-- on its way out; 'drive' calls it on every exit after a command that may
-- have reached the controller.
--
-- They go out under the ordinary mask, which an operation that blocks still
-- interrupts, so that the timeout of every request still works. They take
-- the link's lock like any write. Where the link opens a session for them,
-- the 'Reopening' bounds how many it opens and how long it waits before
-- each, and after a session they lost; a final whose write ended the
-- connection goes again on the next session, within those openings. On a
-- closed link, which opens no session, they are skipped as 'NoSession' at
-- once.
--
-- Once begun, the finals go on whatever is thrown in them. A write that
-- throws, as where a signal's exception lands in a wait for an answer,
-- counts as the session lost, which the link drops when next asked, and the
-- final goes again, within the openings. An opening that throws is a failed
-- one, which the link reports with the result of its next call. A report
-- that throws is passed over, and the first exception a report threw is
-- thrown again after the finals; the first other one is in 'Released'. A
-- report that blocks holds them back, as in 'driveWith'.
release :: DriveRequests s v -> Reopening -> (DriveEventOn v -> IO ()) -> [Command] -> IO (ReleasedOn v)
release rq reopening report commands = mask_ $ do
  reportFailed <- newIORef (Nothing :: Maybe SomeException)
  thrown <- newIORef Nothing
  let -- what is thrown is kept, the first of each kind, and not let through
      keepFirst ref e = modifyIORef' ref (maybe (Just e) Just)
      guarded :: IO a -> IO (Either SomeException a)
      guarded act = try act >>= \r -> r <$ either (keepFirst thrown) (const (pure ())) r
      told e = try (report e) >>= either (keepFirst reportFailed) pure
      toldRound = told . RoundEvent
      skipAll why = mapM (\c -> Written c (Left why) <$ told (Skipped c why))
      -- the openings left, which a final after a loss needs
      final _ _ [] = pure []
      final left how cs@(c@(Command t v) : rest)
        | left <= 0, AfterPause <- how = skipAll NoSession cs
        | otherwise = do
            case how of
              AtOnce -> pure ()
              AfterPause -> void (guarded (sleep (driveClocks rq) (reopeningPause reopening)))
            before <- linkOpenings link
            replied <- guarded (writeTo link t v)
            opened <- subtract before <$> linkOpenings link
            let left' = left - opened
            case replied of
              Left _ -> final left' AfterPause cs
              Right reply -> do
                wrote <- aroundReply (toldRound . LinkDid) reply $ case replyResult reply of
                  Left why -> pure (Left why)
                  Right x -> Right (exchangeResult x) <$ told (Wrote c (exchangeResult x))
                case wrote of
                  -- a link without a session opens one when asked, unless
                  -- it is closed, which no try opens again
                  Left NoSession | opened == 0 -> skipAll NoSession cs
                  Left NoSession -> final left' AfterPause cs
                  Left why@(NotWritableOn _) -> skipAll why cs
                  Right o -> case replyKept reply of
                    Nothing -> final left' AfterPause cs
                    Just _ -> (Written c (Right o) :) <$> final left' AtOnce rest
  told Finals
  written <- final (reopenings reopening) AtOnce commands
  readIORef reportFailed >>= mapM_ throwIO
  Released written <$> readIORef thrown
  where
    link = driveLink rq

-- | When a final is written.
data Pace
  = AtOnce
  | -- | after the pause between openings, as after a failed opening or a
    -- session the finals lost
    AfterPause
