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
import IDM.Navigator.Cli (Unparsed (..))
import IDM.Navigator.Cli.Write (Plan (..), registerText, writeArguments)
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
  case writeArguments args of
    Left Usage -> usage
    Left (Invalid e) -> die e
    Right (host, p) -> run host p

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
  mapM_ (\(SomeTarget t) -> hPutStrLn stderr ("    " <> registerText (targetRegister t) <> costText (targetCost t))) targets
  exitFailure
  where
    costText :: SCost c -> String
    costText SFree = ""
    costText SEepromCycle = " (EEPROM)"

run :: Host -> Plan -> IO ()
run host (Plan t v) = do
  let reg = targetRegister t
  outcome <-
    withSession defaultPatience defaultPoll host navigatorPort navigatorUnit (\s -> either (die . refusal) (\w -> write w t v) (writable s))
      >>= either (die . ("no session, nothing written: " <>) . show) pure
  let (line, verdict) = report reg (targetCost t) v outcome
  putStrLn (registerText reg <> ": " <> line)
  case verdict of
    AsAsked -> pure ()
    NotAsAsked -> exitFailure
  where
    refusal m =
      "refused, nothing written: "
        <> T.unpack (mismatchText (T.pack . show) modbusVersionText navigator10Software m)

-- | A line for a person, and its verdict.
report :: Register -> SCost c -> Value -> Outcome c -> (String, Verdict)
report reg cost v outcome = case outcome of
  Unchanged -> ("holds " <> number v <> " already; nothing sent, no EEPROM cycle spent", AsAsked)
  Sent c -> case c of
    Confirmed -> ("wrote " <> number v <> spent <> "; reads it back", AsAsked)
    DidNotStick bytes -> ("wrote " <> number v <> spent <> "; reads back " <> heldText bytes, NotAsAsked)
    Unconfirmed -> ("wrote " <> number v <> spent <> "; write-only, not read back", AsAsked)
    ReadBackFailed f -> ("wrote " <> number v <> spent <> "; reading it back failed: " <> show f, NotAsAsked)
  Refused r -> ("refused, nothing sent: " <> show r, NotAsAsked)
  CheckFailed f -> ("reading it before the write failed, nothing sent: " <> show f, NotAsAsked)
  Failed f -> ("the write failed: " <> show f <> sentText f, NotAsAsked)
  where
    spent = case cost of
      SFree -> ""
      SEepromCycle -> ", one EEPROM cycle spent"
    heldText bytes = maybe (hex bytes) number (asWritten reg bytes) <> " (" <> hex bytes <> ")"
    sentText (Unsent _) = "; nothing was sent"
    sentText _ = "; the request went out and may have taken effect"

-- | Whether the write did what was asked, which the exit code says.
data Verdict
  = -- | the register holds the value, or, write-only, the controller
    -- acknowledged the write
    AsAsked
  | NotAsAsked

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
