-- |
-- Module      :  Main
-- Description :  Read the registers of a Navigator 10, once or round after round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Data.Aeson.Encoding (Encoding, encodingToLazyByteString)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.List (intercalate)
import qualified Data.Text as T
import IDM.Modbus.TCP
import IDM.Navigator.Capture (WidthRead (..), endingText, namesMachine, openFailureText, scanCapture, watchLine, widthsCapture)
import IDM.Navigator.Cli (Unparsed (..), warn)
import IDM.Navigator.Cli.Dump (Completeness (..), Miss (..), Mode (..), Scope (..), completeness, dumpArguments, miss)
import IDM.Navigator.Client
import IDM.Navigator.Duration (delayFor)
import IDM.Navigator.Link (LinkEventOn (..), withLink)
import IDM.Navigator.Register
import IDM.Navigator.Rounds (Period, RoundEventOn (..), need, rounds)
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web (redacted)
import System.Environment (getArgs, getProgName)
import System.Exit (exitFailure)
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import Text.Printf (printf)

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  case dumpArguments args of
    Right (Host host, mode) -> run host mode
    Left Usage -> usage
    Left (Invalid e) -> hPutStrLn stderr e >> exitFailure

usage :: IO ()
usage = do
  name <- getProgName
  hPutStrLn stderr $ "usage: " <> name <> " HOST [--all | --json | ADDRESS...]"
  hPutStrLn stderr $ "       " <> name <> " HOST --watch SECONDS ADDRESS..."
  hPutStrLn stderr $ "       " <> name <> " HOST --widths ADDRESS..."
  hPutStrLn stderr ""
  hPutStrLn stderr "  Reads every register the reference machine answered for."
  hPutStrLn stderr "  --all sweeps the whole parameter list instead, including"
  hPutStrLn stderr "  addresses for hardware that is probably not fitted."
  hPutStrLn stderr "  ADDRESS... reads the given addresses once, in the same format."
  hPutStrLn stderr "  --json sweeps every address, write-only ones included, and"
  hPutStrLn stderr "  prints what the machine answered as a capture: address,"
  hPutStrLn stderr "  status, the exception code behind a refusal, the bytes, and"
  hPutStrLn stderr "  the number they spell. Nothing the parameter list already"
  hPutStrLn stderr "  says is repeated there."
  hPutStrLn stderr "  --watch reads the given addresses every SECONDS until"
  hPutStrLn stderr "  interrupted, after the alarm codes 1950 to 1958, which say"
  hPutStrLn stderr "  whether the display has lost the central unit, and prints a"
  hPutStrLn stderr "  line per read in the same format, stamped with the local time"
  hPutStrLn stderr "  the read was sent."
  hPutStrLn stderr "  --widths reads each address as one register and as two, and"
  hPutStrLn stderr "  the address after it as one, whether or not the parameter"
  hPutStrLn stderr "  list names it, and prints what the machine answered."
  hPutStrLn stderr "  The myiDM identifier names the machine, and no output shows it:"
  hPutStrLn stderr "  a read that takes in one of its registers prints <redacted>."
  hPutStrLn stderr "  Each connection first reads the controller's software, which"
  hPutStrLn stderr "  every capture records. Where it is not the software the table"
  hPutStrLn stderr "  describes, a warning on stderr names both."
  hPutStrLn stderr "  Where a read got no answer, or one that does not read as asked,"
  hPutStrLn stderr "  every mode but --watch prints all the same, then names on stderr"
  hPutStrLn stderr "  how many reads failed and exits with 1: it does not connect again,"
  hPutStrLn stderr "  so a read that ends the connection fails every read after it. An"
  hPutStrLn stderr "  exception the controller answers with is an answer, not a failure."
  exitFailure

run :: String -> Mode -> IO ()
run host mode = case mode of
  Report scope -> connected $ \s -> do
    warn (sessionView s)
    samples <- readMany s (registers scope)
    mapM_ (putStrLn . render) samples
    let readings = [answerReading a | sample <- samples, Right a <- [sampleResult sample]]
        failures = [f | sample <- samples, Left f <- [sampleResult sample]]
        count m = length (filter ((== m) . miss) failures)
    printf
      "\n%d read, %d no value, %d perhaps no value, %d absent, %d refused, %d failed\n"
      (length [() | Measured _ <- readings])
      (length [() | NoValue <- readings])
      (length [() | NoValueOr _ <- readings])
      (count AbsentAddress)
      (count Refused)
      (count Failed)
    pure failures
  Capture -> connected $ \s -> do
    warn (sessionView s)
    samples <- probe s Table.navigator10
    putCapture (scanCapture (sessionSoftware s) samples)
    pure [f | sample <- samples, Left f <- [sampleResult sample]]
  Watch period regs -> watch (open defaultPatience defaultPoll (Host host) navigatorPort navigatorUnit) period regs
  Widths addrs -> connected $ \s -> do
    warn (sessionView s)
    answers <- concat <$> mapM (widths s) addrs
    putCapture (widthsCapture (sessionSoftware s) answers)
    pure [ReadFailed e | Left e <- map widthResult answers]
  where
    connected action =
      withSession defaultPatience defaultPoll (Host host) navigatorPort navigatorUnit action
        >>= either (\why -> hPutStrLn stderr (openFailureText why) >> exitFailure) finish
    registers Fitted = Table.presentOnReference
    registers Documented = Table.readable
    registers (Named regs) = regs

