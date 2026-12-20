{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Modbus
-- Description :  Checks of the framing, of the pause after a request, and of a connection against listeners on the loopback interface
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Modbus (modbusChecks) where

import Check (Check, expect, that, timedOut)
import Control.Concurrent (forkIO, killThread, newEmptyMVar, putMVar, takeMVar, threadDelay, throwTo)
import Control.Exception (IOException, SomeException, bracket, fromException, throwIO, try)
import Control.Monad (void, when)
import qualified Data.ByteString as B
import Data.IORef (newIORef, readIORef, writeIORef)
import GHC.Conc (BlockReason (..), ThreadStatus (..), threadStatus)
import IDM.Modbus.TCP.Internal (Address (..), BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..), FunctionCode (..), Host (..), Patience (..), Port (..), ReadRequest (..), Registers (..), TransactionId (..), UnitId (..), Write (..), connect, disconnect, exceptionByte, exceptionCode, openFirst, parseResponse, parseWriteResponse, quantity, quantityCount, readRegisters, registerPair, singleRegister)
import qualified IDM.Modbus.TCP.Internal as TCP
import IDM.Navigator.Client (Poll (..), defaultPoll)
import qualified IDM.Navigator.Client as Client
import IDM.Navigator.Duration (Clocks (..), diffInstant, monotonicNow, pausedAfter)
import IDM.Navigator.Link (LinkRequestsOn (..), Sessions (..))
import IDM.Navigator.Link.Internal (sessionRequests)
import IDM.Navigator.Software
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB
import Support (Signalled (..), fakeWaitClocks, versionEnded)
import System.Timeout (timeout)

-- | The checks of the framing and of a connection.
modbusChecks :: IO [Check]
modbusChecks = do
  pauses <- pauseChecks
  connections <- connectionChecks
  addresses <- addressChecks
  pure (frameChecks <> pauses <> connections <> addresses)

