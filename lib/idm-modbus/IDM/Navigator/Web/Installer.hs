{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Installer
-- Description :  Holding the installer level while a program reads
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- 'withInstaller' holds the installer level while an action runs, so that the
-- pages of that level answer, and leaves it on every exit where an entry of
-- its own may stand. The controller ends the level sixty minutes from the
-- last entry, however often it was read meanwhile, and an entry sent at
-- installer level restarts them
-- (@doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md@),
-- so the hold sends one before then.
--
-- The hold reads the level in a thread of its own, every
-- 'holdPeriod' and when a renewal or a try is due, through the
-- program's web link, which other parts share, and acts through the link's
-- writes of the level. What it decides has no IO and is private to the
-- package, so that the test suite reaches it, and the hold runs on any
-- 'HoldRequests'.
--
-- What the link did with its session for the hold is a 'LinkDid', as in a
-- round of "IDM.Navigator.Rounds" or "IDM.Navigator.Web.Rounds": import
-- one of them qualified where both are in scope.
--
-- Setting the user level is interface, not strategy: the hold changes no
-- setting of the machine, but the display shows the level too, and anyone
-- there, or another session, may change it.
module IDM.Navigator.Web.Installer
  ( -- * Holding the level
    withInstaller,
    withInstallerOn,
    HoldRequests (..),
    holdRequestsOn,
    HoldEventOn (..),
    HoldEvent,
    Change (..),
    NotRenewed (..),
    NotLeft (..),
    NotHeld (..),
    Untaken (..),

    -- * Timings
    holdPeriod,
    renewAfter,
    renewalMargin,
    entryGap,
    Tries (..),
    maxTries,
  )
where

import qualified Control.Concurrent.Async as Async
import Control.Exception (SomeException, mask, throwIO, try)
import Control.Monad (unless, void)
import Data.Either (isRight)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Web (OtherLevel, Status (..), UserLevel (..))
import IDM.Navigator.Web.Installer.Core
import IDM.Navigator.Web.Level (Entry (..), Exit (..), LevelSent (..), Renewal, settleTime)
import IDM.Navigator.Web.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SkipReason (..), closeLink, enterInstaller, leaveInstaller, renewInstaller)
import qualified IDM.Navigator.Web.Link as Link
import IDM.Navigator.Web.Session (Ending, Failure, SessionView, viewWritable)

-- | The requests a hold is made of, on sessions viewed as @v@ that end for
-- reasons of type @e@.
data HoldRequests m v e = HoldRequests
  { holdStatus :: m (Reply v Failure e (Either Failure Status)),
    -- | 'Link.enterInstaller'
    holdEnter :: m (Reply v Failure e (Either Failure Entry)),
    -- | 'Link.renewInstaller'
    holdRenew :: m (Reply v Failure e (Either Failure Renewal)),
    -- | 'Link.leaveInstaller'
    holdLeave :: m (Reply v Failure e (Either Failure Exit)),
    -- | whether the level may be changed on a session of the view
    holdWritable :: v -> Bool,
    -- | let go of the session held, so that the next request opens another
    holdReopen :: m (),
    -- | the monotonic clock
    holdClock :: m NominalDiffTime,
    holdSleep :: NominalDiffTime -> m ()
  }

-- | The requests of a hold through the link given, the level changed only
-- on a session whose view the predicate accepts.
holdRequestsOn :: (v -> Bool) -> LinkOn s v -> HoldRequests IO v Ending
holdRequestsOn canWrite link =
  HoldRequests
    { holdStatus = Link.askStatus link,
      holdEnter = enterInstaller link,
      holdRenew = renewInstaller link,
      holdLeave = leaveInstaller link,
      holdWritable = canWrite,
      holdReopen = closeLink link,
      holdClock = monotonicNow,
      holdSleep = delayFor
    }

