{-# LANGUAGE DeriveFunctor #-}

-- |
-- Module      :  IDM.Navigator.Web.Installer.Core
-- Description :  What the hold of the installer level decides, without IO
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The decisions of "IDM.Navigator.Web.Installer": what a round does after it
-- read the level, what a try came to, where the hold stands after it, and
-- what came of the hold's last code: whether it may still take, which the
-- leave on exit waits for, and whether it stands, which the one-shot of
-- "IDM.Navigator.Web.Installer" leaves where it does. A try sends the code of the installer level: an entry, from customer
-- level, or a renewal, at installer level, which never leaves the level.
-- Either starts the sixty minutes anew where it takes.
-- They have no IO, so that the test suite reaches them. The package
-- re-exports 'Untaken', which a change of level carries, 'Tries' and the
-- hold's timings but 'periodFits', and nothing else of them.
module IDM.Navigator.Web.Installer.Core
  ( -- * What a round decides
    Tries (..),
    Since (..),
    Bar (..),
    LastRead (..),
    Holding (..),
    lifted,
    ReadReport (..),
    afterRead,
    Decision (..),
    decide,
    nextDue,
    EntryStep (..),
    entryStep,

    -- * What a try came to
    Attempt (..),
    Untaken (..),
    attempt,
    afterTry,
    renewalAttempt,
    LastCode (..),
    codeAfter,

    -- * Timings
    renewAfter,
    renewalMargin,
    periodFits,
    tryGap,
    maxTries,
  )
where

import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (Instant, addInstant)
import IDM.Navigator.Software (Writability (..))
import IDM.Navigator.Web.Level (Entry (..), LevelSent (..), Renewal (..))
import IDM.Navigator.Web.Session (Failure)
import IDM.Navigator.Web.Status (OtherLevel, UserLevel (..))

-- | Tries in a row that did not take. A try that takes resets them.
newtype Tries = Tries Int
  deriving (Show, Eq, Ord)

-- | What the hold last did about the level, and when.
data Since t
  = -- | when the level's sixty minutes began is not known: nothing yet,
    -- the level fell back, or a try sent nothing. An entry is due, or at
    -- installer level, whoever entered it, a renewal.
    Unknown
  | -- | a try took, and the sixty minutes began
    Taken t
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
    -- of what it knows of its own code
    holdingBar :: Bar,
    holdingLastRead :: LastRead
  }
  deriving (Show, Eq, Functor)

-- | Whether the hold's last read of the level failed.
data LastRead = WasRead | WasUnread
  deriving (Show, Eq)

-- | What a round's read of the level reports beside the level: every
-- failure, and the first read answered after one, so that a webwatch shows
-- the level unknown in between.
data ReadReport = ReportUnread Failure | ReportReadAgain
  deriving (Show, Eq)

-- | Where the hold stands after a round's read of the level, and what of
-- the read it reports.
afterRead :: Either Failure a -> Holding t -> (Holding t, Maybe ReadReport)
afterRead r h = case (r, holdingLastRead h) of
  (Left e, _) -> (h {holdingLastRead = WasUnread}, Just (ReportUnread e))
  (Right _, WasUnread) -> (h {holdingLastRead = WasRead}, Just ReportReadAgain)
  (Right _, WasRead) -> (h, Nothing)

-- | Where the hold stands once a round knows whether its session gives a
-- 'IDM.Navigator.Web.Session.Writable': one that does lifts the bar, so that
-- the hold says so again where a later session gives none.
lifted :: Writability -> Holding t -> Holding t
lifted writability h = case writability of
  CanWrite -> h {holdingBar = Unbarred}
  CannotWrite -> h

-- | What the hold does in a round, after reading the level.
data Decision
  = -- | send nothing
    Wait
  | -- | try an entry
    Enter
  | -- | try a renewal, which never leaves the level and restarts the sixty
    -- minutes: 'renewAfter' from the hold's last try that took, and at once
    -- at an installer level the hold did not see a try of its own take to,
    -- whoever entered it, so that it knows when the sixty minutes began
    Renew
  | -- | the level is not Installer where a try took; the next round tries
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
-- sees its level fall back, which needs no write.
decide ::
  Writability ->
  -- | the level the round read, if it did
  Maybe UserLevel ->
  -- | with the time since what the hold did last
  Holding NominalDiffTime ->
  Decision