-- | The checks of a frame, which need no connection.
frameChecks :: [Check]
frameChecks =
  [ ( "an answer is read only as the answer to its own request",
      -- transaction 7, unit 1, two bytes from function code 3
      let frame = B.pack [0, 7, 0, 0, 0, 5, 1, 3, 2, 0x12, 0x34]
       in do
            expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Right (B.pack [0x12, 0x34]))
            expect (parseResponse (TransactionId 8) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (Ended (UnexpectedTransaction (TransactionId 7))))
    ),
    ( "an exception code round-trips through its number",
      mapM_ (\n -> expect (exceptionByte (exceptionCode n)) n) [minBound .. maxBound]
    ),
    ( "an address is a number from 0 to 65535",
      expect (map TCP.addressOf [-1, 0, 65535, 65536]) [Nothing, Just (Address 0), Just (Address 65535), Nothing]
    ),
    ( "a refusal is the device's, and leaves the connection open",
      expect
        (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 3, 1, 0x83, 2]))
        (Left (BadAnswer (DeviceException IllegalDataAddress)))
    ),
    ( "a frame whose length field disagrees with its length ends the connection",
      mapM_
        (\frame -> expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (Ended (Malformed frame))))
        [ B.pack [0, 7, 0, 0, 0, 1, 1, 3],
          B.pack [0, 7, 0, 0, 0, 5, 1, 3, 2, 0x12],
          B.pack [0, 7, 0, 0]
        ]
    ),
    ( "a refusal of another function is no refusal of this request, and leaves the connection open",
      -- 0x84 refuses function code 4, not the 3 that was sent
      do
        expect
          (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 3, 1, 0x84, 2]))
          (Left (BadAnswer (UnexpectedFunctionCode 0x84)))
        expect
          (parseWriteResponse (TransactionId 7) (UnitId 1) (Write (Address 74) (Two 0 0x4040)) (B.pack [0, 7, 0, 0, 0, 3, 1, 0x86, 2]))
          (Left (BadAnswer (UnexpectedFunctionCode 0x86)))
    ),
    ( "an answer from another unit is refused, and leaves the connection open",
      do
        expect
          (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 5, 2, 3, 2, 0x12, 0x34]))
          (Left (BadAnswer (UnexpectedUnit (UnitId 2))))
        expect
          (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 3, 0, 0x83, 2]))
          (Left (BadAnswer (UnexpectedUnit (UnitId 0))))
        expect
          (parseWriteResponse (TransactionId 7) (UnitId 1) (Write (Address 1710) (One 1)) (B.pack [0, 7, 0, 0, 0, 6, 2, 6, 0x06, 0xAE, 0, 1]))
          (Left (BadAnswer (UnexpectedUnit (UnitId 2))))
    ),
    ( "a read answered with another number of registers than asked is refused, and leaves the connection open",
      let frame = B.pack [0, 7, 0, 0, 0, 7, 1, 3, 4, 0x12, 0x34, 0x56, 0x78]
       in do
            expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (BadAnswer (UnexpectedCount 4)))
            expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters registerPair frame) (Right (B.pack [0x12, 0x34, 0x56, 0x78]))
    ),
    ( "a frame of another protocol, or a read whose byte count disagrees with its length, ends the connection",
      do
        mapM_
          (\frame -> expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (Ended (Malformed frame))))
          [ B.pack [0, 7, 0, 1, 0, 5, 1, 3, 2, 0x12, 0x34],
            B.pack [0, 7, 0, 0, 0, 5, 1, 3, 4, 0x12, 0x34],
            B.pack [0, 7, 0, 0, 0, 7, 1, 3, 2, 0x12, 0x34, 0x56, 0x78],
            B.pack [0, 7, 0, 0, 0, 3, 1, 3, 2]
          ]
        expect
          (parseWriteResponse (TransactionId 7) (UnitId 1) (Write (Address 1710) (One 1)) (B.pack [0, 7, 0x80, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 1]))
          (Left (Ended (Malformed (B.pack [0, 7, 0x80, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 1]))))
    ),
    ( "a write of one register is acknowledged by its echo, and only by it",
      let w = Write (Address 1710) (One 1)
       in do
            expect (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 1])) (Right ())
            expect
              (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 0]))
              (Left (BadAnswer (UnexpectedEcho (B.pack [0x06, 0xAE, 0, 0]))))
            expect
              (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 3, 1, 0x86, 2]))
              (Left (BadAnswer (DeviceException IllegalDataAddress)))
    ),
    ( "a write of several registers is acknowledged by its address and quantity",
      let w = Write (Address 74) (Two 0 0x4040)
       in do
            expect (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 16, 0, 74, 0, 2])) (Right ())
            expect
              (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 16, 0, 74, 0, 1]))
              (Left (BadAnswer (UnexpectedEcho (B.pack [0, 74, 0, 1]))))
    ),
    ( "a read asks for 1 to 125 registers, as Modbus allows",
      do
        expect (quantity 0) Nothing
        expect (fmap quantityCount (quantity 1)) (Just 1)
        expect (fmap quantityCount (quantity 125)) (Just 125)
        expect (quantity 126) Nothing
    )
  ]

