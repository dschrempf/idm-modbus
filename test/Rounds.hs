{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Rounds
-- Description :  Checks of rounds, against the fake controller, on a fake clock and against a listener
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Rounds (roundsChecks) where

import Check (Check, expect, timedOut)
import Control.Concurrent (forkIO, killThread)
import Control.Exception (bracket, finally, throwIO, try)
import Control.Monad (forever, unless, when)
import qualified Data.ByteString as B
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime)
import FakeController (FakeSession (..), RoundRequest (..), Seen (..), besideAlarms, isAlarmCode, requestedBesideAlarms, requestsOf, roundsAgainst, roundsAlarmed, roundsIdle, seenOf)
import IDM.Modbus.TCP.Internal (Address (..), BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..), Host (..), Port (..), defaultPatience, quantityCount)
import IDM.Navigator.Client (Poll (..), ReadFailure (..), Sample (..), defaultPoll, sampleOf)
import qualified IDM.Navigator.Client as Client
import IDM.Navigator.Duration (delayFor)
import IDM.Navigator.Link (LinkEventOn (..), closeLink, newLink)
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Link.Internal (sessionRequests)
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB
import Support (Signalled (..), refusedConnect, register, tableView, zoned)
import System.Timeout (timeout)

-- | The checks of rounds, against the fake controller, on a fake clock and
-- against a listener.
roundsChecks :: IO [Check]
roundsChecks = do
  cadences <- cadenceChecks
  idles <- idleChecks
  handed <- handedChecks
  pure (roundChecks <> outageChecks <> handed <> cadences <> idles)

