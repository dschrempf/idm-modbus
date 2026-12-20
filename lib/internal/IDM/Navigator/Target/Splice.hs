{-# LANGUAGE TemplateHaskellQuotes #-}

-- |
-- Module      :  IDM.Navigator.Target.Splice
-- Description :  Taking a register from the table at compile time
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A target's register for "IDM.Navigator.Target", and a register read by
-- name for "IDM.Navigator.Named", apart from them because a splice cannot
-- run a function of the module it splices into.
module IDM.Navigator.Target.Splice
  ( registerOf,
    costAt,
    readableOf,
  )
where

import qualified Data.Map.Strict as M
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Register
import IDM.Navigator.Table (byAddress, readableAt)
import Language.Haskell.TH.Syntax (Code, Exp, Q, liftTyped, unsafeCodeCoerce)

-- | The register at an address, as the table has it.
registerOf :: Address -> Code Q Register
registerOf addr = either (unsafeCodeCoerce . fail) liftTyped (target addr)

-- | What a write to the register at an address costs, as an 'SCost'. Untyped,
-- so that GHC checks it against the cost the constructor's type states.
costAt :: Address -> Q Exp
costAt addr = case costOf . registerPersistence <$> target addr of
  Left why -> fail why
  Right Free -> [|SFree|]
  Right EepromCycle -> [|SEepromCycle|]

-- | The register a target may write, or why the build fails: the table has
-- no register there, nothing may write it, or it is write-only and costs an
-- EEPROM cycle, which 'IDM.Navigator.Write.Core.write' saves only by
-- reading first.
target :: Address -> Either String Register
target addr@(Address a) = case M.lookup addr byAddress of
  Nothing -> refuse "the table has no register there"
  Just r
    | registerAccess r == ReadOnly -> refuse "the register is read-only"
    | not (isReadable (registerAccess r)) && costOf (registerPersistence r) /= Free ->
        refuse "the register is write-only, and a write to it costs an EEPROM cycle"
    | otherwise -> Right r
  where
    refuse why = Left ("target " <> show a <> ": " <> why)

-- | The register at an address, as the table has it, or the build fails
-- where a read may not ask it.
readableOf :: Address -> Code Q Register
readableOf (Address a) = either (unsafeCodeCoerce . fail . refuse) liftTyped (readableAt (toInteger a))
  where
    refuse why = "register " <> show a <> ": " <> show why
