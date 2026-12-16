{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}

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
-- @overview@, @detail@ and @traverse@, and 'Query' can express nothing else:
-- 'queryJSON' spells a command only from a type private to this module, with
-- a constructor for each of the three, so that a new 'Query' cannot render
-- @save@ or @execute@. Each query states its controller, its command and
-- their data once, from which 'queryJSON' renders its request, 'parseQuery'
-- reads one back, and 'answerKey' spells the key of its answer. The writes,
-- which "IDM.Navigator.Web.Level" and "IDM.Navigator.Web.Clock" send, are
-- each a change of the hidden "IDM.Navigator.Web.Change", rendered there
-- from a command of its own, @save@, and only the hidden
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
    -- $named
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
    redacted,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard, unless)
import Data.Aeson (FromJSON, Value (..), (.:), (.:?), (.=))
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Pair, Parser, parseMaybe, withObject)
import Data.Bits (bit, finiteBitSize, testBit)
import Data.Char (chr, isDigit, isHexDigit)
import Data.List (find)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Read as TR
import Data.Time (LocalTime, defaultTimeLocale, formatTime, parseTimeM, utc, utcToLocalTime)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Duration (NonNegativeSeconds, PositiveSeconds, WholeSeconds (..), nonNegativeSeconds, nonNegativeSecondsOf, positiveSeconds, positiveSecondsOf, toDuration)
import IDM.Navigator.Named (NoticeCode (..))
import IDM.Navigator.Register (ParameterId (..))
import IDM.Navigator.Table (myIdmAddress)
import IDM.Navigator.Table.Parse (settingIdOf)
import IDM.Navigator.Web.Envelope (Controller (..), Envelope (..), answerKeyOf, controllerName, parseEnvelope, request)
import IDM.Navigator.Web.Types (OtherLevel (..), SettingId (..), UserLevel (..), otherLevelNumber)
import Text.Read (readMaybe)

settingsRoot :: SettingId
settingsRoot = SettingId "-1"

-- $named
-- The settings this package reads or writes, each named after the
-- manufacturer's identifier, @N2_SENSORS@ as 'n2Sensors'. The ids are those
-- of the settings tree on the software the table describes, written by hand
-- in @data\/navigator-10-settings.tsv@ and taken from it when this module is
-- compiled; @tools\/transcribe.py@ refuses one that a walk of the tree on
-- that software names otherwise. Nothing says that they hold on another
-- software. Some answer at
-- installer level only, and at customer level a @detail@ of them stalls or is
-- refused (@doc\/web-backend.md@).

-- | @N2_SYSTEM_INFO@, the page that prints the software, at customer level.
n2SystemInfo :: SettingId
n2SystemInfo = SettingId $$(settingIdOf "N2_SYSTEM_INFO")

-- | @N2_SENSORS@, the sensor values, the refrigerant circuit's among them.
n2Sensors :: SettingId
n2Sensors = SettingId $$(settingIdOf "N2_SENSORS")

-- | @N2_EVR_OVERVIEW@, the expansion valve; at installer level only.
n2EvrOverview :: SettingId
n2EvrOverview = SettingId $$(settingIdOf "N2_EVR_OVERVIEW")

-- | @N2_MODULATION_OVERVIEW@, the inverter; at installer level only.
n2ModulationOverview :: SettingId
n2ModulationOverview = SettingId $$(settingIdOf "N2_MODULATION_OVERVIEW")

-- | @N2_PV_POWER@, the PV control's page.
n2PvPower :: SettingId
n2PvPower = SettingId $$(settingIdOf "N2_PV_POWER")

-- | @N2_GLTMON@, the register page; at installer level only.
n2Gltmon :: SettingId
n2Gltmon = SettingId $$(settingIdOf "N2_GLTMON")

-- | @N2_SERVICE_INFO@; at installer level only.
n2ServiceInfo :: SettingId
n2ServiceInfo = SettingId $$(settingIdOf "N2_SERVICE_INFO")

