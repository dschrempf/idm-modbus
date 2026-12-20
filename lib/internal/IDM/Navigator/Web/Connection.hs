{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- |
-- Module      :  IDM.Navigator.Web.Connection
-- Description :  The websocket to a Navigator's web backend
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Sends a 'IDM.Navigator.Web.Query' or a
-- 'IDM.Navigator.Web.Change.Change', and nothing else, and tells its reply
-- by what the request is: a query's is the first message 'replyTo' reads as
-- its reply, so that no one after the connection reads a query's messages
-- for it again. The package does not expose it, since a change
-- writes: "IDM.Navigator.Web.Session" and
-- "IDM.Navigator.Web.Session.Internal" send only a query, and
-- "IDM.Navigator.Web.Level.Internal" the changes that open, renew and close
-- a code level, and "IDM.Navigator.Web.Clock.Internal" the one that sets the
-- controller's clock.
module IDM.Navigator.Web.Connection
  ( Pin (..),
    Pace (..),
    defaultPace,
    Failure (..),
    failureEnding,
    BadAnswer (..),
    OpenFailure (..),
    Ending (..),
    Session,
    webPort,
    paceOf,
    open,
    close,
    ended,
    exchange,
    Timed (..),
    timedMessages,
    askTimed,
    answerOf,
    askFor,
    andThen,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent (ThreadId, forkIO, killThread)
import Control.Concurrent.STM
import Control.Exception (IOException, SomeException, bracketOnError, catch, finally, fromException, onException, throwIO, try)
import Control.Monad (forever, guard, void)
import Data.Aeson (Value (..), decodeStrict, encode)
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as B
import Data.Maybe (fromMaybe)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP.Internal (Host (..), Port (..), openFirst)
import IDM.Navigator.Duration (Instant, addInstant, delayFor, diffInstant, monotonicNow, pausedAfter, timeoutAfter)
import IDM.Navigator.Table (redacted)
import IDM.Navigator.Web.Change (Change, changeAwaited, changeJSON)
import IDM.Navigator.Web.Envelope (Awaited (..))
import IDM.Navigator.Web.Query (Query, Response (..), SettingId, queryJSON, replyTo)
import IDM.Navigator.Web.Redact (redact)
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
  { -- | pause after each request, before it returns or the exception
    -- that interrupted it goes on; none where the session had ended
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

-- | Why a request did not produce its answer, in the shape of the Modbus
-- channel's 'IDM.Modbus.TCP.Failure': whether the request went out, and,
-- where the session ended, why, or the answer.
data Failure
  = -- | the request went out, or may have, and ended the session; every
    -- later request fails 'Unsent' with the same reason
    Ended Ending
  | -- | not sent: the session had ended, or ended before the request went
    -- out, on a message that arrived before it
    Unsent Ending
  | -- | the controller answered, and the session goes on
    BadAnswer BadAnswer
  deriving (Show, Eq)

-- | Why the session ended, where the failure ended it or found it ended.
failureEnding :: Failure -> Maybe Ending
failureEnding f = case f of
  Ended e -> Just e
  Unsent e -> Just e
  BadAnswer _ -> Nothing

-- | An answer that is not the one a query asks for.
data BadAnswer
  = -- | an answer the parsers of "IDM.Navigator.Web" do not read
    Unrecognized Value
  | -- | the user level does not reach the setting; see
    -- 'IDM.Navigator.Web.Inaccessible'
    Refused SettingId
  deriving (Show, Eq)

-- | Why no session was opened.
data OpenFailure
  = -- | the controller refused the PIN; its greeting, if it sent one,
    -- redacted
    NotAuthorized (Maybe Value)
  | -- | the connection did not come up, or the version read ended it or
    -- found it ended
    OpeningEnded Ending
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
  | -- | the connection, as the websocket library or the socket says,
    -- redacted as a message is
    Lost String
  | -- | 'IDM.Navigator.Web.Session.close' closed it, where no request had
    -- ended it; nothing was sent after
    Closed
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
-- 'OpeningEnded', a handshake the controller does not answer with 101
-- 'OpeningEnded' 'Lost' too. Each address the host resolves to is tried in turn, by
-- 'openFirst'.
--
-- The patience does not bound resolving a name: 'N.getAddrInfo' is a safe
-- foreign call, which 'System.Timeout.timeout' cannot interrupt, so a
-- resolver that hangs holds 'open' until it returns. A numeric address
-- needs no resolver.
open :: Pace -> Host -> Port -> Pin -> IO (Either OpenFailure Session)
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

-- | Send a change and collect the messages that arrive until its reply,
-- which is last in the list, or, where its reply is not known, for the time
-- its 'Awaited' gives. What arrived before the change was sent comes first
-- and is not tested. Every message is redacted.
exchange :: Session -> Change -> IO (Either Failure [Value])
exchange s c = case changeAwaited c of
  Until p -> (>>= replied) <$> collected (pacePatience (sessionPace s)) (guard . p)
  Collecting listening -> fmap collectedEarlier <$> collected listening (const Nothing)
  where
    collected waiting readReply = exchangeWith (pure ()) s (changeJSON c) waiting readReply
    replied x = maybe (Left (Ended NoAnswer)) (\r -> Right (collectedEarlier x <> [repliedMessage r])) (collectedReply x)

-- | A query's reply, stamped on a clock of type @t@.
data Timed t = Timed
  { -- | just before the query was sent
    timedSent :: t,
    -- | what arrived before the reply, since the request before it was
    -- answered, in the order it arrived
    timedEarlier :: [Value],
    -- | the first message 'replyTo' read as the query's reply
    timedReply :: Value,
    -- | 'timedReply' as 'replyTo' read it
    timedResponse :: Response,
    -- | just after the reply arrived, before the pause after it
    timedAnswered :: t
  }

-- | Every message, the reply last, redacted but otherwise verbatim: what a
-- capture keeps.
timedMessages :: Timed t -> [Value]
timedMessages t = timedEarlier t <> [timedReply t]

-- | Send a query and collect the messages that arrive until its reply,
-- stamped by the clock given. A message that arrives after the reply is the
-- next request's. Every message is redacted, and the reply is read
-- redacted.
askTimed :: IO t -> Session -> Query -> IO (Either Failure (Timed t))
askTimed clock s q = (>>= timed) <$> exchangeWith clock s (queryJSON q) (pacePatience (sessionPace s)) (replyTo q)
  where
    timed x = case collectedReply x of
      Just r -> Right (Timed (collectedSent x) (collectedEarlier x) (repliedMessage r) (repliedAs r) (collectedEnded x))
      Nothing -> Left (Ended NoAnswer)

-- | The answer a query's reply gives; a refusal is a 'BadAnswer' 'Refused'.
answerOf :: (Value -> Maybe a) -> Timed t -> Either Failure a
answerOf parse t = case timedResponse t of
  Answered a -> maybe (Left (BadAnswer (Unrecognized (timedReply t)))) Right (parse a)
  Inaccessible i -> Left (BadAnswer (Refused i))

-- | Send a query and read its answer; a refusal is a 'BadAnswer' 'Refused'.
askFor :: (Value -> Maybe a) -> Session -> Query -> IO (Either Failure a)
askFor parse s q = andThen (askTimed (pure ()) s q) (pure . answerOf parse)

-- | What a request collected, stamped on a clock of type @t@, its reply read
-- as an @r@.
data Collected t r = Collected
  { -- | just before the request was sent
    collectedSent :: t,
    -- | every message but the reply, in the order it arrived
    collectedEarlier :: [Value],
    -- | 'Nothing' where the time ran out first
    collectedReply :: Maybe (Replied r),
    -- | just after the reply arrived, or the time ran out, before the pause
    -- after it
    collectedEnded :: t
  }

data Replied r = Replied
  { repliedMessage :: Value,
    repliedAs :: r
  }

-- | Send a request and collect the messages that arrive, each redacted,
-- until the function given reads one as its reply, or the time given runs
-- out. What arrived before the request was sent comes first and is not
-- read.
exchangeWith :: IO t -> Session -> Value -> NominalDiffTime -> (Value -> Maybe r) -> IO (Either Failure (Collected t r))
exchangeWith clock s request waiting readReply = do
  started <- monotonicNow
  paced s $
    traverse decoded <$> atomically (flushTQueue (sessionInbox s)) >>= \case
      Left e -> pure (Left (Unsent e))
      Right earlier -> do
        sent <- clock
        andThen (send s request) $ \() ->
          collect clock sent s (addInstant waiting started) readReply (map redact earlier)

-- | A send cut short leaves half a frame on the wire, after which the
-- controller cannot read another.
send :: Session -> Value -> IO (Either Failure ())
send s request =
  maybe (Left (Ended SendCut)) Right
    <$> timeoutAfter (pacePatience (sessionPace s)) (WS.sendTextData (sessionConnection s) (encode request))

collect :: IO t -> t -> Session -> Instant -> (Value -> Maybe r) -> [Value] -> IO (Either Failure (Collected t r))
collect clock sent s deadline readReply earlier = go (reverse earlier)
  where
    go acc = do
      now <- monotonicNow
      let remaining = diffInstant deadline now
      message <- if remaining <= 0 then pure Nothing else timeoutAfter remaining (atomically next)
      case message of
        Nothing -> collectedWith acc Nothing
        Just (Left reason) -> pure (Left (Ended reason))
        Just (Right bytes) -> case decoded bytes of
          Left e -> pure (Left (Ended e))
          Right v ->
            let m = redact v
             in maybe (go (m : acc)) (collectedWith acc . Just . Replied m) (readReply m)
    collectedWith acc reply = Right . Collected sent (reverse acc) reply <$> clock
    -- what arrived before the connection was lost comes first
    next = (Right <$> readTQueue (sessionInbox s)) `orElse` (readTVar (sessionLost s) >>= maybe retry (pure . Left))

decoded :: B.ByteString -> Either Ending Value
decoded bytes = maybe (Left (NotJson (B.length bytes))) Right (decodeStrict bytes)

-- | Run a request, end the session after a failure that leaves it out of
-- step, and pause afterwards, whatever came of it. An exception that
-- interrupts the request, a signal's or a timeout's, ends the session too,
-- since it may leave half a frame on the wire or an answer on its way; it
-- goes on after the pause. No exception cuts the pause short
-- ('pausedAfter').
paced :: Session -> IO (Either Failure a) -> IO (Either Failure a)
paced s action =
  ended s >>= \case
    Just reason -> pure (Left (Unsent reason))
    Nothing -> pausedAfter delayFor (paceInterval (sessionPace s)) $ do
      r <- caught Ended action `onException` loseWith (sessionLost s) Abandoned
      mapM_ (loseWith (sessionLost s)) (either failureEnding (const Nothing) r)
      pure r

-- | A stalled controller does not signal at all.
guarded :: Pace -> IO (Either OpenFailure a) -> IO (Either OpenFailure a)
guarded pace action = caught OpeningEnded (fromMaybe (Left (OpeningEnded NoAnswer)) <$> timeoutAfter (pacePatience pace) action)

-- | The websocket library and the socket signal a lost connection by
-- exception, and so does the library a failed handshake: a failure by the
-- function given, 'Ended' for a request and 'OpeningEnded' for an opening.
caught :: (Ending -> e) -> IO (Either e a) -> IO (Either e a)
caught endedAs action =
  try action >>= \case
    Right x -> pure x
    Left e
      | Just (ws :: WS.ConnectionException) <- fromException e -> pure (Left (endedAs (lostFor (show ws))))
      | Just (io :: IOException) <- fromException e -> pure (Left (endedAs (lostFor (show io))))
      | Just (hs :: WS.HandshakeException) <- fromException e -> pure (Left (endedAs (lostFor (handshakeText hs))))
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
