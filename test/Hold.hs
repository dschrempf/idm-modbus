-- |
-- Module      :  Hold
-- Description :  Checks of the hold's decisions, which have no IO
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The hold's checks in IO, against a fake, are in "Web".
module Hold (holdChecks) where

import Check (Check, expect, inCase, that)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Web
import IDM.Navigator.Web.Installer hiding (HoldEventOn (..))
import IDM.Navigator.Web.Installer.Core
import IDM.Navigator.Web.Level (Entry (..), Renewal (..))
import qualified IDM.Navigator.Web.Level as Level
import qualified IDM.Navigator.Web.Session as Web
import Support (json)
import Web (otherLevel)

-- | The checks of the hold's decisions.
holdChecks :: [Check]
holdChecks =
  [ ( "the hold decides to renew the level 55 minutes from its entry, and to enter 30 s after the leave as it began",
      let at level = decide CanWrite (Just level) . held (Tries 0)
       in do
            expect (at Installer (Entered (55 * 60 - 1))) Hold
            expect (at Installer (Entered (55 * 60))) Renew
            expect (at Customer (Paused 29)) Hold
            expect (at Customer (Paused 30)) Try
            -- an entry of the watch that took late
            expect (at Installer (Tried 40)) Renew
    ),
    ( "the hold decides to send nothing at an installer level it did not enter",
      let at = decide CanWrite (Just Installer) . held (Tries 0)
       in mapM_ (\since -> inCase (show since) (expect (at since) Hold)) [Unentered, Paused 30]
    ),
    ( "the hold renews in time only with a period shorter than the margin left of the sixty minutes, as its own",
      do
        expect (renewAfter + renewalMargin) (60 * 60)
        that "the hold's period does not fit" (periodFits holdPeriod)
        that "a period a second shorter than the margin does not fit" (periodFits (renewalMargin - 1))
        that "a period of the margin fits" (not (periodFits renewalMargin))
    ),
    ( "the hold's next round is due at a renewal or a try after the round, and a period on where that instant has passed",
      let next began since = nextDue began (began + 30) (held (Tries 0) since)
       in do
            expect (next 0 (Paused 0)) 30
            expect (next 10 (Tried 0)) 30
            expect (next 3290 (Entered 0)) 3300
            expect (next 100 (Entered 0)) 130
            expect (next 0 Unentered) 30
            -- due by the round's instant: the round decided on it
            mapM_ (\(began, since) -> inCase (show since) (expect (next began since) (began + 30))) [(30, Paused 0), (60, Tried 0), (3300, Entered 0), (3600, Entered 0)]
    ),
    ( "a level that fell back is entered again at the next round",
      do
        expect (decide CanWrite (Just Customer) (held (Tries 0) (Entered 600))) FellBack
        expect (decide CanWrite (Just Customer) (held (Tries 0) Unentered)) Try
    ),
    ( "an entry that answered but left the level at customer level is a failed try, as one unread after it, declined or failed; only one that went out may take late",
      -- the answer of 2026-11-10 20:56, seconds after a leave
      let ignored =
            EntrySent
              ( Level.LevelSent
                  Customer
                  (Right Customer)
                  (Right [json "{\"settingSave\":{\"note\":{\"text\":\"action has been executed successfully!\",\"type\":\"success\"}}}"])
              )
          unread = EntrySent (Level.LevelSent Customer (Left (Web.Unsent Web.NoAnswer)) (Left (Web.Ended Web.NoAnswer)))
          untaken = [Right ignored, Right unread]
          unsent = [Right (EntryDeclined otherLevel), Left (Web.Ended Web.NoAnswer)]
       in do
            mapM_ (\r -> inCase (show r) (expect (afterTry 60 (held (Tries 1) (Tried (30 :: Int))) (attempt r)) (held (Tries 2) (Tried 60)))) untaken
            mapM_ (\r -> inCase (show r) (expect (afterTry 60 (held (Tries 1) (Tried (30 :: Int))) (attempt r)) (held (Tries 2) Unentered))) unsent
            expect (attempt (Right ignored)) (Untaken (AnsweredAt Customer))
            expect (attempt (Right unread)) (Untaken (UnreadAfter (Web.Unsent Web.NoAnswer)))
            expect
              (afterTry 60 (held (Tries 2) (Tried (30 :: Int))) (attempt (Right (EntrySent (Level.LevelSent Customer (Right Installer) (Right []))))))
              (held (Tries 0) (Entered 60))
    ),
    ( "a renewal that took restarts the hold's time, one that found Customer is a fall-back, and one that sent nothing leaves the hold as it stood",
      let sent after = Right (RenewalSent (Level.LevelSent Installer after (Right [])))
       in do
            expect (renewalAttempt (sent (Right Installer))) (RenewalTried Took)
            expect (renewalAttempt (sent (Right Customer))) (RenewalTried (Untaken (AnsweredAt Customer)))
            expect (renewalAttempt (sent (Left (Web.Unsent Web.NoAnswer)))) (RenewalTried (Untaken (UnreadAfter (Web.Unsent Web.NoAnswer))))
            expect (renewalAttempt (Right (RenewalDeclined otherLevel))) (RenewalTried (Untaken (Declined otherLevel)))
            expect (renewalAttempt (Right RenewalAtCustomer)) RenewalFoundCustomer
            expect (renewalAttempt (Left (Web.Ended Web.NoAnswer))) (RenewalUnsent (Web.Ended Web.NoAnswer))
            expect (afterTry 4000 (held (Tries 0) (Entered (700 :: Int))) Took) (held (Tries 0) (Entered 4000))
    ),
    ( "the hold decides to try 30 s apart, to give up after three, and to try no more",
      let failed = Untaken (AnsweredAt Customer)
          third = foldl (\h t -> afterTry t h failed) (held (Tries 0) Unentered) [0, 30, 60 :: NominalDiffTime]
          sinces = [Unentered, Entered 0, Entered 4000, Paused 0, Paused 40, Tried 0, Tried 40]
          levels = [Nothing, Just Customer, Just Installer, Just (OtherLevel otherLevel)]
       in do
            expect (decide CanWrite (Just Customer) (held (Tries 2) (Tried 29))) Hold
            expect (decide CanWrite (Just Customer) (held (Tries 2) (Tried 30))) Try
            expect (holdingTries third) maxTries
            sequence_
              [ inCase (unwords [show w, show l, show h]) (expect (decide w l h) GiveUp)
              | w <- [CanWrite, CannotWrite],
                l <- levels,
                s <- sinces,
                n <- [3, 4],
                b <- [Unbarred, Barred],
                let h = Holding (Tries n) s b
              ]
    ),
    ( "the hold claims the level after an entry that went out or may have, and not after one it did not send",
      let sent after = Right (EntrySent (Level.LevelSent Customer after (Right [])))
       in do
            expect (map (claimAfter Unclaimed . attempt) [sent (Right Installer), sent (Right Customer), sent (Left (Web.Ended Web.NoAnswer))]) [Held, Pending, Pending]
            -- a failure before the save, as a status read that got no answer
            expect (map (claimAfter Unclaimed . attempt) [Left (Web.Ended Web.NoAnswer), Right (EntryDeclined otherLevel), Right AlreadyInstaller]) (replicate 3 Unclaimed)
    ),
    ( "an entry that finds the installer level after one of the hold that may still take keeps that one, which the hold renews; after none it is not the hold's",
      let tried = held (Tries 1) (Tried (30 :: NominalDiffTime))
       in do
            expect (attempt (Right AlreadyInstaller)) Preempted
            expect (afterTry 60 tried Preempted) tried
            expect (claimAfter Pending Preempted) Pending
            expect (decide CanWrite (Just Installer) (fmap (60 -) (afterTry 60 tried Preempted))) Renew
            mapM_
              (\since -> inCase (show since) (expect (afterTry 60 (held (Tries 1) since) Preempted) (held (Tries 1) Unentered)))
              [Unentered, Paused 0]
            mapM_ (\c -> inCase (show c) (expect (claimAfter c Preempted) Unclaimed)) [Unclaimed, Held]
    ),
    ( "the hold decides to try nothing without a Writable, to say so once, and to see its entry fall back",
      let sinces = [Unentered, Entered 0, Entered 4000, Paused 0, Paused 40, Tried 0, Tried 40]
          levels = [Nothing, Just Customer, Just Installer, Just (OtherLevel otherLevel)]
          fellBack l s = case (l, s) of
            (Just Customer, Entered _) -> True
            (Just (OtherLevel _), Entered _) -> True
            _ -> False
       in sequence_
            [ inCase (unwords [show l, show h]) (expect (decide CannotWrite l h) expected)
            | l <- levels,
              s <- sinces,
              n <- [0, 2],
              b <- [Unbarred, Barred],
              let h = Holding (Tries n) s b
                  expected
                    | fellBack l s = FellBack
                    | b == Barred = Hold
                    | otherwise = Unwritable
            ]
    ),
    ( "a session without a Writable for a while costs the hold nothing of its entry, which it renews once one gives one again",
      do
        let barred = Holding (Tries 0) (Entered 0) Barred
        expect (lifted CannotWrite barred) barred
        expect (lifted CanWrite barred) (held (Tries 0) (Entered 0))
        expect (decide CannotWrite (Just Installer) (held (Tries 0) (Entered (55 * 60)))) Unwritable
        expect (decide CannotWrite (Just Installer) (Holding (Tries 0) (Entered (55 * 60)) Barred)) Hold
        expect (decide CanWrite (Just Installer) (Holding (Tries 0) (Entered (55 * 60)) Barred)) Renew
    )
  ]

-- | Where the hold stands, without a bar.
held :: Tries -> Since t -> Holding t
held tries since = Holding tries since Unbarred
