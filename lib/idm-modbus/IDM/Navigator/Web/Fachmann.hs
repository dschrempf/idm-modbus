{-# LANGUAGE DeriveFunctor #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Fachmann
-- Description :  Holding the Fachmann level while a program reads
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- 'withFachmann' holds the Fachmann level while an action runs, so that the
-- pages of that level answer, and leaves it on every exit where an entry of
-- its own may stand. The controller ends the level sixty minutes from the
-- entry, however often it was read meanwhile
-- (@doc/verification/2026-11-09-heating-run-as-on-1574.md@), so the hold
-- leaves it before then and enters again.
--
-- The hold reads the level in a thread of its own, every
-- 'holdPeriodSeconds' and when a renewal or a try is due, through the
-- program's web link, which other parts share. It asks 'decide', acts
-- through the link's two writes of the level, and counts a try with
-- 'afterTry'; those decisions have no IO, so that the test suite reaches
-- them, and the hold runs on any 'HoldRequests'.
--
-- Setting the user level is interface, not strategy: the hold changes no
-- setting of the machine, but the display shows the level too, and anyone
-- there, or another session, may change it.
module IDM.Navigator.Web.Fachmann
  ( -- * Holding the level
    withFachmann,
    withFachmannOn,
    HoldRequests (..),
    holdRequestsOn,
    HoldEventOn (..),
    HoldEvent,
    Change (..),
    NotLeft (..),
    NotHeld (..),
    holdPeriodSeconds,
    nextDue,

    -- * What a round decides
    Writability (..),
    Tries (..),
    Since (..),
    Holding (..),
    Decision (..),
    decide,
    Attempt (..),
    Untaken (..),
    attempt,
    afterTry,
    Claim (..),
    claimAfter,
    renewAfterSeconds,
    renewalMarginSeconds,
    periodFits,
    gapSeconds,
    maxTries,
  )
where

import Control.Concurrent (threadDelay)
import qualified Control.Concurrent.Async as Async
import Control.Exception (SomeException, mask, throwIO, try)
import Control.Monad (unless, void)
import Data.Either (isRight)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import GHC.Clock (getMonotonicTime)
import IDM.Navigator.Web (Status (..), UserLevel (..))
import IDM.Navigator.Web.Level (Entry (..), Exit (..), Sent (..), settleMicroseconds)
import IDM.Navigator.Web.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SkipReason (..), closeLink, enterFachmann, leaveFachmann)
import qualified IDM.Navigator.Web.Link as Link
import IDM.Navigator.Web.Session (Ending, Failure, SessionView, viewWritable)

-- | The requests a hold is made of, on sessions viewed as @v@ that end for
-- reasons of type @e@.
data HoldRequests m v e = HoldRequests
  { holdStatus :: m (Reply v e (Either Failure Status)),
    -- | 'Link.enterFachmann'
    holdEnter :: m (Reply v e (Either Failure Entry)),
    -- | 'Link.leaveFachmann'
    holdLeave :: m (Reply v e (Either Failure Exit)),
    -- | whether the level may be changed on a session of the view
    holdWritable :: v -> Bool,
    -- | let go of the session held, so that the next request opens another
    holdReopen :: m (),
    -- | seconds, monotonic
    holdClock :: m Double,
    holdSleep :: Double -> m ()
  }

-- | The requests of a hold through the link given, the level changed only
-- on a session whose view the predicate accepts.
holdRequestsOn :: (v -> Bool) -> LinkOn s v -> HoldRequests IO v Ending
holdRequestsOn canWrite link =
  HoldRequests
    { holdStatus = Link.askStatus link,
      holdEnter = enterFachmann link,
      holdLeave = leaveFachmann link,
      holdWritable = canWrite,
      holdReopen = closeLink link,
      holdClock = getMonotonicTime,
      holdSleep = threadDelay . ceiling . (* 1e6)
    }

