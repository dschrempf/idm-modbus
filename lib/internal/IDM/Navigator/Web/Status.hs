{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Status
-- Description :  The user level, the clock and the notices the web backend reports
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The payloads of @status@ and @notification@ answers: the controller's
-- user level and clock, the notifications standing, and the display's log
-- of notices.
module IDM.Navigator.Web.Status
  ( -- * Status
    UserLevel (..),
    OtherLevel,
    otherLevelNumber,
    userLevel,
    userLevelNumber,
    Status (..),
    status,

    -- * Notifications
    NotificationCode (..),
    Notification (..),
    QuitType (..),
    notifications,
    userLevelNotice,

    -- ** The display's log
    NoticeLog (..),
    LoggedNotice (..),
    noticeLog,
    noticeTimeText,
    parseNoticeTime,
  )
where

import Data.Aeson (Value (..), (.:), (.:?))
import Data.Aeson.Types (parseMaybe, withObject)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (LocalTime, defaultTimeLocale, formatTime, parseTimeM, utc, utcToLocalTime)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import IDM.Navigator.Named (NoticeCode (..))

-- | Who the controller takes the web interface to be. The house document on
-- the codes names three levels; the captures have seen 0 and 2 only.
data UserLevel
  = -- | the customer level, "Kundenebene"; no code
    Customer
  | -- | the installer level, "Fachmannebene"; the code of the hour,
    -- 'IDM.Navigator.Web.Level.installerCode'
    Installer
  | OtherLevel OtherLevel
  deriving (Show, Eq)

-- | A level neither 'Customer' nor 'Installer', which only
-- 'IDM.Navigator.Web.userLevel' builds.
newtype OtherLevel = MkOtherLevel Int
  deriving (Show, Eq)

-- | The number the controller sends for the level.
otherLevelNumber :: OtherLevel -> Int
otherLevelNumber (MkOtherLevel n) = n

-- | The level the controller sends as the number given.
userLevel :: Int -> UserLevel
userLevel n = fromMaybe (OtherLevel (MkOtherLevel n)) (find ((== n) . userLevelNumber) [Customer, Installer])

-- | The number the controller sends for the level, the inverse of
-- 'userLevel'.
userLevelNumber :: UserLevel -> Int
userLevelNumber l = case l of
  Customer -> 0
  Installer -> 2
  OtherLevel o -> otherLevelNumber o

-- | The controller's @status@ overview: its user level and its clock.
data Status = Status
  { statusUserLevel :: UserLevel,
    -- | the controller's wall clock. It sends milliseconds since 1970 as if
    -- local time were UTC.
    statusClock :: LocalTime,
    -- | @jsonVersion@; the captures have seen 11
    statusProtocol :: Int
  }
  deriving (Show, Eq)

-- | Read the payload of a @status@ answer.
status :: Value -> Maybe Status
status = parseMaybe $ withObject "status" $ \o -> do
  level <- o .: "userlevel"
  millis <- o .: "timestamp"
  version <- o .: "jsonVersion"
  pure
    Status
      { statusUserLevel = userLevel level,
        statusClock = utcToLocalTime utc (posixSecondsToUTCTime (fromInteger millis / 1000)),
        statusProtocol = version
      }

-- | A notification is acknowledged by its code, as the list gave it.
newtype NotificationCode = NotificationCode Text
  deriving (Show, Eq)

-- | A notification that is still standing.
data Notification = Notification
  { notificationCode :: NotificationCode,
    -- | the translation key, e.g. @N2_USERLEVELACTIVE@
    notificationText :: Text,
    notificationQuitType :: QuitType
  }
  deriving (Show, Eq)

-- | How a notification is acknowledged, by its @quitType@; the captures
-- have seen 2 and 4.
data QuitType
  = -- | 2: the web interface acknowledges it with @remindMeLater@ set
    RemindMeLater
  | -- | another type, by its number, acknowledged here with @remindMeLater@
    -- cleared
    OtherQuitType Int
  deriving (Show, Eq)

quitTypeOf :: Int -> QuitType
quitTypeOf n = if n == 2 then RemindMeLater else OtherQuitType n

-- | Read the payload of a @notification@ answer: the notifications standing;
-- 'noticeLog' reads the history.
notifications :: Value -> Maybe [Notification]
notifications = parseMaybe $ withObject "notification" $ \o -> do
  current <- o .: "current"
  traverse one current
  where
    one = withObject "current" $ \n ->
      Notification
        <$> (NotificationCode <$> n .: "code")
        <*> n .: "textEnum"
        <*> (quitTypeOf <$> n .: "quitType")

-- | The display's log of notices, the @history@ of a @notification@ answer,
-- its last 100.
data NoticeLog
  = -- | the answer holds no @history@: the level did not reach it, which only
    -- the installer level does. It does not say that the log is empty.
    LogWithheld
  | -- | the notices, newest first, as the answer orders them
    Logged [LoggedNotice]
  deriving (Show, Eq)

-- | A notice of the display's log.
data LoggedNotice = LoggedNotice
  { -- | @code@, a number here where 'Notification' holds a string
    loggedCode :: NoticeCode,
    -- | @textEnum@, the translation key, e.g. @N2_ZENOTCONN@
    loggedText :: Text,
    -- | @textEnum2@, where given
    loggedText2 :: Maybe Text,
    -- | @info@, where given: on 999 and 20999 the code of the notice they
    -- close
    loggedInfo :: Maybe Text,
    -- | @dateTime@, the controller's local time, to the second
    loggedAt :: LocalTime
  }
  deriving (Show, Eq)

-- | Read the payload of a @notification@ answer: the display's log.
noticeLog :: Value -> Maybe NoticeLog
noticeLog = parseMaybe $ withObject "notification" $ \o ->
  o .:? "history" >>= maybe (pure LogWithheld) (fmap Logged . traverse one)
  where
    one = withObject "history" $ \n ->
      LoggedNotice
        <$> (NoticeCode <$> n .: "code")
        <*> n .: "textEnum"
        <*> n .:? "textEnum2"
        <*> n .:? "info"
        <*> (n .: "dateTime" >>= parseNoticeTime)

-- | A logged notice's time, as the controller writes it.
noticeTimeText :: LocalTime -> Text
noticeTimeText = T.pack . formatTime defaultTimeLocale noticeTimeFormat

-- | Read what 'noticeTimeText' writes.
parseNoticeTime :: (MonadFail m) => Text -> m LocalTime
parseNoticeTime t = maybe (fail ("not a time of a notice: " <> T.unpack t)) pure (parseTimeM False defaultTimeLocale noticeTimeFormat (T.unpack t))

-- | @2026-12-15 01:52:40@.
noticeTimeFormat :: String
noticeTimeFormat = "%Y-%m-%d %H:%M:%S"

-- | The notice the controller raises while a code level is open. Acknowledging
-- it is how the web interface leaves the level.
userLevelNotice :: Text
userLevelNotice = "N2_USERLEVELACTIVE"
