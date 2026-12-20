{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  WebProtocol.Session
-- Description :  Checks of a web session against fake backends on the loopback interface
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module WebProtocol.Session
  ( webChecks,
  )
where

import Check (Check, expect, that, timedOut)
import Control.Concurrent (forkIO, killThread, newEmptyMVar, putMVar, takeMVar, threadDelay, throwTo)
import Control.Exception (SomeException, bracket, finally, fromException, try)
import Control.Monad (forever, void, when)
import qualified Data.Aeson.Encoding as E
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.Maybe (fromMaybe, isJust)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import IDM.Modbus.TCP.Internal (Host (..), Port (..))
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Duration (diffInstant, monotonicNow, timeoutAfter)
import IDM.Navigator.Web
import qualified IDM.Navigator.Web.Session as Web
import IDM.Navigator.Web.Session.Internal (askNotifications, askSetting, askStatus)
import qualified Network.Socket as N
import qualified Network.WebSockets as WS
import Support (Signalled (..))
import System.Timeout (timeout)

-- | The checks of a web session against two fake backends on the loopback
-- interface. Both refuse the version read. The first refuses the PIN @bad@
-- and takes any other, answers a notifications overview with a message that
-- is not JSON, and nothing else; the second takes any PIN and reads nothing
-- after it.
webChecks :: IO [Check]
webChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let pace = Web.defaultPace {Web.paceInterval = 0, Web.pacePatience = 2}
        openingPaced p pin = bracket (Web.open p (Host "127.0.0.1") (Port (fromIntegral port)) (Web.Pin pin)) (either (const (pure ())) Web.close)
        opening = openingPaced pace
        unopened e = pure (Left ("the session did not open: " <> show e))
    bracket (forkIO (backend lsock)) killThread $ \_ -> do
      interrupted <- openingPaced pace {Web.paceInterval = 0.3} "0000" $ \case
        Left e -> unopened e
        Right s -> do
          done <- newEmptyMVar
          asker <- forkIO (try (askStatus s) >>= \r -> monotonicNow >>= \t -> putMVar done (r, t))
          -- the request is out, and its answer will not come
          threadDelay 200000
          thrown <- monotonicNow
          throwTo asker Signalled
          (first, returned) <- takeMVar done
          lost <- Web.ended s
          second <- timeout 1000000 (askStatus s)
          pure $ do
            expect (either fromException (const Nothing) first) (Just Signalled)
            that ("the exception went on after " <> show (diffInstant returned thrown)) (diffInstant returned thrown >= 0.3)
            expect lost (Just Web.Abandoned)
            expect second (Just (Left (Web.Unsent Web.Abandoned)))
      garbled <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          r <- askNotifications s
          lost <- Web.ended s
          pure $ do
            expect r (Left (Web.Ended (Web.NotJson (length garbage))))
            expect lost (Just (Web.NotJson (length garbage)))
            expect (either CaptureWeb.failureText (const "answered") r) "a message that is not JSON, 21 bytes"
      refused <- opening "bad" $ \r ->
        pure (expect (either CaptureWeb.openFailureText (const "opened") r) "the PIN was refused: {\"authorized\":false,\"mac\":\"<redacted>\"}")
      unread <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> pure $ do
          expect (Web.sessionSoftware s) (Left (Web.UnreadAnswer (Web.Refused (SettingId (T.pack "4754")))))
          expect
            (E.encodingToLazyByteString (CaptureWeb.software (CaptureWeb.webSoftware (Web.sessionSoftware s))))
            (BL.pack "{\"error\":\"setting 4754 is not accessible at this user level\"}")
      closed <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          Web.close s
          why <- Web.ended s
          r <- timeout 1000000 (askStatus s)
          pure $ do
            expect why (Just Web.Closed)
            expect r (Just (Left (Web.Unsent Web.Closed)))
            expect (fmap (either CaptureWeb.failureText (const "answered")) r) (Just "not sent, the session had ended: closed at this end")
      pure [interrupted, garbled, refused, unread, closed]
  closing <- timeout 30000000 $ bracket listener N.close $ \lsock -> do
    -- a small receive window, so that the client's send buffer fills soon
    N.setSocketOption lsock N.RecvBuffer 4096
    port <- N.socketPort lsock
    let patience = 0.5
        pace = Web.defaultPace {Web.paceInterval = 0, Web.pacePatience = patience}
    bracket (forkIO (deaf lsock)) killThread $ \_ ->
      Web.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Web.Pin "0000") >>= \case
        Left e -> pure (Left ("the session did not open: " <> show e))
        Right s -> do
          filled <- fill s (0 :: Int)
          lost <- Web.ended s
          started <- monotonicNow
          closed <- timeoutAfter (4 * patience) (Web.close s)
          took <- (`diffInstant` started) <$> monotonicNow
          pure $ do
            that ("the requests did not fill the send buffer: " <> show filled) (isJust lost)
            that ("the close took " <> show took) (isJust closed)
  pure $
    zip
      [ "an exception that interrupts a web request ends the session, and goes on a pause later; the next request fails unsent",
        "a web message that is not JSON ends the session, and only its length is kept",
        "a refused PIN keeps the controller's greeting, redacted",
        "a web version read the controller refuses opens a session whose version is unread, refused, as a capture records it",
        "a closed web session ended Closed, and a later request fails unsent with it",
        "a web session closes within its patience where the peer reads nothing"
      ]
      (fromMaybe (repeat timedOut) results <> [fromMaybe timedOut closing])
  where
    garbage = "MAC 00:1A:2B:3C:4D:5E"
    -- a setting id long enough that a few requests fill a send buffer
    long = replicate 50000 '1'
    -- ask until a request is not refused: the one whose send the full
    -- buffer cut
    fill s n
      | n > 10000 = pure (n, Nothing)
      | otherwise =
          askSetting s (SettingId (T.pack long)) >>= \case
            Left (Web.BadAnswer (Web.Refused _)) -> fill s (n + 1)
            other -> pure (n, Just (show other))
    -- Accept one connection, take the PIN, and read nothing after it, but
    -- refuse the version's setting and the long one every 10 ms, an answer
    -- to whatever was asked since.
    deaf lsock = do
      (sock, _) <- N.accept lsock
      void (try (refuseAll sock) :: IO (Either SomeException ())) `finally` N.close sock
    refuseAll sock = do
      conn <- WS.acceptRequest =<< WS.makePendingConnection sock WS.defaultConnectionOptions
      WS.sendTextData conn (BL.pack "{\"authorized\":true}")
      forever $ do
        mapM_ (WS.sendTextData conn . BL.pack . refusal) ["4754", long]
        threadDelay 10000
    refusal i = "{\"setting\":{\"note\":{\"text\":\"setting item [" <> i <> "] is not accessible!\"}}}"
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 1
      pure sock
    backend lsock = forever $ do
      (sock, _) <- N.accept lsock
      forkIO . void $ (try (serve sock) :: IO (Either SomeException ())) `finally` N.close sock
    serve sock = do
      pending <- WS.makePendingConnection sock WS.defaultConnectionOptions
      let refusing = TE.encodeUtf8 (T.pack "auth_code=bad") `B.isInfixOf` WS.requestPath (WS.pendingRequest pending)
      conn <- WS.acceptRequest pending
      if refusing
        then WS.sendTextData conn (BL.pack "{\"authorized\":false,\"mac\":\"00:1A:2B:3C:4D:5E\"}")
        else do
          WS.sendTextData conn (BL.pack "{\"authorized\":true}")
          _ <- WS.receiveDataMessage conn
          WS.sendTextData conn (BL.pack "{\"setting\":{\"note\":{\"text\":\"setting item [4754] is not accessible!\"}}}")
          forever $ do
            m <- WS.receiveData conn
            when (T.pack "\"notification\"" `T.isInfixOf` m) (WS.sendTextData conn (BL.pack garbage))
      forever (WS.receiveDataMessage conn)
