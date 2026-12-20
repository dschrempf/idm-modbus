{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Web.Backend
-- Description :  Checks of a web session against a fake web backend on the loopback interface
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Web.Backend
  ( backendChecks,
  )
where

import Check (Check, expect, that, timedOut)
import Control.Concurrent (forkIO, killThread)
import Control.Exception (SomeException, bracket, finally, try)
import Control.Monad (forever, replicateM, void)
import qualified Data.Aeson as A
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Maybe (fromMaybe)
import IDM.Modbus.TCP (Host (..), Port (..))
import IDM.Navigator.Web
import IDM.Navigator.Web.Link
import qualified IDM.Navigator.Web.Link as WL
import IDM.Navigator.Web.Session (Ending (..), Failure (..), OpenFailure (..))
import qualified IDM.Navigator.Web.Session as Session
import qualified IDM.Navigator.Web.Session.Internal as Session.Internal
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB
import qualified Network.WebSockets as WS
import Support (json)
import System.Timeout (timeout)
import Web.Fake

-- | What a fake web backend on the loopback interface does with a
-- connection.
data Answer
  = -- | reads the upgrade and answers it with the status line given, then
    -- closes
    Unavailable String
  | -- | reads the upgrade and closes without an answer
    Silent
  | -- | takes the PIN, refuses the version read, and answers every request
    -- after it with a status at customer level
    Serving
  | -- | as 'Serving', but answers the first request after the version read
    -- with a close frame of the reason given
    Closing String
  | -- | as 'Serving', but pushes a message no query reads as its reply
    -- before each answer and another after it
    Pushing

-- | Accept connections, each answered as the script's next 'Answer' says,
-- 'Serving' once the script is done.
fakeBackend :: IORef [Answer] -> N.Socket -> IO ()
fakeBackend script lsock = forever $ do
  (sock, _) <- N.accept lsock
  a <- atomicModifyIORef' script (\case [] -> ([], Serving); x : xs -> (xs, x))
  forkIO . void $ (try (answering a sock) :: IO (Either SomeException ())) `finally` N.close sock
  where
    answering a sock = case a of
      Unavailable line -> do
        _ <- NB.recv sock 4096
        NB.sendAll sock (BC.pack ("HTTP/1.1 " <> line <> "\r\nContent-Length: 0\r\n\r\n"))
      Silent -> void (NB.recv sock 4096)
      Serving -> do
        conn <- accepted sock
        forever (WS.receiveDataMessage conn >> WS.sendTextData conn (A.encode (statusMessage Customer)))
      Closing why -> do
        conn <- accepted sock
        _ <- WS.receiveDataMessage conn
        WS.sendCloseCode conn 1011 (BL.pack why)
        forever (WS.receiveDataMessage conn)
      Pushing -> do
        conn <- accepted sock
        forever (WS.receiveDataMessage conn >> mapM_ (WS.sendTextData conn . A.encode) [pushed "before", statusMessage Customer, pushed "after"])
    accepted sock = do
      conn <- WS.acceptRequest =<< WS.makePendingConnection sock WS.defaultConnectionOptions
      WS.sendTextData conn (BL.pack "{\"authorized\":true}")
      _ <- WS.receiveDataMessage conn
      WS.sendTextData conn (BL.pack "{\"setting\":{\"note\":{\"text\":\"setting item [4754] is not accessible!\"}}}")
      pure conn

-- | The checks of a web link on sessions to a fake backend on the loopback
-- interface, which answers each connection as a script says.
backendChecks :: IO [Check]
backendChecks = do
  results <- againstBackend [Unavailable ("503 Service Unavailable " <> mac), Silent, Closing (myIdm <> " " <> mac)] $ \opening ->
    WL.withLink opening $ \link -> do
      asked <- try (replicateM 4 (WL.askStatus link))
      pure $ case asked of
        Left (e :: SomeException) -> let threw = Left ("a request threw: " <> show e) in [threw, threw]
        Right replies -> [handshakes replies, closed replies]
  pushes <- againstBackend [Pushing] $ \opening ->
    bracket opening (either (const (pure ())) Session.close) $
      either (pure . Left . ("no session: " <>) . show) (fmap pushedAround . replicateM 2 . flip Session.Internal.askTimed StatusOverview)
  pure $
    zip
      [ "a web link fails to open where the handshake is answered 503 or not at all, throws nothing, and opens on the next request",
        "a web session lost to a close frame says why redacted, as does a handshake's status line, and the web link opens another",
        "a query's reply is the first message that replies to it, and a message pushed after it arrives before the next query's"
      ]
      (fromMaybe (repeat timedOut) results <> [fromMaybe timedOut pushes])
  where
    mac = "00:1A:2B:3C:4D:5E"
    myIdm = "m12345@abcdef"
    handshakes replies = case replies of
      [unavailable, silent, opened, _] -> do
        expect (replyBefore unavailable) [SessionNotOpened (OpeningEnded (Lost "the handshake was answered 503 Service Unavailable <redacted>: Wrong response status or message."))]
        expect (either Just (const Nothing) (replyResult unavailable)) (Just NoSession)
        expect (replyBefore silent) [SessionNotOpened (OpeningEnded (Lost "Network.WebSockets.Client.newClientConnection: no handshake response from server"))]
        expect (either Just (const Nothing) (replyResult silent)) (Just NoSession)
        that ("the third request opened no session: " <> show (replyBefore opened)) (isOpened (replyBefore opened))
      _ -> Left ("not four replies: " <> show (length replies))
    closed replies = case replies of
      [_, _, closing, served] -> do
        let why = Lost "CloseRequest 1011 \"<redacted> <redacted>\""
        expect [(exchangeResult x, exchangeEnded x) | Right x <- [replyResult closing]] [(Left (Ended why), Just why)]
        that ("the fourth request opened no session: " <> show (replyBefore served)) (isOpened (replyBefore served))
        expect [statusUserLevel <$> exchangeResult x | Right x <- [replyResult served]] [Right Customer]
      _ -> Left ("not four replies: " <> show (length replies))
    isOpened before = case before of
      [SessionOpened _] -> True
      _ -> False
    pushedAround asked = case asked of
      [Right first, Right second] -> do
        expect (Session.timedMessages first) [pushed "before", statusMessage Customer]
        expect (Session.timedMessages second) [pushed "after", pushed "before", statusMessage Customer]
      _ -> Left ("not two replies: " <> show (map (fmap Session.timedMessages) asked))

-- | A message a fake backend pushes, which no query reads as its reply.
pushed :: String -> A.Value
pushed tag = json ("{\"pushed\":\"" <> tag <> "\"}")

-- | Run the action given against a fake backend on the loopback interface
-- that answers each connection as the script says, handing it an opening of
-- a session; 'Nothing' where it did not finish within 20 s.
againstBackend :: [Answer] -> (IO (Either OpenFailure Session.Session) -> IO a) -> IO (Maybe a)
againstBackend answers action = do
  script <- newIORef answers
  timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let pace = Session.defaultPace {Session.paceInterval = 0, Session.pacePatience = 2}
    bracket (forkIO (fakeBackend script lsock)) killThread $ \_ ->
      action (Session.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Session.Pin "0000"))
  where
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 4
      pure sock
