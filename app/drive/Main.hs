{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  Main
-- Description :  Run a schedule of writes to 74, 88 and 4108, and record what the controller did
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (myThreadId)
import Control.Exception (fromException, handle, toException)
import Data.Aeson.Encoding (Encoding, encodingToLazyByteString)
import qualified Data.Aeson.Key as K
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString.Lazy.Char8 as BLC
import Data.Either (isRight)
import Data.List (intercalate)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime, ZonedTime, getZonedTime)
import IDM.Modbus.TCP
import IDM.Navigator.Capture (value)
import IDM.Navigator.Cli (warn)
import IDM.Navigator.Cli.Output (Output, Printed (..), withOutput)
import IDM.Navigator.Client (SessionView (..), defaultPoll, navigatorPort, navigatorUnit, open, viewWritable)
import IDM.Navigator.Drive (Command (..), DriveEvent, DriveEventOn (..), Finish (..), drive)
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Duration (monotonicNow)
import IDM.Navigator.Link (LinkEventOn (..), SentAt (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Control (PathTaken (..), Reply (..), phaseDocument, steerControl, withControl)
import IDM.Navigator.Schedule.Drive
import IDM.Navigator.Schedule.Log
import IDM.Navigator.Schedule.Parse (parseSchedule, parseSteer)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Signals (Interruption, ignoreSignals, interruptOnSignals, interruptionExitCode)
import System.Environment (getArgs, getProgName)
import System.Exit (ExitCode (..), exitFailure, exitWith)
import System.IO (BufferMode (..), hPutStr, hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import System.Posix.Process (exitImmediately, getProcessID)
import System.Posix.Signals (Signal, sigHUP, sigINT, sigTERM)

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  case args of
    ["--check", path] -> readSchedule path >>= check . snd
    "--steer" : socket' : p : ps -> steerDrive socket' (fmap T.pack (p NE.:| ps))
    ["--control", socket', host, path] | operand host -> readSchedule path >>= run (Just socket') host path
    [host, path] | operand host -> readSchedule path >>= run Nothing host path
    _ -> usage
  where
    operand a = take 1 a /= "-"

usage :: IO ()
usage = do
  name <- getProgName
  hPutStrLn stderr $ "usage: " <> name <> " [--control SOCKET] HOST SCHEDULE"
  hPutStrLn stderr $ "       " <> name <> " --check SCHEDULE"
  hPutStrLn stderr $ "       " <> name <> " --steer SOCKET PHASE..."
  hPutStrLn stderr ""
  hPutStrLn stderr "  Runs the schedule, a TOML file such as those in schedules/, on"
  hPutStrLn stderr "  the controller at HOST: every round it reads the registers the"
  hPutStrLn stderr "  schedule watches and 1100 and 4122, and writes what the current"
  hPutStrLn stderr "  phase says to 74, 88 and 4108. On every exit, the end of the"
  hPutStrLn stderr "  schedule, the compressor's stop, SIGINT, SIGTERM, SIGHUP or an"
  hPutStrLn stderr "  error, it writes the schedule's final values, to 88, 4108 and 74"
  hPutStrLn stderr "  in this order. It writes nothing, and steps no phase, unless the"
  hPutStrLn stderr "  controller runs the software the table describes,"
  hPutStrLn stderr "  data/navigator-10-software.tsv. On other software a warning on"
  hPutStrLn stderr "  stderr names both, and it reads on until a signal stops it."
  hPutStrLn stderr "  It prints one JSONL stream: a line per read, as idm-dump --watch"
  hPutStrLn stderr "  prints it, and a line per event, with an \"event\" field. The"
  hPutStrLn stderr "  first event names the pid to send SIGTERM to. Every round reads"
  hPutStrLn stderr "  the alarm codes 1950 to 1958 first; after one that read 20101,"
  hPutStrLn stderr "  the display's notice that it has lost the central unit and"
  hPutStrLn stderr "  serves stale values, or one not read on a standing session, it"
  hPutStrLn stderr "  steps nothing and writes nothing, and says so in an"
  hPutStrLn stderr "  \"unstepped\" line."
  hPutStrLn stderr "  --control listens on SOCKET, a path no file holds yet, which only"
  hPutStrLn stderr "  its owner may open, for a change of phases while the drive runs."
  hPutStrLn stderr "  --steer sends one there: the PHASEs, each the keys of a phase as"
  hPutStrLn stderr "  a schedule states it, as one argument, such as"
  hPutStrLn stderr "  'surplus = 1.0, until = \"stop\"', replace the current phase and"
  hPutStrLn stderr "  every later one, from the next round, unless another change or"
  hPutStrLn stderr "  the drive's end comes first. A change whose phases would all end"
  hPutStrLn stderr "  in that round, as until = \"start\" after the start, is refused:"
  hPutStrLn stderr "  it would end the run. The finals stay the schedule's. It prints"
  hPutStrLn stderr "  the reply, and exits 1 where the drive refused the change; the"
  hPutStrLn stderr "  stream records it in a \"steer\" line."
  hPutStrLn stderr "  --check reads the schedule and prints its phases, and connects"
  hPutStrLn stderr "  to nothing."
  exitFailure

-- | The file as read, and the schedule it holds; or the reasons it holds
-- none, on stderr, and exit.
readSchedule :: FilePath -> IO (T.Text, Schedule)
readSchedule path = do
  bytes <- B.readFile path
  text <- either (const (failWith [path <> ": not UTF-8"])) pure (TE.decodeUtf8' bytes)
  either (failWith . map ((path <> ": ") <>)) (pure . (,) text) (parseSchedule text)
  where
    failWith es = mapM_ (hPutStrLn stderr) es >> exitFailure

check :: Schedule -> IO ()
check s = do
  let Seconds r = scheduleRound s
  putStrLn ("round = " <> show r)
  putStrLn ("watch = " <> unwords [show a | Address a <- map registerAddress (scheduleWatch s)])
  putStrLn ("final, in this order: " <> intercalate ", " [json (address t) <> " = " <> json (value v) | Command t v <- finalCommands (scheduleFinal s)])
  mapM_ (\(i, p) -> putStrLn ("phase " <> show i <> ": " <> phaseText p)) (zip [0 :: Int ..] (NE.toList (schedulePhases s)))

-- | A phase's keys as a schedule states them.
phaseText :: Phase -> String
phaseText p = intercalate ", " [K.toString k <> " = " <> json v | (k, v) <- phaseKeys p]

json :: Encoding -> String
json = T.unpack . TE.decodeUtf8 . BL.toStrict . encodingToLazyByteString

-- | Send the phases to the drive listening at the socket, and print its
-- reply.
steerDrive :: FilePath -> NE.NonEmpty T.Text -> IO ()
steerDrive path phases = do
  reply <- steerControl path (phaseDocument phases)
  case reply of
    Took t -> putStr (T.unpack t)
    Refused t -> hPutStr stderr ("refused: " <> T.unpack t) >> exitFailure

-- | An event line, at the time given.
type Emit = ZonedTime -> Entry -> IO ()

-- | Every line, and the warnings on stderr, go out through the output, so
-- that a stdout no one reads holds back neither the rounds nor the finals.
run :: Maybe FilePath -> String -> FilePath -> (T.Text, Schedule) -> IO ()
run control host path (text, s) = do
  hSetBuffering stdout LineBuffering
  (code, printed) <- withOutput outputGrace (driving control host path (text, s))
  case printed of
    AllPrinted -> exitWith code
    Dropped -> exitImmediately code

driving :: Maybe FilePath -> String -> FilePath -> (T.Text, Schedule) -> Output -> IO ExitCode
driving control host path (text, s) output = do
  let line l = output (BLC.putStrLn (encodingToLazyByteString l))
      emitAt t entry = line (eventLine t entry)
      emit entry = getZonedTime >>= \t -> emitAt t entry
  (scheduled, steering) <- scheduleDrive (isRight . viewWritable) monotonicNow (\st -> mapM_ (stepEvent emitAt (steppedRound st)) (steppedEvents st)) s
  let listening = maybe id (\c -> withControl c (steered emit (scheduleRound s) steering)) control
      taken (PathTaken p) = ExitFailure 1 <$ output (hPutStrLn stderr (p <> ": exists; remove it where no drive listens on it"))
      -- a signal before the drive began, which has written nothing yet
      interrupted i = interruptionExitCode i <$ emit (endEntry (Interrupted (toException (i :: Interruption))))
  -- the drive records the signal, and its finals run on its interruption;
  -- the handlers go before the socket, so that a signal while it is set
  -- up removes its file too
  myThreadId >>= interruptOnSignals (emit . signalEntry . signalName)
  handle interrupted . handle taken . listening $ do
    pid <- getProcessID
    emit (beginEntry pid path control text)
    let opening = open defaultPatience defaultPoll (Host host) navigatorPort navigatorUnit
    finish <-
      drive
        opening
        (driveEvent output (closeSteering steering) line emit)
        (roundPeriod s)
        [need (scheduleWatch s) (const (pure ()))]
        scheduled
    emit (endEntry finish)
    pure (exitCode finish)

-- | A change of phases from the socket: refused where its text states no
-- phases, handed to the schedule where it does, and recorded either way;
-- where it is handed over, before any round can step on it.
steered :: (Entry -> IO ()) -> Seconds -> Steering -> T.Text -> IO Reply
steered emit r steering text = case parseSteer r text of
  Left why -> Refused (T.pack (unlines why)) <$ emit (steerEntry text (Left why))
  Right ps -> do
    result <- steerWith steering ps (emit . steerEntry text . Right)
    pure $ case steerRefusal result of
      Nothing -> Took (T.pack (unlines (from : map phaseText (NE.toList ps))))
      Just why -> Refused (T.pack (why <> "\n"))
  where
    from = "from the next round, unless another change or the drive's end comes first:"

-- | 0 where the schedule or the compressor ended the drive, the shell's
-- status of the signal where one did, and 1 for an error.
exitCode :: Finish r -> ExitCode
exitCode f = case f of
  Finished _ -> ExitSuccess
  Interrupted e -> case fromException e of
    Just i -> interruptionExitCode (i :: Interruption)
    Nothing -> ExitFailure 1

-- | The line of what the step did. The run's start and stop are stamped with
-- the time the read of 1100 went out.
stepEvent :: Emit -> Round -> Event -> IO ()
stepEvent emitAt r e = case e of
  CompressorStarted -> at1100
  CompressorStopped -> at1100
  _ -> getZonedTime >>= \t -> emitAt t (stepEntry e)
  where
    at1100 = maybe getZonedTime (pure . sentLocal) (compressorSent r) >>= \t -> emitAt t (stepEntry e)

-- | The line of what the drive did: a read as a watch writes it, and the
-- rest as events. The finals ignore SIGINT, SIGTERM and SIGHUP from their
-- beginning, and take no change of phases.
driveEvent :: Output -> IO () -> (Encoding -> IO ()) -> (Entry -> IO ()) -> DriveEvent -> IO ()
driveEvent output closing line emit e = do
  case e of
    Drive.Finals -> ignoreSignals >> closing
    RoundEvent (LinkDid (SessionOpened v)) -> output (warn v)
    _ -> pure ()
  either line emit (driveEntry viewSoftware (isRight . viewWritable) e)

-- | How long a drive that has ended waits for stdout to take the lines
-- left, before it exits without them.
outputGrace :: NominalDiffTime
outputGrace = 10

-- | The name a @signal@ line gives a signal.
signalName :: Signal -> String
signalName signal
  | signal == sigINT = "SIGINT"
  | signal == sigTERM = "SIGTERM"
  | signal == sigHUP = "SIGHUP"
  | otherwise = show signal
