{-# LANGUAGE DeriveFunctor #-}

-- |
-- Module      :  IDM.Navigator.Web.Installer.Core
-- Description :  What the hold of the installer level decides, without IO
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The decisions of "IDM.Navigator.Web.Installer": what a round does after it
-- read the level, what a try came to, where the hold stands after it, and
-- whether an installer level may be the hold's own, which it leaves on exit.
-- They have no IO, so that the test suite reaches them. The package
-- re-exports 'Untaken', which a change of level carries, 'Tries' and the
-- hold's timings but 'periodFits', and nothing else of them.
module IDM.Navigator.Web.Installer.Core
  ( -- * What a round decides
    Writability (..),
    Tries (..),
    Since (..),
    Bar (..),
    Holding (..),
    lifted,
    Decision (..),
    decide,
    nextDue,

    -- * What a try came to
    Attempt (..),
    Untaken (..),
    attempt,
    afterTry,
    RenewalAttempt (..),
    renewalAttempt,
    Claim (..),
    claimAfter,

    -- * Timings
    renewAfter,
    renewalMargin,
    periodFits,
    entryGap,
    maxTries,
  )
where

import Data.Time (NominalDiffTime)
import IDM.Navigator.Web.Types (Entry (..), Failure, LevelSent (..), OtherLevel, Renewal (..), UserLevel (..))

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
    -- is due, and an installer level read is not the hold's
    Unentered
  | -- | an entry took
    Entered t
  | -- | the hold left an installer level it found as it began, to enter it
    -- again after 'entryGap'
    Paused t
  | -- | a try went out, or may have, and did not take
    Tried t
  deriving (Show, Eq, Functor)

-- | Whether the hold has said that the session gives no
-- 'IDM.Navigator.Web.Session.Writable'.
data Bar
  = Unbarred
  | -- | it said so, and no session since gave one
    Barred
  deriving (Show, Eq)

-- | Where the hold stands with the level. The hold keeps instants;
-- 'decide' is given the time since them.
data Holding t = Holding
  { holdingTries :: Tries,
    holdingSince :: Since t,
    -- | kept beside what the hold did last, so that a session that gives no
    -- 'IDM.Navigator.Web.Session.Writable' for a while costs the hold none
    -- of what it knows of its own entry
    holdingBar :: Bar
  }
  deriving (Show, Eq, Functor)

-- | Where the hold stands once a round knows whether its session gives a
-- 'IDM.Navigator.Web.Session.Writable': one that does lifts the bar, so that
-- the hold says so again where a later session gives none.
lifted :: Writability -> Holding t -> Holding t
lifted writability h = case writability of
  CanWrite -> h {holdingBar = Unbarred}
  CannotWrite -> h

-- | What the hold does in a round, after reading the level.
data Decision
  = -- | send nothing. Also where the level is Installer and the hold has no
    -- entry of its own that may stand: a person's at the display or another
    -- session's, which the hold reads at until it falls back.
    Hold
  | -- | try an entry
    Try
  | -- | send the code again at installer level, which restarts the sixty
    -- minutes. Also where an entry of the hold that did not take at once
    -- turned to installer level, so that it knows when the sixty minutes began.
    Renew
  | -- | the level is not Installer where an entry took; the next round tries
    FellBack
  | -- | 'maxTries' tries in a row did not take; try no more
    GiveUp
  | -- | the session gives no 'IDM.Navigator.Web.Session.Writable', and the
    -- hold has not said so yet; try nothing
    Unwritable
  deriving (Show, Eq)

-- | The decision for a round. From 'maxTries' tries on, it is 'GiveUp'
-- whatever else holds, so a hold that has given up tries nothing again.
-- Without a 'IDM.Navigator.Web.Session.Writable' it sends nothing, but it
-- sees its entry fall back, which needs no write.
decide ::
  Writability ->
  -- | the level the round read, if it did
  Maybe UserLevel ->
  -- | with the time since what the hold did last
  Holding NominalDiffTime ->
  Decision
decide writability level (Holding tries since bar)
  | tries >= maxTries = GiveUp
  | otherwise = case (writability, level, since) of
      (_, Just l, Entered _) | l /= Installer -> FellBack
      (CannotWrite, _, _)
        | bar == Barred -> Hold
        | otherwise -> Unwritable
      (CanWrite, l, s) -> writing l s
  where
    writing l s = case (l, s) of
      (Nothing, _) -> Hold
      (Just Installer, Entered t)
        | t >= renewAfter -> Renew
        | otherwise -> Hold
      -- an entry that took late: when the sixty minutes began is not known
      (Just Installer, Tried _) -> Renew
      -- not the hold's: it sends nothing
      (Just Installer, _) -> Hold
      (Just _, Entered _) -> FellBack
      (Just _, Paused t) -> after t
      (Just _, Tried t) -> after t
      (Just _, Unentered) -> Try
    after t = if t >= entryGap then Try else Hold

-- | When the next round is due: at the latest instant given, sooner where a
-- renewal, or a try after 'entryGap', comes due after the round and before
-- that instant. One due by the round's own instant the round has decided on,
-- having read the level after it: where it could not act on it, without a
-- session, with the level unread, or at a level not the hold's, the next
-- round decides again at the latest, not at once.
nextDue ::
  -- | when the round was due
  NominalDiffTime ->
  -- | the latest the next round is due
  NominalDiffTime ->
  -- | where the hold stands after the round, at instants
  Holding NominalDiffTime ->
  NominalDiffTime
nextDue began latest (Holding _ since _) = case since of
  Entered t -> sooner (t + renewAfter)
  Paused t -> sooner (t + entryGap)
  Tried t -> sooner (t + entryGap)
  Unentered -> latest
  where
    sooner i = if i > began then min latest i else latest

-- | What a try came to.
data Attempt
  = -- | the level is Installer now
    Took
  | Untaken Untaken
  | -- | Installer already, though the round read another level; nothing was
    -- sent. The level is the hold's only where an earlier try that went out,
    -- or may have, took late.
    Preempted
  deriving (Show, Eq)

-- | Why a try did not take.
data Untaken
  = -- | the entry answered, and the controller reported this level after it
    AnsweredAt UserLevel
  | -- | a level neither customer nor installer; nothing was sent
    Declined OtherLevel
  | -- | nothing was sent: the level could not be read before the entry
    FailedWith Failure
  | -- | the entry went out, or may have, and the level could not be read
    -- after it
    UnreadAfter Failure
  deriving (Show, Eq)

-- | What an entry, or its failure, came to as a try of the hold.
attempt :: Either Failure Entry -> Attempt
attempt r = case r of
  Right (EntrySent sent) -> sentAttempt sent
  Right (EntryDeclined o) -> Untaken (Declined o)
  Right AlreadyInstaller -> Preempted
  Left e -> Untaken (FailedWith e)

-- | What a code that went out, or may have, came to.
sentAttempt :: LevelSent -> Attempt
sentAttempt sent = case sentAfter sent of
  Right Installer -> Took
  Right l -> Untaken (AnsweredAt l)
  Left e -> Untaken (UnreadAfter e)

-- | What a renewal came to.
data RenewalAttempt
  = -- | a try, as an entry is one: it took, or did not
    RenewalTried Attempt
  | -- | the level fell back before the renewal; nothing was sent
    RenewalFoundCustomer
  | -- | nothing was sent: the level could not be read before the renewal.
    -- The hold stands as before, and the next round decides again.
    RenewalUnsent Failure
  deriving (Show, Eq)

-- | What a renewal, or its failure, came to.
renewalAttempt :: Either Failure Renewal -> RenewalAttempt
renewalAttempt r = case r of
  Right (RenewalSent sent) -> RenewalTried (sentAttempt sent)
  Right (RenewalDeclined o) -> RenewalTried (Untaken (Declined o))
  Right RenewalAtCustomer -> RenewalFoundCustomer
  Left e -> RenewalUnsent e

-- | Where the hold stands after a try. A try that sent nothing counts, but
-- leaves no entry that may take late. One that found the level at installer
-- level after a try that may still take leaves the hold as it stood, with
-- that try's entry, which the next round renews.
afterTry ::
  -- | when the try began
  t ->
  -- | where the hold stood before it
  Holding t ->
  Attempt ->
  Holding t
afterTry t h@(Holding (Tries n) since _) a = case a of
  Took -> h {holdingTries = Tries 0, holdingSince = Entered t}
  Untaken (FailedWith _) -> failed Unentered
  Untaken (Declined _) -> failed Unentered
  Untaken _ -> failed (Tried t)
  Preempted -> case since of
    Tried _ -> h
    _ -> h {holdingSince = Unentered}
  where
    failed s = h {holdingTries = Tries (n + 1), holdingSince = s}

-- | Whether an installer level may be the hold's own, which it leaves on
-- exit. A level the hold did not enter, a person's at the display or a
-- remote session's, it leaves alone then.
data Claim
  = -- | no entry of the hold stands: it sent none, left the level since, or
    -- saw it fall back
    Unclaimed
  | -- | an entry of the hold went out, or may have, and the level did not
    -- read at installer level after it: it may still take. The hold counts an
    -- entry as one from before it is sent.
    Pending
  | -- | an entry of the hold took
    Held
  deriving (Show, Eq)

-- | The claim after a try. An entry that answered but left the level at
-- customer level may still take, and one whose level was not read after it
-- may have gone out. An entry that failed before it was sent claims nothing:
-- the round's read found the level not at installer level, 'entryGap' or more
-- after the hold's last entry. One that found the level at installer level
-- keeps a claim that is 'Pending': the earlier entry took late.
claimAfter ::
  -- | the claim before the try
  Claim ->
  Attempt ->
  Claim
claimAfter before a = case a of
  Took -> Held
  Untaken (AnsweredAt _) -> Pending
  Untaken (UnreadAfter _) -> Pending
  -- nothing was sent
  Untaken (FailedWith _) -> Unclaimed
  Untaken (Declined _) -> Unclaimed
  Preempted
    | before == Pending -> Pending
    | otherwise -> Unclaimed

-- | The time from an entry, or a renewal, to the next renewal,
-- 'renewalMargin' short of the sixty minutes the controller grants from
-- either (@doc/verification/2026-11-09-heating-run-as-on-1574.md@,
-- @doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md@).
renewAfter :: NominalDiffTime
renewAfter = 60 * 60 - renewalMargin

-- | The time from a renewal's due time to the end of the level: room for a
-- round's period, the renewal's own wait for the hour to turn, and a try
-- that did not take, 'entryGap' before the next.
renewalMargin :: NominalDiffTime
renewalMargin = 5 * 60

-- | Whether a hold whose rounds start the time given apart renews in
-- time: the round that leaves the level must fall within 'renewalMargin'.
-- With a longer period the level ends before the hold renews it, and the
-- pages of the installer level are refused until a round enters it again.
-- 'IDM.Navigator.Web.Installer.holdPeriod' fits.
periodFits :: NominalDiffTime -> Bool
periodFits period = period < renewalMargin

-- | The time from a leave to the entry after it, and from a try that did not
-- take to the next. An entry sent seconds after a leave answered success and
-- left the level at customer level; sent again 20 s later it took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@). 30 s
-- leave a margin.
entryGap :: NominalDiffTime
entryGap = 30

-- | Tries in a row before the hold gives up. Repeated wrong entries block
-- the code input for a while, @N2_USERLEVELINPUTBLOCKED@, as
-- Xerolux/idm-heatpump-hass reports, untested here; an entry that did not
-- take may count as one. On 2026-11-10 the second try took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@), so three
-- leave one spare.
maxTries :: Tries
maxTries = Tries 3
