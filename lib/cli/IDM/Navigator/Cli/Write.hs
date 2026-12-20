{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  IDM.Navigator.Cli.Write
-- Description :  What idm-write decides before it connects
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-write@ as a write it may send, or why it may not,
-- and its usage, without IO, so that the test suite reaches them and the
-- EEPROM consent.
module IDM.Navigator.Cli.Write
  ( writeArguments,
    writeFlags,
    writeUsage,
    Consent (..),
    MissingConsent (..),
    consentFor,
    Plan (..),
    Unplanned (..),
    plan,
    unplannedText,
    registerText,
  )
where

import qualified Data.Text as T
import IDM.Modbus.TCP (Address (..), Host (..))
import IDM.Navigator.Cli (Unparsed (..), withFlags)
import IDM.Navigator.Register (Register (..), SCost (..), Value, parseValue)
import IDM.Navigator.Target (SomeTarget (..), Target, targetCost, targetRegister, targets)
import Text.Read (readMaybe)

-- | The host and the write the arguments ask for, @HOST ADDRESS VALUE
-- [--eeprom]@: 'Usage' where they fit no such form, and where they do but
-- 'plan' refuses the write, its 'unplannedText'.
writeArguments :: [String] -> Either Unparsed (Host, Plan)
writeArguments = withFlags writeFlags $ \args -> case args of
  [host, addr, v] -> planned host addr v NotConsented
  [host, addr, v, "--eeprom"] -> planned host addr v Consented
  _ -> Left Usage
  where
    planned host addr v consent = either (Left . Invalid . unplannedText) (Right . (,) (Host host)) (plan addr v consent)

-- | The flags 'writeArguments' takes, those 'writeUsage' names.
writeFlags :: [String]
writeFlags = ["--eeprom"]

-- | The usage, given the name the program is called by.
writeUsage :: String -> [String]
writeUsage name =
  [ "usage: " <> name <> " HOST ADDRESS VALUE [--eeprom]",
    "",
    "  Writes VALUE to the register at ADDRESS and reads it back.",
    "  Only the targets of data/navigator-10-targets.tsv may be",
    "  written. A write that changes a register stored in the EEPROM",
    "  costs one of the controller's 300000 EEPROM cycles, so without",
    "  --eeprom nothing is done for one, not even a read. With it, the",
    "  register is read first and left alone if it holds VALUE already.",
    "  Nothing is written unless the controller runs the software the",
    "  table describes, data/navigator-10-software.tsv.",
    "",
    "  Targets:"
  ]
    <> map (\(SomeTarget t) -> "    " <> registerText (targetRegister t) <> costText (targetCost t)) targets
  where
    costText :: SCost c -> String
    costText SFree = ""
    costText SEepromCycle = " (EEPROM)"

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

-- | Why the arguments ask for no write, for a person.
unplannedText :: Unplanned -> String
unplannedText u = case u of
  NotATarget a -> a <> ": not a target; see the usage for the list"
  NotAValue a reg -> a <> ": not a value of " <> registerText reg
  NeedsConsent reg ->
    registerText reg
      <> " is stored in EEPROM; a write that changes it costs one of"
      <> " 300000 cycles. Repeat with --eeprom."

-- | A register's address and name, for a person.
registerText :: Register -> String
registerText reg =
  let Address a = registerAddress reg
   in show a <> " " <> T.unpack (registerName reg)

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
