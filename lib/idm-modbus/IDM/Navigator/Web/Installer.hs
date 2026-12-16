{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Installer
-- Description :  Holding the installer level while a program reads
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- 'withInstaller' holds the installer level while an action runs, so that the
-- pages of that level answer, and leaves it on exit where it is the last
-- holder on the host. The controller ends the level sixty minutes from the
-- last entry or renewal, however often it was read meanwhile: a renewal sends
-- the code again at installer level, which never leaves the level and
-- restarts the sixty minutes
-- (@doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md@),
-- so the hold renews before then.
--
-- The level is the controller's, and a leave ends it for every session, so
-- the holders on a host share a lock, "IDM.Navigator.Web.Lock": each holds it
-- shared, renews an installer level it finds rather than leaving it, and
-- leaves the level on exit only where it can take the lock exclusive
-- (@doc/verification/2026-12-16-holds-on-one-host-share-the-installer-level-and-only-the-last-leaves-it.md@).
--
-- The hold reads the level and acts on it once before the action, and then
-- in a thread of its own, every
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
    HoldLock (..),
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
    tryGap,
    Tries (..),
    maxTries,
  )
where

import qualified Control.Concurrent.Async as Async
import Control.Exception (SomeException, finally, mask, onException, throwIO, try)
import Control.Monad (unless, void)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Software (writability)
import IDM.Navigator.Web (OtherLevel, Status (..), UserLevel (..))
import IDM.Navigator.Web.Installer.Core
import IDM.Navigator.Web.Level (Entry (..), Leave (..), LevelSent (..), Renewal, Unleavable, settleTime)
import IDM.Navigator.Web.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SkipReason (..), dropSession, enterInstaller, leaveInstaller, renewInstaller)
import qualified IDM.Navigator.Web.Link as Link
import IDM.Navigator.Web.Lock (HoldLock (..), InstallerLock, SharedExclusive (..), fileLock)
import IDM.Navigator.Web.Session (Ending, Failure, SessionView, viewWritable)
import IDM.Navigator.Writability (Writability (..))

-- | The requests a hold is made of, on sessions viewed as @v@ that end for
-- reasons of type @e@.
data HoldRequests m v e = HoldRequests
  { holdStatus :: m (Reply v Failure e (Either Failure Status)),
    -- | 'Link.enterInstaller'
    holdEnter :: m (Reply v Failure e (Either Failure Entry)),
    -- | 'Link.renewInstaller'
    holdRenew :: m (Reply v Failure e (Either Failure Renewal)),
    -- | 'Link.leaveInstaller'
    holdLeave :: m (Reply v Failure e (Either Failure Leave)),
    -- | whether the level may be changed on a session of the view
    holdWritable :: v -> Writability,
    -- | let go of the session held, so that the next request opens another
    holdReopen :: m (),
    -- | the lock the holders on the host share
    holdLock :: HoldLock m,
    -- | the monotonic clock
    holdClock :: m NominalDiffTime,
    holdSleep :: NominalDiffTime -> m ()
  }

-- | The requests of a hold through the link given, under the lock given, the
-- level changed only on a session whose view the function given finds
-- 'CanWrite'.
holdRequestsOn :: HoldLock IO -> (v -> Writability) -> LinkOn s v -> HoldRequests IO v Ending
holdRequestsOn lock canWrite link =
  HoldRequests
    { holdStatus = Link.askStatus link,
      holdEnter = enterInstaller link,
      holdRenew = renewInstaller link,
      holdLeave = leaveInstaller link,
      holdWritable = canWrite,
      holdReopen = dropSession link,
      holdLock = lock,
      holdClock = monotonicNow,
      holdSleep = delayFor
    }

-- | What a hold reports as it goes, on sessions viewed as @v@ that end for
-- reasons of type @e@.
data HoldEventOn v e
  = -- | a change of the level, a decision about it, or a read of it that
    -- failed or followed a failed one: the session the request went out
    -- on, the change, and the level the controller reported after it. A
    -- line of a webwatch.
    LevelChanged v Change (Maybe UserLevel)
  | -- | a renewal sent nothing; the next round decides again
    RenewalNotSent (NotRenewed v)
  | -- | another holder on the host is leaving the level: the hold waits for
    -- it before it reads the level
    WaitingForLeave
  | -- | the leave on exit did not leave the level
    ExitNotLeft (NotLeft v)
  | -- | what the link did with its session for the hold, as
    -- "IDM.Navigator.Web.Link" reports it
    LinkDid (LinkEventOn v Failure e)
  deriving (Show, Eq)