-- | What a hold reports as it goes, on sessions viewed as @v@ that end for
-- reasons of type @e@.
data HoldEventOn v e
  = -- | a change of the level, or a decision about it: the session the
    -- request went out on, the change, and the level the controller
    -- reported after it. A line of a webwatch.
    LevelChanged v Change (Maybe UserLevel)
  | -- | the level could not be read; the round decides nothing
    LevelUnread Failure
  | -- | a renewal sent nothing; the next round decides again
    RenewalNotSent (NotRenewed v)
  | -- | the leave on exit did not leave the level
    ExitNotLeft (NotLeft v)
  | -- | what the link did with its session for the hold, as
    -- "IDM.Navigator.Web.Link" reports it
    LinkDid (LinkEventOn v Failure e)
  deriving (Show, Eq)

type HoldEvent = HoldEventOn SessionView Ending

-- | A change of level, or a decision about it, as a line of a webwatch
-- names it.
data Change
  = LevelEntered
  | -- | the hold leaves an installer level it found as it began, to enter
    -- its own 'entryGap' later
    LevelLeaving
  | -- | a renewal took, or the entry after 'LevelLeaving' did
    LevelRenewed
  | -- | Customer, or another level, where Installer was entered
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

-- | Why a renewal sent nothing, on sessions viewed as @v@.
data NotRenewed v
  = -- | no session, or one on other software than the table describes
    RenewalSkipped (SkipReason v)
  | -- | the level could not be read before the renewal
    RenewalUnread Failure
  deriving (Show, Eq)

-- | Why a leave did not leave the level, on sessions viewed as @v@.
data NotLeft v
  = -- | nothing was sent: no session, or one on other software than the
    -- table describes
    LeaveUnsent (SkipReason v)
  | -- | a level neither customer nor installer; nothing was sent
    LeaveDeclined OtherLevel
  | -- | Installer without the notice that would close it; nothing was sent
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
unleft :: Either Failure UserLevel -> NotLeft v
unleft = either LeaveUnreadAfter LeaveUnchanged

-- | Why 'withInstaller' did not run its action. Nothing was sent but where
-- 'HeldNotLeft' says so.
data NotHeld v
  = -- | no session could be opened, and the link said why
    HeldNotOpened Failure
  | -- | no session, and the reply named no failure to open one
    HeldNoSession
  | -- | the level could not be read
    HeldUnread Failure
  | -- | the session runs other software than the table describes
    HeldUnwritable v
  | -- | a level neither customer nor installer
    HeldAt OtherLevel
  | -- | the level was Installer, and leaving it, so that the hold knows when
    -- the sixty minutes of its own entry begin, failed
    HeldNotLeft (NotLeft v)
  deriving (Show, Eq)

-- | The time between two reads of the level, where nothing is due sooner:
-- a level that fell back is entered again within it, once 'entryGap' has
-- passed.
holdPeriod :: NominalDiffTime
holdPeriod = 30

-- | 'withInstallerOn' the web link given, the level changed only on a
-- session on the software the table describes.
withInstaller :: LinkOn s SessionView -> (HoldEvent -> IO ()) -> IO a -> IO (Either (NotHeld SessionView) a)
withInstaller link = withInstallerOn (holdRequestsOn (isRight . viewWritable) link)