-- | @N2_LOG_HISTORY@, the controller's log, which dates a restart; at
-- installer level only, and refused at customer level.
n2LogHistory :: SettingId
n2LogHistory = SettingId $$(settingIdOf "N2_LOG_HISTORY")

-- | @N2_CODE_ENTRY_EXPERT@, at the root of the settings tree, the item of
-- type @actioncode@ the code of the installer level is saved into.
n2CodeEntryExpert :: SettingId
n2CodeEntryExpert = SettingId $$(settingIdOf "N2_CODE_ENTRY_EXPERT")

-- | @N2_SETDATETIME@, of type @setdt@, at customer level: the controller's
-- clock, which "IDM.Navigator.Web.Clock" sets.
n2SetDateTime :: SettingId
n2SetDateTime = SettingId $$(settingIdOf "N2_SETDATETIME")

-- | A graph, as @graph@\/@overview@ numbers it.
newtype GraphId = GraphId Int
  deriving (Show, Eq)

-- | How much of a graph's history to ask for. The web interface's own tabs
-- give no @toSecs@, which ends the span now.
data Span = Span
  { -- | @fromSecs@: how far back from now the span reaches
    spanFromSeconds :: PositiveSeconds,
    -- | @stepSecs@: the resolution; 0 lets the controller choose it
    spanStepSeconds :: NonNegativeSeconds,
    -- | @toSecs@, where given: how far back from now the span ends, 0 now,
    -- and nearer than @fromSecs@ by convention, which @idm-web@ checks
    spanToSeconds :: Maybe NonNegativeSeconds
  }
  deriving (Show, Eq)

-- | A statistic, by the @type@ @statistic@\/@overview@ gives it: 6 the heat
-- quantities, 0 the runtimes, 3 the energy management.
newtype StatisticType = StatisticType Int
  deriving (Show, Eq)

-- | Every request this library can send on its own. The write commands,
-- @save@ and @execute@, have no constructor, and neither have the two reads
-- that open the relay test and ask for user level 4. The pages are those of
-- the web interface, each asked as the interface asks it.
data Query
  = StatusOverview
  | NotificationOverview
  | SettingOverview SettingId
  | -- | a read: the web interface asks it of each item it opens, and acts
    -- only on a later @save@ or @execute@. Of the controls, only the @execute@
    -- item @N2_PING@ has been asked, and it answered with its detail.
    SettingDetail SettingId
  | GraphOverview
  | -- | every channel that could be plotted, whether or not a graph holds it
    GraphTraverse
  | GraphDetail GraphId Span
  | -- | the system page: the heat pump, the buffer, the hot water, the
    -- circuits, the energy flow
    SystemOverview
  | -- | a heating circuit's page, by the letter the system page lists it by
    HeatingCircuitDetail Circuit
  | HomeOverview
  | HomeDetail
  | -- | the fresh water station's page
    FreshwaterDetail
  | -- | the heat pump's performance page
    PerformanceDetail
  | EnergyFlowOverview
  | -- | the statistics there are, each by its type
    StatisticOverview
  | -- | a statistic, every period at once, the cumulative @total@ among them
    StatisticDetail StatisticType
  | WeatherDetail
  deriving (Show, Eq)

-- | A query as its request spells it: the controller, the command and its
-- data. 'queryJSON' renders it, 'answerKey' spells its answer's key from it,
-- and 'parseQuery' reads it back.
data Shape = Shape
  { shapeController :: Controller,
    shapeCommand :: Command,
    shapeData :: [Pair]
  }