-- | What a hold reports as it goes, on sessions viewed as @v@ that end for
-- reasons of type @e@.
data HoldEventOn v e
  = -- | a change of the level, or a decision about it: the session the
    -- request went out on, the change, and the level the controller
    -- reported after it. A line of a webwatch.
    LevelChanged (Maybe v) Change (Maybe UserLevel)
  | -- | the level could not be read; the round decides nothing
    LevelUnread Failure
  | -- | a renewal did not leave the level; the next round decides again
    RenewalNotLeft NotLeft
  | -- | the leave on exit did not leave the level
    ExitNotLeft NotLeft
  | -- | what the link did with its session for the hold, as
    -- "IDM.Navigator.Web.Link" reports it
    HoldLink (LinkEventOn v e)
  deriving (Show, Eq)

type HoldEvent = HoldEventOn SessionView Ending

-- | A change of level, or a decision about it, as a line of a webwatch
-- names it.
data Change
  = LevelEntered
  | -- | a renewal begins
    LevelLeaving
  | LevelRenewed
  | -- | Kunde, or another level, where Fachmann was entered
    LevelFellBack
  | -- | a try that did not take
    LevelFailed Untaken
  | -- | 'maxTries' tries in a row did not take: the hold tries no more, and
    -- the action reads on at whatever level the controller is at
    LevelGaveUp
  | -- | the session runs other software than the table describes; nothing
    -- is tried until one does
    LevelNotWritable
  | -- | the leave on exit
    LevelLeft
  deriving (Show, Eq)

-- | Why a leave did not leave the level.
data NotLeft
  = -- | nothing was sent: no session, or one on other software than the
    -- table describes
    LeaveUnsent SkipReason
  | -- | a level neither Kunde nor Fachmann; nothing was sent
    LeaveDeclined Int
  | -- | Fachmann without the notice that would close it; nothing was sent
    LeaveWithoutNotice
  | -- | nothing was sent: the level, or the notices, could not be read
    -- before the leave
    LeaveFailed Failure
  | -- | the leave went out, or may have, and the level could not be read
    -- after it
    LeaveUnreadAfter Failure
  | -- | the leave went out, and the controller reported this level after it
    LeaveUnchanged UserLevel
  deriving (Show, Eq)

-- | Why a leave that went out, or may have, did not leave the level, given
-- the level read after it, or why it was not.
unleft :: Either Failure UserLevel -> NotLeft
unleft = either LeaveUnreadAfter LeaveUnchanged

-- | Why 'withFachmann' did not run its action. Nothing was sent but where
-- 'HeldNotLeft' says so.
data NotHeld v
  = -- | no session could be opened
    HeldNoSession
  | -- | the level could not be read
    HeldUnread Failure
  | -- | the session runs other software than the table describes
    HeldUnwritable v
  | -- | a level neither Kunde nor Fachmann
    HeldAt Int
  | -- | the level was Fachmann, and leaving it, so that the hold knows when
    -- the sixty minutes of its own entry begin, failed
    HeldNotLeft NotLeft
  deriving (Show, Eq)

-- | Seconds between two reads of the level, where nothing is due sooner: a
-- level that fell back is entered again within them, once 'gapSeconds'
-- have passed.
holdPeriodSeconds :: Double
holdPeriodSeconds = 30

-- | 'withFachmannOn' the web link given, the level changed only on a
-- session on the software the table describes.
withFachmann :: LinkOn s SessionView -> (HoldEvent -> IO ()) -> IO a -> IO (Either (NotHeld SessionView) a)
withFachmann link = withFachmannOn (holdRequestsOn (isRight . viewWritable) link)

-- | Hold the Fachmann level while the action runs, and leave it on every
-- exit where an entry of the hold's own may stand, its 'Claim'.
--
-- First the level is read. Kunde is entered in the hold's first round, and
-- Fachmann left now, to be entered 'gapSeconds' later, so that the hold
-- knows when its sixty minutes began. At any other level, at Fachmann where
-- the leave fails, or on other software than the table describes, the
-- action does not run, and 'NotHeld' says why.
--
-- Then the action runs in the calling thread, so that an exception thrown
-- to that thread, a signal's, interrupts it, and the hold in a thread of its
-- own. A hold that throws interrupts the action with its exception, wrapped
-- in 'Async.ExceptionInLinkedThread'. A hold that gave up ends, and the
-- action reads on.
--
-- On exit, the action's return or an exception, the hold's thread is ended
-- first, then the level left where the hold's entry may stand: on the
-- link's session, or, where that fails, on a new one. Only Fachmann is left:
-- at Kunde, or at another level, nothing is sent. After an entry that did
-- not read Fachmann, Kunde is read again once 'settleMicroseconds' have
-- passed, since the controller may not have applied the entry yet. The
-- leave runs under the ordinary mask, as in 'Control.Exception.finally', so
-- that the timeouts of its requests still work: a program that wants no
-- second signal to cut it short ignores signals from the first on. The
-- action's exception is thrown again after the leave; one the leave throws,
-- in its place.
withFachmannOn :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO a -> IO (Either (NotHeld v) a)
withFachmannOn rq report action =
  begin rq report >>= \case
    Left why -> pure (Left why)
    Right since -> do
      claim <- newIORef Unclaimed
      mask $ \restore -> do
        r <-
          try . restore $
            Async.withAsync (holdLoop rq report claim (Holding (Tries 0) since)) $ \h ->
              Async.link h >> action
        leaveAtExit rq report claim
        either (throwIO :: SomeException -> IO b) (pure . Right) r