-- | The checks of the pause a connection of either channel waits after a
-- request, 'pausedAfter', by fake clocks and a sleep the check lets end,
-- rather than by time. The whole runs under a time limit.
pauseChecks :: IO [Check]
pauseChecks = do
  results <- timeout 10000000 $ do
    (clocks, slept) <- fakeWaitClocks
    answered <- try (pausedAfter (sleep clocks) 0.15 (pure 'a'))
    failed <- try (pausedAfter (sleep clocks) 0.15 (throwIO Signalled))
    pauses <- slept
    -- a sleep that waits for the gate, and an exception thrown into it
    entered <- newEmptyMVar
    gate <- newEmptyMVar
    ended <- newIORef False
    let held d = putMVar entered d >> takeMVar gate >> writeIORef ended True
    done <- newEmptyMVar
    sleeper <- forkIO (try (pausedAfter held 0.15 (pure ())) >>= putMVar done)
    pause <- takeMVar entered
    thrown <- newEmptyMVar
    thrower <- forkIO (throwTo sleeper Signalled >> readIORef ended >>= putMVar thrown)
    blockedInThrow thrower
    putMVar gate ()
    endedFirst <- takeMVar thrown
    heldOut <- takeMVar done
    pure
      ( do
          expect (answered :: Either Signalled Char) (Right 'a')
          expect (failed :: Either Signalled ()) (Left Signalled)
          expect pauses [0.15, 0.15],
        do
          expect pause 0.15
          that "the exception cut the pause short" endedFirst
          expect heldOut (Left Signalled)
      )
  pure
    [ ( "a request's pause follows its answer, and an exception that interrupts it, which goes on after the pause",
        maybe timedOut fst results
      ),
      ( "an exception thrown into a request's pause waits for its end, and its thrower with it",
        maybe timedOut snd results
      )
    ]
  where
    -- wait until the thread waits in its throw, or has given up on it
    blockedInThrow t =
      threadStatus t >>= \case
        ThreadBlocked BlockedOnException -> pure ()
        ThreadFinished -> pure ()
        ThreadDied -> pure ()
        _ -> threadDelay 1000 >> blockedInThrow t