queryShape :: Query -> Shape
queryShape q = case q of
  StatusOverview -> Shape StatusController Overview []
  NotificationOverview -> Shape NotificationController Overview []
  SettingOverview i -> Shape SettingController Overview (onSetting i)
  SettingDetail i -> Shape SettingController Detail (onSetting i)
  GraphOverview -> Shape GraphController Overview []
  GraphTraverse -> Shape GraphController Traverse []
  GraphDetail (GraphId g) (Span from step to) ->
    Shape GraphController Detail (["id" .= g, "fromSecs" .= wholeSeconds from, "stepSecs" .= wholeSeconds step] <> maybe [] (\t -> ["toSecs" .= wholeSeconds t]) to)
  SystemOverview -> Shape SystemController Overview []
  HeatingCircuitDetail c -> Shape HeatingCircuitController Detail ["hcId" .= circuitLetter c]
  HomeOverview -> Shape HomeController Overview []
  HomeDetail -> Shape HomeController Detail []
  FreshwaterDetail -> Shape FreshwaterController Detail []
  PerformanceDetail -> Shape PerformanceController Detail []
  EnergyFlowOverview -> Shape EnergyFlowController Overview []
  StatisticOverview -> Shape StatisticController Overview []
  StatisticDetail (StatisticType t) -> Shape StatisticController Detail (["statisticType" .= t] <> everyPeriod)
  WeatherDetail -> Shape WeatherController Detail []
  where
    onSetting (SettingId i) = ["settingId" .= i]

-- | What a statistic's detail asks besides its type: period 0 answers with
-- every period at once.
everyPeriod :: [Pair]
everyPeriod = ["periodType" .= (0 :: Int), "statisticSubType" .= Null]

-- | The request of a query, the only way this module builds one.
queryJSON :: Query -> Value
queryJSON q = request (shapeController s) (commandText (shapeCommand s)) (shapeData s)
  where
    s = queryShape q

-- | Read a request as 'queryJSON' writes it, and only so: its controller
-- and command name the query, and its data the query's arguments; a request
-- that holds more, or other than the query writes, is none.
parseQuery :: Value -> Parser Query
parseQuery v = do
  q <- readQuery v
  q <$ unless (queryJSON q == v) (fail ("a request otherwise than the query writes it: " <> show v))

-- | The query a request's controller and command name, with the arguments
-- its data gives.
readQuery :: Value -> Parser Query
readQuery v = do
  e <- parseEnvelope v
  let d = envelopeData e
      field k = d .: k
      name = T.unpack (controllerName (envelopeController e)) <> " " <> T.unpack (envelopeCommand e)
  command <- maybe (fail ("not a command of a query: " <> name)) pure (find ((== envelopeCommand e) . commandText) [minBound .. maxBound])
  case (envelopeController e, command) of
    (StatusController, Overview) -> pure StatusOverview
    (NotificationController, Overview) -> pure NotificationOverview
    (SettingController, Overview) -> SettingOverview . SettingId <$> field "settingId"
    (SettingController, Detail) -> SettingDetail . SettingId <$> field "settingId"
    (GraphController, Overview) -> pure GraphOverview
    (GraphController, Traverse) -> pure GraphTraverse
    (GraphController, Detail) -> GraphDetail <$> (GraphId <$> field "id") <*> (Span <$> (field "fromSecs" >>= checked positiveSeconds) <*> (field "stepSecs" >>= checked nonNegativeSeconds) <*> (d .:? "toSecs" >>= traverse (checked nonNegativeSeconds)))
    (SystemController, Overview) -> pure SystemOverview
    (HeatingCircuitController, Detail) -> field "hcId" >>= maybe (fail "not a circuit") (pure . HeatingCircuitDetail) . circuitOfLetter
    (HomeController, Overview) -> pure HomeOverview
    (HomeController, Detail) -> pure HomeDetail
    (FreshwaterController, Detail) -> pure FreshwaterDetail
    (PerformanceController, Detail) -> pure PerformanceDetail
    (EnergyFlowController, Overview) -> pure EnergyFlowOverview
    (StatisticController, Overview) -> pure StatisticOverview
    (StatisticController, Detail) -> StatisticDetail . StatisticType <$> field "statisticType"
    (WeatherController, Detail) -> pure WeatherDetail
    _ -> fail ("not a query: " <> name)
  where
    checked :: (Integer -> Maybe a) -> Integer -> Parser a
    checked whole n = maybe (fail (show n <> ": not the seconds a span takes")) pure (whole n)