-- | What the link did with its session in a call, as the hold reports it.
linked :: (HoldEventOn v e -> IO ()) -> Reply v e a -> IO ()
linked report = mapM_ (report . HoldLink) . replyBefore

-- | A loss the request caused, as the hold reports it.
dropped :: (HoldEventOn v e -> IO ()) -> Exchange v e a -> IO ()
dropped report = mapM_ (report . HoldLink . SessionDropped) . exchangeEnded

-- | The level before the first round, and where the hold stands with it.
begin :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO (Either (NotHeld v) (Since Double))
begin rq report = do
  reply <- holdStatus rq
  linked report reply
  case replyResult reply of
    Left _ -> pure (Left HeldNoSession)
    Right x -> do
      dropped report x
      case exchangeResult x of
        Left e -> pure (Left (HeldUnread e))
        Right st
          | not (holdWritable rq (exchangeSession x)) -> pure (Left (HeldUnwritable (exchangeSession x)))
          | otherwise -> case statusUserLevel st of
              Customer -> pure (Right Unentered)
              OtherLevel n -> pure (Left (HeldAt n))
              Fachmann -> leaving
  where
    leaving = do
      reply <- holdLeave rq
      linked report reply
      case replyResult reply of
        Left why -> pure (Left (HeldNotLeft (LeaveUnsent why)))
        Right x -> do
          dropped report x
          case exchangeResult x of
            Left e -> pure (Left (HeldNotLeft (LeaveFailed e)))
            Right AlreadyCustomer -> pure (Right Unentered)
            Right (ExitDeclined n) -> pure (Left (HeldNotLeft (LeaveDeclined n)))
            Right NoNotice -> pure (Left (HeldNotLeft LeaveWithoutNotice))
            Right (ExitSent sent) -> case sentAfter sent of
              Right Customer -> do
                report (LevelChanged (Just (exchangeSession x)) LevelLeaving (Just Customer))
                Right . Paused <$> holdClock rq
              after -> pure (Left (HeldNotLeft (unleft after)))

-- | The hold's rounds, the first at once, until it gives up.
holdLoop :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Claim -> Holding Double -> IO ()
holdLoop rq report claim h0 = holdClock rq >>= go h0
  where
    go h due = do
      now <- holdClock rq
      holdSleep rq (max 0 (due - now))
      holdRound rq report claim h >>= \case
        Nothing -> pure ()
        Just h' -> do
          after <- holdClock rq
          go h' (max after (nextDue (due + holdPeriodSeconds) h'))

-- | When the next round is due, at the latest at the instant given: sooner
-- where a renewal, or a try after 'gapSeconds', is due before it.
nextDue :: Double -> Holding Double -> Double
nextDue latest (Holding _ since) = case since of
  Entered t -> min latest (t + renewAfterSeconds)
  Paused t -> min latest (t + gapSeconds)
  Tried t -> min latest (t + gapSeconds)
  _ -> latest