-- | The checks of a connection against a listener on the loopback interface
-- that accepts and never answers. The whole runs under a time limit, so a
-- defect fails the checks rather than hanging the suite.
connectionChecks :: IO [Check]
connectionChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let openPaced p pause = connect (Patience p) pause (Host "127.0.0.1") (Port (fromIntegral port)) (UnitId 1)
        open p = openPaced p 0
        timed act = do
          t0 <- monotonicNow
          r <- act
          t1 <- monotonicNow
          pure (r, diffInstant t1 t0)
        ask conn = readRegisters conn ReadHoldingRegisters (ReadRequest (Address 1100) singleRegister)
    -- the exception goes on only after the pause, so whatever the thread
    -- does next, as opening a connection, comes a pause after it
    interrupted <- serving lsock $ \(request, rest) -> bracket (openPaced 10 0.3) disconnect $ \conn -> do
      done <- newEmptyMVar
      reader <- forkIO (try (ask conn) >>= \r -> monotonicNow >>= \t -> putMVar done (r, t))
      sent <- takeMVar request
      thrown <- monotonicNow
      throwTo reader Signalled
      (first, returned) <- takeMVar done
      (second, secondTook) <- timed (ask conn)
      after <- takeMVar rest
      pure $ do
        expect (B.length sent) 12
        expect (either fromException (const Nothing) first) (Just Signalled)
        that ("the exception went on after " <> show (diffInstant returned thrown)) (diffInstant returned thrown >= 0.3)
        expect second (Left (Unsent Abandoned))
        that ("the unsent request returned after " <> show secondTook) (secondTook < 0.3)
        expect after B.empty
    unanswered <- serving lsock $ \(_, rest) -> do
      conn <- open 0.2
      first <- ask conn
      second <- ask conn
      disconnect conn
      why <- TCP.endedWith conn
      _ <- takeMVar rest
      pure $ do
        expect first (Left (Ended NoAnswer))
        expect second (Left (Unsent NoAnswer))
        expect why (Just NoAnswer)
    closed <- serving lsock $ \(request, rest) -> do
      conn <- open 10
      disconnect conn
      why <- TCP.endedWith conn
      r <- ask conn
      sent <- takeMVar request
      after <- takeMVar rest
      pure $ do
        expect why (Just Closed)
        expect r (Left (Unsent Closed))
        expect (sent, after) (B.empty, B.empty)
    -- the answer to 522 sends the opening into its pause, where the
    -- exception lands and waits for the pause to end
    opening <- answeringFirst lsock $ \(answered, rest) -> do
      done <- newEmptyMVar
      let slow = defaultPoll {pollInterval = 0.5}
      opener <- forkIO (try (Client.open (Patience 10) slow (Host "127.0.0.1") (Port (fromIntegral port)) Client.navigatorUnit) >>= \r -> monotonicNow >>= \t -> putMVar done (r, t))
      sent <- takeMVar answered
      threadDelay 100000
      throwTo opener Signalled
      (thrown, returned) <- takeMVar done
      remaining <- timeout 2000000 (takeMVar rest)
      mapM_ Client.close (either (const Nothing) (either (const Nothing) Just) thrown)
      pure $ do
        expect (either fromException (const Nothing) thrown) (Just Signalled)
        that ("the opening returned " <> show (diffInstant returned sent) <> " after the answer") (diffInstant returned sent >= 0.5)
        expect remaining (Just B.empty)
    let opened p = openSession (linkSessions (sessionRequests (Client.open (Patience p) defaultPoll (Host "127.0.0.1") (Port (fromIntegral port)) Client.navigatorUnit)))
    ended <- serving lsock $ \(_, rest) -> do
      o <- opened 0.2
      after <- takeMVar rest
      mapM_ Client.close (either (const Nothing) Just o)
      pure $ do
        either (\why -> expect why versionEnded) (const (Left "the session opened")) o
        expect after B.empty
    let unwritable answer =
          answeringEvery lsock answer $ do
            o <- opened 10
            mapM_ Client.close (either (const Nothing) Just o)
            pure $ case Client.writable <$> o of
              Right (Left m) -> Right m
              Right (Right _) -> Left "the session can write"
              Left why -> Left ("the session did not open: " <> show why)
    -- 0x83, the refusal of a read of holding registers, with code 2
    refused <- unwritable (\unit -> [0, 3, unit, 0x83, 2])
    -- four bytes, where one register is two
    miscounted <- unwritable (\unit -> [0, 7, unit, 3, 4, 0, 0, 0, 0])
    let unread = do
          refused >>= \m -> expect m (NotRead (DeviceException IllegalDataAddress))
          miscounted >>= \m -> expect m (NotRead (UnexpectedCount 4))
    paced <- answeringEvery lsock (\unit -> [0, 5, unit, 3, 2, 0, 0]) $ do
      conn <- openPaced 10 0.1
      (first, firstTook) <- timed (ask conn)
      (second, secondTook) <- timed (ask conn)
      disconnect conn
      (unsent, unsentTook) <- timed (ask conn)
      pure $ do
        expect (first, second, unsent) (Right (B.pack [0, 0]), Right (B.pack [0, 0]), Left (Unsent Closed))
        that ("the requests returned after " <> show [firstTook, secondTook]) (all (>= 0.1) [firstTook, secondTook])
        that ("the unsent request returned after " <> show unsentTook) (unsentTook < 0.1)
    endedPaced <- serving lsock $ \(_, rest) -> do
      conn <- openPaced 0.2 0.3
      (r, took) <- timed (ask conn)
      _ <- takeMVar rest
      pure $ do
        expect r (Left (Ended NoAnswer))
        that ("the request returned after " <> show took) (took >= 0.5)
    pure [interrupted, unanswered, opening, ended >> unread, closed, paced, endedPaced]
  pure $
    zip
      [ "an exception that interrupts a request ends the connection Abandoned, and goes on a pause later, so that the next opening comes a pause after it; a later request fails unsent at once",
        "a request that gets no answer in time ends the connection NoAnswer, not Abandoned",
        "an exception during an opening's version read goes on, and closes the connection; one in the pause after the answer goes on only after the pause",
        "a version read that ends the connection is a failed opening, and closes it; one refused, or answered otherwise than as a register, opens a session that cannot write, its version unread as it was answered",
        "a closed connection sends nothing, and a later request fails unsent Closed; one a request ended keeps its reason",
        "a connection waits its pause after each answer before the request returns, and a request it does not send does not wait",
        "a request that ends its connection waits the pause before it returns, so that whatever opens the next connection does so a pause after"
      ]
      (maybe (repeat timedOut) id results)
  where
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 1
      pure sock
    -- Accept one connection and answer nothing: hand over the first 12
    -- bytes, a read request, and then what else arrives until the client
    -- closes.
    serving lsock k = do
      request <- newEmptyMVar
      rest <- newEmptyMVar
      let serve = bracket (fst <$> N.accept lsock) N.close $ \sock -> do
            recvUpTo sock 12 B.empty >>= putMVar request
            recvUpTo sock maxBound B.empty >>= putMVar rest
      bracket (forkIO (void (try serve :: IO (Either SomeException ())))) killThread (const (k (request, rest)))
    -- Accept one connection, answer its first read request with a register
    -- of zeros, and say when, just before the answer went out; then hand
    -- over what else arrives until the client closes.
    answeringFirst lsock k = do
      answered <- newEmptyMVar
      rest <- newEmptyMVar
      let serve = bracket (fst <$> N.accept lsock) N.close $ \sock -> do
            req <- recvUpTo sock 12 B.empty
            sent <- monotonicNow
            NB.sendAll sock (B.take 4 req <> B.pack [0, 5, B.index req 6, 3, 2, 0, 0])
            putMVar answered sent
            recvUpTo sock maxBound B.empty >>= putMVar rest
      bracket (forkIO (void (try serve :: IO (Either SomeException ())))) killThread (const (k (answered, rest)))
    -- Accept one connection and answer every read request alike, until the
    -- client closes: the transaction and protocol ids, then the bytes given
    -- the unit id, from the length field on.
    answeringEvery lsock answer k = do
      let serve = bracket (fst <$> N.accept lsock) N.close each
          each sock =
            recvUpTo sock 12 B.empty >>= \req -> when (B.length req == 12) $ do
              NB.sendAll sock (B.take 4 req <> B.pack (answer (B.index req 6)))
              each sock
      bracket (forkIO (void (try serve :: IO (Either SomeException ())))) killThread (const k)
    recvUpTo sock n acc
      | B.length acc >= n = pure acc
      | otherwise = do
          chunk <- NB.recv sock (min 4096 (n - B.length acc))
          if B.null chunk then pure acc else recvUpTo sock n (acc <> chunk)

