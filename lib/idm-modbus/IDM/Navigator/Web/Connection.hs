{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- |
-- Module      :  IDM.Navigator.Web.Connection
-- Description :  The websocket to a Navigator's web backend
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Sends a 'Request', a 'IDM.Navigator.Web.Query' or a
-- 'IDM.Navigator.Web.Change.Change', and nothing else, and tells its reply
-- by what the request is. The package does not expose it, since a change
-- writes: "IDM.Navigator.Web.Session" sends only a query, and
-- "IDM.Navigator.Web.Level" the changes that open, renew and close a code
-- level, and "IDM.Navigator.Web.Clock" the one that sets the controller's
-- clock.
module IDM.Navigator.Web.Connection
  ( Pin (..),
    Pace (..),
    defaultPace,
    Failure (..),
    Ending (..),
    Session,
    Request (..),
    webPort,
    paceOf,
    open,
    close,
    ended,
    exchange,
    Timed (..),
    exchangeTimed,
    andThen,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent (ThreadId, forkIO, killThread)
import Control.Concurrent.STM
import Control.Exception (IOException, SomeException, bracketOnError, catch, finally, fromException, onException, throwIO, try)
import Control.Monad (forever, void)
import Data.Aeson (Value (..), decodeStrict, encode)
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as B
import Data.Maybe (fromMaybe, isJust)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal (Host (..), Port (..), openFirst)
import IDM.Navigator.Duration (delayFor, monotonicNow, timeoutAfter)
import IDM.Navigator.Web.Change (Change, changeAwaited, changeJSON)
import IDM.Navigator.Web.Envelope (Awaited (..))
import IDM.Navigator.Web.Query (Query, queryJSON, replyTo)
import IDM.Navigator.Web.Redact (redact, redacted)
import IDM.Navigator.Web.Types (Ending (..), Failure (..))
import qualified Network.Socket as N
import qualified Network.WebSockets as WS
import qualified Network.WebSockets.Stream as WS

-- | The local PIN of the web interface, which travels in the URL.
newtype Pin = Pin String

-- | How to pace a session.
--
-- The manufacturer's own client polls a settings page every 500 ms, so that is
-- what the controller is known to bear.
data Pace = Pace
  { -- | pause after each answer, before the next request
    paceInterval :: NominalDiffTime,
    -- | how long an answer, or the connection, may take
    pacePatience :: NominalDiffTime
  }
  deriving (Show, Eq)

defaultPace :: Pace
defaultPace =
  Pace
    { paceInterval = 0.5,
      pacePatience = 5
    }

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
-- 'Ended', a handshake the controller does not answer with 101 'Ended'
-- 'Lost' too. Each address the host resolves to is tried in turn, by
-- 'openFirst'.
--
-- The patience does not bound resolving a name: 'N.getAddrInfo' is a safe
-- foreign call, which 'System.Timeout.timeout' cannot interrupt, so a
-- resolver that hangs holds 'open' until it returns. A numeric address
-- needs no resolver.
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
            `catch` (\(e :: SomeException) -> loseWith lost (lostFor (show e)))
      pure (Session sock conn pace inbox lost reader)

-- | Close the session, within the patience. The socket is closed and the
-- reader stopped whatever interrupts it. Every later request fails
-- 'Unsent', with the reason the session ended, or 'Closed' where it had
-- not; 'close' may still be called.
close :: Session -> IO ()
close s = do
  loseWith (sessionLost s) Closed
  hangUp (sessionPace s) (sessionSocket s) (sessionConnection s) `finally` killThread (sessionReader s)

-- | Send the close frame and close the socket. A peer that does not read
-- leaves the send buffer full, so the frame waits at most the patience.
hangUp :: Pace -> N.Socket -> WS.Connection -> IO ()
hangUp pace sock conn =
  ( void (timeoutAfter (pacePatience pace) (WS.sendClose conn ("" :: B.ByteString)))
      `catch` (\(_ :: WS.ConnectionException) -> pure ())
      `catch` (\(_ :: IOException) -> pure ())
  )
    `finally` N.close sock

-- | Why the session ended, if it has.
ended :: Session -> IO (Maybe Ending)
ended = readTVarIO . sessionLost

loseWith :: TVar (Maybe Ending) -> Ending -> IO ()
loseWith lost reason = atomically (modifyTVar' lost (<|> Just reason))

-- | What a session sends: a read, or a write.
data Request
  = Ask Query
  | Make Change

requestJSON :: Request -> Value
requestJSON r = case r of
  Ask q -> queryJSON q
  Make c -> changeJSON c

-- | How the request's reply is told: a query's is the message 'replyTo'
-- reads as its reply, a change's as 'changeAwaited' says.
awaited :: Request -> Awaited
awaited r = case r of
  Ask q -> Until (isJust . replyTo q)
  Make c -> changeAwaited c

-- | Send a request and collect the messages that arrive until its reply,
-- which is last in the list, or, where its reply is not known, for the time
-- its 'Awaited' gives. What arrived before the request was sent comes first
-- and is not tested. Every message is redacted.
exchange :: Session -> Request -> IO (Either Failure [Value])
exchange s request = fmap timedMessages <$> exchangeTimed (pure ()) s request

-- | What 'exchangeTimed' returned, stamped on a clock of type @t@.
data Timed t = Timed
  { -- | just before the request was sent
    timedSent :: t,
    -- | as 'exchange' returns them
    timedMessages :: [Value],
    -- | just after the answer arrived, or the time to collect it ran out,
    -- before the pause after it
    timedAnswered :: t
  }

-- | 'exchange', stamped by the clock given.
exchangeTimed :: IO t -> Session -> Request -> IO (Either Failure (Timed t))
exchangeTimed clock s request = do
  started <- monotonicNow
  let (deadline, done, ranOut) = case awaited request of
        Until p -> (started + pacePatience (sessionPace s), p, const (Left (Ended NoAnswer)))
        Collecting listening -> (started + listening, const False, Right)
  paced s $
    traverse decoded <$> atomically (flushTQueue (sessionInbox s)) >>= \case
      Left e -> pure (Left (Unsent e))
      Right earlier -> do
        sent <- clock
        andThen (send s (requestJSON request)) $ \() ->
          collect s deadline done (map redact earlier) >>= \case
            Right (ms, True) -> Right . Timed sent ms <$> clock
            Right (ms, False) -> traverse (\m -> Timed sent m <$> clock) (ranOut ms)
            Left e -> pure (Left e)

-- | A send cut short leaves half a frame on the wire, after which the
-- controller cannot read another.
send :: Session -> Value -> IO (Either Failure ())
send s request =
  maybe (Left (Ended SendCut)) Right
    <$> timeoutAfter (pacePatience (sessionPace s)) (WS.sendTextData (sessionConnection s) (encode request))

collect :: Session -> NominalDiffTime -> (Value -> Bool) -> [Value] -> IO (Either Failure ([Value], Bool))
collect s deadline done earlier = go (reverse earlier)
  where
    go acc = do
      now <- monotonicNow
      let remaining = deadline - now
      message <- if remaining <= 0 then pure Nothing else timeoutAfter remaining (atomically next)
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
      delayFor (paceInterval (sessionPace s))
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
guarded pace action = caught (fromMaybe (Left (Ended NoAnswer)) <$> timeoutAfter (pacePatience pace) action)

-- | The websocket library and the socket signal a lost connection by
-- exception, and so does the library a failed handshake.
caught :: IO (Either Failure a) -> IO (Either Failure a)
caught action =
  try action >>= \case
    Right x -> pure x
    Left e
      | Just (ws :: WS.ConnectionException) <- fromException e -> pure (Left (Ended (lostFor (show ws))))
      | Just (io :: IOException) <- fromException e -> pure (Left (Ended (lostFor (show io))))
      | Just (hs :: WS.HandshakeException) <- fromException e -> pure (Left (Ended (lostFor (handshakeText hs))))
      | otherwise -> throwIO e

-- | A failed handshake, without the request, whose path carries the PIN.
handshakeText :: WS.HandshakeException -> String
handshakeText e = case e of
  WS.MalformedResponse r why -> answered r <> ": " <> why
  WS.RequestRejected _ r -> answered r
  WS.MalformedRequest _ why -> "the handshake's request: " <> why
  WS.OtherHandshakeException why -> why
  WS.NotSupported -> show e
  WS.ConnectionTimeout -> show e
  where
    answered r = "the handshake was answered " <> show (WS.responseCode r) <> " " <> T.unpack (TE.decodeUtf8Lenient (WS.responseMessage r))

-- | 'Lost', with what the websocket library or the socket said, redacted as
-- a message is: a close frame's reason and a handshake's status line are
-- the controller's.
lostFor :: String -> Ending
lostFor why = Lost $ case redact (String (T.pack why)) of
  String t -> T.unpack t
  _ -> T.unpack redacted

andThen :: IO (Either e a) -> (a -> IO (Either e b)) -> IO (Either e b)
andThen m k = m >>= either (pure . Left) k
