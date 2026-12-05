{-# LANGUAGE DeriveFunctor #-}

-- |
-- Module      :  IDM.Navigator.Web.Fachmann
-- Description :  When a web watch enters, renews and gives up the Fachmann level
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The decisions of @idm-web --watch --fachmann@, without its IO, so that the
-- test suite reaches them. The watch reads the level first in every round,
-- asks 'decide', acts through "IDM.Navigator.Web.Level", whose two writes
-- this module only schedules, and counts a try with 'afterTry'.
--
-- The controller ends the level sixty minutes from the entry, however often
-- it was read meanwhile (@doc/verification/2026-11-09-heating-run-as-on-1574.md@),
-- so the watch leaves it before then and enters again.
module IDM.Navigator.Web.Fachmann
  ( Writability (..),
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

import IDM.Navigator.Web (UserLevel (..))
import IDM.Navigator.Web.Level (Entry (..), Sent (..))
import IDM.Navigator.Web.Session (Failure)

-- | Whether the round's session gave a
-- 'IDM.Navigator.Web.Session.Writable': whether it is on the software the
-- table describes.
data Writability = CanWrite | CannotWrite
  deriving (Show, Eq)

-- | Tries in a row that did not take. An entry that takes resets them.
newtype Tries = Tries Int
  deriving (Show, Eq, Ord)

-- | What the watch last did about the level, and when.
data Since t
  = -- | nothing yet, or the level fell back: an entry is due
    Unentered
  | -- | an entry took
    Entered t
  | -- | the watch left the level, to enter it again after 'gapSeconds'
    Paused t
  | -- | a try did not take
    Tried t
  | -- | the session gave no 'IDM.Navigator.Web.Session.Writable', and the
    -- watch said so
    Barred
  deriving (Show, Eq, Functor)

-- | Where the watch stands with the level. The watch keeps instants;
-- 'decide' is given the seconds since them.
data Holding t = Holding
  { holdingTries :: Tries,
    holdingSince :: Since t
  }
  deriving (Show, Eq, Functor)

-- | What the watch does in a round, after reading the level.
data Decision
  = -- | send nothing. Also where the level is Fachmann and the watch has no
    -- entry of its own that may stand: a person's at the display or another
    -- session's, which the watch reads at until it falls back.
    Hold
  | -- | try an entry
    Try
  | -- | leave the level, to enter it again 'gapSeconds' later. Also where
    -- an entry of the watch that did not take at once turned Fachmann, so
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
-- whatever else holds, so a watch that has given up tries nothing again.
decide ::
  Writability ->
  -- | the level the round read, if it did
  Maybe UserLevel ->
  -- | with the seconds since what the watch did last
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
      -- not the watch's: it sends nothing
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
    -- sent, and the level is not the watch's
    Preempted
  deriving (Show, Eq)

-- | Why a try did not take.
data Untaken
  = -- | the entry answered, and the controller reported this level after it
    AnsweredAt UserLevel
  | -- | a level neither Kunde nor Fachmann; nothing was sent
    Declined Int
  | FailedWith Failure
  deriving (Show, Eq)

attempt :: Either Failure Entry -> Attempt
attempt r = case r of
  Right (EntrySent sent)
    | sentAfter sent == Fachmann -> Took
    | otherwise -> Untaken (AnsweredAt (sentAfter sent))
  Right (EntryDeclined n) -> Untaken (Declined n)
  Right AlreadyFachmann -> Preempted
  Left e -> Untaken (FailedWith e)

-- | Where the watch stands after a try begun at the instant.
afterTry :: t -> Tries -> Attempt -> Holding t
afterTry t tries@(Tries n) a = case a of
  Took -> Holding (Tries 0) (Entered t)
  Untaken _ -> Holding (Tries (n + 1)) (Tried t)
  Preempted -> Holding tries Unentered

-- | Whether a Fachmann level may be the watch's own, which it leaves on
-- exit. A level the watch did not enter, a person's at the display or a
-- remote session's, it leaves alone then.
data Claim
  = -- | no entry of the watch stands: it sent none, left the level since, or
    -- saw it fall back
    Unclaimed
  | -- | an entry of the watch went out, or may have, and the level did not
    -- read Fachmann after it: it may still take. The watch counts an entry
    -- as one from before it is sent.
    Pending
  | -- | an entry of the watch took
    Held
  deriving (Show, Eq)

-- | The claim after a try. An entry that answered but left the level at
-- Kunde may still take, and one that failed may have gone out.
claimAfter :: Attempt -> Claim
claimAfter a = case a of
  Took -> Held
  Untaken (AnsweredAt _) -> Pending
  Untaken (FailedWith _) -> Pending
  -- nothing was sent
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

-- | Whether a watch whose rounds start the seconds apart renews in time: the
-- round that leaves the level must fall within 'renewalMarginSeconds'. With
-- a longer period the level ends before the watch renews it, and the pages
-- of the Fachmann level are refused until a round enters it again.
periodFits :: Double -> Bool
periodFits period = period < renewalMarginSeconds

-- | Seconds from a leave to the entry after it, and from a try that did not
-- take to the next. An entry sent seconds after a leave answered success and
-- left the level at Kunde; sent again 20 s later it took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@). 30 s
-- leave a margin.
gapSeconds :: Double
gapSeconds = 30

-- | Tries in a row before the watch gives up. Repeated wrong entries block
-- the code input for a while, @N2_USERLEVELINPUTBLOCKED@, as
-- Xerolux/idm-heatpump-hass reports, untested here; an entry that did not
-- take may count as one. On 2026-11-10 the second try took
-- (@captures/navigator-10-level-20.24-2608-2026-11-10-2056.log@), so three
-- leave one spare.
maxTries :: Tries
maxTries = Tries 3
