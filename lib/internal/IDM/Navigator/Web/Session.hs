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
-- at; nothing here raises it. A program asks through its link,
-- "IDM.Navigator.Web.Link", which opens its sessions with 'open'.
--
-- A session judges against the one table, "IDM.Navigator.Table", whatever
-- controller it reaches: 'writable' and 'viewWritable' compare the software
-- it read with the table's.
--
-- 'Session', 'open', 'close', 'ended', 'SessionView',
-- 'sessionView', 'viewWritable', 'viewWritability', 'Writable', 'writable',
-- 'sessionSoftware', 'Unread', 'OpenFailure', 'Failure', 'failureEnding',
-- 'BadAnswer' and 'Ending' share their names with those of the Modbus
-- channel, "IDM.Navigator.Client" and "IDM.Modbus.TCP", and so do 'Ended',
-- 'Unsent', 'NoAnswer', 'Lost', 'Abandoned' and 'Closed', which mean there
-- what they mean here: import this module qualified where both channels
-- are in scope. 'SessionViewOn' and
-- 'writableSession' are the same in both, "IDM.Navigator.Software"'s.
module IDM.Navigator.Web.Session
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
    sessionSoftware,
    Unread (..),
    softwareOf,
    open,
    close,
    ended,
    SessionViewOn (..),
    SessionView,
    sessionView,
    viewWritable,
    viewWritability,
    Writable,
    writableSession,
    writable,
    ask,
    Timed (..),
    timedMessages,
    askTimed,
    askTimedWith,
    askFor,
    answerOf,
    askStatus,
    askNotifications,
    askSetting,
  )
where

import Control.Exception (onException)
import Data.Aeson (Value)
import Data.Functor ((<&>))
import Data.Time (ZonedTime, getZonedTime)
import IDM.Modbus.TCP (Host, Port)
import IDM.Navigator.Software (Mismatch, SessionViewOn (..), WebVersion, Writability, checked, webAgreement, webVersion, writability, writableBy, writableSession)
import qualified IDM.Navigator.Software as Software
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web
import IDM.Navigator.Web.Connection (BadAnswer (..), Ending (..), Failure (..), OpenFailure (..), Pace (..), Pin (..), Timed (..), andThen, defaultPace, failureEnding, timedMessages, webPort)
import qualified IDM.Navigator.Web.Connection as C
import IDM.Navigator.Web.Session.Internal (Session (..), Unread (..))

-- | Connect, wait for the controller to accept the PIN, and read the
-- version. A version the controller answered for but that cannot be read
-- leaves the session open for reads, its 'Unread'. A version read that ended
-- the connection, as one that got no answer in time does, or found it
-- ended, fails the opening, 'OpeningEnded', so that a caller tells a
-- controller it may ask again from one on other software: the connection
-- is closed. An exception during the version read closes the connection
-- too.
open :: Pace -> Host -> Port -> Pin -> IO (Either OpenFailure Session)
open pace host port pin = andThen (C.open pace host port pin) $ \l ->
  (readSoftware l `onException` C.close l) >>= \case
    Left why -> Left (OpeningEnded why) <$ C.close l
    Right v -> pure (Right (Session l v))

close :: Session -> IO ()
close = C.close . sessionLink

-- | Why the session ended, if it has.
ended :: Session -> IO (Maybe Ending)
ended = C.ended . sessionLink

-- | The version, or why the controller's answer did not give it; 'Left'
-- where the read ended the connection or found it ended.
readSoftware :: C.Session -> IO (Either Ending (Either Unread WebVersion))
readSoftware l =
  askForOn setting l (SettingDetail n2SystemInfo) <&> \case
    Right st -> Right (softwareOf st)
    Left (BadAnswer a) -> Right (Left (UnreadAnswer a))
    Left (Ended why) -> Left why
    Left (Unsent why) -> Left why

-- | The version @N2_SYSTEM_INFO@ prints.
softwareOf :: Setting -> Either Unread WebVersion
softwareOf st = case settingValue st of
  SettingInfo rows
    | (t : _) <- [t | InfoCells ["Software Version", t] <- rows] ->
        maybe (Left (Unspelled t)) Right (webVersion t)
  _ -> Left (NoVersionRow st)

-- | What a link, a round and a capture say of a web session; whether a
-- level may be changed on it too.
type SessionView = SessionViewOn Unread WebVersion

sessionView :: Session -> SessionView
sessionView = SessionView . sessionSoftware

-- | 'Right' where the session runs the software the table describes, series,
-- major and minor, as 'writable' requires.
viewWritable :: SessionView -> Either (Mismatch Unread WebVersion) ()
viewWritable = checked webAgreement navigator10Software . viewSoftware

-- | 'viewWritable' as a 'Writability': whether the level may be changed on a session of the view.
viewWritability :: SessionView -> Writability
viewWritability = writability . viewWritable

-- | A session on the software the table describes; see 'writable'.
type Writable = Software.Writable Session

-- | The session, if it read the software the table describes, series, major
-- and minor; the page states no patch. Another session would answer the
-- same: the controller answered the version read, or 'open' would have
-- failed.
writable :: Session -> Either (Mismatch Unread WebVersion) Writable
writable = writableBy sessionView viewWritable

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
askTimedOn = C.askTimed

-- | Send a query and read its answer; a refusal is a 'BadAnswer' 'Refused'.
askFor :: (Value -> Maybe a) -> Session -> Query -> IO (Either Failure a)
askFor parse = askForOn parse . sessionLink

askForOn :: (Value -> Maybe a) -> C.Session -> Query -> IO (Either Failure a)
askForOn parse l q = andThen (askTimedOn (pure ()) l q) (pure . answerOf parse)

-- | The answer a query's reply gives; a refusal is a 'BadAnswer' 'Refused'.
answerOf :: (Value -> Maybe a) -> Timed t -> Either Failure a
answerOf parse t = case timedResponse t of
  Answered a -> maybe (Left (BadAnswer (Unrecognized (timedReply t)))) Right (parse a)
  Inaccessible i -> Left (BadAnswer (Refused i))

askStatus :: Session -> IO (Either Failure Status)
askStatus s = askFor status s StatusOverview

askNotifications :: Session -> IO (Either Failure [Notification])
askNotifications s = askFor notifications s NotificationOverview

askSetting :: Session -> SettingId -> IO (Either Failure Setting)
askSetting s = askFor setting s . SettingDetail
