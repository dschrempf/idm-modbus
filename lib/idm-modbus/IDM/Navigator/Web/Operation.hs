{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Operation
-- Description :  What the heat pump does, and why, as the web backend's system page says
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The @heatpump@ of a @system@ answer: its operation mode, and the bits of
-- @info@ that give its reasons, by the translation keys the web interface
-- prints for them.
module IDM.Navigator.Web.Operation
  ( Operation (..),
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
  )
where

import Data.Aeson (Value (..), (.:), (.:?))
import Data.Aeson.Types (parseMaybe, withObject)
import Data.Bits (bit, finiteBitSize, testBit)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T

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