-- | The checks of rounds against the fake controller.
roundChecks :: [Check]
roundChecks =
  [ ( "a loss in mid-round closes the session and asks nothing more",
      let (rs, c) = roundsAgainst [] [Right (B.pack [0, 0, 0xbf, 0]), Left (Ended NoAnswer)] (Just (FakeSession 0)) [[register 74, register 88, register 4108]]
          s0 = Just (FakeSession 0)
       in do
            expect
              (besideAlarms (seenOf c))
              [ SawRead (Address 74) s0 (Just (Right (B.pack [0, 0, 0xbf, 0]))),
                SawRead (Address 88) s0 (Just (Left (ReadFailed (Ended NoAnswer)))),
                SawDropped NoAnswer,
                SawRead (Address 4108) Nothing Nothing
              ]
            expect (requestedBesideAlarms c) [ReadOn (FakeSession 0) (Address 74), ReadOn (FakeSession 0) (Address 88), Closing (FakeSession 0)]
            expect (map roundSession rs) [Nothing]
            -- one clock, a quarter on at every look: the five alarm codes
            -- take half a second each, asked and sent; 74 asked at 2.5 and
            -- sent at 2.75; 88 asked at 3 and sent at 3.25; 4108 asked at
            -- 3.5, unsent
            expect (map (map (ML.sentMonotonic . askedTime) . roundReads . restrict [register 74, register 88, register 4108]) rs) [map Instant [2.75, 3.25, 3.5]]
            expect
              [sampleResult <$> roundSample r (Address a) | r <- rs, a <- [88, 4108]]
              [Just (Left (ReadFailed (Ended NoAnswer))), Nothing]
    ),
    ( "a request left unsent ends the session as a loss does",
      let (_, c) = roundsAgainst [] [Left (Unsent ConnectionClosed)] (Just (FakeSession 0)) [[register 74, register 88]]
       in do
            expect
              (besideAlarms (seenOf c))
              [ SawRead (Address 74) (Just (FakeSession 0)) (Just (Left (ReadFailed (Unsent ConnectionClosed)))),
                SawDropped ConnectionClosed,
                SawRead (Address 88) Nothing Nothing
              ]
            expect (requestedBesideAlarms c) [ReadOn (FakeSession 0) (Address 74), Closing (FakeSession 0)]
    ),
    ( "the round after a loss opens a session anew, reports it, and reads on it",
      let (rs, c) = roundsAgainst [] [Left (Ended NoAnswer), Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100], [register 1100]]
       in do
            expect
              (besideAlarms (seenOf c))
              [ SawRead (Address 1100) (Just (FakeSession 0)) (Just (Left (ReadFailed (Ended NoAnswer)))),
                SawDropped NoAnswer,
                SawOpened (FakeSession 1),
                SawRead (Address 1100) (Just (FakeSession 1)) (Just (Right (B.pack [0, 1])))
              ]
            expect (requestedBesideAlarms c) [ReadOn (FakeSession 0) (Address 1100), Closing (FakeSession 0), Opening, ReadOn (FakeSession 1) (Address 1100)]
            expect (map roundSession rs) [Nothing, Just (FakeSession 1)]
    ),
    ( "a held session idle past its limit is closed before it is asked anything, and the round reads on a new one",
      let (rs, c) = roundsIdle [FakeSession 0] [] [Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100]]
       in do
            expect
              (besideAlarms (seenOf c))
              [ SawRetired (FakeSession 0) 11,
                SawOpened (FakeSession 1),
                SawRead (Address 1100) (Just (FakeSession 1)) (Just (Right (B.pack [0, 1])))
              ]
            expect (requestedBesideAlarms c) [Closing (FakeSession 0), Opening, ReadOn (FakeSession 1) (Address 1100)]
            expect (map roundSession rs) [Just (FakeSession 1)]
    ),
    ( "a session that does not open asks nothing, and the next round tries again",
      let (rs, c) = roundsAgainst [Left refusedConnect] [Right (B.pack [0, 0, 0xbf, 0])] Nothing [[register 74, register 88], [register 74]]
       in do
            expect
              (besideAlarms (seenOf c))
              [ SawNotOpened refusedConnect,
                SawRead (Address 74) Nothing Nothing,
                SawRead (Address 88) Nothing Nothing,
                SawOpened (FakeSession 1),
                SawRead (Address 74) (Just (FakeSession 1)) (Just (Right (B.pack [0, 0, 0xbf, 0])))
              ]
            expect (requestedBesideAlarms c) [Opening, Opening, ReadOn (FakeSession 1) (Address 74)]
            expect (map roundSession rs) [Nothing, Just (FakeSession 1)]
    ),
    ( "a round reads what every need names, each register once, in the order of first mention",
      let ignore = const (pure ())
       in expect
            (map registerAddress (needed [need [register 74, register 88] ignore, need [register 4108, register 74] ignore, need [register 88, register 1100] ignore]))
            (map Address [74, 88, 4108, 1100])
    ),
    ( "a need is due in every so many rounds, the first included",
      let ignore = const (pure ())
          needs = [need [register 74] ignore, needEvery (every @3) [register 88] ignore, needEvery (every @2) [register 4108] ignore]
       in expect
            [map registerAddress (needed (dueAt n needs)) | n <- [0 .. 4]]
            [map Address [74, 88, 4108], map Address [74], map Address [74, 4108], map Address [74, 88], map Address [74, 4108]]
    ),
    ( "a need is due in every round at least: everyRounds takes 1 and more, and refuses 0 and less",
      do
        expect (everyRounds 1) (Just (every @1))
        expect (everyRounds 6) (Just (every @6))
        expect (everyRounds 0) Nothing
        expect (everyRounds (-1)) Nothing
    )
  ]

-- | The checks of a round's mark, against the fake controller.
outageChecks :: [Check]
outageChecks =
  [ ( "a round reads the alarm codes 1950 to 1958 first, each once where it names one, and is marked NoOutage where all read and none 20101",
      let (rs, c) = roundsAgainst [] [Right (B.pack [0, 0, 0xbf, 0])] (Just s0) [[register 1952, register 74]]
       in do
            expect [a | ReadOn _ (Address a) <- requestsOf c] [1950, 1952, 1954, 1956, 1958, 74]
            expect (map roundMark rs) [NoOutage]
    ),
    ( "an alarm code that reads 20101 marks the round InOutage, beside a failed one too, and its values are kept",
      let (rs, _) = roundsAlarmed [zero, lost20101, zero, zero, zero, Left busy, lost20101] [] [Right (B.pack [0, 0, 0xbf, 0]), Right (B.pack [0, 0, 0xbf, 0])] (Just s0) [[register 74], [register 74]]
       in do
            expect (map roundMark rs) [InOutage, InOutage]
            expect (map (fmap sampleResult . (`roundSample` Address 74)) rs) (replicate 2 (Just (Right (answered 74 [0, 0, 0xbf, 0]))))
    ),
    ( "a round is marked OutageUnknown where an alarm code failed on a standing session, where the session was lost in them, and where none opened",
      let (failed, _) = roundsAlarmed [zero, Left busy] [] [Right (B.pack [0, 1])] (Just s0) [[register 1100]]
          (lost, cLost) = roundsAlarmed [Left (Ended NoAnswer)] [] [] (Just s0) [[register 1100]]
          (unopened, _) = roundsAgainst [Left refusedConnect] [] Nothing [[register 1100]]
       in do
            expect (map (\r -> (roundMark r, roundSession r)) failed) [(OutageUnknown, Just s0)]
            expect (map (\r -> (roundMark r, roundSession r)) lost) [(OutageUnknown, Nothing)]
            expect [a | ReadOn _ (Address a) <- requestsOf cLost] [1950]
            expect (map (\r -> (roundMark r, roundSession r)) unopened) [(OutageUnknown, Nothing)]
    )
  ]
  where
    s0 = FakeSession 0
    zero = Right (B.pack [0, 0])
    lost20101 = Right (B.pack [0x4e, 0x85])
    busy = BadAnswer (DeviceException ServerDeviceFailure)
    answered a bytes = case sampleResult (sampleOf tableView (register a) (Right (B.pack bytes))) of
      Right x -> x
      Left e -> error (show e)

