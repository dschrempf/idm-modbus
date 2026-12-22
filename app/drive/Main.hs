{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}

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
import Data.List (intercalate)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime, ZonedTime, getZonedTime)
import IDM.Modbus.TCP
import IDM.Navigator.Capture (watchLine)
import IDM.Navigator.Capture.Fields (value)
import IDM.Navigator.Cli (runMain, warn)
import qualified IDM.Navigator.Cli.Drive as Cli
import IDM.Navigator.Cli.Output (Output, Printed (..), withOutput)
import IDM.Navigator.Client (SessionViewOn (..), openAt, viewWritability)
import IDM.Navigator.Drive (Command (..), DriveEvent, DriveEventOn (..), Finish (..), drive)
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Duration (monotonicNow, wholeSeconds)
import IDM.Navigator.Link (LinkEventOn (..), SentAt (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Control (PathTaken (..), Reply (..), phaseDocument, steerControl, withControl)
import IDM.Navigator.Schedule.Drive
import IDM.Navigator.Schedule.Log
import IDM.Navigator.Schedule.Parse (parseSchedule, parseSteer)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Signals (Interruption, ignoreSignals, interruptOnSignals, interruptionExitCode, signalName)
import System.Exit (ExitCode (..), die, exitFailure, exitWith)
import System.IO (BufferMode (..), hPutStr, hPutStrLn, hSetBuffering, stderr, stdout)
import System.Posix.Process (exitImmediately, getProcessID)

main :: IO ()
main = runMain Cli.driveArguments Cli.driveUsage $ \case
  Cli.Check path -> readSchedule path >>= check . snd
  Cli.Steer socket' phases -> steerDrive socket' phases
  Cli.Run control host path -> readSchedule path >>= run control host path

-- | The file as read, and the schedule it holds; or the reasons it holds
-- none, on stderr, and exit.
readSchedule :: FilePath -> IO (T.Text, Schedule)
readSchedule path = do
  bytes <- B.readFile path
  text <- either (const (die (path <> ": not UTF-8"))) pure (TE.decodeUtf8' bytes)
  either (die . intercalate "\n" . map ((path <> ": ") <>)) (pure . (,) text) (parseSchedule text)

check :: Schedule -> IO ()
check s = do
  let r = wholeSeconds (scheduleRound s)
  putStrLn ("round = " <> show r)
  putStrLn ("watch = " <> unwords [show a | Address a <- map registerAddress (scheduleWatch s)])
  putStrLn ("final, in this order: " <> intercalate ", " [json (address t) <> " = " <> json (value v) | Command t v <- finalCommands (scheduleFinal s)])
  mapM_ (\(i, p) -> putStrLn ("phase " <> show i <> ": " <> phaseText p)) (zip [0 :: Int ..] (NE.toList (phaseList (schedulePhases s))))

-- | A phase's keys as a schedule states them.
phaseText :: Phase LastEnd -> String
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
run :: Maybe FilePath -> Host -> FilePath -> (T.Text, Schedule) -> IO ()
run control host path (text, s) = do
  hSetBuffering stdout LineBuffering
  (code, printed) <- withOutput outputGrace (driving control host path (text, s))
  case printed of
    AllPrinted -> exitWith code
    Dropped -> exitImmediately code

driving :: Maybe FilePath -> Host -> FilePath -> (T.Text, Schedule) -> Output -> IO ExitCode
driving control host path (text, s) output = do
  let line l = output (BLC.putStrLn (encodingToLazyByteString l))
      emitAt t entry = line (eventLine t entry)
      emit entry = getZonedTime >>= \t -> emitAt t entry
  (scheduled, steering) <- scheduleDrive viewWritability monotonicNow (\st -> mapM_ (stepEvent emitAt (steppedRound st)) (steppedEvents st)) s
  let listening = maybe id (\c -> withControl c (steered emit (scheduleRound s) steering)) control
      taken (PathTaken p) = ExitFailure 1 <$ output (hPutStrLn stderr (p <> ": exists; remove it where no drive listens on it"))
      -- a signal before the drive began, or as one that has written nothing
      -- closes its link
      interrupted i = interruptionExitCode i <$ emit (endEntry (Interrupted (toException (i :: Interruption))))
  -- the drive records the signal, and its finals run on its interruption;
  -- the handlers go before the socket, so that a signal while it is set
  -- up removes its file too
  myThreadId >>= interruptOnSignals (emit . signalEntry . signalName)
  handle interrupted . handle taken . listening $ do
    pid <- getProcessID
    emit (beginEntry pid path control text)
    finish <-
      drive
        (openAt host)
        (driveEvent output (closeSteering steering) line emit)
        (roundPeriod s)
        [need (scheduleWatch s) (const (pure ()))]
        scheduled
    -- as the finals' beginning did, where there were any
    ignoreSignals >> closeSteering steering
    emit (endEntry finish)
    case finish of
      Finished (GaveWay signs) -> output (hPutStrLn stderr (gaveWay signs))
      _ -> pure ()
    pure (exitCode finish)

-- | A change of phases from the socket: refused where its text states no
-- phases, handed to the schedule where it does, and recorded either way;
-- where it is handed over, before any round can step on it.
steered :: (Entry -> IO ()) -> PositiveSeconds -> Steering -> T.Text -> IO Reply
steered emit r steering text = case parseSteer r text of
  Left why -> Refused (T.pack (unlines why)) <$ emit (steerEntry text (Left why))
  Right ps -> do
    result <- steerWith steering ps (emit . steerEntry text . Right)
    pure $ case steerRefusal result of
      Nothing -> Took (T.pack (unlines (from : map phaseText (NE.toList (phaseList ps)))))
      Just why -> Refused (T.pack (why <> "\n"))
  where
    from = "from the next round, unless another change or the drive's end comes first:"

-- | Why the drive ran nothing, and what a person does about it.
gaveWay :: NE.NonEmpty Sign -> String
gaveWay signs =
  "gave way to a run already going, and wrote nothing: "
    <> signsText signs
    <> ". Start the schedule again once that run is over; clear a value that a program left behind with idm-write."

-- | 0 where the schedule or the compressor ended the drive, the shell's
-- status of the signal where one did, and 1 for an error or a drive that
-- gave way to a run already going.
exitCode :: Finish Done -> ExitCode
exitCode f = case f of
  Finished (GaveWay _) -> ExitFailure 1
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
  either (line . watchLine) emit (driveEntry viewSoftware viewWritability e)

-- | How long a drive that has ended waits for stdout to take the lines
-- left, before it exits without them.
outputGrace :: NominalDiffTime
outputGrace = 10