decide writability level (Holding tries since bar _)
  | tries >= maxTries = GiveUp
  | otherwise = case (writability, level, since) of
      (_, Just l, Taken _) | l /= Installer -> FellBack
      (CannotWrite, _, _)
        | bar == Barred -> Wait
        | otherwise -> Unwritable
      (CanWrite, l, s) -> writing l s
  where
    writing l s = case (l, s) of
      (Nothing, _) -> Wait
      (Just Installer, Taken t)
        | t >= renewAfter -> Renew
        | otherwise -> Wait
      -- when the sixty minutes began is not known
      (Just Installer, _) -> Renew
      (Just _, Taken _) -> FellBack
      (Just _, Tried t) -> after t
      (Just _, Unknown) -> Enter
    after t = if t >= tryGap then Enter else Wait

-- | When the next round is due: at the latest instant given, sooner where a
-- renewal, or a try after 'tryGap', comes due after the round and before
-- that instant. One due by the round's own instant the round has decided on,
-- having read the level after it: where it could not act on it, without a
-- session, with the level unread, or on a session that gives no
-- 'IDM.Navigator.Web.Session.Writable', the next round decides again at the latest, not at once.
nextDue ::
  -- | when the round was due
  Instant ->
  -- | the latest the next round is due
  Instant ->
  -- | where the hold stands after the round
  Holding Instant ->
  Instant
nextDue began latest (Holding _ since _ _) = case since of
  Taken t -> sooner (addInstant renewAfter t)
  Tried t -> sooner (addInstant tryGap t)
  Unknown -> latest
  where
    sooner i = if i > began then min latest i else latest

-- | What the one-shot's entry does in a round, after reading the level. It
-- enters as the hold does, and never renews.
data EntryStep
  = -- | the level is Installer: the entry is done
    Arrived
  | -- | act on the decision of 'decide', an entry or a wait for 'tryGap', at
    -- customer level, and read the level again
    Going Decision
  | -- | act on the decision of 'decide', and end: the level was not read, it is
    -- neither customer nor installer, where an entry declines and sends
    -- nothing, the session gives no 'IDM.Navigator.Web.Session.Writable', or
    -- the tries are spent
    Ending Decision
  deriving (Show, Eq)

-- | The one-shot entry's step for a round.
entryStep ::
  Writability ->
  -- | the level the round read, if it did
  Maybe UserLevel ->
  -- | with the time since what the entry did last
  Holding NominalDiffTime ->
  EntryStep
entryStep writability level h = case level of
  Just Installer -> Arrived
  Just Customer | d == Enter || d == Wait -> Going d
  _ -> Ending d
  where
    d = decide writability level h

-- | What a try, an entry or a renewal, came to.
data Attempt
  = -- | the level is Installer now
    Took
  | Untaken Untaken
  | -- | an entry: Installer already, though the round read another level;
    -- nothing was sent. An earlier try that went out, or may have, took
    -- late, or someone else entered the level; the next round renews it.
    FoundInstaller
  | -- | a renewal: the level fell back before it; nothing was sent
    RenewalFoundCustomer
  | -- | a renewal: nothing was sent, the level could not be read before it.
    -- Unlike an entry's 'FailedWith', no try: the hold stands as before, and
    -- the next round decides again.
    RenewalUnsent Failure
  deriving (Show, Eq)

-- | Why a try did not take.
data Untaken
  = -- | the code answered, and the controller reported this level after it
    AnsweredAt UserLevel
  | -- | a level neither customer nor installer; nothing was sent
    Declined OtherLevel
  | -- | nothing was sent: the level could not be read before the code
    FailedWith Failure
  | -- | the code went out, or may have, and the level could not be read
    -- after it
    UnreadAfter Failure
  deriving (Show, Eq)

-- | What an entry, or its failure, came to as a try of the hold.
attempt :: Either Failure Entry -> Attempt
attempt r = case r of
  Right (EntrySent sent) -> sentAttempt sent
  Right (EntryDeclined o) -> Untaken (Declined o)
  Right EntryAtInstaller -> FoundInstaller
  Left e -> Untaken (FailedWith e)

-- | What a code that went out, or may have, came to.
sentAttempt :: LevelSent -> Attempt
sentAttempt sent = case sentAfter sent of
  Right Installer -> Took
  Right l -> Untaken (AnsweredAt l)
  Left e -> Untaken (UnreadAfter e)

-- | What a renewal, or its failure, came to as a try of the hold.
renewalAttempt :: Either Failure Renewal -> Attempt
renewalAttempt r = case r of
  Right (RenewalSent sent) -> sentAttempt sent
  Right (RenewalDeclined o) -> Untaken (Declined o)
  Right RenewalAtCustomer -> RenewalFoundCustomer
  Left e -> RenewalUnsent e

