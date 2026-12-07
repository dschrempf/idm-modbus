{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Rounds
-- Description :  Checks of rounds, against the fake controller, on a fake clock and against a listener
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Rounds (roundsChecks) where

import Check (Check, expect, timedOut)
import Control.Concurrent (forkIO, killThread)
import Control.Exception (bracket, finally, throwIO, try)
import Control.Monad (forever, when)
import qualified Data.ByteString as B
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime)
import FakeController (FakeSession (..), RoundRequest (..), Seen (..), requestsOf, roundsAgainst, roundsIdle, seenOf)
import IDM.Modbus.TCP.Internal (Address (..), Ending (..), Failure (..), Host (..), Port (..), defaultPatience)
import IDM.Navigator.Client (Poll (..), ReadFailure (..), Sample (..), defaultPoll, sampleOf)
import qualified IDM.Navigator.Client as Client
import IDM.Navigator.Duration (delayFor)
import IDM.Navigator.Link (LinkEventOn (..), closeLink, newLink, sessionRequests)
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import Link (tableView)
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB
import Support (Signalled (..), refusedConnect, register, zoned)
import System.Timeout (timeout)

-- | The checks of rounds, against the fake controller, on a fake clock and
-- against a listener.
roundsChecks :: IO [Check]
roundsChecks = do
  cadences <- cadenceChecks
  idles <- idleChecks
  pure (roundChecks <> cadences <> idles)

-- | The checks of rounds against the fake controller.
roundChecks :: [Check]
roundChecks =
  [ ( "a loss in mid-round closes the session and asks nothing more",
      let (rs, c) = roundsAgainst [] [Right (B.pack [0, 0, 0xbf, 0]), Left (Ended NoAnswer)] (Just (FakeSession 0)) [[register 74, register 88, register 4108]]
          s0 = Just (FakeSession 0)
       in do
            expect
              (seenOf c)
              [ SawRead (Address 74) s0 (Just (Right (B.pack [0, 0, 0xbf, 0]))),
                SawRead (Address 88) s0 (Just (Left (ReadFailed (Ended NoAnswer)))),
                SawDropped NoAnswer,
                SawRead (Address 4108) Nothing Nothing
              ]
            expect (requestsOf c) [ReadOn (FakeSession 0) (Address 74), ReadOn (FakeSession 0) (Address 88), Closing (FakeSession 0)]
            expect (map roundSession rs) [Nothing]
            -- one clock, a quarter on at every look: 74 asked at 0 and sent
            -- at 0.25, answered at 0.5; 88 asked at 0.75, paced at 1 and
            -- sent at 1.25, answered at 1.5; 4108 asked at 1.75, unsent
            expect (map (map (ML.sentMonotonic . askedTime) . roundReads) rs) [[0.25, 1.25, 1.75]]
            expect
              [sampleResult <$> roundSample r (Address a) | r <- rs, a <- [88, 4108]]
              [Just (Left (ReadFailed (Ended NoAnswer))), Nothing]
    ),
    ( "a request left unsent ends the session as a loss does",
      let (_, c) = roundsAgainst [] [Left (Unsent ConnectionClosed)] (Just (FakeSession 0)) [[register 74, register 88]]
       in do
            expect
              (seenOf c)
              [ SawRead (Address 74) (Just (FakeSession 0)) (Just (Left (ReadFailed (Unsent ConnectionClosed)))),
                SawDropped ConnectionClosed,
                SawRead (Address 88) Nothing Nothing
              ]
            expect (requestsOf c) [ReadOn (FakeSession 0) (Address 74), Closing (FakeSession 0)]
    ),
    ( "the round after a loss opens a session anew, reports it, and reads on it",
      let (rs, c) = roundsAgainst [] [Left (Ended NoAnswer), Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100], [register 1100]]
       in do
            expect
              (seenOf c)
              [ SawRead (Address 1100) (Just (FakeSession 0)) (Just (Left (ReadFailed (Ended NoAnswer)))),
                SawDropped NoAnswer,
                SawOpened (FakeSession 1),
                SawRead (Address 1100) (Just (FakeSession 1)) (Just (Right (B.pack [0, 1])))
              ]
            expect (requestsOf c) [ReadOn (FakeSession 0) (Address 1100), Closing (FakeSession 0), Opening, ReadOn (FakeSession 1) (Address 1100)]
            expect (map roundSession rs) [Nothing, Just (FakeSession 1)]
    ),
    ( "a held session idle past its limit is closed before it is asked anything, and the round reads on a new one",
      let (rs, c) = roundsIdle [FakeSession 0] [] [Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100]]
       in do
            expect
              (seenOf c)
              [ SawRetired (FakeSession 0) 11,
                SawOpened (FakeSession 1),
                SawRead (Address 1100) (Just (FakeSession 1)) (Just (Right (B.pack [0, 1])))
              ]
            expect (requestsOf c) [Closing (FakeSession 0), Opening, ReadOn (FakeSession 1) (Address 1100)]
            expect (map roundSession rs) [Just (FakeSession 1)]
    ),
    ( "a session that does not open asks nothing, and the next round tries again",
      let (rs, c) = roundsAgainst [Left refusedConnect] [Right (B.pack [0, 0, 0xbf, 0])] Nothing [[register 74, register 88], [register 74]]
       in do
            expect
              (seenOf c)
              [ SawNotOpened refusedConnect,
                SawRead (Address 74) Nothing Nothing,
                SawRead (Address 88) Nothing Nothing,
                SawOpened (FakeSession 1),
                SawRead (Address 74) (Just (FakeSession 1)) (Just (Right (B.pack [0, 0, 0xbf, 0])))
              ]
            expect (requestsOf c) [Opening, Opening, ReadOn (FakeSession 1) (Address 74)]
            expect (map roundSession rs) [Nothing, Just (FakeSession 1)]
    ),
    ( "a round reads what every need names, each register once, in the order of first mention",
      let ignore = const (pure ())
       in expect
            (map registerAddress (needed [need [register 74, register 88] ignore, need [register 4108, register 74] ignore, need [register 88, register 1100] ignore]))
            (map Address [74, 88, 4108, 1100])
    ),
    ( "a need is due in every so many rounds, the first included, and one below 1 in every round",
      let ignore = const (pure ())
          needs = [need [register 74] ignore, needEvery (Every 3) [register 88] ignore, needEvery (Every 0) [register 4108] ignore]
       in expect
            [map registerAddress (needed (dueAt n needs)) | n <- [0 .. 3]]
            [map Address [74, 88, 4108], map Address [74, 4108], map Address [74, 4108], map Address [74, 88, 4108]]
    )
  ]

