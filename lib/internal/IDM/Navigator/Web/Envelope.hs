{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Envelope
-- Description :  What every request to a Navigator's web backend is wrapped in
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A request names a controller, by its dotted name, and a command, and
-- carries the command's data; its answer arrives under a key spelled from
-- the two. This module spells any command it is given, which is why the
-- package does not expose it: "IDM.Navigator.Web" spells only the three
-- reads, from a type private to it, and "IDM.Navigator.Web.Change" only
-- @save@.
module IDM.Navigator.Web.Envelope
  ( Controller (..),
    controllerName,
    request,
    Envelope (..),
    parseEnvelope,
    answerKeyOf,
    Awaited (..),
  )
where

import Data.Aeson (Object, Value, object, (.:), (.:?), (.=))
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Pair, Parser, withObject)
import Data.Char (toUpper)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (NominalDiffTime)

-- | A controller of the web backend, a request's addressee.
data Controller
  = StatusController
  | NotificationController
  | SettingController
  | GraphController
  | SystemController
  | HeatingCircuitController
  | HomeController
  | FreshwaterController
  | PerformanceController
  | EnergyFlowController
  | StatisticController
  | WeatherController
  deriving (Show, Eq, Enum, Bounded)

-- | The dotted name a request gives the controller.
controllerName :: Controller -> Text
controllerName c = case c of
  StatusController -> "status"
  NotificationController -> "notification"
  SettingController -> "setting"
  GraphController -> "graph"
  SystemController -> "system"
  HeatingCircuitController -> "system.heatingcircuit"
  HomeController -> "home"
  FreshwaterController -> "system.freshwater"
  PerformanceController -> "system.heatpump.performance"
  EnergyFlowController -> "energyflow"
  StatisticController -> "statistic"
  WeatherController -> "weather"

-- | A request to a controller, with a command and its data. Without data it
-- has no @data@.
request :: Controller -> Text -> [Pair] -> Value
request controller command d =
  object $
    ["controller" .= controllerName controller, "command" .= command]
      <> ["data" .= object d | not (null d)]

-- | A request as 'request' writes it.
data Envelope = Envelope
  { envelopeController :: Controller,
    envelopeCommand :: Text,
    -- | empty where the request has no @data@
    envelopeData :: Object
  }

-- | Read what 'request' writes.
parseEnvelope :: Value -> Parser Envelope
parseEnvelope = withObject "request" $ \o -> do
  name <- o .: "controller"
  controller <- maybe (fail ("not a controller: " <> T.unpack name)) pure (find ((== name) . controllerName) [minBound .. maxBound])
  command <- o .: "command"
  Envelope controller command . fromMaybe KM.empty <$> o .:? "data"

-- | The key the answer to a request arrives under: the controller's last
-- dotted segment, followed by the command, capitalized, unless it is
-- @overview@.
answerKeyOf :: Controller -> Text -> K.Key
answerKeyOf controller command = K.fromText (lastSegment <> named)
  where
    lastSegment = snd (T.breakOnEnd "." (controllerName controller))
    named
      | command == "overview" = ""
      | otherwise = maybe "" (\(c, rest) -> T.cons (toUpper c) rest) (T.uncons command)

-- | How the reply to a request is told among the messages that arrive after
-- it.
data Awaited
  = -- | the first message the predicate accepts, within the session's
    -- patience; none is no answer
    Until (Value -> Bool)
  | -- | whatever arrives in the time given: a request whose answer is not
    -- known
    Collecting NominalDiffTime