type HoldEvent = HoldEventOn SessionView Ending

-- | A change of level, a decision about it, or a read of it worth a line,
-- as a line of a webwatch names it.
data Change
  = LevelEntered
  | -- | a renewal took, which never left the level: 'renewAfter' from the
    -- hold's last entry or renewal, or at an installer level the hold found
    -- standing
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
  | -- | the level could not be read; the round decides nothing
    LevelUnread Failure
  | -- | the level read, where the read before failed
    LevelReadAgain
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
  = -- | nothing was sent: another holder on the host holds the level still
    LeaveToOthers
  | -- | nothing was sent: no session, or one on other software than the
    -- table describes
    LeaveSkipped (SkipReason v)
  | -- | nothing was sent, at a level other than Customer
    Unleavable Unleavable
  | -- | nothing was sent: the level, or the notices, could not be read
    -- before the leave
    LeaveFailed Failure
  | -- | the leave went out, or may have, and the level could not be read
    -- after it
    LeaveUnreadAfter Failure
  | -- | the leave went out, and the controller reported this level after it
    LeaveUnchanged UserLevel
  deriving (Show, Eq)

-- | Why 'withInstaller' did not run its action. Nothing was sent.
data NotHeld v
  = -- | no session could be opened, and the link said why
    UnheldNotOpened Failure
  | -- | no session, and the reply named no failure to open one
    UnheldNoSession
  | -- | the level could not be read
    UnheldUnread Failure
  | -- | the session runs other software than the table describes
    UnheldUnwritable v
  | -- | a level neither customer nor installer
    UnheldAt OtherLevel
  deriving (Show, Eq)

-- | The time between two reads of the level, where nothing is due sooner:
-- a level that fell back is entered again within it, once 'tryGap' has
-- passed.
holdPeriod :: NominalDiffTime
holdPeriod = 30

-- | 'withInstallerOn' the web link given, under the lock given, the level
-- changed only on a session on the software the table describes.
withInstaller :: InstallerLock -> LinkOn s SessionView -> (HoldEvent -> IO ()) -> IO a -> IO (Either (NotHeld SessionView) a)
withInstaller lock link = withInstallerOn (holdRequestsOn (fileLock lock) (writability . viewWritable) link)

-- | Hold the installer level while the action runs, and leave it on exit
-- where the hold is the last holder on the host.
--
-- First the hold takes the host's lock shared, waiting while another holder
-- leaves the level, which it says by 'WaitingForLeave'. Then the level is
-- read. At customer level the hold's first round enters it, and at installer
-- level, whoever entered it, renews it, so that the hold knows when its sixty
-- minutes began. At any other level, or on other software than the table
-- describes, the action does not run, and 'NotHeld' says why.
--
-- The first round runs in the calling thread before the action, so that the
-- action begins at installer level, or after a first try that did not take.
-- Then the action runs in the calling thread, so that an exception thrown to
-- that thread, a signal's, interrupts it, and the later rounds in a thread
-- of their own. A hold that throws interrupts the action with its
-- exception, wrapped in 'Async.ExceptionInLinkedThread'. A hold that gave up
-- ends, and the action reads on.
--
-- On exit, the action's return or an exception, the hold's thread is ended
-- first. Then the hold lets the shared lock go and tries it exclusive without
-- waiting: where another holder holds it, the hold sends nothing and says so
-- by 'LeaveToOthers', and otherwise it leaves the level, holding the lock
-- exclusive until it is done, on the link's session, or, where that fails, on
-- a new one. Only the installer level is left: at customer level, or at
-- another level, nothing is sent. After an entry or a renewal that did not
-- read at installer level, the level is read again once 'settleTime' has
-- passed, since the controller may not have applied the code yet. Two holders
-- that exit at once may both find the other's lock and leave nothing; the
-- controller ends the level sixty minutes after its last entry or renewal. The leave
-- runs under the ordinary mask, as in
-- 'Control.Exception.finally', so that the timeouts of its requests still
-- work: a program that wants no second signal to cut it short ignores signals
-- from the first on. The action's exception is thrown again after the leave;
-- one the leave throws, in its place.
withInstallerOn :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO a -> IO (Either (NotHeld v) a)
withInstallerOn rq report action = mask $ \restore -> do
  -- taken masked, so that an exception cannot lose it once taken; the wait
  -- is interruptible all the same
  unshare <- share rq report
  (restore (begin rq report) `onException` unshare) >>= \case
    Left why -> Left why <$ unshare
    Right () -> do
      pending <- newIORef NonePending
      r <- try . restore $ do
        first <- holdClock rq >>= roundDue rq report pending (Holding (Tries 0) Unknown Unbarred WasRead)
        case first of
          Nothing -> action
          Just next -> Async.withAsync (holdLoop rq report pending next) $ \h -> Async.link h >> action
      exitHold rq report pending unshare
      either (throwIO :: SomeException -> IO b) (pure . Right) r