-- | Exit with 1 where a read failed, once all is printed: the session is not
-- opened again, so the output is partial.
finish :: [ReadFailure] -> IO ()
finish failures = case completeness failures of
  Complete -> pure ()
  Incomplete n -> do
    hPutStrLn stderr (show n <> (if n == 1 then " read" else " reads") <> " failed; the output is partial")
    exitFailure

render :: Sample -> String
render s =
  intercalate
    "  "
    [ printf "%5d" addr,
      printf "%-5s" (accessText (registerAccess reg)),
      printf "%-8s" (persistenceText (registerPersistence reg)),
      printf "%18s" valueText,
      printf "%-4s" (maybe "" unitText (registerUnit reg)),
      T.unpack (registerName reg)
    ]
  where
    reg = sampleRegister s
    Address addr = registerAddress reg
    valueText = case sampleResult s of
      Left e -> failureText e
      Right _ | namesMachine reg -> T.unpack redacted
      Right a -> case answerReading a of
        NoValue -> "--"
        NoValueOr v -> "-- or " <> shown v
        Measured v -> shown v
    shown v = case (v, sampleLabel s) of
      (Count n, _) -> show n
      (Code n, Just l) -> show n <> " " <> T.unpack l
      (Code n, Nothing) -> show n
      (Real x, _) -> printf "%.2f" x
      (Flag b, _) -> if b then "on" else "off"
      (DriveSignal NotDriven, _) -> "not driven"
      (DriveSignal (Driven n), _) -> show n

putCapture :: Encoding -> IO ()
putCapture = BL.putStrLn . encodingToLazyByteString

-- | What tells one register from two: a value two registers wide answers when
-- asked for two, while the address inside it refuses on its own. A register
-- followed by another answers for two as well, which is why the address after
-- it is read too.
widths :: Session -> Address -> IO [WidthRead]
widths s a@(Address n) =
  mapM
    (\(at, q) -> WidthRead at q <$> readAddress s at q <* pause)
    [(a, singleRegister), (a, registerPair), (Address (n + 1), singleRegister)]
  where
    pause = delayFor (pollInterval defaultPoll)

-- | Read the same registers round after round, a line per read, until
-- interrupted. Every round reads the alarm codes first
-- ('IDM.Navigator.Rounds.alarmCodes'), whose lines say whether the display
-- had lost the central unit; the round's mark is not a line of its own.
--
-- A lost connection is opened again at the next round, so that a stall does
-- not end a run left to watch a charge. Each read it cost is still a line, with
-- status @error@, so the gap is in the capture rather than only on stderr.
-- Every line carries the software of the session it was read on, which a new
-- connection reads anew. A line is printed as its read is made.
watch :: IO (Either OpenFailure Session) -> Period -> [Register] -> IO ()
watch opening period regs = do
  hSetBuffering stdout LineBuffering
  withLink opening $ \link -> rounds link report period [need regs (const (pure ()))]
  where
    report e = case e of
      ReadDone a -> putCapture (watchLine a)
      LinkDid (SessionOpened v) -> warn v
      LinkDid (SessionNotOpened why) -> hPutStrLn stderr (openFailureText why)
      LinkDid (SessionOpeningThrew what) -> hPutStrLn stderr what
      LinkDid (SessionDropped why) -> hPutStrLn stderr (endingText why)
      LinkDid (SessionRetired _ _) -> pure ()

failureText :: ReadFailure -> String
failureText f = case f of
  ReadFailed (DeviceException IllegalDataAddress) -> "(absent)"
  ReadFailed e -> "(" <> show e <> ")"
  WidthDiffers bytes -> "(" <> show (B.length bytes) <> " bytes)"

accessText :: Access -> String
accessText a = case a of
  ReadOnly -> "ro"
  ReadWrite -> "rw"
  WriteOnly -> "w"
  Supplied -> "rw/ro"

persistenceText :: Persistence -> String
persistenceText p = case p of
  Eeprom -> "eeprom"
  Volatile -> ""
  UnknownPersistence -> "?"

unitText :: Unit -> String
unitText u = case u of
  DegreeCelsius -> "°C"
  Percent -> "%"
  RelativeHumidity -> "%rF"
  Kilowatt -> "kW"
  KilowattHour -> "kWh"
  Hour -> "h"
  Bar -> "bar"
  Liter -> "l"
  LiterPerHour -> "l/h"
  LiterPerMinute -> "l/min"
  Minute -> "min"
  EuroPerMegawattHour -> "€/MWh"
  UnknownUnit t -> T.unpack t