-- | The checks of trying the addresses a host resolves to, against a
-- listener on the loopback interface and a port bound there that refuses.
-- The whole runs under a time limit.
addressChecks :: IO [Check]
addressChecks = do
  results <- timeout 20000000 $ bracket (bound True) N.close $ \listening -> bracket (bound False) N.close $ \refusing -> do
    open <- addressOf <$> N.socketPort listening
    refused <- addressOf <$> N.socketPort refusing
    reached <- try (bracket (openFirst "test" [refused, open]) N.close N.getPeerName)
    none <- try (openFirst "test" [refused, refused] >>= N.close)
    unresolved <- try (openFirst "test" [] >>= N.close)
    pure
      ( either (\e -> Left ("no address connected: " <> show e)) (\a -> expect a (N.addrAddress open)) (reached :: Either IOException N.SockAddr),
        do
          either (const (Right ())) (const (Left "it connected where every address refuses")) (none :: Either IOException ())
          either (const (Right ())) (const (Left "it connected where there is no address")) (unresolved :: Either IOException ())
      )
  pure
    [ ( "a connection tries the next address where one refuses",
        maybe timedOut fst results
      ),
      ( "a connection fails where every address refuses, or there is none",
        maybe timedOut snd results
      )
    ]
  where
    loopback = N.tupleToHostAddress (127, 0, 0, 1)
    bound listening = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 loopback)
      when listening (N.listen sock 1)
      pure sock
    addressOf port = N.defaultHints {N.addrFamily = N.AF_INET, N.addrSocketType = N.Stream, N.addrAddress = N.SockAddrInet port loopback}