-- | Hold the installer level while the action runs, and leave it on every
-- exit where an entry of the hold's own may stand.
--
-- First the level is read. At customer level the level is entered in the
-- hold's first round, and at installer level left now, to be entered
-- 'entryGap' later, so that the hold knows when its sixty minutes began. At
-- any other level, at installer level where the leave fails, or on other
-- software than the table describes, the action does not run, and 'NotHeld'
-- says why.
--
-- Then the action runs in the calling thread, so that an exception thrown
-- to that thread, a signal's, interrupts it, and the hold in a thread of its
-- own. A hold that throws interrupts the action with its exception, wrapped
-- in 'Async.ExceptionInLinkedThread'. A hold that gave up ends, and the
-- action reads on.
--
-- On exit, the action's return or an exception, the hold's thread is ended
-- first, then the level left where the hold's entry may stand: on the
-- link's session, or, where that fails, on a new one. Only the installer
-- level is left: at customer level, or at another level, nothing is sent.
-- After an entry that did not read at installer level, the level is read
-- again once 'settleTime' has passed, since the controller may not have
-- applied the entry yet. The leave runs under the ordinary mask, as in
-- 'Control.Exception.finally', so that the timeouts of its requests still
-- work: a program that wants no second signal to cut it short ignores signals
-- from the first on. The action's exception is thrown again after the leave;
-- one the leave throws, in its place.
withInstallerOn :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO a -> IO (Either (NotHeld v) a)
withInstallerOn rq report action =
  begin rq report >>= \case
    Left why -> pure (Left why)
    Right since -> do
      claim <- newIORef Unclaimed
      mask $ \restore -> do
        r <-
          try . restore $
            Async.withAsync (holdLoop rq report claim (Holding (Tries 0) since Unbarred)) $ \h ->
              Async.link h >> action
        leaveAtExit rq report claim
        either (throwIO :: SomeException -> IO b) (pure . Right) r

-- | What the link did with its session in a call, as the hold reports it.
linked :: (HoldEventOn v e -> IO ()) -> Reply v Failure e a -> IO ()
linked report = mapM_ (report . LinkDid) . replyBefore

-- | A loss the request caused, as the hold reports it.
dropped :: (HoldEventOn v e -> IO ()) -> Exchange v e a -> IO ()
dropped report = mapM_ (report . LinkDid . SessionDropped) . exchangeEnded

-- | The level before the first round, and where the hold stands with it.
begin :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO (Either (NotHeld v) (Since NominalDiffTime))
begin rq report = do
  reply <- holdStatus rq
  linked report reply
  case replyResult reply of
    Left _ -> pure (Left (maybe HeldNoSession HeldNotOpened (lastFailure reply)))
    Right x -> do
      dropped report x
      case exchangeResult x of
        Left e -> pure (Left (HeldUnread e))
        Right st
          | not (holdWritable rq (exchangeSession x)) -> pure (Left (HeldUnwritable (exchangeSession x)))
          | otherwise -> case statusUserLevel st of
              Customer -> pure (Right Unentered)
              OtherLevel o -> pure (Left (HeldAt o))
              Installer -> leaving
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
            Right (ExitDeclined o) -> pure (Left (HeldNotLeft (LeaveDeclined o)))
            Right NoNotice -> pure (Left (HeldNotLeft LeaveWithoutNotice))
            Right (ExitSent sent) -> case sentAfter sent of
              Right Customer -> do
                report (LevelChanged (exchangeSession x) LevelLeaving (Just Customer))
                Right . Paused <$> holdClock rq
              after -> pure (Left (HeldNotLeft (unleft after)))

-- | Why the link last failed to open a session in a call, if it did.
lastFailure :: Reply v o e a -> Maybe o
lastFailure reply = case reverse [why | SessionNotOpened why <- replyBefore reply] of
  why : _ -> Just why
  [] -> Nothing

-- | The hold's rounds, the first at once, until it gives up.
holdLoop :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Claim -> Holding NominalDiffTime -> IO ()
holdLoop rq report claim h0 = holdClock rq >>= go h0
  where
    go h due = do
      now <- holdClock rq
      holdSleep rq (max 0 (due - now))
      holdRound rq report claim h >>= \case
        Nothing -> pure ()
        Just h' -> do
          after <- holdClock rq
          go h' (max after (nextDue due (due + holdPeriod) h'))

-- | Read the level and act on it, where the hold stands at instants on the
-- monotonic clock, and keep the 'Claim' for the leave on exit. 'Nothing'
-- once the hold has given up.
holdRound :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Claim -> Holding NominalDiffTime -> IO (Maybe (Holding NominalDiffTime))
holdRound rq report claim h = do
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
          noted change = report (LevelChanged v change level)
      holdAct rq report claim (lifted writability h) (decide writability level (fmap (now -) h)) noted