-- | Read the level and act on it, where the hold stands at instants on the
-- monotonic clock, and keep the 'Claim' for the leave on exit. 'Nothing'
-- once the hold has given up.
holdRound :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Claim -> Holding Double -> IO (Maybe (Holding Double))
holdRound rq report claim h@Holding {holdingTries = tries, holdingSince = since} = do
  reply <- holdStatus rq
  linked report reply
  case replyResult reply of
    -- no level read: nothing to decide on
    Left _ -> pure (Just h)
    Right x -> do
      dropped report x
      let v = exchangeSession x
      level <- either (\e -> Nothing <$ report (LevelUnread e)) (pure . Just . statusUserLevel) (exchangeResult x)
      now <- holdClock rq
      let writability = if holdWritable rq v then CanWrite else CannotWrite
          noted change = report (LevelChanged (Just v) change level)
      case decide writability level (fmap (now -) h) of
        Hold -> pure (Just h)
        Unwritable -> Just h {holdingSince = Barred} <$ noted LevelNotWritable
        GiveUp -> Nothing <$ noted LevelGaveUp
        FellBack -> Just h {holdingSince = Unentered} <$ (writeIORef claim Unclaimed >> noted LevelFellBack)
        Try -> Just <$> entry
        Renew -> Just <$> renewal
  where
    entry = do
      started <- holdClock rq
      before <- readIORef claim
      -- an entry interrupted in flight may have gone out
      writeIORef claim Pending
      reply <- holdEnter rq
      linked report reply
      case replyResult reply of
        -- nothing was sent
        Left _ -> h <$ writeIORef claim before
        Right x -> do
          let a = attempt (exchangeResult x)
              v = exchangeSession x
          writeIORef claim (claimAfter a)
          case a of
            Took -> report (LevelChanged (Just v) (took since) (Just Fachmann))
            Untaken u -> report (LevelChanged (Just v) (LevelFailed u) (untakenLevel u))
            Preempted -> pure ()
          dropped report x
          pure (afterTry started tries a)
    untakenLevel u = case u of
      AnsweredAt l -> Just l
      Declined n -> Just (OtherLevel n)
      FailedWith _ -> Nothing
      UnreadAfter _ -> Nothing
    renewal = do
      reply <- holdLeave rq
      linked report reply
      case replyResult reply of
        Left why -> h <$ report (RenewalNotLeft (LeaveUnsent why))
        Right x -> do
          let v = exchangeSession x
          h' <- case exchangeResult x of
            Right (ExitSent sent) -> case sentAfter sent of
              Right Customer -> do
                writeIORef claim Unclaimed
                report (LevelChanged (Just v) LevelLeaving (Just Customer))
                Holding tries . Paused <$> holdClock rq
              after -> h <$ report (RenewalNotLeft (unleft after))
            -- fell back between the two reads
            Right AlreadyCustomer -> do
              writeIORef claim Unclaimed
              report (LevelChanged (Just v) LevelFellBack (Just Customer))
              pure (Holding tries Unentered)
            Right (ExitDeclined n) -> h <$ report (RenewalNotLeft (LeaveDeclined n))
            Right NoNotice -> h <$ report (RenewalNotLeft LeaveWithoutNotice)
            Left e -> h <$ report (RenewalNotLeft (LeaveFailed e))
          h' <$ dropped report x
    -- the entry that ends a renewal's pause
    took (Paused _) = LevelRenewed
    took _ = LevelEntered

-- | What a try of the leave on exit came to.
data LeaveTry
  = -- | another session could do better: none could be opened, or the
    -- request failed
    TryAnother
  | -- | the level read Kunde, and nothing was sent
    FoundCustomer
  | -- | the level was left, or is not to be left: another session, whose
    -- controller answers alike, could not do better
    Finished