-- | The checks of what a round hands a need: the reads it named and the
-- round's mark.
handedChecks :: IO [Check]
handedChecks = do
  let (rs, _) = roundsAlarmed [Right (B.pack [0x4e, 0x85])] [] [Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100]]
  handed <- newIORef []
  let keep r = atomicModifyIORef' handed (\hs -> (r : hs, ()))
  mapM_ (\r -> mapM_ (handOver r) [need [register 1100] keep, need [register 1950] keep]) rs
  got <- reverse <$> readIORef handed
  pure
    [ ( "a need is handed the round's mark, and the reads of the alarm codes only where it names them",
        expect
          [(map (registerAddress . askedKey) (roundReads r), roundMark r) | r <- got]
          [([Address 1100], InOutage), ([Address 1950], InOutage)]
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
      stamp = zoned "2026-11-10T12:00:00.000+01:00"
      -- an alarm code's read takes no time, and is left out of the events
      answering r = do
        t <- readIORef clock
        unless (isAlarmCode (registerAddress r)) $ do
          note (Left (registerAddress r, t))
          atomicModifyIORef' costs (\cs -> (drop 1 cs, take 1 cs)) >>= mapM_ advance
        let sample = sampleOf tableView r (Right (B.replicate (2 * fromIntegral (quantityCount (registerWidth (registerDatatype r)))) 0))
        pure (ML.Reply [] (Right (ML.Exchange (FakeSession 1) (ML.SentAt stamp (Instant t)) sample Nothing)))
      requests = RoundRequests answering Clocks {monotonic = Instant <$> readIORef clock, sleep = \t -> note (Right t) >> advance t, local = pure stamp}
      -- the fourth round ends the rounds, once it has read
      counted _ = do
        n <- atomicModifyIORef' started (\k -> (k + 1, k + 1))
        when (n >= 4) (throwIO Signalled)
  ended <- try (roundsWith requests (const (pure ())) (period (positiveSecondsOf @10)) [need [register 74] counted, needEvery (every @2) [register 88] (const (pure ()))])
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
        -- the alarm codes, then 1100
        answered r = case [sampleResult . snd <$> askedSent a | a <- roundReads r] of
          rs | length rs == 6, all (maybe False (either (const False) (const True))) rs -> Right ()
          _ -> Left ("expected six reads, answered\n      got " <> show r)
    bracket (forkIO (answering lsock)) killThread $ \_ -> do
      (rKept, eKept) <- pausing 0.2 0
      (rLost, eLost) <- pausing 10 0.5
      (rRetired, eRetired) <- pausing 0.2 0.5
      pure
        ( do
            answered rKept
            expect (events eKept) (replicate 6 "read"),
          do
            expect (map (fmap (sampleResult . snd) . askedSent) (roundReads rLost)) (Just (Left (ReadFailed (Ended ConnectionClosed))) : replicate 5 Nothing)
            expect (events eLost) (["read", "dropped"] <> replicate 5 "read"),
          do
            answered rRetired
            expect (events eRetired) (["retired", "opened"] <> replicate 6 "read")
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
