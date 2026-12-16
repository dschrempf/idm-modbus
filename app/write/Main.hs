{-# LANGUAGE GADTs #-}

-- |
-- Module      :  Main
-- Description :  Write one register of a Navigator 10
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import qualified Data.ByteString as B
import qualified Data.Text as T
import IDM.Modbus.TCP
import IDM.Navigator.Cli.Write (Consent (..), Plan (..), Unplanned (..), plan)
import IDM.Navigator.Client (defaultPoll, navigatorPort, navigatorUnit, withSession, writable)
import IDM.Navigator.Register
import IDM.Navigator.Software (mismatchText, modbusVersionText)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Target
import IDM.Navigator.Write
import System.Environment (getArgs, getProgName)
import System.Exit (exitFailure)
import System.IO (hPutStrLn, hSetEncoding, stderr, stdout, utf8)
import Text.Printf (printf)

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  case args of
    [host, addr, value] -> run host addr value NotConsented
    [host, addr, value, "--eeprom"] -> run host addr value Consented
    _ -> usage

usage :: IO ()
usage = do
  name <- getProgName
  hPutStrLn stderr $ "usage: " <> name <> " HOST ADDRESS VALUE [--eeprom]"
  hPutStrLn stderr ""
  hPutStrLn stderr "  Writes VALUE to the register at ADDRESS and reads it back."
  hPutStrLn stderr "  Only the targets of data/navigator-10-targets.tsv may be"
  hPutStrLn stderr "  written. A write that changes a register stored in the EEPROM"
  hPutStrLn stderr "  costs one of the controller's 300000 EEPROM cycles, so without"
  hPutStrLn stderr "  --eeprom nothing is done for one, not even a read. With it, the"
  hPutStrLn stderr "  register is read first and left alone if it holds VALUE already."
  hPutStrLn stderr "  Nothing is written unless the controller runs the software the"
  hPutStrLn stderr "  table describes, data/navigator-10-software.tsv."
  hPutStrLn stderr ""
  hPutStrLn stderr "  Targets:"
  mapM_ (\(SomeTarget t) -> hPutStrLn stderr ("    " <> describe (targetRegister t) <> costText (targetCost t))) targets
  exitFailure
  where
    costText :: SCost c -> String
    costText SFree = ""
    costText SEepromCycle = " (EEPROM)"

run :: String -> String -> String -> Consent -> IO ()
run host addrArg valueArg consent = case plan addrArg valueArg consent of
  Left (NotATarget a) -> die (a <> ": not a target; see the usage for the list")
  Left (NotAValue a reg) -> die (a <> ": not a value of " <> describe reg)
  Left (NeedsConsent reg) ->
    die $
      describe reg
        <> " is stored in EEPROM; a write that changes it costs one of"
        <> " 300000 cycles. Repeat with --eeprom."
  Right (Plan t v) -> do
    let reg = targetRegister t
    outcome <-
      withSession defaultPatience defaultPoll (Host host) navigatorPort navigatorUnit (\s -> either (die . refusal) (\w -> write w t v) (writable s))
        >>= either (die . ("no session, nothing written: " <>) . show) pure
    let (line, ok) = report reg (targetCost t) v outcome
    putStrLn (describe reg <> ": " <> line)
    if ok then pure () else exitFailure
  where
    refusal m =
      "refused, nothing written: "
        <> T.unpack (mismatchText (T.pack . show) modbusVersionText navigator10Software m)

-- | A line for a person, and whether the write did what was asked.
report :: Register -> SCost c -> Value -> Outcome c -> (String, Bool)
report reg cost v outcome = case outcome of
  Unchanged -> ("holds " <> number v <> " already; nothing sent, no EEPROM cycle spent", True)
  Sent c -> case c of
    Confirmed -> ("wrote " <> number v <> spent <> "; reads it back", True)
    DidNotStick bytes -> ("wrote " <> number v <> spent <> "; reads back " <> heldText bytes, False)
    Unconfirmed -> ("wrote " <> number v <> spent <> "; write-only, not read back", True)
    ReadBackFailed f -> ("wrote " <> number v <> spent <> "; reading it back failed: " <> show f, False)
  Refused r -> ("refused, nothing sent: " <> show r, False)
  CheckFailed f -> ("reading it before the write failed, nothing sent: " <> show f, False)
  Failed f -> ("the write failed: " <> show f <> sentText f, False)
  where
    spent = case cost of
      SFree -> ""
      SEepromCycle -> ", one EEPROM cycle spent"
    heldText bytes = maybe (hex bytes) number (asWritten reg bytes) <> " (" <> hex bytes <> ")"
    sentText (Unsent _) = "; nothing was sent"
    sentText _ = "; the request went out and may have taken effect"

describe :: Register -> String
describe reg =
  let Address a = registerAddress reg
   in show a <> " " <> T.unpack (registerName reg)

number :: Value -> String
number v = case v of
  Real x -> show x
  Count n -> show n
  Code n -> show n
  Flag b -> if b then "1" else "0"
  Undocumented n -> show n
  DriveSignal NotDriven -> "-1"
  DriveSignal (Driven n) -> show n

hex :: B.ByteString -> String
hex = concatMap (printf "%02x") . B.unpack

die :: String -> IO a
die msg = hPutStrLn stderr msg >> exitFailure
