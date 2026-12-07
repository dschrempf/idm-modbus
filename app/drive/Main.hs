{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  Main
-- Description :  Run a schedule of writes to 74, 88 and 4108, and record what the controller did
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (myThreadId)
import Control.Concurrent.MVar (newMVar, withMVar)
import Control.Exception (fromException)
import Data.Aeson.Encoding (Encoding, encodingToLazyByteString)
import qualified Data.Aeson.Key as K
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString.Lazy.Char8 as BLC
import Data.Either (isRight)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (find, intercalate)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (ZonedTime, getZonedTime)
import Data.Word (Word16)
import GHC.Clock (getMonotonicTime)
import IDM.Modbus.TCP
import IDM.Navigator.Capture (value)
import IDM.Navigator.Client (Answer (..), Sample (..), SessionView (..), defaultPoll, navigatorPort, navigatorUnit, open, viewWritable)
import IDM.Navigator.Drive (Command (..), DriveEvent, DriveEventOn (..), DriveOn (..), Finish (..), defaultReopening, drive)
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Link (LinkEventOn (..), SentAt (..))
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Log
import IDM.Navigator.Schedule.Parse (parseSchedule)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Signals (Interruption, ignoreSignals, interruptOnSignals, interruptionExitCode)
import IDM.Navigator.Software (mismatchText, modbusVersionText)
import qualified IDM.Navigator.Table as Table
import System.Environment (getArgs, getProgName)
import System.Exit (ExitCode (..), exitFailure, exitWith)
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import System.Posix.Process (getProcessID)
import System.Posix.Signals (Signal, sigHUP, sigINT, sigTERM)

main :: IO ()
main = do
  -- names and units are German, which a locale such as C cannot encode
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  case args of
    ["--check", path] -> readSchedule path >>= check . snd
    [host, path] | take 1 host /= "-" -> readSchedule path >>= run host path
    _ -> usage

usage :: IO ()
usage = do
  name <- getProgName
  hPutStrLn stderr $ "usage: " <> name <> " HOST SCHEDULE"
  hPutStrLn stderr $ "       " <> name <> " --check SCHEDULE"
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
  hPutStrLn stderr "  first event names the pid to send SIGTERM to."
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
  let Period r = scheduleRound s
  putStrLn ("round = " <> show r)
  putStrLn ("watch = " <> unwords [show a | Address a <- map registerAddress (scheduleWatch s)])
  putStrLn ("final, in this order: " <> intercalate ", " [json (address t) <> " = " <> json (value v) | Command t v <- finalCommands (scheduleFinal s)])
  mapM_
    (\(i, p) -> putStrLn ("phase " <> show i <> ": " <> intercalate ", " [K.toString k <> " = " <> json v | (k, v) <- phaseKeys p]))
    (zip [0 :: Int ..] (NE.toList (schedulePhases s)))
  where
    json = T.unpack . TE.decodeUtf8 . BL.toStrict . encodingToLazyByteString

-- | An event line, at the time given.
type Emit = ZonedTime -> Entry -> IO ()

run :: String -> FilePath -> (T.Text, Schedule) -> IO ()
run host path (text, s) = do
  hSetBuffering stdout LineBuffering
  lock <- newMVar ()
  let line l = withMVar lock (const (BLC.putStrLn (encodingToLazyByteString l)))
      emitAt t entry = line (eventLine t entry)
      emit entry = getZonedTime >>= \t -> emitAt t entry
  driver <- either (\e -> hPutStrLn stderr e >> exitFailure) pure (traverse readable [1100, 4122])
  pid <- getProcessID
  -- the drive records the signal, and its finals run on its interruption
  myThreadId >>= interruptOnSignals (emit . signalEntry . signalName)
  emit (beginEntry pid path text)
  begun <- getMonotonicTime
  progress <- newIORef notBegun
  let -- A round whose commands could not go out is not stepped, so a phase's
      -- 88, which goes in its first round only, waits for one that can write.
      -- The schedule is fixed before the run, so what its writes came to
      -- does not steer it; the log has them.
      stepping _ r
        | Just session <- roundSession r,
          Right _ <- viewWritable session = do
            o <- observation begun r
            (p', es, result) <- (\p -> step s p o) <$> readIORef progress
            writeIORef progress p'
            mapM_ (stepEvent emitAt r) es
            pure result
        | otherwise = pure (Right [])
      opening = open defaultPatience defaultPoll (Host host) navigatorPort navigatorUnit
  finish <-
    drive
      opening
      (driveEvent line emit)
      (scheduleRound s)
      [need (scheduleWatch s) (const (pure ()))]
      (Drive driver stepping (finalCommands (scheduleFinal s)) defaultReopening)
  emit (endEntry finish)
  exitWith (exitCode finish)
  where
    readable n = either (const (Left (show n <> ": not readable"))) Right (Table.readableAt n)

-- | 0 where the schedule or the compressor ended the drive, the shell's
-- status of the signal where one did, and 1 for an error.
exitCode :: Finish r -> ExitCode
exitCode f = case f of
  Finished _ -> ExitSuccess
  Interrupted e -> case fromException e of
    Just i -> interruptionExitCode (i :: Interruption)
    Nothing -> ExitFailure 1

-- | What the schedule sees of a round: 1100 and 4122, and the time the read
-- of 1100 went out, on the monotonic clock, since the drive began.
observation :: Double -> Round -> IO Observation
observation begun r = do
  now <- getMonotonicTime
  pure
    Observation
      { observedAt = Instant (maybe now (sentMonotonic . askedTime) (askedOf r 1100) - begun),
        observedCompressor = compressorOf =<< readingAt 1100,
        observedDraw = drawOf =<< readingAt 4122
      }
  where
    readingAt a = either (const Nothing) (Just . answerReading) . sampleResult =<< roundSample r (Address a)

askedOf :: Round -> Word16 -> Maybe Asked
askedOf r a = find ((== Address a) . registerAddress . askedRegister) (roundReads r)

-- | The line of what the step did. The run's start and stop are stamped with
-- the time the read of 1100 went out.
stepEvent :: Emit -> Round -> Event -> IO ()
stepEvent emitAt r e = case e of
  CompressorStarted -> at1100
  CompressorStopped -> at1100
  _ -> getZonedTime >>= \t -> emitAt t (stepEntry e)
  where
    at1100 = maybe getZonedTime (pure . sentLocal . askedTime) (askedOf r 1100) >>= \t -> emitAt t (stepEntry e)

-- | The line of what the drive did: a read as a watch writes it, and the
-- rest as events. The finals ignore SIGINT, SIGTERM and SIGHUP from their
-- beginning.
driveEvent :: (Encoding -> IO ()) -> (Entry -> IO ()) -> DriveEvent -> IO ()
driveEvent line emit e = do
  case e of
    Drive.Finals -> ignoreSignals
    RoundEvent (LinkDid (SessionOpened v)) -> warn v
    _ -> pure ()
  either line emit (driveEntry viewSoftware (isRight . viewWritable) e)

-- | On the terminal, both versions, where the session read another software
-- than the table describes.
warn :: SessionView -> IO ()
warn v =
  either
    (hPutStrLn stderr . ("warning: " <>) . T.unpack . mismatchText (T.pack . show) modbusVersionText Table.navigator10Software)
    (const (pure ()))
    (viewWritable v)

-- | The name a @signal@ line gives a signal.
signalName :: Signal -> String
signalName signal
  | signal == sigINT = "SIGINT"
  | signal == sigTERM = "SIGTERM"
  | signal == sigHUP = "SIGHUP"
  | otherwise = show signal
