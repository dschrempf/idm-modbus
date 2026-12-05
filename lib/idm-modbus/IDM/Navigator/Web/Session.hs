{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Session
-- Description :  Reading a Navigator's web backend
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Read support only: a session sends a 'Query' and nothing else. Opening and
-- closing a code level is the one exception, and it lives in
-- "IDM.Navigator.Web.Level"; it needs a 'Writable'.
--
-- What the backend answers depends on the user level the controller stands
-- at; nothing here raises it.
module IDM.Navigator.Web.Session
  ( Pin (..),
    Pace (..),
    defaultPace,
    Failure (..),
    Session,
    webPort,
    sessionLink,
    sessionSoftware,
    Unread (..),
    softwareOf,
    open,
    close,
    ended,
    withSession,
    Writable,
    writableSession,
    writable,
    ask,
    askFor,
    askStatus,
    askNotifications,
    askSetting,
    askOperation,
  )
where

import Control.Exception (bracket, onException)
import Data.Aeson (Value)
import Data.Maybe (isJust)
import Data.Text (Text)
import IDM.Modbus.TCP (Host, Port)
import IDM.Navigator.Software (Mismatch, WebVersion, checked, webAgreement, webVersion)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web
import IDM.Navigator.Web.Connection (Failure (..), Pace (..), Pin (..), andThen, defaultPace, exchange, webPort)
import qualified IDM.Navigator.Web.Connection as C

-- | A connection, and the software the controller ran when it was made.
-- An update restarts the controller and ends the connection, so the version
-- holds for as long as the session can ask anything.
data Session = Session
  { -- | the websocket, which sends any JSON
    sessionLink :: C.Session,
    sessionSoftware :: Either Unread WebVersion
  }

-- | Why the version could not be read off @N2_SYSTEM_INFO@, the controller
-- having answered: a version read that ended the connection is no session
-- (see 'open').
data Unread
  = -- | a failure that left the connection open: a refusal, or an answer the
    -- parsers of "IDM.Navigator.Web" do not read
    Failed Failure
  | -- | the page, without a row @Software Version@
    NoVersionRow Setting
  | -- | the row, in a spelling 'webVersion' does not read
    Unspelled Text
  deriving (Show, Eq)

-- | Connect, wait for the controller to accept the PIN, and read the
-- version. A version the controller answered for but that cannot be read
-- leaves the session open for reads. A version read that ended the
-- connection, as one that got no answer in time does, fails the opening, so
-- that a caller tells a controller it may ask again from one on other
-- software: the connection is closed, and its failure returned. An
-- exception during the version read closes the connection too.
open :: Pace -> Host -> Port -> Pin -> IO (Either Failure Session)
open pace host port pin = andThen (C.open pace host port pin) $ \l ->
  (readSoftware l `onException` C.close l) >>= \case
    Left (Failed e) ->
      C.ended l >>= \case
        Just _ -> Left e <$ C.close l
        Nothing -> pure (Right (Session l (Left (Failed e))))
    v -> pure (Right (Session l v))

close :: Session -> IO ()
close = C.close . sessionLink

-- | Why the session ended, if it has.
ended :: Session -> IO (Maybe String)
ended = C.ended . sessionLink

-- | Open a session, run an action, close it again.
withSession :: Pace -> Host -> Port -> Pin -> (Session -> IO a) -> IO (Either Failure a)
withSession pace host port pin action =
  bracket (open pace host port pin) (either (const (pure ())) close) $
    either (pure . Left) (fmap Right . action)

-- | @N2_SYSTEM_INFO@, which Kunde level shows.
systemInfo :: SettingId
systemInfo = SettingId "4754"

readSoftware :: C.Session -> IO (Either Unread WebVersion)
readSoftware l = either (Left . Failed) softwareOf <$> askForOn setting l (SettingDetail systemInfo)

-- | The version @N2_SYSTEM_INFO@ prints.
softwareOf :: Setting -> Either Unread WebVersion
softwareOf st = case settingValue st of
  SettingInfo rows
    | (t : _) <- [t | InfoCells ["Software Version", t] <- rows] ->
        maybe (Left (Unspelled t)) Right (webVersion t)
  _ -> Left (NoVersionRow st)

-- | A session on the software the table describes; see 'writable'.
newtype Writable = Writable {writableSession :: Session}

-- | The session, if it read the software the table describes, series, major
-- and minor; the page states no patch. Another session would answer the
-- same: the controller answered the version read, or 'open' would have
-- failed.
writable :: Session -> Either (Mismatch Unread WebVersion) Writable
writable s = Writable s <$ checked webAgreement navigator10Software (sessionSoftware s)

-- | Send a query and return every message that arrived until its reply, the
-- reply last, redacted but otherwise verbatim. This is what a capture keeps.
ask :: Session -> Query -> IO (Either Failure [Value])
ask = askOn . sessionLink

askOn :: C.Session -> Query -> IO (Either Failure [Value])
askOn l q = exchange l (queryJSON q) (isJust . replyTo q)

-- | Send a query and read its answer; a refusal is a 'Refused'.
askFor :: (Value -> Maybe a) -> Session -> Query -> IO (Either Failure a)
askFor parse = askForOn parse . sessionLink

askForOn :: (Value -> Maybe a) -> C.Session -> Query -> IO (Either Failure a)
askForOn parse l q = andThen (askOn l q) $ \ms -> pure $
  -- the answer is last
  case reverse ms of
    [] -> Left NoAnswer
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