-- | The checks of the cadence of rounds, on a fake clock that a read and a
-- sleep advance, and nothing else.
cadenceChecks :: IO [Check]
cadenceChecks = do
  clock <- newIORef (0 :: NominalDiffTime)
  -- the time each read takes, in order
  costs <- newIORef [3, 3, 13, 3, 3, 3 :: NominalDiffTime]
  seen <- newIORef []
  started <- newIORef (0 :: Int)
  let note x = atomicModifyIORef' seen (\xs -> (x : xs, ()))
      advance t = atomicModifyIORef' clock (\c -> (c + t, ()))
      local = zoned "2026-11-10T12:00:00.000+01:00"
      answering r = do
        t <- readIORef clock
        note (Left (registerAddress r, t))
        atomicModifyIORef' costs (\cs -> (drop 1 cs, take 1 cs)) >>= mapM_ advance
        let sample = sampleOf tableView r (Right (B.pack [0, 0, 0, 0]))
        pure (ML.Reply [] (Right (ML.Exchange (FakeSession 1) (ML.SentAt local t) sample Nothing)))
      requests = RoundRequests answering (pure local) (readIORef clock) (\t -> note (Right t) >> advance t)
      -- the fourth round ends the rounds, once it has read
      counted _ = do
        n <- atomicModifyIORef' started (\k -> (k + 1, k + 1))
        when (n >= 4) (throwIO Signalled)
  ended <- try (roundsWith requests (const (pure ())) (Period 10) [need [register 74] counted, needEvery (Every 2) [register 88] (const (pure ()))])
  events <- reverse <$> readIORef seen
  pure
    [ ( "rounds start every period, the first at once, and one that overran its period starts the next at once, without catching up",
        do
          expect (either Just (const Nothing) (ended :: Either Signalled ())) (Just Signalled)
          expect
            events
            [ Right 0,
              Left (Address 74, 0),
              Left (Address 88, 3),
              Right 4,
              Left (Address 74, 10),
              Right 0,
              Left (Address 74, 23),
              Left (Address 88, 26),
              Right 4,
              Left (Address 74, 33)
            ]
      )
    ]

