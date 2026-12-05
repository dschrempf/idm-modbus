{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  IDM.Navigator.Cli.Write
-- Description :  What idm-write decides before it connects
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-write@ as a write it may send, or why it may not,
-- without IO, so that the test suite reaches the EEPROM consent.
module IDM.Navigator.Cli.Write
  ( Consent (..),
    MissingConsent (..),
    consentFor,
    Plan (..),
    Unplanned (..),
    plan,
  )
where

import qualified Data.Text as T
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Register (Register (..), SCost (..), Value, parseValue)
import IDM.Navigator.Target (SomeTarget (..), Target, targetCost, targetRegister, targets)
import Text.Read (readMaybe)

-- | Whether the caller has said that a write may cost an EEPROM cycle:
-- @--eeprom@.
data Consent = Consented | NotConsented
  deriving (Show, Eq)

-- | A write that costs an EEPROM cycle, asked for without 'Consented'.
data MissingConsent = MissingConsent
  deriving (Show, Eq)

-- | Whether a write of the cost may go ahead. Without consent nothing is
-- done for an EEPROM target, not even the read that would spare the cycle.
consentFor :: Consent -> SCost c -> Either MissingConsent ()
consentFor consent cost = case (cost, consent) of
  (SEepromCycle, NotConsented) -> Left MissingConsent
  _ -> Right ()

-- | A write the arguments ask for, allowed by the consent given.
data Plan where
  Plan :: Target c -> Value -> Plan

-- | Why the arguments ask for no write.
data Unplanned
  = -- | the address argument
    NotATarget String
  | -- | the value argument, and the register it does not fit
    NotAValue String Register
  | NeedsConsent Register
  deriving (Show)

-- | The write that an address, a value and the consent ask for.
plan :: String -> String -> Consent -> Either Unplanned Plan
plan addrArg valueArg consent = do
  SomeTarget t <- maybe (Left (NotATarget addrArg)) Right (find addrArg)
  let reg = targetRegister t
  v <- maybe (Left (NotAValue valueArg reg)) Right (parseValue reg (T.pack valueArg))
  either (const (Left (NeedsConsent reg))) Right (consentFor consent (targetCost t))
  pure (Plan t v)
  where
    find a = case readMaybe a :: Maybe Integer of
      Just n
        | n >= 0 && n <= 65535 ->
            case [s | s@(SomeTarget t) <- targets, registerAddress (targetRegister t) == Address (fromInteger n)] of
              s : _ -> Just s
              [] -> Nothing
      _ -> Nothing