-- | The commands a request of this module may name: the three reads, and no
-- @save@ or @execute@.
data Command
  = Overview
  | Detail
  | Traverse
  deriving (Eq, Enum, Bounded)

commandText :: Command -> Text
commandText command = case command of
  Overview -> "overview"
  Detail -> "detail"
  Traverse -> "traverse"

-- | The key the answer to a query arrives under, by the rule of
-- 'answerKeyOf': @settingDetail@, @graphTraverse@, @status@.
answerKey :: Query -> K.Key
answerKey q = answerKeyOf (shapeController s) (commandText (shapeCommand s))
  where
    s = queryShape q

-- | What a message says to the query it answers.
data Response
  = -- | the payload under the query's 'answerKey'
    Answered Value
  | -- | @setting item [N] is not accessible!@: the user level does not reach
    -- the setting. It arrives under @setting@, for a detail as well, and only
    -- its text names the setting.
    Inaccessible SettingId
  deriving (Show, Eq)

-- | What the message says to the query, if it is the reply to it.
replyTo :: Query -> Value -> Maybe Response
replyTo q (Object o) = answered <|> refused
  where
    answered = do
      a <- KM.lookup (answerKey q) o
      Answered a <$ guard (maybe True ($ a) (naming q))
    refused = do
      i <- case q of
        SettingOverview i -> Just i
        SettingDetail i -> Just i
        _ -> Nothing
      let SettingId t = i
          noted = withObject "setting" $ \x -> x .: "note" >>= withObject "note" (.: "text")
      text <- KM.lookup "setting" o >>= parseMaybe noted
      Inaccessible i <$ guard (text == "setting item [" <> t <> "] is not accessible!")
replyTo _ _ = Nothing

-- | Whether a payload under the query's key answers this very query, for the
-- queries whose answer says.
naming :: Query -> Maybe (Value -> Bool)
naming q = case q of
  StatusOverview -> Nothing
  NotificationOverview -> Nothing
  SettingOverview i -> Just (namesSetting i)
  SettingDetail i -> Just (namesSetting i)
  GraphOverview -> Nothing
  GraphTraverse -> Nothing
  GraphDetail g s -> Just (namesGraph g s)
  SystemOverview -> Nothing
  -- a circuit's page and a statistic name themselves
  HeatingCircuitDetail c -> Just (names "heatingcircuitDetail" "id" (circuitLetter c))
  HomeOverview -> Nothing
  HomeDetail -> Nothing
  FreshwaterDetail -> Nothing
  PerformanceDetail -> Nothing
  EnergyFlowOverview -> Nothing
  StatisticOverview -> Nothing
  StatisticDetail (StatisticType t) -> Just (names "statisticDetail" "type" t)
  WeatherDetail -> Nothing
  where
    names :: (Eq a, FromJSON a) => String -> K.Key -> a -> Value -> Bool
    names what key x = holds $ withObject what $ \o -> (== x) <$> o .: key
    namesSetting (SettingId i) = holds $ withObject "setting" $ \o -> (== i) <$> o .: "id"
    -- the answer names its graph only by the name @graphs@ gives the id, and
    -- its span by the instants it reaches from and to. @graphs@ may give the
    -- name no id, as for graph 2 at customer level, or several: an answer
    -- whose name it lacks is taken on its span alone, as a session has one
    -- query in flight.
    namesGraph (GraphId g) (Span from step to) = holds $ withObject "graphDetail" $ \o -> do
      name <- o .: "name"
      graphs <- o .: "graphs" >>= mapM (withObject "graph" $ \x -> (,) <$> x .: "name" <*> x .: "id")
      navigation <- o .: "navigation"
      reached <- (-) <$> navigation .: "to" <*> navigation .: "from"
      stepped <- navigation .: "step"
      let ids = [i | (n, i) <- graphs, n == (name :: Text)]
          whole :: (WholeSeconds a) => a -> Integer
          whole = toInteger . wholeSeconds
      pure ((null ids || g `elem` ids) && reached == whole from - maybe 0 whole to && stepped == whole step)
    holds p = fromMaybe False . parseMaybe p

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