-- | Take the host's lock shared, waiting while another holder leaves the
-- level: the action that lets it go.
share :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO (IO ())
share rq report =
  lockTry (holdLock rq) Shared >>= \case
    Just unshare -> pure unshare
    Nothing -> report WaitingForLeave >> lockShared (holdLock rq)

-- | Let the shared lock go, and leave the level where the hold takes the
-- lock exclusive; see 'withInstallerOn'.
exitHold :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Pending -> IO () -> IO ()
exitHold rq report pending unshare = do
  unshare
  lockTry (holdLock rq) Exclusive >>= \case
    Nothing -> report (ExitNotLeft LeaveToOthers)
    Just unlock -> leaveAtExit rq report pending `finally` unlock

-- | What the link did with its session in a call, as the hold reports it.
linked :: (HoldEventOn v e -> IO ()) -> Reply v Failure e a -> IO ()
linked report = mapM_ (report . LinkDid) . replyBefore

-- | A loss the request caused, as the hold reports it.
dropped :: (HoldEventOn v e -> IO ()) -> Exchange v e a -> IO ()
dropped report = mapM_ (report . LinkDid . SessionDropped) . exchangeEnded

-- | Read the level before the first round, and whether the hold may begin.
begin :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO (Either (NotHeld v) ())
begin rq report = do
  reply <- holdStatus rq
  linked report reply
  case replyResult reply of
    Left _ -> pure (Left (maybe UnheldNoSession UnheldNotOpened (lastFailure reply)))
    Right x -> do
      dropped report x
      pure $ case exchangeResult x of
        Left e -> Left (UnheldUnread e)
        Right st
          | holdWritable rq (exchangeSession x) == CannotWrite -> Left (UnheldUnwritable (exchangeSession x))
          | otherwise -> case statusUserLevel st of
              OtherLevel o -> Left (UnheldAt o)
              _ -> Right ()

-- | Why the link last failed to open a session in a call, if it did.
lastFailure :: Reply v o e a -> Maybe o
lastFailure reply = case reverse [why | SessionNotOpened why <- replyBefore reply] of
  why : _ -> Just why
  [] -> Nothing

-- | The hold's rounds after the first, each due when the one before says,
-- until it gives up.
holdLoop :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Pending -> (Holding NominalDiffTime, NominalDiffTime) -> IO ()
holdLoop rq report pending (h, due) = roundDue rq report pending h due >>= mapM_ (holdLoop rq report pending)

