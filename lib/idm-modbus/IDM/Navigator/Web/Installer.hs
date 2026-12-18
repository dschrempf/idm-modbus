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

    -- * Reading once
    FirstRead (..),
    readAtInstaller,
    readAtInstallerOn,

    -- * The requests
    HoldRequests (..),
    Clocks (..),
    systemClocks,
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
import Control.Monad (unless, void, when)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (Clocks (..), systemClocks)
import IDM.Navigator.Software (writability)
import IDM.Navigator.Web.Installer.Core
import IDM.Navigator.Web.Level (Entry (..), Leave (..), LevelSent (..), Renewal, Unleavable, settleTime)
import IDM.Navigator.Web.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SkipReason (..), dropSession, enterInstaller, leaveInstaller, renewInstaller)
import qualified IDM.Navigator.Web.Link as Link
import IDM.Navigator.Web.Lock (HoldLock (..), InstallerLock, SharedExclusive (..), fileLock)
import IDM.Navigator.Web.Session (Ending, Failure, SessionView, viewWritable)
import IDM.Navigator.Web.Status (OtherLevel, Status (..), UserLevel (..))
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
    -- | the clocks the rounds of the hold go by
    holdClocks :: Clocks m
  }

-- | The requests of a hold through the link given, under the lock given, the
-- level changed only on a session whose view the function given finds
-- 'CanWrite'.
holdRequestsOn :: HoldLock IO -> (v -> Writability) -> LinkOn s v -> HoldRequests IO v Ending
holdRequestsOn lock canWrite link =
  HoldRequests
    { holdStatus = Link.askStatus link,
      holdEnter = enterInstaller (const (pure ())) link,
      holdRenew = renewInstaller (const (pure ())) link,
      holdLeave = leaveInstaller link,
      holdWritable = canWrite,
      holdReopen = dropSession link,
      holdLock = lock,
      holdClocks = systemClocks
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
  | -- | the leave on exit waits the time given, so that it comes 'tryGap'
    -- after the hold's last code: a leave sooner leaves the level standing
    LeaveWaits NominalDiffTime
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
-- a new one. Where the hold's last code went out less than 'tryGap' before,
-- the leave waits for it first, and says so by 'LeaveWaits': a leave seconds
-- after an entry acknowledges the notice and leaves the level standing, with
-- no notice left to acknowledge. Only the installer level is left: at customer level, or at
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
      code <- newIORef NoCode
      r <- try . restore $ do
        first <- monotonic (holdClocks rq) >>= roundDue rq (holdRound rq report code) fresh
        case first of
          Left () -> action
          Right next -> Async.withAsync (holdLoop rq report code next) $ \h -> Async.link h >> action
      exitHold rq report code unshare
      either (throwIO :: SomeException -> IO b) (pure . Right) r

-- | Where a hold or an entry stands before its first round.
fresh :: Holding t
fresh = Holding (Tries 0) Unknown Unbarred WasRead

-- | What a read at whatever level the controller is at came to.
data FirstRead a
  = -- | nothing was refused
    AllRead a
  | -- | the level refused some of it: what was read, and the read again of
    -- what was refused, to run at installer level, which comes to the whole
    SomeRefused a (IO a)

-- | 'readAtInstallerOn' the web link given, under the lock given, the level
-- changed only on a session on the software the table describes.
readAtInstaller :: InstallerLock -> LinkOn s SessionView -> (HoldEvent -> IO ()) -> IO () -> IO (FirstRead a) -> IO a
readAtInstaller lock link = readAtInstallerOn (holdRequestsOn (fileLock lock) (writability . viewWritable) link)

-- | Read once at whatever level the controller is at, and what the level
-- refused once more at installer level: a read of seconds, where a hold
-- would renew the sixty minutes and need a thread.
--
-- The host's lock is held shared from before the first read to the exit, as
-- 'withInstallerOn' holds it, so that no holder leaves the level in between.
-- Where the first read is 'AllRead', nothing is sent but the read: under
-- an installer level someone else holds, the level is never touched. Where
-- it is 'SomeRefused', the level is entered as a hold enters it, in the
-- calling thread, round after round, 'tryGap' after a try that did not take,
-- until the level reads Installer, or the tries are spent, the level reads
-- neither customer nor installer level or is not read, or the session runs
-- other software than the table describes, each a 'HoldEvent' as of a hold.
-- At installer level the read again runs; otherwise what the first read came
-- to is returned. An installer level found standing is not renewed.
--
-- On exit, the reads' return or an exception, the action given runs first,
-- where a program ignores its signals. Then, where a code of the entry went
-- out, or may have, the level is left as 'withInstallerOn' leaves it, where
-- no other holder on the host holds the lock, 'tryGap' after the entry at the
-- earliest; otherwise the lock is let go. An entry and a leave make a one-shot
-- take 'tryGap' and some seconds.
readAtInstallerOn :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO () -> IO (FirstRead a) -> IO a
readAtInstallerOn rq report beforeExit firstRead = mask $ \restore -> do
  unshare <- share rq report
  code <- newIORef NoCode
  r <-
    try . restore $
      firstRead >>= \case
        AllRead a -> pure a
        SomeRefused a again ->
          entering rq report code >>= \case
            Arrived -> again
            _ -> pure a
  beforeExit
  readIORef code >>= \case
    NoCode -> unshare
    _ -> exitHold rq report code unshare
  either (throwIO :: SomeException -> IO b) pure r

-- | The one-shot's entry: rounds until the level reads Installer, or the
-- entry ends; see 'readAtInstallerOn'. 'Arrived' where it reads Installer.
entering :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> IO EntryStep
entering rq report code = monotonic (holdClocks rq) >>= go fresh
  where
    go h due = roundDue rq (entryRound rq report code) h due >>= either pure (uncurry go)

-- | A round of the one-shot's entry: where it stands after it, or how it
-- ended.
entryRound :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> Holding NominalDiffTime -> IO (Either EntryStep (Holding NominalDiffTime))
entryRound rq report code h =
  readLevel rq report h >>= \case
    Nothing -> pure (Left (Ending Wait))
    Just r ->
      decided rq r entryStep >>= \case
        Arrived -> pure (Left Arrived)
        Ending d -> Left (Ending d) <$ actOn rq report code r d
        Going d ->
          actOn rq report code r d >>= \case
            Nothing -> pure (Left (Ending d))
            Just h''
              | Taken _ <- holdingSince h'' -> pure (Left Arrived)
              | otherwise -> pure (Right h'')

-- | Take the host's lock shared, waiting while another holder leaves the
-- level: the action that lets it go.
share :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IO (IO ())
share rq report =
  lockTry (holdLock rq) Shared >>= \case
    Just unshare -> pure unshare
    Nothing -> report WaitingForLeave >> lockShared (holdLock rq)

-- | Let the shared lock go, and leave the level where the hold takes the
-- lock exclusive; see 'withInstallerOn'.
exitHold :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> IO () -> IO ()
exitHold rq report code unshare = do
  unshare
  lockTry (holdLock rq) Exclusive >>= \case
    Nothing -> report (ExitNotLeft LeaveToOthers)
    Just unlock -> leaveAtExit rq report code `finally` unlock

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
holdLoop :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> (Holding NominalDiffTime, NominalDiffTime) -> IO ()
holdLoop rq report code (h, due) = roundDue rq (holdRound rq report code) h due >>= either pure (holdLoop rq report code)

-- | The round given once the instant on the monotonic clock given has come:
-- where it stands after it, and when the next round is due, or how it ended.
roundDue :: HoldRequests IO v e -> (Holding NominalDiffTime -> IO (Either r (Holding NominalDiffTime))) -> Holding NominalDiffTime -> NominalDiffTime -> IO (Either r (Holding NominalDiffTime, NominalDiffTime))
roundDue rq act h due = do
  now <- monotonic (holdClocks rq)
  sleep (holdClocks rq) (max 0 (due - now))
  act h >>= traverse (\h' -> (\after -> (h', max after (nextDue due (due + holdPeriod) h'))) <$> monotonic (holdClocks rq))

-- | Read the level and act on it, where the hold stands at instants on the
-- monotonic clock, and keep for the leave on exit what came of its last
-- code. 'Left' once the hold has given up.
holdRound :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> Holding NominalDiffTime -> IO (Either () (Holding NominalDiffTime))
holdRound rq report code h =
  readLevel rq report h >>= \case
    -- no level read: nothing to decide on
    Nothing -> pure (Right h)
    Just r -> decided rq r decide >>= fmap (maybe (Left ()) Right) . actOn rq report code r

-- | What the decision function given makes of a round's read, given the time
-- since what the hold did last.
decided :: HoldRequests IO v e -> LevelRead -> (Writability -> Maybe UserLevel -> Holding NominalDiffTime -> d) -> IO d
decided rq r f = (\now -> f (readWritability r) (readUserLevel r) (fmap (now -) (readHolding r))) <$> monotonic (holdClocks rq)

-- | 'holdAct' on a round's read.
actOn :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> LevelRead -> Decision -> IO (Maybe (Holding NominalDiffTime))
actOn rq report code r d = holdAct rq report code (lifted (readWritability r) (readHolding r)) d (readNoted r)

-- | What a round's read of the level came to, where a session answered.
data LevelRead = LevelRead
  { -- | whether the level may be changed on the round's session
    readWritability :: Writability,
    -- | the level, where it was read
    readUserLevel :: Maybe UserLevel,
    -- | where the hold stands after the read
    readHolding :: Holding NominalDiffTime,
    -- | report a change on the round's session, with the level it read
    readNoted :: Change -> IO ()
  }

-- | Read the level, reporting what the read says beside it; 'Nothing' where
-- no session answered.
readLevel :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> Holding NominalDiffTime -> IO (Maybe LevelRead)
readLevel rq report h = do
  reply <- holdStatus rq
  linked report reply
  case replyResult reply of
    Left _ -> pure Nothing
    Right x -> do
      dropped report x
      let v = exchangeSession x
          level = either (const Nothing) (Just . statusUserLevel) (exchangeResult x)
          (h', read') = afterRead (exchangeResult x) h
          noted change = report (LevelChanged v change level)
      mapM_ (noted . readChange) read'
      pure (Just (LevelRead (holdWritable rq v) level h' noted))
  where
    readChange r = case r of
      ReportUnread e -> LevelUnread e
      ReportReadAgain -> LevelReadAgain

-- | Act on a round's decision, where the hold stands, the bar lifted where
-- the round's session gives a 'IDM.Navigator.Web.Session.Writable'.
holdAct ::
  HoldRequests IO v e ->
  (HoldEventOn v e -> IO ()) ->
  IORef (LastCode NominalDiffTime) ->
  Holding NominalDiffTime ->
  Decision ->
  -- | report a change on the round's session, with the level it read
  (Change -> IO ()) ->
  IO (Maybe (Holding NominalDiffTime))
holdAct rq report code h decision noted =
  case decision of
    Wait -> pure (Just h)
    Unwritable -> Just h {holdingBar = Barred} <$ noted LevelNotWritable
    GiveUp -> Nothing <$ noted LevelGaveUp
    FellBack -> Just h {holdingSince = Unknown} <$ (writeIORef code NoCode >> noted LevelFellBack)
    Enter -> Just <$> entry
    Renew -> Just <$> renewal
  where
    entry = do
      started <- monotonic (holdClocks rq)
      before <- readIORef code
      -- an entry interrupted in flight may have gone out
      writeIORef code (CodePending started)
      reply <- holdEnter rq
      answered <- monotonic (holdClocks rq)
      linked report reply
      case replyResult reply of
        -- nothing was sent
        Left _ -> h <$ writeIORef code before
        Right x -> do
          let a = attempt (exchangeResult x)
              v = exchangeSession x
          writeIORef code (codeAfter answered before a)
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
      started <- monotonic (holdClocks rq)
      before <- readIORef code
      reply <- holdRenew rq
      answered <- monotonic (holdClocks rq)
      linked report reply
      case replyResult reply of
        Left why -> h <$ report (RenewalNotSent (RenewalSkipped why))
        Right x -> do
          let v = exchangeSession x
          h' <- case renewalAttempt (exchangeResult x) of
            RenewalTried a -> do
              writeIORef code (codeAfter answered before a)
              case a of
                Took -> report (LevelChanged v LevelRenewed (Just Installer))
                Untaken u -> report (LevelChanged v (LevelFailed u) (untakenLevel u))
                FoundInstaller -> pure ()
              pure (afterTry started h a)
            RenewalFoundCustomer -> do
              writeIORef code NoCode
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
leaveAtExit :: HoldRequests IO v e -> (HoldEventOn v e -> IO ()) -> IORef (LastCode NominalDiffTime) -> IO ()
leaveAtExit rq report code =
  readIORef code >>= \last' ->
    settled last' >> case last' of
      CodePending _ ->
        leaving >>= \case
          FoundCustomer -> sleep (holdClocks rq) settleTime >> void leaving
          _ -> pure ()
      _ -> void leaving
  where
    settled last' = case last' of
      NoCode -> pure ()
      CodePending t -> waitFrom t
      CodeTaken t -> waitFrom t
    waitFrom t = do
      now <- monotonic (holdClocks rq)
      let wait = t + tryGap - now
      when (wait > 0) (report (LeaveWaits wait) >> sleep (holdClocks rq) wait)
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
