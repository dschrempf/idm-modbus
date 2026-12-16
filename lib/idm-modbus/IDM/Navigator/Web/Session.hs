{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Session
-- Description :  Reading a Navigator's web backend
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Read support only: a session sends a 'Query' and nothing else. Changing
-- the user level and setting the controller's clock are the exceptions, and
-- they live in "IDM.Navigator.Web.Level" and "IDM.Navigator.Web.Clock"; they
-- need a 'Writable'.
--
-- What the backend answers depends on the user level the controller stands
-- at; nothing here raises it.
--
-- A session judges against the one table, "IDM.Navigator.Table", whatever
-- controller it reaches: 'writable' and 'viewWritable' compare the software
-- it read with the table's.
--
-- 'Session', 'open', 'close', 'ended', 'withSession', 'SessionView',
-- 'sessionView', 'viewSoftware', 'viewWritable', 'Writable', 'writable',
-- 'sessionSoftware', 'Unread', 'Failure' and 'Ending' share their names with
-- those of the Modbus channel, "IDM.Navigator.Client" and "IDM.Modbus.TCP",
-- and so do 'UnreadRefused', 'Ended', 'Unsent', 'NoAnswer', 'Lost',
-- 'Abandoned' and 'Closed', which mean there what they mean here: import this module
-- qualified where both channels are in scope.
module IDM.Navigator.Web.Session
  ( Pin (..),
    Pace (..),
    defaultPace,
    Failure (..),
    Ending (..),
    Session,
    webPort,
    sessionSoftware,
    Unread (..),
    softwareOf,
    open,
    close,
    ended,
    withSession,
    SessionView (..),
    sessionView,
    viewWritable,
    Writable,
    writableSession,
    writable,
    ask,
    Timed (..),
    askTimed,
    askTimedWith,
    askFor,
    answerOf,
    askStatus,
    askNotifications,
    askSetting,
    askOperation,
  )
where

import Control.Exception (bracket, onException)
import Data.Aeson (Value)
import Data.Time (ZonedTime, getZonedTime)
import IDM.Modbus.TCP (Host, Port)
import IDM.Navigator.Software (Mismatch, WebVersion, checked, webAgreement, webVersion)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web
import IDM.Navigator.Web.Connection (Ending (..), Failure (..), Pace (..), Pin (..), Timed (..), andThen, defaultPace, exchangeTimed, webPort)
import qualified IDM.Navigator.Web.Connection as C
import IDM.Navigator.Web.Session.Internal (Session (..), Unread (..))

-- | Connect, wait for the controller to accept the PIN, and read the
-- version. A version the controller answered for but that cannot be read
-- leaves the session open for reads, its 'Unread'. A version read that ended
-- the connection, as one that got no answer in time does, fails the opening,
-- so that a caller tells a controller it may ask again from one on other
-- software: the connection is closed, and its failure returned. An
-- exception during the version read closes the connection too.
open :: Pace -> Host -> Port -> Pin -> IO (Either Failure Session)
open pace host port pin = andThen (C.open pace host port pin) $ \l ->
  (readSoftware l `onException` C.close l) >>= \case
    Left e -> Left e <$ C.close l
    Right v -> pure (Right (Session l v))

close :: Session -> IO ()
close = C.close . sessionLink

-- | Why the session ended, if it has.
ended :: Session -> IO (Maybe Ending)
ended = C.ended . sessionLink

-- | Open a session, run an action, close it again.
withSession :: Pace -> Host -> Port -> Pin -> (Session -> IO a) -> IO (Either Failure a)
withSession pace host port pin action =
  bracket (open pace host port pin) (either (const (pure ())) close) $
    either (pure . Left) (fmap Right . action)

-- | The version, or why the controller's answer did not give it; 'Left'
-- where the read ended the connection.
readSoftware :: C.Session -> IO (Either Failure (Either Unread WebVersion))
readSoftware l = either unreadOf (Right . softwareOf) <$> askForOn setting l (SettingDetail n2SystemInfo)
  where
    unreadOf e = case e of
      Refused i -> Right (Left (UnreadRefused i))
      Unrecognized v -> Right (Left (UnreadUnrecognized v))
      Ended _ -> Left e
      Unsent _ -> Left e
      -- only connecting is refused a PIN
      NotAuthorized _ -> Left e

-- | The version @N2_SYSTEM_INFO@ prints.
softwareOf :: Setting -> Either Unread WebVersion
softwareOf st = case settingValue st of
  SettingInfo rows
    | (t : _) <- [t | InfoCells ["Software Version", t] <- rows] ->
        maybe (Left (Unspelled t)) Right (webVersion t)
  _ -> Left (NoVersionRow st)

-- | What a link, a round and a capture say of a session: the software it
-- read, and so whether a level may be changed on it. It holds nothing to ask
-- the session with.
newtype SessionView = SessionView
  { -- | as 'sessionSoftware'
    viewSoftware :: Either Unread WebVersion
  }
  deriving (Show, Eq)

sessionView :: Session -> SessionView
sessionView = SessionView . sessionSoftware

-- | 'Right' where the session runs the software the table describes, series,
-- major and minor, as 'writable' requires.
viewWritable :: SessionView -> Either (Mismatch Unread WebVersion) ()
viewWritable = checked webAgreement navigator10Software . viewSoftware

-- | A session on the software the table describes; see 'writable'.
newtype Writable = Writable {writableSession :: Session}

-- | The session, if it read the software the table describes, series, major
-- and minor; the page states no patch. Another session would answer the
-- same: the controller answered the version read, or 'open' would have
-- failed.
writable :: Session -> Either (Mismatch Unread WebVersion) Writable
writable s = Writable s <$ viewWritable (sessionView s)

-- | Send a query and return every message that arrived until its reply, the
-- reply last, redacted but otherwise verbatim. This is what a capture keeps.
ask :: Session -> Query -> IO (Either Failure [Value])
ask = askOn . sessionLink

-- | 'ask', stamped with the local time just before the query was sent and
-- just after its reply arrived, before the pause after it.
askTimed :: Session -> Query -> IO (Either Failure (Timed ZonedTime))
askTimed = askTimedWith getZonedTime

-- | 'askTimed', stamped by the clock given.
askTimedWith :: IO t -> Session -> Query -> IO (Either Failure (Timed t))
askTimedWith clock = askTimedOn clock . sessionLink

askOn :: C.Session -> Query -> IO (Either Failure [Value])
askOn l q = fmap timedMessages <$> askTimedOn (pure ()) l q

askTimedOn :: IO t -> C.Session -> Query -> IO (Either Failure (Timed t))
askTimedOn clock l = exchangeTimed clock l . C.Ask

-- | Send a query and read its answer; a refusal is a 'Refused'.
askFor :: (Value -> Maybe a) -> Session -> Query -> IO (Either Failure a)
askFor parse = askForOn parse . sessionLink

askForOn :: (Value -> Maybe a) -> C.Session -> Query -> IO (Either Failure a)
askForOn parse l q = andThen (askOn l q) (pure . answerOf parse q)

-- | The answer to a query, read off the messages 'ask' returned for it; a
-- refusal is a 'Refused'.
answerOf :: (Value -> Maybe a) -> Query -> [Value] -> Either Failure a
answerOf parse q ms =
  -- the answer is last
  case reverse ms of
    -- 'ask' returns the answer last, so none is no answer
    [] -> Left (Ended NoAnswer)
    (message : _) -> case replyTo q message of
      Just (Answered a) -> maybe (Left (Unrecognized message)) Right (parse a)
      Just (Inaccessible i) -> Left (Refused i)
      Nothing -> Left (Unrecognized message)

askStatus :: Session -> IO (Either Failure Status)
askStatus s = askFor status s StatusOverview

askNotifications :: Session -> IO (Either Failure [Notification])
askNotifications s = askFor notifications s NotificationOverview

askSetting :: Session -> SettingId -> IO (Either Failure Setting)
askSetting s = askFor setting s . SettingDetail

askOperation :: Session -> IO (Either Failure Operation)
askOperation s = askFor operation s SystemOverview
