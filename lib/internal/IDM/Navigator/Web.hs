-- |
-- Module      :  IDM.Navigator.Web
-- Description :  The vocabulary of the Navigator's web backend
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The web interface of a Navigator 10 is a single-page application; every
-- value it shows arrives as JSON over a websocket on port 61220. The protocol is
-- undocumented. What is known of it comes from the controller's own JavaScript
-- and from what the controller answered; see
-- @doc\/verification\/2026-09-20-webapi.md@.
--
-- A request names a controller and a command. The commands that read are
-- @overview@, @detail@ and @traverse@, and 'Query' can express nothing else
-- ("IDM.Navigator.Web.Query" says why). The writes, which the hidden
-- "IDM.Navigator.Web.Level.Internal" and "IDM.Navigator.Web.Clock.Internal"
-- send, are each a change of the hidden "IDM.Navigator.Web.Change",
-- rendered there from a command of its own, @save@, and only the hidden
-- "IDM.Navigator.Web.Connection" sends a query or a change.
-- A response is an object with a single key, the controller's last dotted
-- segment followed by the command, capitalized, unless the command is
-- @overview@: @settingDetail@, @graphTraverse@, @status@.
--
-- A response the parsers here do not recognize is handed back whole rather
-- than read as empty.
module IDM.Navigator.Web
  ( -- * Requests
    SettingId (..),
    settingsRoot,

    -- * Settings by name
    n2SystemInfo,
    n2Sensors,
    n2EvrOverview,
    n2ModulationOverview,
    n2PvPower,
    n2Gltmon,
    n2ServiceInfo,
    n2LogHistory,
    n2CodeEntryExpert,
    n2SetDateTime,

    -- * Queries
    GraphId (..),
    Span (..),

    -- ** Whole seconds, as a span states them
    PositiveSeconds,
    positiveSeconds,
    positiveSecondsOf,
    NonNegativeSeconds,
    nonNegativeSeconds,
    nonNegativeSecondsOf,
    WholeSeconds (..),
    toDuration,

    -- ** Other queries
    StatisticType (..),
    Query (..),
    queryJSON,
    parseQuery,
    answerKey,
    Response (..),
    replyTo,

    -- * Status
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

    -- * The heat pump's request
    Operation (..),
    OperationMode (..),
    Reason (..),
    Circuit (..),
    circuitLetter,
    circuitOfLetter,
    operation,
    operationModeNumber,
    reasonBits,
    reasonBit,
    reasonKey,

    -- * Settings
    ParameterId (..),
    Setting (..),
    SettingValue (..),
    Choice (..),
    InfoRow (..),
    InfoValue (..),
    setting,
    infoRows,

    -- * Captures
    redact,
  )
where

import IDM.Navigator.Duration (NonNegativeSeconds, PositiveSeconds, WholeSeconds (..), nonNegativeSeconds, nonNegativeSecondsOf, positiveSeconds, positiveSecondsOf, toDuration)
import IDM.Navigator.Web.Operation
import IDM.Navigator.Web.Query
import IDM.Navigator.Web.Redact
import IDM.Navigator.Web.Setting
import IDM.Navigator.Web.Status