-- | A round once the instant on the monotonic clock given has come: where
-- the hold stands after it, and when the next round is due; 'Nothing' once
-- the hold has given up.
roundDue :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Pending -> Holding NominalDiffTime -> NominalDiffTime -> IO (Maybe (Holding NominalDiffTime, NominalDiffTime))
roundDue rq report pending h due = do
  now <- holdClock rq
  holdSleep rq (max 0 (due - now))
  holdRound rq report pending h >>= traverse (\h' -> (\after -> (h', max after (nextDue due (due + holdPeriod) h'))) <$> holdClock rq)

-- | Read the level and act on it, where the hold stands at instants on the
-- monotonic clock, and keep for the leave on exit whether a code may still
-- take. 'Nothing' once the hold has given up.
holdRound :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Pending -> Holding NominalDiffTime -> IO (Maybe (Holding NominalDiffTime))
holdRound rq report pending h = do
  reply <- holdStatus rq
  linked report reply
  case replyResult reply of
    -- no level read: nothing to decide on
    Left _ -> pure (Just h)
    Right x -> do
      dropped report x
      let v = exchangeSession x
          level = either (const Nothing) (Just . statusUserLevel) (exchangeResult x)
          (h', read') = afterRead (exchangeResult x) h
          noted change = report (LevelChanged v change level)
      mapM_ (noted . readChange) read'
      now <- holdClock rq
      let w = holdWritable rq v
      holdAct rq report pending (lifted w h') (decide w level (fmap (now -) h')) noted
  where
    readChange r = case r of
      ReportUnread e -> LevelUnread e
      ReportReadAgain -> LevelReadAgain

-- | Act on a round's decision, where the hold stands, the bar lifted where
-- the round's session gives a 'IDM.Navigator.Web.Session.Writable'.
holdAct ::
  HoldRequests IO v e ->
  (HoldEventOn v e -> IO ()) ->
  IORef Pending ->
  Holding NominalDiffTime ->
  Decision ->
  -- | report a change on the round's session, with the level it read
  (Change -> IO ()) ->
  IO (Maybe (Holding NominalDiffTime))
holdAct rq report pending h decision noted =
  case decision of
    Wait -> pure (Just h)
    Unwritable -> Just h {holdingBar = Barred} <$ noted LevelNotWritable
    GiveUp -> Nothing <$ noted LevelGaveUp
    FellBack -> Just h {holdingSince = Unknown} <$ (writeIORef pending NonePending >> noted LevelFellBack)
    Enter -> Just <$> entry
    Renew -> Just <$> renewal
  where
    entry = do
      started <- holdClock rq
      before <- readIORef pending
      -- an entry interrupted in flight may have gone out
      writeIORef pending CodePending
      reply <- holdEnter rq
      linked report reply
      case replyResult reply of
        -- nothing was sent
        Left _ -> h <$ writeIORef pending before
        Right x -> do
          let a = attempt (exchangeResult x)
              v = exchangeSession x
          writeIORef pending (pendingAfter before a)
          case a of
            Took -> report (LevelChanged v LevelEntered (Just Installer))
            Untaken u -> report (LevelChanged v (LevelFailed u) (untakenLevel u))
            FoundInstaller -> pure ()
          dropped report x
          pure (afterTry started h a)
    untakenLevel u = case u of
      AnsweredAt l -> Just l
      Declined o -> Just (OtherLevel o)
      FailedWith _ -> Nothing
      UnreadAfter _ -> Nothing
    renewal = do
      started <- holdClock rq
      before <- readIORef pending
      reply <- holdRenew rq
      linked report reply
      case replyResult reply of
        Left why -> h <$ report (RenewalNotSent (RenewalSkipped why))
        Right x -> do
          let v = exchangeSession x
          h' <- case renewalAttempt (exchangeResult x) of
            RenewalTried a -> do
              writeIORef pending (pendingAfter before a)
              case a of
                Took -> report (LevelChanged v LevelRenewed (Just Installer))
                Untaken u -> report (LevelChanged v (LevelFailed u) (untakenLevel u))
                FoundInstaller -> pure ()
              pure (afterTry started h a)
            RenewalFoundCustomer -> do
              writeIORef pending NonePending
              report (LevelChanged v LevelFellBack (Just Customer))
              pure h {holdingSince = Unknown}
            RenewalUnsent e -> h <$ report (RenewalNotSent (RenewalUnread e))
          h' <$ dropped report x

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
leaveAtExit :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef Pending -> IO ()
leaveAtExit rq report pending =
  readIORef pending >>= \case
    NonePending -> void leaving
    CodePending ->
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
        Left NoSession -> TryAnother <$ notLeft (LeaveSkipped NoSession)
        -- a session on other software is one whose controller answered
        Left why@(NotWritableOn _) -> Finished <$ notLeft (LeaveSkipped why)
        Right x -> do
          r <- case exchangeResult x of
            Right (LeaveSent sent) -> case sentAfter sent of
              Right after -> do
                report (LevelChanged (exchangeSession x) LevelLeft (Just after))
                unless (after == Customer) (notLeft (LeaveUnchanged after))
                pure Finished
              -- the level is not known: another session reads it
              Left e -> TryAnother <$ notLeft (LeaveUnreadAfter e)
            Right LeaveAtCustomer -> pure FoundCustomer
            Right (LeaveDeclined u) -> Finished <$ notLeft (Unleavable u)
            Left e -> TryAnother <$ notLeft (LeaveFailed e)
          r <$ dropped report x