-- | The checks of rounds against a listener on the loopback interface that
-- answers every read with zeros and, as the controller does, closes a
-- connection idle for 0.3 s. The whole runs under a time limit.
idleChecks :: IO [Check]
idleChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let opening limit =
          Client.open defaultPatience defaultPoll {pollInterval = 0, pollIdleLimit = limit} (Host "127.0.0.1") (Port (fromIntegral port)) Client.navigatorUnit
        -- a round that opens the link's session, the pause, and the round
        -- after it, with what the link did in it
        pausing limit pause = do
          seen <- newIORef []
          link <- newLink (sessionRequests (opening limit))
          let once = readRound (roundRequestsOn link) (\e -> atomicModifyIORef' seen (\es -> (e : es, ()))) [register 1100]
          _ <- once
          delayFor pause
          writeIORef seen []
          r <- once
          closeLink link
          (,) r . reverse <$> readIORef seen
        events = map (\e -> case e of ReadDone _ -> "read"; LinkDid (SessionOpened _) -> "opened"; LinkDid (SessionNotOpened _) -> "unopened"; LinkDid (SessionOpeningThrew _) -> "threw"; LinkDid (SessionDropped _) -> "dropped"; LinkDid (SessionRetired _ _) -> "retired")
        answered r = case [sampleResult . snd <$> askedSent a | a <- roundReads r] of
          [Just (Right _)] -> Right ()
          _ -> Left ("expected one read, answered\n      got " <> show r)
    bracket (forkIO (answering lsock)) killThread $ \_ -> do
      (rKept, eKept) <- pausing 0.2 0
      (rLost, eLost) <- pausing 10 0.5
      (rRetired, eRetired) <- pausing 0.2 0.5
      pure
        ( do
            answered rKept
            expect (events eKept) ["read"],
          do
            expect (map (fmap (sampleResult . snd) . askedSent) (roundReads rLost)) [Just (Left (ReadFailed (Ended ConnectionClosed)))]
            expect (events eLost) ["read", "dropped"],
          do
            answered rRetired
            expect (events eRetired) ["retired", "opened", "read"]
        )
  pure
    [ ( "a session asked within its idle limit is kept",
        maybe timedOut (\(k, _, _) -> k) results
      ),
      ( "a held session past the time the listener closes it loses the round's read, where its limit is longer",
        maybe timedOut (\(_, l, _) -> l) results
      ),
      ( "a held session idle past its limit is retired, and the round reads on a new one",
        maybe timedOut (\(_, _, r) -> r) results
      )
    ]
  where
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 4
      pure sock
    answering lsock = forever $ do
      (sock, _) <- N.accept lsock
      forkIO (serve sock `finally` N.close sock)
    serve sock =
      timeout 300000 (recvExactly sock 12) >>= \case
        Just req | B.length req == 12 -> do
          let q = fromIntegral (B.index req 10) * 256 + fromIntegral (B.index req 11) :: Int
              body = B.pack [B.index req 6, 3, fromIntegral (2 * q)] <> B.replicate (2 * q) 0
          NB.sendAll sock (B.take 4 req <> B.pack [0, fromIntegral (B.length body)] <> body)
          serve sock
        _ -> pure ()
    recvExactly sock n = go B.empty
      where
        go acc
          | B.length acc >= n = pure acc
          | otherwise = do
              chunk <- NB.recv sock (n - B.length acc)
              if B.null chunk then pure acc else go (acc <> chunk)
