{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Web
-- Description :  Checks of a web link, a web round and the hold of the installer level, against fakes
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The modules below it hold the checks; this one runs them, and the
-- checks of a web round.
module Web (webLinkChecks, webRoundChecks) where

import Check (Check, expect)
import Control.Monad.Trans.State.Strict (State, modify, runState)
import qualified Data.Text as T
import IDM.Navigator.Web
import IDM.Navigator.Web.Link
import qualified IDM.Navigator.Web.Rounds as WR
import IDM.Navigator.Web.Session (Ending (..), Failure (..))
import System.Timeout (timeout)
import Web.Backend
import Web.Fake
import Web.Hold
import Web.Link

webLinkChecks :: IO [Check]
webLinkChecks = do
  results <-
    timeout 30000000 $
      sequence
        [ oneAtATime,
          reopened,
          levelOnTableSoftware,
          entryWaitsUnlocked,
          entryLossReported,
          clockWaitsUnlocked,
          exitGivesUpOnUnreadSoftware,
          exitGivesUpWithoutSession,
          notOpenedAtBegin,
          renewing,
          renewalUntaken,
          fallingBack,
          givingUp,
          beginningAtInstaller,
          refusedAtOtherSoftware,
          cancelledInRequest,
          enteredBeforeAction,
          failedBeforeTheSave,
          pastDueBarred,
          pastDueUnread,
          lateEntry,
          barredForAWhile,
          unreadForAWhile,
          holdDies,
          twoHolders,
          waitingForLeave,
          lastOfTwo,
          onceEntered,
          onceWhole,
          onceUnderAnother,
          onceUntaken,
          onceLeftToOthers,
          onceThrown,
          walkGoesOnPastNoReply,
          walkStopsOnOtherSoftware,
          walkStopsOnRefusedPin
        ]
  backend <- backendChecks
  pure $
    backend <> case results of
      Just cs -> cs
      Nothing -> [("the checks of a web link and the hold", Left "they did not end within 30 s")]

-- | Checks of a web round, read off a fake in 'State'.
webRoundChecks :: [Check]
webRoundChecks =
  [ ( "a web round stamps a query with the time it was sent, reports a loss after its query, and asks nothing more, as a Modbus round does",
      do
        let (r, seen) = roundOf [StatusOverview, sensors, SystemOverview]
        expect (length (WR.roundAsked r)) 3
        expect
          seen
          [ "link opened 10",
            "asked StatusOverview at 5s on 10: answered",
            "asked SettingDetail (SettingId \"4768\") at 6s on 10: failed",
            "link dropped",
            "asked SystemOverview at 1s on none: unsent"
          ]
    ),
    ( "a web round asks nothing after a query that found no session, and has each query it cost in it, unasked",
      do
        let (r, seen) = roundOf [SystemOverview, StatusOverview, sensors]
        expect (length (WR.roundAsked r)) 3
        expect
          seen
          [ "link not opened",
            "asked SystemOverview at 1s on none: unsent",
            "asked StatusOverview at 1s on none: unsent",
            "asked SettingDetail (SettingId \"4768\") at 1s on none: unsent"
          ]
    ),
    ( "a web round asks each query some need names once, in the order of first mention",
      expect
        (WR.needed [WR.need [StatusOverview, sensors] (const (pure ())), WR.need [sensors, SystemOverview] (const (pure ()))] :: [Query])
        [StatusOverview, sensors, SystemOverview]
    ),
    ( "a web need is due in every so many rounds, the first included",
      let needs = [WR.need [StatusOverview] (const (pure ())), WR.needEvery (WR.every @2) [sensors] (const (pure ()))]
       in expect [WR.needed (WR.dueAt n needs) :: [Query] | n <- [0 .. 2]] [[StatusOverview, sensors], [StatusOverview], [StatusOverview, sensors]]
    )
  ]
  where
    sensors = SettingDetail (SettingId (T.pack "4768"))
    roundOf qs = (\(a, s) -> (a, reverse s)) (runState (WR.readRound requests saw qs) [])
    requests :: WR.RoundRequests (State [String]) Int
    requests = WR.RoundRequests answer (WR.Clocks (pure (Instant 1)) (const (pure ())) (pure stamp))
    answer q = pure $ case q of
      StatusOverview -> Reply [SessionOpened 10] (Right (Exchange 10 (SentAt stamp (Instant 5)) (Right [statusMessage Customer]) Nothing))
      SystemOverview -> Reply [SessionNotOpened (NotAuthorized Nothing)] (Left NoSession)
      _ -> Reply [] (Right (Exchange 10 (SentAt stamp (Instant 6)) (Left (Ended NoAnswer)) (Just NoAnswer)))
    saw :: WR.RoundEventOn Int -> State [String] ()
    saw e = modify (describe e :)
    describe e = case e of
      WR.ReadDone a ->
        "asked "
          <> show (WR.askedQuery a)
          <> " at "
          <> (case sentMonotonic (WR.askedTime a) of Instant t -> show t)
          <> " on "
          <> maybe "none" (show . fst) (WR.askedSent a)
          <> ": "
          <> maybe "unsent" (either (const "failed") (const "answered") . snd) (WR.askedSent a)
      WR.LinkDid (SessionOpened v) -> "link opened " <> show v
      WR.LinkDid (SessionNotOpened _) -> "link not opened"
      WR.LinkDid (SessionOpeningThrew _) -> "link opening threw"
      WR.LinkDid (SessionDropped _) -> "link dropped"
      WR.LinkDid (SessionRetired _ _) -> "link retired"