-- | Where the hold stands after a try. A try that sent nothing counts, but
-- leaves no code that may take late. One that found the level at installer
-- level leaves the hold as it stood after a try that may still take, and
-- 'Unknown' otherwise; the next round renews the level either way. A
-- renewal that found the level fallen back, or could not read it, counts
-- none, and leaves the hold 'Unknown', or as it stood.
afterTry ::
  -- | when the try began
  t ->
  -- | where the hold stood before it
  Holding t ->
  Attempt ->
  Holding t
afterTry t h@(Holding (Tries n) since _ _) a = case a of
  Took -> h {holdingTries = Tries 0, holdingSince = Taken t}
  Untaken (FailedWith _) -> failed Unknown
  Untaken (Declined _) -> failed Unknown
  Untaken _ -> failed (Tried t)
  FoundInstaller -> case since of
    Tried _ -> h
    _ -> h {holdingSince = Unknown}
  RenewalFoundCustomer -> h {holdingSince = Unknown}
  RenewalUnsent _ -> h
  where
    failed s = h {holdingTries = Tries (n + 1), holdingSince = s}

-- | What came of the hold's last code, an entry or a renewal, and when it
-- went out, an instant @t@: the leave on exit waits 'tryGap' from it.
data LastCode t
  = -- | none stands, or may still take: the hold sent none, its last try
    -- sent nothing, or it saw the level fall back since
    NoCode
  | -- | a code of the hold went out, or may have, and the level did not
    -- read at installer level after it, so that the leave on exit, finding
    -- customer level, reads the level again before it gives up. The hold
    -- counts a code as one from before it is sent.
    CodePending t
  | -- | the hold's last code took, and the level has not been seen to fall
    -- back since
    CodeTaken t
  deriving (Show, Eq, Functor)

-- | What came of the hold's last code after a try. A code that answered but
-- left the level at customer level may still take, and one whose level was
-- not read after it may have gone out. A try that failed before it was
-- sent leaves none: the round's read found the level not at installer level,
-- 'tryGap' or more after the hold's last try. One that found the level at
-- installer level leaves it as it was, as does a renewal that could not read
-- the level; one that found it fallen back leaves none.
codeAfter ::
  -- | when the try's answer came, by which its code had gone out
  t ->
  -- | before the try
  LastCode t ->
  Attempt ->
  LastCode t
codeAfter t before a = case a of
  Took -> CodeTaken t
  Untaken (AnsweredAt _) -> CodePending t
  Untaken (UnreadAfter _) -> CodePending t
  -- nothing was sent
  Untaken (FailedWith _) -> NoCode
  Untaken (Declined _) -> NoCode
  FoundInstaller -> before
  RenewalFoundCustomer -> NoCode
  RenewalUnsent _ -> before

-- | The time from a try that took, an entry or a renewal, to the next renewal,
-- 'renewalMargin' short of the sixty minutes the controller grants from
-- either (@doc/verification/2026-11-09-heating-run-as-on-1574.md@,
-- @doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md@).
renewAfter :: NominalDiffTime
renewAfter = 60 * 60 - renewalMargin

-- | The time from a renewal's due time to the end of the level: room for a
-- round's period, the renewal's own wait for the hour to turn, and a try
-- that did not take, 'tryGap' before the next.
renewalMargin :: NominalDiffTime
renewalMargin = 5 * 60

-- | Whether a hold whose rounds start the time given apart renews in
-- time: a round must fall within 'renewalMargin' of the level's end.
-- With a longer period the level ends before the hold renews it, and the
-- pages of the installer level are refused until a round enters it again.
-- 'IDM.Navigator.Web.Installer.holdPeriod' fits.
periodFits :: NominalDiffTime -> Bool
periodFits period = period < renewalMargin

-- | The time from a try that did not take to the next, as from a leave to
-- the entry after it, and from a code to the leave after it. An entry sent
-- seconds after a leave answered success and left the level at customer
-- level; sent again 20 s later it took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@). A leave
-- 3.6 s after an entry acknowledged the notice and left the level at
-- installer level; one 34 s after a renewal took
-- (@doc/verification/2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md@).
-- 30 s leave a margin.
tryGap :: NominalDiffTime
tryGap = 30

-- | Tries in a row before the hold gives up. Repeated wrong codes block
-- the code input for a while, @N2_USERLEVELINPUTBLOCKED@, as
-- Xerolux/idm-heatpump-hass reports, untested here; a try that did not
-- take may count as one. On 2026-11-10 the second try took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@), so three
-- leave one spare.
maxTries :: Tries
maxTries = Tries 3
