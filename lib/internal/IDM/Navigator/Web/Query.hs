{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}

-- |
-- Module      :  IDM.Navigator.Web.Query
-- Description :  The reads a request to the web backend may ask, and what a reply says to one
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Each query states its controller, its command and their data once, from
-- which 'queryJSON' renders its request, 'parseQuery' reads one back, and
-- 'answerKey' spells the key of its answer. 'queryJSON' spells a command
-- only from a type private to this module, with a constructor for each of
-- @overview@, @detail@ and @traverse@, so that a new 'Query' cannot render
-- @save@ or @execute@.
module IDM.Navigator.Web.Query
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
    StatisticType (..),
    Query (..),
    queryJSON,
    parseQuery,
    answerKey,
    Response (..),
    replyTo,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard, unless)
import Data.Aeson (FromJSON, Value (..), (.:), (.:?), (.=))
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Pair, Parser, parseMaybe, withObject)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import IDM.Navigator.Duration (NonNegativeSeconds, PositiveSeconds, WholeSeconds (..), nonNegativeSeconds, positiveSeconds)
import IDM.Navigator.Table.Parse (settingIdOf)
import IDM.Navigator.Web.Envelope (Controller (..), Envelope (..), answerKeyOf, controllerName, parseEnvelope, request)
import IDM.Navigator.Web.Operation (Circuit, circuitLetter, circuitOfLetter)

-- | A node of the settings tree. The protocol sends it as a string of digits,
-- and the root as @-1@.
newtype SettingId = SettingId Text
  deriving (Show, Eq, Ord)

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