-- | What the heat pump does, and why: @heatpump@ of the @system@ overview,
-- where the web interface's JavaScript reads it (@Jf@ in
-- @main-7UP7UE6I.js@ of 20.24-2608).
data Operation = Operation
  { operationMode :: OperationMode,
    -- | the bits of @info@, lowest first. The controller sends no @info@ at
    -- rest, read here as no bit.
    operationReasons :: [Reason]
  }
  deriving (Show, Eq)

-- | @operationMode@, by the text the web interface prints for it.
data OperationMode
  = -- | 0, @RD_READY@
    Ready
  | -- | 1, @RD_OPERATING_MODE_HEATING@
    Heating
  | -- | 2, @RD_ACTIVE_COOLING@
    Cooling
  | -- | 4, @RD_HOT_WATER@
    HotWater
  | -- | 8, @RD_OPERATING_MODE_DEFROST@
    Defrost
  | OtherMode Int
  deriving (Show, Eq)

operationModeOf :: Int -> OperationMode
operationModeOf n = fromMaybe (OtherMode n) (find ((== n) . operationModeNumber) [Ready, Heating, Cooling, HotWater, Defrost])

-- | The number the controller sends for the mode, the inverse of reading it.
operationModeNumber :: OperationMode -> Int
operationModeNumber m = case m of
  Ready -> 0
  Heating -> 1
  Cooling -> 2
  HotWater -> 4
  Defrost -> 8
  OtherMode n -> n

-- | A bit of @info@, by the translation key the web interface prints for it
-- ('reasonKey'). A key may name a bit in more than one mode, and a different
-- bit in each ('reasonBits').
data Reason
  = -- | "No Request", though a bit
    NoInfo
  | ExternalDI
  | ExternalBus
  | -- | "System Cooling"
    SystemCooling
  | PV
  | FrostProtection
  | CircuitRequest Circuit
  | SystemOff
  | ION
  | HeatingBooster
  | SingleCharge
  | SingleBoostCharge
  | Schedule
  | ScheduleBoost
  | ComfortCharge
  | Cascade
  | HotWaterBooster
  | -- | a bit the web interface does not name in the mode, by its value: 1
    -- in every mode, which it clears before it counts the bits, and every
    -- bit in a mode it has no table for
    Unnamed Int
  deriving (Show, Eq)

-- | A heating circuit, A to G as the controller letters them.
data Circuit = CircuitA | CircuitB | CircuitC | CircuitD | CircuitE | CircuitF | CircuitG
  deriving (Show, Eq, Ord, Enum, Bounded)

-- | The letter the controller gives the circuit.
circuitLetter :: Circuit -> Text
circuitLetter c = T.singleton (toEnum (fromEnum 'A' + fromEnum c))

-- | The circuit of the letter, the inverse of 'circuitLetter'.
circuitOfLetter :: Text -> Maybe Circuit
circuitOfLetter t = find ((== t) . circuitLetter) [minBound .. maxBound]

-- | The bits the web interface names in a mode, by their value.
reasonBits :: OperationMode -> [(Int, Reason)]
reasonBits m = case m of
  Heating ->
    [(2, NoInfo), (4, ExternalDI), (8, ExternalBus), (16, SystemCooling), (32, PV), (64, FrostProtection)]
      <> circuits
      <> [(16384, SystemOff), (32768, ION), (65536, HeatingBooster)]
  Cooling ->
    [(2, NoInfo), (4, ExternalDI), (8, ExternalBus), (16, PV)]
      <> circuits
      <> [(16384, SystemOff), (32768, ION)]
  HotWater ->
    [ (2, SingleCharge),
      (4, SingleBoostCharge),
      (8, ExternalDI),
      (16, ExternalBus),
      (32, PV),
      (64, SystemCooling),
      (128, Schedule),
      (256, ScheduleBoost),
      (512, SystemOff),
      (1024, ComfortCharge),
      (2048, ION),
      (4096, Cascade),
      (8192, HotWaterBooster)
    ]
  _ -> []
  where
    circuits = zip (iterate (* 2) 128) (map CircuitRequest [minBound .. maxBound])

