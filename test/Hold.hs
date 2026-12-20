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
import IDM.Navigator.Software (Writability (..))
import IDM.Navigator.Web
import IDM.Navigator.Web.Installer hiding (HoldEventOn (..))
import IDM.Navigator.Web.Installer.Core
import IDM.Navigator.Web.Level (Entry (..), Renewal (..))
import qualified IDM.Navigator.Web.Level as Level
import qualified IDM.Navigator.Web.Session as Web
import Support (json)
import Web.Fake (otherLevel)

-- | The checks of the hold's decisions.
holdChecks :: [Check]
holdChecks =
  [ ( "the hold decides to renew the level 55 minutes from its last entry or renewal, and to enter 30 s after a try that did not take",
      let at level = decide CanWrite (Just level) . held (Tries 0)
       in do
            expect (at Installer (Taken (55 * 60 - 1))) Wait
            expect (at Installer (Taken (55 * 60))) Renew
            expect (at Customer (Tried 29)) Wait
            expect (at Customer (Tried 30)) Enter
            -- an entry of the watch that took late
            expect (at Installer (Tried 40)) Renew
    ),
    ( "the hold decides to renew at once an installer level it did not see a try of its own take to, whoever entered it",
      expect (decide CanWrite (Just Installer) (held (Tries 0) Unknown)) Renew
    ),
    ( "the hold renews in time only with a period shorter than the margin left of the sixty minutes, as its own",
      do
        expect (renewAfter + renewalMargin) (60 * 60)
        that "the hold's period does not fit" (periodFits holdPeriod)
        that "a period a second shorter than the margin does not fit" (periodFits (renewalMargin - 1))
        that "a period of the margin fits" (not (periodFits renewalMargin))
    ),
    ( "the hold's next round is due at a renewal or a try after the round, and a period on where that instant has passed",
      let next began since = case nextDue (Instant began) (Instant (began + 30)) (Instant <$> held (Tries 0) since) of Instant t -> t
       in do
            expect (next 0 (Tried 0)) 30
            expect (next 10 (Tried 0)) 30
            expect (next 3290 (Taken 0)) 3300
            expect (next 100 (Taken 0)) 130
            expect (next 0 Unknown) 30
            -- due by the round's instant: the round decided on it
            mapM_ (\(began, since) -> inCase (show since) (expect (next began since) (began + 30))) [(30, Tried 0), (60, Tried 0), (3300, Taken 0), (3600, Taken 0)]
    ),
    ( "a level that fell back is entered again at the next round",
      do
        expect (decide CanWrite (Just Customer) (held (Tries 0) (Taken 600))) FellBack
        expect (decide CanWrite (Just Customer) (held (Tries 0) Unknown)) Enter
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
            mapM_ (\r -> inCase (show r) (expect (afterTry 60 (held (Tries 1) (Tried (30 :: Int))) (attempt r)) (held (Tries 2) Unknown))) unsent
            expect (attempt (Right ignored)) (Untaken (AnsweredAt Customer))
            expect (attempt (Right unread)) (Untaken (UnreadAfter (Web.Unsent Web.NoAnswer)))
            expect
              (afterTry 60 (held (Tries 2) (Tried (30 :: Int))) (attempt (Right (EntrySent (Level.LevelSent Customer (Right Installer) (Right []))))))
              (held (Tries 0) (Taken 60))
    ),
    ( "a renewal that took restarts the hold's time, one that found Customer is a fall-back, and one that sent nothing leaves the hold as it stood",
      let sent after = Right (RenewalSent (Level.LevelSent Installer after (Right [])))
       in do
            expect (renewalAttempt (sent (Right Installer))) Took
            expect (renewalAttempt (sent (Right Customer))) (Untaken (AnsweredAt Customer))
            expect (renewalAttempt (sent (Left (Web.Unsent Web.NoAnswer)))) (Untaken (UnreadAfter (Web.Unsent Web.NoAnswer)))
            expect (renewalAttempt (Right (RenewalDeclined otherLevel))) (Untaken (Declined otherLevel))
            expect (renewalAttempt (Right RenewalAtCustomer)) RenewalFoundCustomer
            expect (renewalAttempt (Left (Web.Ended Web.NoAnswer))) (RenewalUnsent (Web.Ended Web.NoAnswer))
            expect (afterTry 4000 (held (Tries 0) (Taken (700 :: Int))) Took) (held (Tries 0) (Taken 4000))
            expect (afterTry 4000 (held (Tries 1) (Taken (700 :: Int))) RenewalFoundCustomer) (held (Tries 1) Unknown)
            expect (afterTry 4000 (held (Tries 1) (Taken (700 :: Int))) (RenewalUnsent (Web.Ended Web.NoAnswer))) (held (Tries 1) (Taken 700))
            expect (codeAfter (4000 :: Int) (CodeTaken 700) RenewalFoundCustomer) NoCode
            expect (codeAfter (4000 :: Int) (CodeTaken 700) (RenewalUnsent (Web.Ended Web.NoAnswer))) (CodeTaken 700)
    ),
    ( "the hold decides to try 30 s apart, to give up after three, and to try no more",
      let failed = Untaken (AnsweredAt Customer)
          third = foldl (\h t -> afterTry t h failed) (held (Tries 0) Unknown) [0, 30, 60 :: NominalDiffTime]
          sinces = [Unknown, Taken 0, Taken 4000, Tried 0, Tried 40]
          levels = [Nothing, Just Customer, Just Installer, Just (OtherLevel otherLevel)]
       in do
            expect (decide CanWrite (Just Customer) (held (Tries 2) (Tried 29))) Wait
            expect (decide CanWrite (Just Customer) (held (Tries 2) (Tried 30))) Enter
            expect (holdingTries third) maxTries
            sequence_
              [ inCase (unwords [show w, show l, show h]) (expect (decide w l h) GiveUp)
              | w <- [CanWrite, CannotWrite],
                l <- levels,
                s <- sinces,
                n <- [3, 4],
                b <- [Unbarred, Barred],
                let h = Holding (Tries n) s b WasRead
              ]
    ),
    ( "an entry that went out, or may have, and did not take may still take, one that took stands, and one not sent leaves none",
      let sent after = Right (EntrySent (Level.LevelSent Customer after (Right [])))
       in do
            expect (map (codeAfter (60 :: Int) (CodePending 0) . attempt) [sent (Right Installer), sent (Right Customer), sent (Left (Web.Ended Web.NoAnswer))]) [CodeTaken 60, CodePending 60, CodePending 60]
            -- a failure before the save, as a status read that got no answer
            expect (map (codeAfter (60 :: Int) (CodePending 0) . attempt) [Left (Web.Ended Web.NoAnswer), Right (EntryDeclined otherLevel)]) (replicate 2 NoCode)
    ),
    ( "an entry that finds the installer level keeps the hold's code that may still take, and the hold renews the level either way",
      let tried = held (Tries 1) (Tried (30 :: NominalDiffTime))
       in do
            expect (attempt (Right EntryAtInstaller)) FoundInstaller
            expect (afterTry 60 tried FoundInstaller) tried
            mapM_ (\p -> inCase (show p) (expect (codeAfter (60 :: Int) p FoundInstaller) p)) [NoCode, CodePending 0, CodeTaken 0]
            expect (afterTry (60 :: NominalDiffTime) (held (Tries 1) Unknown) FoundInstaller) (held (Tries 1) Unknown)
            mapM_
              (\h -> inCase (show h) (expect (decide CanWrite (Just Installer) (fmap (60 -) (afterTry 60 h FoundInstaller))) Renew))
              [tried, held (Tries 1) Unknown]
    ),
    ( "the one-shot's entry arrives at installer level, which it never renews, enters at customer level, waits there for the gap, and ends otherwise",
      let step w level = entryStep w level . held (Tries 0)
       in do
            mapM_ (\s -> inCase (show s) (expect (step CanWrite (Just Installer) s) Arrived)) [Unknown, Tried 10, Taken 3400]
            expect (step CanWrite (Just Customer) Unknown) (Going Enter)
            expect (step CanWrite (Just Customer) (Tried 10)) (Going Wait)
            expect (step CanWrite Nothing Unknown) (Ending Wait)
            -- an entry declines, sending nothing
            expect (step CanWrite (Just (OtherLevel otherLevel)) Unknown) (Ending Enter)
            expect (step CannotWrite (Just Customer) Unknown) (Ending Unwritable)
            expect (entryStep CanWrite (Just Customer) (held maxTries (Tried 60))) (Ending GiveUp)
    ),
    ( "the hold decides to try nothing without a Writable, to say so once, and to see its level fall back",
      let sinces = [Unknown, Taken 0, Taken 4000, Tried 0, Tried 40]
          levels = [Nothing, Just Customer, Just Installer, Just (OtherLevel otherLevel)]
          fellBack l s = case (l, s) of
            (Just Customer, Taken _) -> True
            (Just (OtherLevel _), Taken _) -> True
            _ -> False
       in sequence_
            [ inCase (unwords [show l, show h]) (expect (decide CannotWrite l h) expected)
            | l <- levels,
              s <- sinces,
              n <- [0, 2],
              b <- [Unbarred, Barred],
              let h = Holding (Tries n) s b WasRead
                  expected
                    | fellBack l s = FellBack
                    | b == Barred = Wait
                    | otherwise = Unwritable
            ]
    ),
    ( "the hold reports every failed read of the level, and the first read after one only",
      let h = held (Tries 0) (Taken (0 :: NominalDiffTime))
          unread = h {holdingLastRead = WasUnread}
          failure = Web.Ended Web.NoAnswer
       in do
            expect (afterRead (Right Installer) h) (h, Nothing)
            expect (afterRead (Left failure :: Either Web.Failure UserLevel) h) (unread, Just (ReportUnread failure))
            expect (afterRead (Left failure :: Either Web.Failure UserLevel) unread) (unread, Just (ReportUnread failure))
            expect (afterRead (Right Customer) unread) (h, Just ReportReadAgain)
    ),
    ( "a session without a Writable for a while costs the hold nothing of its last try that took, and it renews once one gives one again",
      do
        let barred = Holding (Tries 0) (Taken (0 :: NominalDiffTime)) Barred WasRead
        expect (lifted CannotWrite barred) barred
        expect (lifted CanWrite barred) (held (Tries 0) (Taken 0))
        expect (decide CannotWrite (Just Installer) (held (Tries 0) (Taken (55 * 60)))) Unwritable
        expect (decide CannotWrite (Just Installer) (Holding (Tries 0) (Taken (55 * 60)) Barred WasRead)) Wait
        expect (decide CanWrite (Just Installer) (Holding (Tries 0) (Taken (55 * 60)) Barred WasRead)) Renew
    )
  ]

-- | Where the hold stands, without a bar.
held :: Tries -> Since t -> Holding t
held tries since = Holding tries since Unbarred WasRead
