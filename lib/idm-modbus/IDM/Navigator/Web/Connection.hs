{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- |
-- Module      :  IDM.Navigator.Web.Connection
-- Description :  The websocket to a Navigator's web backend
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Sends any JSON it is given, which is why the package does not expose it:
-- "IDM.Navigator.Web.Session" sends only a 'IDM.Navigator.Web.Query', and
-- "IDM.Navigator.Web.Level" the two requests that open and close a code level.
module IDM.Navigator.Web.Connection
  ( Pin (..),
    Pace (..),
    defaultPace,
    Failure (..),
    Ending (..),
    Session,
    webPort,
    paceOf,
    open,
    close,
    ended,
    exchange,
    drain,
    andThen,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent (ThreadId, forkIO, killThread, threadDelay)
import Control.Concurrent.STM
import Control.Exception (IOException, SomeException, bracketOnError, catch, finally, fromException, onException, throwIO, try)
import Control.Monad (forever, void)
import Data.Aeson (Value (..), decodeStrict, encode)
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as B
import Data.Maybe (fromMaybe)
import GHC.Clock (getMonotonicTime)
import IDM.Modbus.TCP.Internal (Host (..), Port (..), openFirst)
import IDM.Navigator.Web (SettingId, redact)
import qualified Network.Socket as N
import qualified Network.WebSockets as WS
import qualified Network.WebSockets.Stream as WS
import System.Timeout (timeout)

-- | The local PIN of the web interface, which travels in the URL.
newtype Pin = Pin String

-- | How to pace a session.
--
-- The manufacturer's own client polls a settings page every 500 ms, so that is
-- what the controller is known to bear.
data Pace = Pace
  { -- | pause after each answer, before the next request
    paceIntervalMicroseconds :: Int,
    -- | how long an answer, or the connection, may take
    pacePatienceMicroseconds :: Int
  }
  deriving (Show, Eq)

defaultPace :: Pace
defaultPace =
  Pace
    { paceIntervalMicroseconds = 500000,
      pacePatienceMicroseconds = 5000000
    }

-- | Why a request did not produce its answer, in the shape of the Modbus
-- channel's 'IDM.Modbus.TCP.Failure': whether the request went out, and,
-- where the session ended, why.
data Failure
  = -- | the controller refused the PIN; its greeting, if it sent one,
    -- redacted
    NotAuthorized (Maybe Value)
  | -- | the request went out, or may have, and ended the session; every
    -- later request fails 'Unsent' with the same reason. Also the opening's
    -- failure where the connection did not come up.
    Ended Ending
  | -- | not sent: the session had ended, or ended before the request went
    -- out, on a message that arrived before it
    Unsent Ending
  | -- | an answer the parsers of "IDM.Navigator.Web" do not read
    Unrecognized Value
  | -- | the user level does not reach the setting; see
    -- 'IDM.Navigator.Web.Inaccessible'
    Refused SettingId
  deriving (Show, Eq)

-- | Why a session ended. Each leaves it out of step, or gone: an answer
-- still on its way would be taken for the answer to the next request.
data Ending
  = -- | no answer in time, which may still come
    NoAnswer
  | -- | a message that is not JSON, of so many bytes; the answer may still
    -- be on its way. It is not kept, since only JSON is redacted.
    NotJson Int
  | -- | a send was cut short, leaving half a frame on the wire
    SendCut
  | -- | an exception interrupted a request, as a signal's or a timeout's;
    -- the exception goes on to the caller, so no 'Failure' carries this, but
    -- every later request fails 'Unsent' with it
    Abandoned
  | -- | the connection, as the websocket library or the socket says
    Lost String
  deriving (Show, Eq)

-- | A thread receives every message as it arrives, so a request that runs out
-- of patience never interrupts a frame half read.
data Session = Session
  { sessionSocket :: N.Socket,
    sessionConnection :: WS.Connection,
    sessionPace :: Pace,
    sessionInbox :: TQueue B.ByteString,
    -- | why the session ended, first reason only
    sessionLost :: TVar (Maybe Ending),
    sessionReader :: ThreadId
  }

paceOf :: Session -> Pace
paceOf = sessionPace

-- | The port the controller's web backend listens on.
webPort :: Port
webPort = Port 61220

-- | Connect and wait for the controller to accept the PIN, all within the
-- patience. A connection that does not come up in time, or fails, is
-- 'Ended'. Each address the host resolves to is tried in turn, by
-- 'openFirst'.
--
-- The patience does not bound resolving a name: 'N.getAddrInfo' is a safe
-- foreign call, which 'timeout' cannot interrupt, so a resolver that hangs
-- holds 'open' until it returns. A numeric address needs no resolver.
open :: Pace -> Host -> Port -> Pin -> IO (Either Failure Session)
open pace (Host host) (Port port) (Pin pin) =
  guarded pace $ do
    bracketOnError
      (N.getAddrInfo (Just hints) (Just host) (Just (show port)) >>= openFirst host)
      N.close
      $ \sock -> do
        stream <- WS.makeSocketStream sock
        conn <- WS.newClientConnection stream host ("/?auth_code=" <> pin) WS.defaultConnectionOptions []
        hello <- decodeStrict <$> WS.receiveData conn
        case hello of
          Just greeting@(Object o)
            | KM.lookup "authorized" o == Just (Bool True) -> Right <$> listen sock conn
            | otherwise -> Left (NotAuthorized (Just (redact greeting))) <$ hangUp pace sock conn
          _ -> Left (NotAuthorized Nothing) <$ hangUp pace sock conn
  where
    hints = N.defaultHints {N.addrSocketType = N.Stream}

    listen sock conn = do
      inbox <- newTQueueIO
      lost <- newTVarIO Nothing
      reader <-
        forkIO $
          forever (WS.receiveData conn >>= atomically . writeTQueue inbox)
            `catch` (\(e :: SomeException) -> loseWith lost (Lost (show e)))
      pure (Session sock conn pace inbox lost reader)

-- | Close the session, within the patience. The socket is closed and the
-- reader stopped whatever interrupts it.
close :: Session -> IO ()
close s = hangUp (sessionPace s) (sessionSocket s) (sessionConnection s) `finally` killThread (sessionReader s)

-- | Send the close frame and close the socket. A peer that does not read
-- leaves the send buffer full, so the frame waits at most the patience.
hangUp :: Pace -> N.Socket -> WS.Connection -> IO ()
hangUp pace sock conn =
  ( void (timeout (pacePatienceMicroseconds pace) (WS.sendClose conn ("" :: B.ByteString)))
      `catch` (\(_ :: WS.ConnectionException) -> pure ())
      `catch` (\(_ :: IOException) -> pure ())
  )
    `finally` N.close sock

-- | Why the session ended, if it has.
ended :: Session -> IO (Maybe Ending)
ended = readTVarIO . sessionLost

loseWith :: TVar (Maybe Ending) -> Ending -> IO ()
loseWith lost reason = atomically (modifyTVar' lost (<|> Just reason))

-- | Send a request and collect the messages that arrive until one satisfies
-- the predicate, which is last in the list. What arrived before the request
-- was sent comes first and is not tested. Every message is redacted.
exchange :: Session -> Value -> (Value -> Bool) -> IO (Either Failure [Value])
exchange s request done = do
  started <- getMonotonicTime
  let deadline = started + fromIntegral (pacePatienceMicroseconds (sessionPace s)) / 1e6
  paced s $
    traverse decoded <$> atomically (flushTQueue (sessionInbox s)) >>= \case
      Left e -> pure (Left (Unsent e))
      Right earlier ->
        andThen (send s request) $ \() ->
          collect s deadline done (map redact earlier) >>= \case
            Right (ms, True) -> pure (Right ms)
            Right (_, False) -> pure (Left (Ended NoAnswer))
            Left e -> pure (Left e)

-- | Send a request and collect whatever arrives for a while. For a request
-- whose answer is not known in advance.
drain :: Session -> Value -> Int -> IO (Either Failure [Value])
drain s request micros = do
  started <- getMonotonicTime
  paced s $
    andThen (send s request) $ \() ->
      fmap fst <$> collect s (started + fromIntegral micros / 1e6) (const False) []

-- | A send cut short leaves half a frame on the wire, after which the
-- controller cannot read another.
send :: Session -> Value -> IO (Either Failure ())
send s request =
  maybe (Left (Ended SendCut)) Right
    <$> timeout (pacePatienceMicroseconds (sessionPace s)) (WS.sendTextData (sessionConnection s) (encode request))

collect :: Session -> Double -> (Value -> Bool) -> [Value] -> IO (Either Failure ([Value], Bool))
collect s deadline done earlier = go (reverse earlier)
  where
    go acc = do
      now <- getMonotonicTime
      let remaining = round ((deadline - now) * 1e6)
      message <- if remaining <= 0 then pure Nothing else timeout remaining (atomically next)
      case message of
        Nothing -> pure (Right (reverse acc, False))
        Just (Left reason) -> pure (Left (Ended reason))
        Just (Right bytes) -> case decoded bytes of
          Left e -> pure (Left (Ended e))
          Right v
            | done v -> pure (Right (reverse (redact v : acc), True))
            | otherwise -> go (redact v : acc)
    -- what arrived before the connection was lost comes first
    next = (Right <$> readTQueue (sessionInbox s)) `orElse` (readTVar (sessionLost s) >>= maybe retry (pure . Left))

decoded :: B.ByteString -> Either Ending Value
decoded bytes = maybe (Left (NotJson (B.length bytes))) Right (decodeStrict bytes)

-- | Run a request, end the session after a failure that leaves it out of
-- step, and pause afterwards, whatever came of it. An exception that
-- interrupts the request, a signal's or a timeout's, ends the session too,
-- since it may leave half a frame on the wire or an answer on its way; it
-- goes on, and the pause is skipped.
paced :: Session -> IO (Either Failure a) -> IO (Either Failure a)
paced s action =
  ended s >>= \case
    Just reason -> pure (Left (Unsent reason))
    Nothing -> do
      r <- caught action `onException` loseWith (sessionLost s) Abandoned
      mapM_ (loseWith (sessionLost s)) (either ending (const Nothing) r)
      threadDelay (paceIntervalMicroseconds (sessionPace s))
      pure r

-- | Why a failure ends the session, if it does.
ending :: Failure -> Maybe Ending
ending e = case e of
  NotAuthorized _ -> Nothing
  Ended reason -> Just reason
  Unsent reason -> Just reason
  Unrecognized _ -> Nothing
  Refused _ -> Nothing

-- | A stalled controller does not signal at all.
guarded :: Pace -> IO (Either Failure a) -> IO (Either Failure a)
guarded pace action = caught (fromMaybe (Left (Ended NoAnswer)) <$> timeout (pacePatienceMicroseconds pace) action)

-- | The websocket library and the socket signal a lost connection by
-- exception.
caught :: IO (Either Failure a) -> IO (Either Failure a)
caught action =
  try action >>= \case
    Right x -> pure x
    Left e
      | Just (ws :: WS.ConnectionException) <- fromException e -> pure (Left (Ended (Lost (show ws))))
      | Just (io :: IOException) <- fromException e -> pure (Left (Ended (Lost (show io))))
      | otherwise -> throwIO e

andThen :: IO (Either e a) -> (a -> IO (Either e b)) -> IO (Either e b)
andThen m k = m >>= either (pure . Left) k