-- | The leave on exit; see 'withFachmannOn'.
leaveAtExit :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Claim -> IO ()
leaveAtExit rq report claim =
  readIORef claim >>= \case
    Unclaimed -> pure ()
    Held -> void leaving
    Pending ->
      leaving >>= \case
        FoundCustomer -> holdSleep rq (fromIntegral settleMicroseconds / 1e6) >> void leaving
        _ -> pure ()
  where
    leaving =
      leaveOnce >>= \case
        TryAnother -> holdReopen rq >> leaveOnce
        r -> pure r
    notLeft why = report (ExitNotLeft why)
    leaveOnce = do
      reply <- holdLeave rq
      linked report reply
      case replyResult reply of
        Left NoSession -> TryAnother <$ notLeft (LeaveUnsent NoSession)
        -- a session on other software is one whose controller answered
        Left SoftwareDiffers -> Finished <$ notLeft (LeaveUnsent SoftwareDiffers)
        Right x -> do
          r <- case exchangeResult x of
            Right (ExitSent sent) -> case sentAfter sent of
              Right after -> do
                report (LevelChanged (Just (exchangeSession x)) LevelLeft (Just after))
                unless (after == Customer) (notLeft (LeaveUnchanged after))
                pure Finished
              -- the level is not known: another session reads it
              Left e -> TryAnother <$ notLeft (LeaveUnreadAfter e)
            Right AlreadyCustomer -> pure FoundCustomer
            Right (ExitDeclined n) -> Finished <$ notLeft (LeaveDeclined n)
            Right NoNotice -> Finished <$ notLeft LeaveWithoutNotice
            Left e -> TryAnother <$ notLeft (LeaveFailed e)
          r <$ dropped report x

-- | Whether the round's session gave a
-- 'IDM.Navigator.Web.Session.Writable': whether it is on the software the
-- table describes.
data Writability = CanWrite | CannotWrite
  deriving (Show, Eq)

-- | Tries in a row that did not take. An entry that takes resets them.
newtype Tries = Tries Int
  deriving (Show, Eq, Ord)

-- | What the hold last did about the level, and when.
data Since t
  = -- | nothing yet, the level fell back, or a try sent nothing: an entry
    -- is due, and a Fachmann level read is not the hold's
    Unentered
  | -- | an entry took
    Entered t
  | -- | the hold left the level, to enter it again after 'gapSeconds'
    Paused t
  | -- | a try went out, or may have, and did not take
    Tried t
  | -- | the session gave no 'IDM.Navigator.Web.Session.Writable', and the
    -- hold said so
    Barred
  deriving (Show, Eq, Functor)

-- | Where the hold stands with the level. The hold keeps instants;
-- 'decide' is given the seconds since them.
data Holding t = Holding
  { holdingTries :: Tries,
    holdingSince :: Since t
  }
  deriving (Show, Eq, Functor)

-- | What the hold does in a round, after reading the level.
data Decision
  = -- | send nothing. Also where the level is Fachmann and the hold has no
    -- entry of its own that may stand: a person's at the display or another
    -- session's, which the hold reads at until it falls back.
    Hold
  | -- | try an entry
    Try
  | -- | leave the level, to enter it again 'gapSeconds' later. Also where
    -- an entry of the hold that did not take at once turned Fachmann, so
    -- that it knows when the sixty minutes began.
    Renew
  | -- | the level is not Fachmann where an entry took; the next round tries
    FellBack
  | -- | 'maxTries' tries in a row did not take; try no more
    GiveUp
  | -- | the session gives no 'IDM.Navigator.Web.Session.Writable'; try
    -- nothing
    Unwritable
  deriving (Show, Eq)

-- | The decision for a round. From 'maxTries' tries on, it is 'GiveUp'
-- whatever else holds, so a hold that has given up tries nothing again.
decide ::
  Writability ->
  -- | the level the round read, if it did
  Maybe UserLevel ->
  -- | with the seconds since what the hold did last
  Holding Double ->
  Decision
decide writability level (Holding tries since)
  | tries >= maxTries = GiveUp
  | writability == CannotWrite = if since == Barred then Hold else Unwritable
  | otherwise = case (level, since) of
      (Nothing, _) -> Hold
      (Just Fachmann, Entered t)
        | t >= renewAfterSeconds -> Renew
        | otherwise -> Hold
      -- an entry that took late: when the sixty minutes began is not known
      (Just Fachmann, Tried _) -> Renew
      -- not the hold's: it sends nothing
      (Just Fachmann, _) -> Hold
      (Just _, Entered _) -> FellBack
      (Just _, Paused t) -> after t
      (Just _, Tried t) -> after t
      (Just _, Unentered) -> Try
      (Just _, Barred) -> Try
  where
    after t = if t >= gapSeconds then Try else Hold

-- | What a try came to.
data Attempt
  = -- | the level is Fachmann now
    Took
  | Untaken Untaken
  | -- | Fachmann already, though the round read another level; nothing was
    -- sent, and the level is not the hold's
    Preempted
  deriving (Show, Eq)

