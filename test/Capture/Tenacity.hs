{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture.Tenacity
-- Description :  Checks of how a capture goes on past a failure, when it gives up, and how its failures read
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture.Tenacity
  ( failureChecks,
    tenacityChecks,
  )
where

import Check (Check, expect, that)
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal (Ending (..))
import IDM.Navigator.Capture (modbusTexts, sampleTry)
import IDM.Navigator.Capture.Tenacity
import qualified IDM.Navigator.Capture.Walk as Walk
import IDM.Navigator.Client (OpenFailure (..))
import IDM.Navigator.Link (LinkEventOn (..))
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Web
import qualified IDM.Navigator.Web.Session as Web
import Support (fakeWaitClocks, zoned)

-- | How a capture goes on past a failed request, and when it gives up, on
-- a scripted trying and a clock only its pauses advance.
tenacityChecks :: IO [Check]
tenacityChecks = do
  let quick = Tenacity {giveUpAfter = 30, pauseAfterFailure = 10}
  neverSent <- scripted quick (repeat (NotSent (NoSessionHeld Nothing))) ["q", "p"]
  notSent <- scripted quick (Replied 1 "r" : repeat (NotSent (NoSessionHeld Nothing))) ["p", "q"]
  afterNoReply <- scripted quick [NoReply 1 "p unreplied" "no answer", NotSent (NoSessionHeld Nothing), Replied 1 "r"] ["p", "q"]
  retried <- scripted quick [Replied 1 "r", NotSent (NoSessionHeld Nothing), Replied 1 "s"] ["p", "q"]
  noReply <- scripted quick [NoReply 1 "q unreplied" "no answer", Replied 1 "r"] ["q", "p"]
  fatal <- scripted quick [Replied 1 "r", Fatal (OpeningRefused "PIN refused"), Replied 1 "never"] ["q", "p", "o"]
  silence <- scripted quick ([Replied 1 "r", NotSent (SessionHadEnded "a"), NotSent (SessionHadEnded "b"), Replied 1 "s"] <> repeat (NotSent (SessionHadEnded "c"))) ["q", "p", "o"]
  changed <- scripted quick [Replied 1 "r", Replied 2 "other"] ["q", "p"]
  threw <- do
    (clock, _) <- fakeWaitClocks
    c <- capture quick clock (\q -> pure (Replied (1 :: Int) q)) (\ask -> ask "q" >> ioError (userError "body"))
    pure (c :: Captured String Int String String String)
  pure
    [ ( "a capture gives up once nothing has replied for giveUpAfter, and pauses after a failure until then",
        do
          expect (afterFailure quick 29) PauseAndGoOn
          expect (afterFailure quick 30) GiveUpNow
          expect (afterFailure quick 31) GiveUpNow
      ),
      ( "a capture whose first request does not go out stops at once, without a pause: a host down from the start is not waited for",
        do
          let (tries, pauses, c) = neverSent
          expect tries ["q"]
          expect pauses []
          expect (capturedRecords c) []
          expect (capturedSession c) Nothing
          expect (capturedIncomplete c) (Just (Incomplete (Just "q") (NeverSent (NoSessionHeld Nothing))))
      ),
      ( "after a request went out, one that did not go out is asked again after each pause, until nothing has replied for giveUpAfter",
        do
          let (tries, pauses, c) = notSent
          expect tries ["p", "q", "q", "q", "q"]
          expect pauses [10, 10, 10]
          expect (capturedRecords c) ["r"]
          expect (capturedSession c) (Just 1)
          expect (capturedIncomplete c) (Just (Incomplete (Just "q") (GaveUp 30 (FailedUnsent (NoSessionHeld Nothing)))))
      ),
      ( "a first request that got no reply went out, so one after it that did not go out is asked again",
        do
          let (tries, pauses, c) = afterNoReply
          expect tries ["p", "q", "q"]
          expect pauses [10, 10]
          expect (capturedRecords c) ["p unreplied", "r"]
          expect (capturedIncomplete c) Nothing
      ),
      ( "a request that did not go out and is then replied to is recorded once",
        do
          let (tries, pauses, c) = retried
          expect tries ["p", "q", "q"]
          expect pauses [10]
          expect (capturedRecords c) ["r", "s"]
          expect (capturedSession c) (Just 1)
          expect (capturedIncomplete c) Nothing
      ),
      ( "a request that got no reply is recorded, counted and not sent again, and the capture pauses and goes on",
        do
          let (tries, pauses, c) = noReply
          expect tries ["q", "p"]
          expect pauses [10]
          expect (capturedRecords c) ["q unreplied", "r"]
          expect (capturedUnreplied c) 1
          expect (capturedIncomplete c) Nothing
      ),
      ( "a capture the controller refuses outright stops at once, without a pause",
        do
          let (tries, pauses, c) = fatal
          expect tries ["q", "p"]
          expect pauses []
          expect (capturedRecords c) ["r"]
          expect (capturedIncomplete c) (Just (Incomplete (Just "p") (Fatally (OpeningRefused "PIN refused"))))
      ),
      ( "a reply starts the time to give up anew",
        do
          let (tries, pauses, c) = silence
          expect tries (["q", "p", "p", "p"] <> replicate 4 "o")
          expect pauses (replicate 5 10)
          expect (capturedRecords c) ["r", "s"]
          expect (capturedIncomplete c) (Just (Incomplete (Just "o") (GaveUp 30 (FailedUnsent (SessionHadEnded "c")))))
      ),
      ( "a capture stops where a session runs other software than its first, and keeps nothing of the other",
        do
          let (_, _, c) = changed
          expect (capturedRecords c) ["r"]
          expect (capturedSession c) (Just 1)
          expect (capturedIncomplete c) (Just (Incomplete (Just "p") (SessionChanged 1 2)))
      ),
      ( "a capture its body ends with an exception keeps what it captured, and names no request between two",
        do
          expect (capturedRecords threw) ["q"]
          expect (capturedIncomplete threw) (Just (Incomplete Nothing (Threw "user error (body)")))
      )
    ]
  where
    -- the requests the body asks in turn, each tried as the script's next
    -- try says: what was tried, the pauses, and what was captured
    scripted :: Tenacity -> [Try Int String String String] -> [String] -> IO ([String], [NominalDiffTime], Captured String Int String String String)
    scripted t script asks = do
      left <- newIORef script
      tried <- newIORef []
      (clock, slept) <- fakeWaitClocks
      let trying q = do
            modifyIORef' tried (q :)
            atomicModifyIORef' left (\case x : xs -> (xs, x); [] -> ([], Fatal ReadRefused))
      c <- capture t clock trying (\ask -> mapM_ ask asks)
      (,,) <$> (reverse <$> readIORef tried) <*> slept <*> pure c

-- | How a capture's failures come about, and how they read where a capture
-- records them and a person reads them.
failureChecks :: [Check]
failureChecks =
  [ ( "a request the link found no session for is not sent, with the first failure to open, unless an opening failed so as to refuse the capture",
      do
        let unopened = [SessionNotOpened "down", SessionNotOpened "pin", SessionNotOpened "later"] :: [LinkEventOn Int String ()]
            skippedBy refuses events = skipped refuses events ML.NoSession :: Try Int String String ()
        expect (skippedBy (const False) unopened) (NotSent (NoSessionHeld (Just "down")))
        expect (skippedBy (== "pin") unopened) (Fatal (OpeningRefused "pin"))
        expect (skippedBy (const True) []) (NotSent (NoSessionHeld Nothing))
    ),
    ( "a read the link refuses stops a capture as a case of its own, on either channel",
      do
        expect (skipped (const True) ([] :: [LinkEventOn Int String ()]) (ML.NotWritableOn 1) :: Try Int String String ()) (Fatal ReadRefused)
        that "a scan's read the link refuses is fatal" (case sampleTry (ML.Reply [] (Left (ML.NotWritableOn (1 :: Int)))) of Fatal ReadRefused -> True; _ -> False)
    ),
    ( "a scan's and a widths probe's cause reads as a Modbus failure",
      do
        let says = causeText modbusTexts
        expect (says (NeverSent (NoSessionHeld Nothing))) "nothing went out: no session"
        expect (says (NeverSent (NoSessionHeld (Just (VersionReadEnded NoAnswer))))) "nothing went out: no session: the connection ended while the software was read: no answer in time"
        expect (says (GaveUp 30 (FailedUnsent (SessionHadEnded ConnectionClosed)))) "nothing replied for 30 s, the last failure: not sent, the connection had ended: connection closed"
        expect (says (GaveUp 300 (FailedUnreplied NoAnswer))) "nothing replied for 300 s, the last failure: no answer in time"
        expect (says (Fatally ReadRefused)) "the link refused a read"
    ),
    ( "a walk's cause, and a walk's entry that got no reply, read as a web failure",
      do
        let says = causeText Walk.webTexts
            unreplied = Walk.Entry StatusOverview (zoned "2026-12-16T09:30:00.250+01:00") (Walk.NoResponse (Web.Ended Web.NoAnswer))
            walked = Captured Nothing [unreplied] 1 (Just (Incomplete Nothing (Fatally ReadRefused))) :: Walk.Walked Web.SessionView
        expect (says (Fatally (OpeningRefused (Web.NotAuthorized Nothing)))) "the PIN was refused"
        expect (says (NeverSent (NoSessionHeld (Just (Web.OpeningEnded (Web.Lost "refused")))))) "nothing went out: no session: refused"
        expect (says (GaveUp 300 (FailedUnsent (SessionHadEnded (Web.Unsent Web.NoAnswer))))) "nothing replied for 300 s, the last failure: not sent, the session had ended: no answer in time"
        expect (says (GaveUp 300 (FailedUnreplied (Web.Ended Web.NoAnswer)))) "nothing replied for 300 s, the last failure: no answer in time"
        expect
          (lines (BL.unpack (Walk.webapiCapture [] walked)))
          [ "{\"software\":null,\"entries\":[",
            "{\"request\":{\"command\":\"overview\",\"controller\":\"status\"},\"captured\":\"2026-12-16T09:30:00.250+01:00\",\"error\":\"no answer in time\",\"responses\":[]}",
            "],\"incomplete\":{\"request\":null,\"error\":\"the link refused a read\"}}"
          ]
    )
  ]
