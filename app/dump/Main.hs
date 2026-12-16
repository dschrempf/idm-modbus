-- |
-- Module      :  Main
-- Description :  Read the registers of a Navigator 10, once or round after round
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (myThreadId)
import Control.Exception (handle)
import Data.Aeson.Encoding (Encoding, encodingToLazyByteString)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.List (intercalate)
import qualified Data.Text as T
import IDM.Modbus.TCP
import IDM.Navigator.Capture (WidthRequest (..), endingText, modbusViewText, namesMachine, openFailureText, sampleTry, scanCapture, watchLine, watchRead, widthTry, widthsCapture)
import IDM.Navigator.Capture.Tenacity (Captured (..), capture, waitClockIO)
import IDM.Navigator.Cli (Unparsed (..), captureEnding, tenacityUsage, warn)
import IDM.Navigator.Cli.Dump (Miss (..), Mode (..), Scope (..), dumpArguments, miss)
import IDM.Navigator.Client
import IDM.Navigator.Link (LinkEvent, LinkEventOn (..), LinkReply, Reply (..), readAt, readRawAt, withLink)
import IDM.Navigator.Register
import IDM.Navigator.Rounds (Period, RoundEventOn (..), need, rounds)
import IDM.Navigator.Signals (ignoreSignals, interruptOnSignals, interruptionExitCode)
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web (redacted)
import System.Environment (getArgs, getProgName)
import System.Exit (ExitCode (..), exitFailure, exitWith)
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import Text.Printf (printf)

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  case dumpArguments args of
    Right (Host host, mode) -> handle (exitWith . interruptionExitCode) (run host mode)
    Left Usage -> usage
    Left (Invalid e) -> hPutStrLn stderr e >> exitFailure

usage :: IO ()
usage = do
  name <- getProgName
  hPutStrLn stderr $ "usage: " <> name <> " HOST [TENACITY] [--all | --json | ADDRESS...]"
  hPutStrLn stderr $ "       " <> name <> " HOST --watch SECONDS ADDRESS..."
  hPutStrLn stderr $ "       " <> name <> " HOST [TENACITY] --widths ADDRESS..."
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
  hPutStrLn stderr "  Every mode but --watch is a capture that reads once. An exception"
  hPutStrLn stderr "  the controller answers with is a reply, not a failure."
  mapM_ (hPutStrLn stderr) tenacityUsage
  exitFailure

run :: String -> Mode -> IO ()
run host mode = case mode of
  Report scope tenacity -> do
    c <- sweep tenacity (\link r -> readAt link r >>= reported sampleTry) (filter (isReadable . registerAccess) (registers scope))
    mapM_ (putStrLn . render) (capturedRecords c)
    let samples = capturedRecords c
        readings = [answerReading a | sample <- samples, Right a <- [sampleResult sample]]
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
    finish (\r -> show (addressNumber (registerAddress r))) c
  Capture tenacity -> do
    c <- sweep tenacity (\link r -> readAt link r >>= reported sampleTry) Table.navigator10
    putCapture (scanCapture c)
    finish (\r -> show (addressNumber (registerAddress r))) c
  Watch period regs -> watch opening period regs
  Widths addrs tenacity -> do
    c <- sweep tenacity (\link w -> readRawAt link (widthRequestAddress w) (widthRequestQuantity w) >>= reported (widthTry w)) (concatMap widths addrs)
    putCapture (widthsCapture c)
    finish (\(WidthRequest a q) -> show (addressNumber a) <> " for " <> show (quantityCount q)) c
  where
    opening = open defaultPatience defaultPoll (Host host) navigatorPort navigatorUnit
    registers Fitted = Table.presentOnReference
    registers Documented = Table.readable
    registers (Named regs) = regs
    addressNumber (Address n) = n
    -- every request in turn through a link, until SIGINT, SIGTERM or
    -- SIGHUP, which stop the capture; from then on they are ignored, so
    -- that nothing cuts the output short
    sweep tenacity trying qs = withLink opening $ \link -> do
      myThreadId >>= interruptOnSignals (const (pure ()))
      c <- capture tenacity waitClockIO (trying link) (\ask -> mapM_ ask qs)
      ignoreSignals
      pure c

-- | Report what the link did with its session, then say what the reply
-- came to.
reported :: (LinkReply SessionView a -> b) -> LinkReply SessionView a -> IO b
reported f reply = f reply <$ mapM_ linkEvent (replyBefore reply)

-- | Say on stderr what the capture came to, and exit as 'captureEnding' says.
finish :: (q -> String) -> Captured q SessionView r -> IO ()
finish requestText c = do
  let (lines', code) = captureEnding requestText modbusViewText c
  mapM_ (hPutStrLn stderr) lines'
  if code == ExitSuccess then pure () else exitWith code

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
      (Undocumented n, _) -> show n <> " undocumented"
      (DriveSignal NotDriven, _) -> "not driven"
      (DriveSignal (Driven n), _) -> show n

putCapture :: Encoding -> IO ()
putCapture = BL.putStrLn . encodingToLazyByteString

-- | What tells one register from two: a value two registers wide answers when
-- asked for two, while the address inside it refuses on its own. A register
-- followed by another answers for two as well, which is why the address after
-- it is read too.
widths :: Address -> [WidthRequest]
widths a@(Address n) = [WidthRequest a singleRegister, WidthRequest a registerPair, WidthRequest (Address (n + 1)) singleRegister]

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
      ReadDone a -> putCapture (watchLine (watchRead viewSoftware a))
      LinkDid l -> linkEvent l

-- | What the link did with its session, on stderr.
linkEvent :: LinkEvent -> IO ()
linkEvent l = case l of
  SessionOpened v -> warn v
  SessionNotOpened why -> hPutStrLn stderr (openFailureText why)
  SessionOpeningThrew what -> hPutStrLn stderr what
  SessionDropped why -> hPutStrLn stderr (endingText why)
  SessionRetired _ _ -> pure ()

failureText :: ReadFailure -> String
failureText f = case f of
  ReadFailed (DeviceException IllegalDataAddress) -> "(absent)"
  ReadFailed (Ended e) -> "(" <> endingText e <> ")"
  ReadFailed (Unsent e) -> "(not sent: " <> endingText e <> ")"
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