-- | The translation key the web interface prints for a reason.
reasonKey :: Reason -> Maybe Text
reasonKey r = case r of
  NoInfo -> Just "RD_REQ_NO_INFO"
  ExternalDI -> Just "RD_REQ_EXTERNAL_DI"
  ExternalBus -> Just "RD_REQ_EXTERNAL_BUS"
  SystemCooling -> Just "RD_REQ_ISC"
  PV -> Just "RD_REQ_PV"
  FrostProtection -> Just "RD_REQ_FROST_PROT"
  CircuitRequest c -> Just ("RD_REQ_HK_" <> circuitLetter c)
  SystemOff -> Just "RD_REQ_SYS_OFF"
  ION -> Just "RD_REQ_ION"
  HeatingBooster -> Just "RD_REQ_HEATING_BOOSTER"
  SingleCharge -> Just "RD_REQ_SINGLE_LOADING"
  SingleBoostCharge -> Just "RD_REQ_SINGLE_LOADING_BOOST"
  Schedule -> Just "RD_REQ_SCHEDULE"
  ScheduleBoost -> Just "RD_REQ_SCHEDULE_BOOST"
  ComfortCharge -> Just "RD_REQ_DHW_COMFORT"
  Cascade -> Just "RD_REQ_CASCADE"
  HotWaterBooster -> Just "RD_REQ_DHW_BOOSTER"
  Unnamed _ -> Nothing

-- | The bit of @info@ a reason stands for in the mode, the inverse of
-- 'reasonBits'.
reasonBit :: OperationMode -> Reason -> Maybe Int
reasonBit m r = case r of
  Unnamed b -> Just b
  _ -> lookup r [(named, b) | (b, named) <- reasonBits m]

-- | Read the payload of a @system@ answer.
operation :: Value -> Maybe Operation
operation = parseMaybe $ withObject "system" $ \o -> o .: "heatpump" >>= withObject "heatpump" heatPump
  where
    heatPump h = do
      mode <- operationModeOf <$> h .: "operationMode"
      info <- fromMaybe 0 <$> h .:? "info"
      pure (Operation mode (reasonsOf mode info))
    reasonsOf :: OperationMode -> Int -> [Reason]
    reasonsOf mode info =
      [ fromMaybe (Unnamed b) (lookup b (reasonBits mode))
      | i <- [0 .. finiteBitSize info - 1],
        testBit info i,
        let b = bit i
      ]

-- | A setting of the settings tree, as its @detail@ answers it.
data Setting = Setting
  { settingId :: SettingId,
    -- | the translation key, e.g. @N2_SENSORS@
    settingName :: Text,
    -- | the parameter list's identifier, where the controller sends one,
    -- which joins the setting to its register's 'registerParameter'
    settingParameter :: Maybe ParameterId,
    settingValue :: SettingValue
  }
  deriving (Show, Eq)

-- | A value by the @type@ the controller gives it.
data SettingValue
  = SettingFloat Double
  | SettingInt Integer
  | SettingBool Bool
  | SettingChoice Choice
  | -- | a table of live readings, one row per line of the page
    SettingInfo [InfoRow]
  | -- | a type this module does not read, and the whole detail
    SettingOther Text Value
  deriving (Show, Eq)

-- | The chosen entry of a list. A language is chosen by key, everything the
-- captures have seen else by number.
data Choice
  = ChoiceIndex Integer
  | ChoiceKey Text
  deriving (Show, Eq)

-- | A row of an info table. The sensor pages print four cells, the other
-- tables what they please.
data InfoRow
  = InfoReading
      { -- | the sensor designator, e.g. @B86v@
        infoDesignator :: Maybe Text,
        infoLabel :: Text,
        infoValue :: InfoValue,
        infoUnit :: Text
      }
  | -- | the cells of a row in any other shape, markup removed
    InfoCells [Text]
  deriving (Show, Eq)

