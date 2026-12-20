{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  IDM.Navigator.Write
-- Description :  Writing a register of a Navigator 10, at a cost the type states
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A write goes to a 'Target', whose type says what it costs. A starred
-- register of the parameter list is written to the controller's EEPROM,
-- rated at 'IDM.Navigator.Register.eepromCycles'; there 'write' reads first and sends nothing when the
-- register holds the value already, since the manual says the EEPROM is
-- written "bei Wertänderungen". A volatile write is always sent: several of
-- them, the PV surplus at 74 among them, are meant to be repeated.
--
-- A register that reads back what was written has stored it. Whether the
-- controller acts on it is another question, and for a register the manual
-- marks @RW\/RO@ it depends on a menu setting: the PV surplus is used only
-- where @PV008@ is "Gebäudeleittechnik/Smartfox". What it does with a value
-- once repeated writes stop differs by register: each constructor of
-- 'Target' says what the machine showed, and @doc\/pv-control.md@ gives the
-- measurements.
--
-- A write goes only to a controller running the software the table
-- describes, which 'IDM.Navigator.Client.writable' checks: an update may have
-- moved the register.
--
-- 'targetAt' and 'freeTarget' find a target by its address and by its cost;
-- they are here because "IDM.Navigator.Target" is generated.
module IDM.Navigator.Write
  ( Outcome (..),
    Confirmation (..),
    write,
    targetAt,
    freeTarget,
  )
where

import Data.Maybe (listToMaybe)
import IDM.Modbus.TCP.Internal
import IDM.Navigator.Client (Writable, writableSession)
import IDM.Navigator.Client.Internal (Poll (..), Session (..))
import IDM.Navigator.Register (Cost (..), SCost (..), Value, registerAddress)
import IDM.Navigator.Target
import IDM.Navigator.Write.Core

-- | Write a value to a target, on a session that read the software the table
-- describes. Its connection pauses after each of its requests, as after a
-- read's.
write :: Writable -> Target c -> Value -> IO (Outcome c)
write w target = writeWith requests (targetCost target) (targetRegister target)
  where
    s = writableSession w
    conn = sessionConnection s
    poll = sessionPoll s
    requests =
      Requests
        { requestRead = readRegisters conn (pollFunctionCode poll),
          requestWrite = writeRegisters conn
        }

-- | The target at an address.
targetAt :: Address -> Maybe SomeTarget
targetAt a = listToMaybe [s | s@(SomeTarget t) <- targets, registerAddress (targetRegister t) == a]

-- | The target, where a write to it costs nothing.
freeTarget :: Target c -> Maybe (Target 'Free)
freeTarget t = case targetCost t of
  SFree -> Just t
  SEepromCycle -> Nothing