-- | Why a try did not take.
data Untaken
  = -- | the entry answered, and the controller reported this level after it
    AnsweredAt UserLevel
  | -- | a level neither Kunde nor Fachmann; nothing was sent
    Declined Int
  | -- | nothing was sent: the level could not be read before the entry
    FailedWith Failure
  | -- | the entry went out, or may have, and the level could not be read
    -- after it
    UnreadAfter Failure
  deriving (Show, Eq)

attempt :: Either Failure Entry -> Attempt
attempt r = case r of
  Right (EntrySent sent) -> case sentAfter sent of
    Right Fachmann -> Took
    Right l -> Untaken (AnsweredAt l)
    Left e -> Untaken (UnreadAfter e)
  Right (EntryDeclined n) -> Untaken (Declined n)
  Right AlreadyFachmann -> Preempted
  Left e -> Untaken (FailedWith e)

-- | Where the hold stands after a try begun at the instant. A try that sent
-- nothing counts, but leaves no entry that may take late.
afterTry :: t -> Tries -> Attempt -> Holding t
afterTry t tries@(Tries n) a = case a of
  Took -> Holding (Tries 0) (Entered t)
  Untaken (FailedWith _) -> Holding (Tries (n + 1)) Unentered
  Untaken (Declined _) -> Holding (Tries (n + 1)) Unentered
  Untaken _ -> Holding (Tries (n + 1)) (Tried t)
  Preempted -> Holding tries Unentered

-- | Whether a Fachmann level may be the hold's own, which it leaves on
-- exit. A level the hold did not enter, a person's at the display or a
-- remote session's, it leaves alone then.
data Claim
  = -- | no entry of the hold stands: it sent none, left the level since, or
    -- saw it fall back
    Unclaimed
  | -- | an entry of the hold went out, or may have, and the level did not
    -- read Fachmann after it: it may still take. The hold counts an entry
    -- as one from before it is sent.
    Pending
  | -- | an entry of the hold took
    Held
  deriving (Show, Eq)

-- | The claim after a try. An entry that answered but left the level at
-- Kunde may still take, and one whose level was not read after it may have
-- gone out. An entry that failed before it was sent claims nothing: the
-- round's read found the level not Fachmann, 'gapSeconds' or more after
-- the hold's last entry.
claimAfter :: Attempt -> Claim
claimAfter a = case a of
  Took -> Held
  Untaken (AnsweredAt _) -> Pending
  Untaken (UnreadAfter _) -> Pending
  -- nothing was sent
  Untaken (FailedWith _) -> Unclaimed
  Untaken (Declined _) -> Unclaimed
  Preempted -> Unclaimed

-- | Seconds from an entry to its renewal, 'renewalMarginSeconds' short of
-- the sixty minutes the controller grants
-- (@doc/verification/2026-11-09-heating-run-as-on-1574.md@).
renewAfterSeconds :: Double
renewAfterSeconds = 60 * 60 - renewalMarginSeconds

-- | Seconds from a renewal's due time to the end of the level: room for a
-- round's period, the pause of 'gapSeconds' and the entry's own wait for the
-- hour to turn.
renewalMarginSeconds :: Double
renewalMarginSeconds = 5 * 60

-- | Whether a hold whose rounds start the seconds apart renews in time: the
-- round that leaves the level must fall within 'renewalMarginSeconds'. With
-- a longer period the level ends before the hold renews it, and the pages
-- of the Fachmann level are refused until a round enters it again.
-- 'holdPeriodSeconds' fits.
periodFits :: Double -> Bool
periodFits period = period < renewalMarginSeconds

-- | Seconds from a leave to the entry after it, and from a try that did not
-- take to the next. An entry sent seconds after a leave answered success and
-- left the level at Kunde; sent again 20 s later it took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@). 30 s
-- leave a margin.
gapSeconds :: Double
gapSeconds = 30

-- | Tries in a row before the hold gives up. Repeated wrong entries block
-- the code input for a while, @N2_USERLEVELINPUTBLOCKED@, as
-- Xerolux/idm-heatpump-hass reports, untested here; an entry that did not
-- take may count as one. On 2026-11-10 the second try took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@), so three
-- leave one spare.
maxTries :: Tries
maxTries = Tries 3