-- | A value as the page prints it, at the precision the page prints.
data InfoValue
  = InfoNumber Double
  | InfoText Text
  deriving (Show, Eq)

-- | Read the payload of a @settingDetail@ answer.
setting :: Value -> Maybe Setting
setting v = flip parseMaybe v $ withObject "settingDetail" $ \o -> do
  i <- o .: "id"
  name <- o .: "name"
  param <- o .:? "param"
  kind <- o .: "type"
  value <- settingValueOf kind o <|> pure (SettingOther kind v)
  pure
    Setting
      { settingId = SettingId i,
        settingName = name,
        settingParameter = ParameterId <$> param,
        settingValue = value
      }
  where
    settingValueOf :: Text -> KM.KeyMap Value -> Parser SettingValue
    settingValueOf kind o = case kind of
      "float" -> SettingFloat <$> o .: "value"
      "int" -> SettingInt <$> o .: "value"
      "bool" -> SettingBool <$> o .: "value"
      "chooselist" ->
        SettingChoice
          <$> ((ChoiceIndex <$> o .: "value") <|> (ChoiceKey <$> o .: "value"))
      "info" -> SettingInfo . infoRows <$> o .: "value"
      _ -> fail "unknown type"

-- | The rows of an info table. The page is HTML, one @tr@ per row and one @td@
-- per cell, and nothing outside a row is a value.
infoRows :: Text -> [InfoRow]
infoRows = map (row . cells . fst . T.breakOn "</tr>") . drop 1 . T.splitOn "<tr"
  where
    -- a cell opens with a tag that may carry attributes, @<td colspan = "4">@
    cells = map (T.strip . decodeEntities . stripTags . T.drop 1 . T.dropWhile (/= '>')) . drop 1 . T.splitOn "<td"
    row [d, l, v, u]
      | not (T.null l) = InfoReading (if T.null d then Nothing else Just d) l (valueOf v) u
    row cs = InfoCells cs
    valueOf t = maybe (InfoText t) InfoNumber (readMaybe (T.unpack t))
    stripTags t = case T.breakOn "<" t of
      (before, rest)
        | T.null rest -> before
        | otherwise -> before <> stripTags (T.drop 1 (T.dropWhile (/= '>') rest))

