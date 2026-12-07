{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  IDM.Navigator.Drive
-- Description :  Writing after every round what a step decides, and final values on every exit
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The part of a driver that every driver shares, whatever decides the
-- values. Round after round, 'drive' reads what the needs and the step name
-- through a link ("IDM.Navigator.Link"), hands the step its reads, and
-- writes the commands it answers with through the same link; and on every
-- exit, the step's own end or an exception, it writes the final values,
-- which nothing thrown once they began stops. The step is where a strategy
-- goes, so this module holds none.
--
-- A command goes to a free target only, so a loop that renews its values
-- cannot wear out an EEPROM register. It goes out only after a round that
-- ended with a session, and only where the link's session runs the software
-- the table describes; otherwise it is skipped, and nothing is sent. Other
-- software comes with an update, which restarts the controller and resets
-- 74 to 0 and 4108 to -1 (@doc\/verification\/2026-11-07-restart.md@).
--
-- Nothing here prints, and nothing installs a signal handler: a signal
-- reaches a drive as the exception its handler throws, and the program that
-- installs the handler decides which, as with
-- 'IDM.Navigator.Signals.interruptOnSignals'.
module IDM.Navigator.Drive
  ( -- * What a drive writes
    Command (..),
    DriveOn (..),
    Drive,

    -- * What it reports
    DriveEventOn (..),
    DriveEvent,
    SkipReason (..),
    Finish (..),

    -- * Driving
    DriveRequests (..),
    driveRequestsOn,
    driveWith,
    drive,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (SomeException, mask, throwIO, try)
import Control.Monad (void)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Time (ZonedTime, getZonedTime)
import GHC.Clock (getMonotonicTime)
import IDM.Navigator.Client (Session, SessionView)
import IDM.Navigator.Link (Exchange (..), LinkOn, Reply (..), SkipReason (..), linkOpenings, readAt, withLink, writeTo)
import IDM.Navigator.Register (Cost (..), Register, Value)
import IDM.Navigator.Rounds
import IDM.Navigator.Target (Target)
import IDM.Navigator.Write (Outcome (..))

-- | A write the loop may repeat.
data Command = Command (Target 'Free) Value
  deriving (Show, Eq)

-- | A driver, on sessions viewed as @v@, whose step ends for reasons of
-- type @r@.
data DriveOn v r = Drive
  { -- | read every round, beside what the needs name
    driveRegisters :: [Register],
    -- | what to write after a round, handed the reads of 'driveRegisters'
    -- only; 'Left' ends the drive, for the step's own reason
    driveStep :: RoundOn v -> IO (Either r [Command]),
    -- | written in this order on every exit
    driveFinal :: [Command]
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
    Skipped Command SkipReason
  | -- | the finals begin; their writes follow as 'Wrote' or 'Skipped'
    Finals

type DriveEvent = DriveEventOn SessionView

-- | How a drive ended: its step's reason, or an exception, a signal's among
-- them. The finals have gone out either way.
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
    driveLocalClock :: IO ZonedTime,
    -- | seconds
    driveMonotonicClock :: IO Double,
    -- | seconds
    sleepFor :: Double -> IO ()
  }

-- | The requests of a drive through the link given.
driveRequestsOn :: LinkOn s v -> DriveRequests s v
driveRequestsOn link =
  DriveRequests
    { driveLink = link,
      driveLocalClock = getZonedTime,
      driveMonotonicClock = getMonotonicTime,
      sleepFor = \t -> threadDelay (round (t * 1e6))
    }

-- | 'driveWith' on the controller, on a link of its own, whose session is
-- closed at the end.
drive :: IO Session -> (DriveEvent -> IO ()) -> Period -> [Need] -> Drive r -> IO (Finish r)
drive opening report period needs d = withLink opening (\link -> driveWith (driveRequestsOn link) report period needs d)

-- | Round after round, every period, read the union of what the needs and
-- the step name, hand each its reads, and write what the step answers, in
-- the order it answers. The first round begins at once; a round that
-- overran its period starts the next at once.
--
-- The commands of a round that ended without a session are skipped. A
-- write whose failure ended the connection skips the commands after it,
-- and the next round's first read opens a new session.
--
-- The finals go out on every exit, as in 'Control.Exception.finally': under
-- the ordinary mask, which an operation that blocks still interrupts, so
-- that the timeout of every request still works. They take the link's lock
-- like any write: a program stops its other users of the link before a
-- drive exits, so that the finals queue behind no one. Where the link opens
-- a session for them, it opens up to three, 10 s apart, and 10 s after a
-- session they lost; a final whose write ended the connection goes again on
-- the next session, within those three. The session stays with the link.
--
-- Once begun, the finals go on whatever is thrown in them. A write that
-- throws, as where a signal's exception lands in a wait for an answer,
-- counts as the session lost, which the link drops when next asked, and the
-- final goes again, within the three openings. An opening that throws is a
-- failed one, which the link reports with the result of its next call. A
-- 'report' that throws is passed over. After the finals, the first
-- exception a 'report' threw is thrown again; otherwise the first other one
-- turns a 'Finished' into 'Interrupted'. An exception thrown to the drive
-- while a 'report' blocks, as a signal's where stdout is a full pipe, is
-- the report's failure: it is thrown again rather than returned.
driveWith :: DriveRequests s v -> (DriveEventOn v -> IO ()) -> Period -> [NeedOn v] -> DriveOn v r -> IO (Finish r)
driveWith rq report (Period seconds) needs d = do
  reportFailed <- newIORef (Nothing :: Maybe SomeException)
  thrown <- newIORef Nothing
  let roundReport = report . RoundEvent
      skip why c = report (Skipped c why)
      go due = do
        now <- driveMonotonicClock rq
        sleepFor rq (max 0 (due - now))
        r <- readRound rr roundReport regs
        mapM_ (handOver r) needs
        stepped <- driveStep d (restrict (driveRegisters d) r)
        case stepped of
          Left why -> pure why
          Right cs -> do
            maybe (mapM_ (skip NoSession) cs) (const (sending cs)) (roundSession r)
            next <- driveMonotonicClock rq
            go (max (due + fromIntegral seconds) next)
      sending [] = pure ()
      sending (c@(Command t v) : cs) = do
        replied <- writeTo link t v
        mapM_ (roundReport . fromLink) (replyBefore replied)
        case replyResult replied of
          Left why -> mapM_ (skip why) (c : cs)
          Right x -> do
            report (Wrote c (exchangeResult x))
            case exchangeEnded x of
              Just why -> roundReport (Dropped why) >> mapM_ (skip NoSession) cs
              Nothing -> sending cs
      -- In the finals: what is thrown is kept, the first of each kind, and
      -- not let through.
      keepFirst ref e = modifyIORef' ref (maybe (Just e) Just)
      guarded :: IO a -> IO (Either SomeException a)
      guarded act = try act >>= \r -> r <$ either (keepFirst thrown) (const (pure ())) r
      told e = try (report e) >>= either (keepFirst reportFailed) pure
      toldRound = told . RoundEvent
      finals = do
        told Finals
        final tries AtOnce (driveFinal d)
      -- the openings left, which a final after a loss needs
      final _ _ [] = pure ()
      final left how cs@(c@(Command t v) : rest)
        | left <= 0, AfterPause <- how = mapM_ (told . (`Skipped` NoSession)) cs
        | otherwise = do
            case how of
              AtOnce -> pure ()
              AfterPause -> void (guarded (sleepFor rq apart))
            before <- linkOpenings link
            replied <- guarded (writeTo link t v)
            left' <- (\after -> left - (after - before)) <$> linkOpenings link
            case replied of
              Left _ -> final left' AfterPause cs
              Right reply -> do
                mapM_ (toldRound . fromLink) (replyBefore reply)
                case replyResult reply of
                  Left NoSession -> final left' AfterPause cs
                  Left SoftwareDiffers -> mapM_ (told . (`Skipped` SoftwareDiffers)) cs
                  Right x -> do
                    told (Wrote c (exchangeResult x))
                    case exchangeEnded x of
                      Just why -> toldRound (Dropped why) >> final left' AfterPause cs
                      Nothing -> final left' AtOnce rest
  mask $ \restore -> do
    ended <- try (restore (driveMonotonicClock rq >>= go))
    finals
    readIORef reportFailed >>= mapM_ throwIO
    inFinals <- readIORef thrown
    pure $ case (ended, inFinals) of
      (Left e, _) -> Interrupted e
      (Right _, Just e) -> Interrupted e
      (Right r, Nothing) -> Finished r
  where
    link = driveLink rq
    rr = RoundRequests (readAt link) (driveLocalClock rq) (driveMonotonicClock rq)
    regs = needed (needs <> [need (driveRegisters d) (const (pure ()))])
    tries = 3 :: Int
    apart = 10

-- | When a final is written.
data Reopening
  = AtOnce
  | -- | after the pause between tries, as after a failed opening or a
    -- session the finals lost
    AfterPause
