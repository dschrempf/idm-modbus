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
import IDM.Navigator.Capture (modbusTexts, sampleTry, scanCapture, watchLine, watchRead, widthTry, widthsCapture)
import IDM.Navigator.Capture.Fields (endingText, namesMachine, openFailureText)
import IDM.Navigator.Capture.Tenacity (Captured (..), capture)
import IDM.Navigator.Cli (captureEnding, runMain, warn)
import IDM.Navigator.Cli.Dump (Miss (..), Mode (..), Scope (..), dumpArguments, dumpUsage, miss)
import IDM.Navigator.Client
import IDM.Navigator.Link (LinkEvent, LinkEventOn (..), LinkReply, aroundReply, readAt, readRawAt, systemClocks, withLink)
import IDM.Navigator.Register
import IDM.Navigator.Rounds (Period, RoundEventOver (..), need, rounds)
import IDM.Navigator.Signals (ignoreSignals, interruptible)
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web.Redact (redacted)
import System.Exit (ExitCode (..), exitWith)
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, stderr, stdout)
import Text.Printf (printf)

main :: IO ()
main = runMain dumpArguments dumpUsage (uncurry run)

run :: Host -> Mode -> IO ()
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
    c <- sweep tenacity (\link w -> readRawAt link w >>= reported (widthTry w)) (concatMap widths addrs)
    putCapture (widthsCapture c)
    finish (\(ReadRequest a q) -> show (addressNumber a) <> " for " <> show (quantityCount q)) c
  where
    opening = openAt host
    registers Fitted = Table.presentOnReference
    registers Documented = Table.readable
    registers (Named regs) = regs
    addressNumber (Address n) = n
    -- every request in turn through a link, until SIGINT, SIGTERM or
    -- SIGHUP, which stop the capture; from then on they are ignored, so
    -- that nothing cuts the output short
    sweep tenacity trying qs = withLink opening $ \link -> interruptible $ do
      c <- capture tenacity systemClocks (trying link) (\ask -> mapM_ ask qs)
      ignoreSignals
      pure c

-- | Report what the link did with its session, then say what the reply
-- came to.
reported :: (LinkReply SessionView a -> b) -> LinkReply SessionView a -> IO b
reported f reply = aroundReply linkEvent reply (pure (f reply))

-- | Say on stderr what the capture came to, and exit as 'captureEnding' says.
finish :: (q -> String) -> Captured q SessionView OpenFailure Ending r -> IO ()
finish requestText c = do
  let (lines', code) = captureEnding requestText modbusTexts c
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
widths :: Address -> [ReadRequest]
widths a@(Address n) = [ReadRequest a singleRegister, ReadRequest a registerPair, ReadRequest (Address (n + 1)) singleRegister]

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