-- | Act on a round's decision, where the hold stands, the bar lifted where
-- the round's session gives a 'IDM.Navigator.Web.Session.Writable'.
holdAct ::
  HoldRequests IO v e ->
  (HoldEventOn v e -> IO ()) ->
  IORef Claim ->
  Holding NominalDiffTime ->
  Decision ->
  -- | report a change on the round's session, with the level it read
  (Change -> IO ()) ->
  IO (Maybe (Holding NominalDiffTime))
holdAct rq report claim h@Holding {holdingSince = since} decision noted =
  case decision of
    Hold -> pure (Just h)
    Unwritable -> Just h {holdingBar = Barred} <$ noted LevelNotWritable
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
          writeIORef claim (claimAfter before a)
          case a of
            Took -> report (LevelChanged v (took since) (Just Installer))
            Untaken u -> report (LevelChanged v (LevelFailed u) (untakenLevel u))
            Preempted -> pure ()
          dropped report x
          pure (afterTry started h a)
    untakenLevel u = case u of
      AnsweredAt l -> Just l
      Declined o -> Just (OtherLevel o)
      FailedWith _ -> Nothing
      UnreadAfter _ -> Nothing
    renewal = do
      started <- holdClock rq
      before <- readIORef claim
      reply <- holdRenew rq
      linked report reply
      case replyResult reply of
        Left why -> h <$ report (RenewalNotSent (RenewalSkipped why))
        Right x -> do
          let v = exchangeSession x
          h' <- case renewalAttempt (exchangeResult x) of
            RenewalTried a -> do
              writeIORef claim (claimAfter before a)
              case a of
                Took -> report (LevelChanged v LevelRenewed (Just Installer))
                Untaken u -> report (LevelChanged v (LevelFailed u) (untakenLevel u))
                Preempted -> pure ()
              pure (afterTry started h a)
            RenewalFoundCustomer -> do
              writeIORef claim Unclaimed
              report (LevelChanged v LevelFellBack (Just Customer))
              pure h {holdingSince = Unentered}
            RenewalUnsent e -> h <$ report (RenewalNotSent (RenewalUnread e))
          h' <$ dropped report x
    -- the entry that ends a renewal's pause
    took (Paused _) = LevelRenewed
    took _ = LevelEntered

-- | What a try of the leave on exit came to.
data LeaveTry
  = -- | another session could do better: none could be opened, or the
    -- request failed
    TryAnother
  | -- | the level read Customer, and nothing was sent
    FoundCustomer
  | -- | the level was left, or is not to be left: another session, whose
    -- controller answers alike, could not do better
    Finished

-- | The leave on exit; see 'withInstallerOn'.
leaveAtExit :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Claim -> IO ()
leaveAtExit rq report claim =
  readIORef claim >>= \case
    Unclaimed -> pure ()
    Held -> void leaving
    Pending ->
      leaving >>= \case
        FoundCustomer -> holdSleep rq settleTime >> void leaving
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
        Left why@(NotWritableOn _) -> Finished <$ notLeft (LeaveUnsent why)
        Right x -> do
          r <- case exchangeResult x of
            Right (ExitSent sent) -> case sentAfter sent of
              Right after -> do
                report (LevelChanged (exchangeSession x) LevelLeft (Just after))
                unless (after == Customer) (notLeft (LeaveUnchanged after))
                pure Finished
              -- the level is not known: another session reads it
              Left e -> TryAnother <$ notLeft (LeaveUnreadAfter e)
            Right AlreadyCustomer -> pure FoundCustomer
            Right (ExitDeclined o) -> Finished <$ notLeft (LeaveDeclined o)
            Right NoNotice -> Finished <$ notLeft LeaveWithoutNotice
            Left e -> TryAnother <$ notLeft (LeaveFailed e)
          r <$ dropped report x