-- | Replace an entity a cell may hold: a no-break space, which a label holds
-- only to keep its words on one line, and the escapes of markup. The controller
-- also writes @&nbsp@ without its semicolon, as browsers accept. Any other
-- entity stays as it is.
decodeEntities :: Text -> Text
decodeEntities t = case T.breakOn "&" t of
  (before, rest)
    | T.null rest -> before
    | otherwise ->
        let s = T.drop 1 rest
         in before <> maybe ("&" <> decodeEntities s) (\(c, more) -> c <> decodeEntities more) (named s <|> numeric s)
  where
    named s = listToMaybe [(c, more) | (n, c) <- names, Just more <- [T.stripPrefix n s]]
    names =
      [ ("nbsp;", " "),
        ("nbsp", " "),
        ("amp;", "&"),
        ("lt;", "<"),
        ("gt;", ">"),
        ("quot;", "\""),
        ("apos;", "'")
      ]
    numeric s = do
      body <- T.stripPrefix "#" s
      (n, more) <- either (const Nothing) Just $ case T.uncons body of
        Just (x, hex) | x `elem` ['x', 'X'] -> TR.hexadecimal hex
        _ -> TR.decimal body
      more' <- T.stripPrefix ";" more
      guard (n <= (0x10FFFF :: Integer))
      pure (T.singleton (chr (fromInteger n)), more')

-- | Strip a response of what identifies the machine: the code that opens the controller and the mainboard's serial number,
-- the myIDM identifier and the MAC address, in keys and values alike, and the
-- session identifier the controller stamps on every message, at any depth. The
-- marker stays, so a reader can tell a removal from an absence, and a redacted
-- setting keeps its shape, so 'setting' still reads it.
redact :: Value -> Value
redact v = case v of
  Object o ->
    Object . KM.fromList $
      [(K.fromText (redactText (K.toText k)), field k x) | (k, x) <- KM.toList (hide o), k /= "remoteSessionId"]
  Array a -> Array (fmap redact a)
  String t -> String (redactText t)
  _ -> v
  where
    field k x
      | k == "myidmInfo" = String redacted
      | otherwise = redact x
    -- the code and the serial each appear twice: as @param@ on its own
    -- detail, and under its translation key in the menu that lists it, where
    -- it carries no @param@
    hide o
      | any (\p -> KM.lookup "param" o == Just (String p)) ["SSYSLPIN", "SSYSHSERIAL"]
          || any (\n -> KM.lookup "name" o == Just (String n)) ["N2_NETWORK_LOCAL_CODE", "N2_MAINBOARD_SERIAL_NUMBER"] =
          KM.mapWithKey hideValue o
      | otherwise = o
    hideValue k x
      | k `elem` ["value", "displayValue"] = String redacted
      | k == "types", Array entries <- x = Array (fmap hideChoice entries)
      | otherwise = x
    -- the serial's detail is a chooselist whose one entry spells the value as
    -- its @key@ and @name@; the entry and its @idx@ stay
    hideChoice (Object e) = Object (KM.mapWithKey (\k x -> if k `elem` ["key", "name"] then String redacted else x) e)
    hideChoice e = e

redacted :: Text
redacted = "<redacted>"

-- | Replace every myIDM identifier, @m@ digits @\@@ hex, and every MAC
-- address, hex in six pairs joined by @:@ or @-@. Hex in either case.
redactText :: Text -> Text
redactText = redactGltMonitor . T.concat . go
  where
    go s = case T.uncons s of
      Nothing -> []
      Just (c, rest) -> case myIdm s <|> mac s of
        Just n -> redacted : go (T.drop n s)
        Nothing -> let (plain, more) = T.break starts rest in T.cons c plain : go more
    starts c = c == 'm' || isHexDigit c
    myIdm s = do
      rest <- T.stripPrefix "m" s
      let digits = T.takeWhile isDigit rest
      hex <- T.takeWhile isHexDigit <$> T.stripPrefix "@" (T.drop (T.length digits) rest)
      if T.null digits || T.null hex then Nothing else Just (2 + T.length digits + T.length hex)
    mac s =
      let candidate = T.unpack (T.take 17 s)
          fits i c = if i `mod` 3 == 2 then c `elem` [':', '-'] else isHexDigit c
       in if length candidate == 17 && and (zipWith fits [0 :: Int ..] candidate)
            then Just 17
            else Nothing

-- | @N2_GLTMON@ prints the myIDM identifier as a number, in the value cell of
-- the row of its register: address, name, access, value.
redactGltMonitor :: Text -> Text
redactGltMonitor t
  | T.null found = t
  | otherwise = case valueCell after of
      Just (kept, rest) -> before <> row <> kept <> redacted <> redactGltMonitor rest
      Nothing -> before <> row <> redactGltMonitor after
  where
    row = "<tr><td>" <> T.pack (show idAddress) <> "</td><td>"
    Address idAddress = myIdmAddress
    (before, found) = T.breakOn row t
    after = T.drop (T.length row) found
    -- the name, the access and the opening of the value cell, and what
    -- follows the value
    valueCell s = do
      s1 <- T.stripPrefix "</td><td>" (T.dropWhile (/= '<') s)
      s2 <- T.stripPrefix "</td><td" (T.dropWhile (/= '<') s1)
      s3 <- T.stripPrefix ">" (T.dropWhile (/= '>') s2)
      let rest = T.dropWhile (/= '<') s3
      guard ("</td>" `T.isPrefixOf` rest)
      pure (T.take (T.length s - T.length s3) s, rest)
