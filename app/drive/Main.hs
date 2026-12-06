{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}

-- |
-- Module      :  Main
-- Description :  Run a schedule of writes to 74, 88 and 4108, and record what the controller did
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Control.Concurrent (ThreadId, myThreadId, throwTo)
import Control.Concurrent.MVar (newMVar, withMVar)
import Control.Exception (IOException, fromException, try)
import Control.Monad (void)
import qualified Data.ByteString as B
import Data.Either (isRight)
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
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
import IDM.Navigator.Drive (Command (..), DriveEvent, DriveOn (..), Finish (..), drive)
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Log
import IDM.Navigator.Schedule.Parse (parseSchedule)
import IDM.Navigator.Schedule.Step
import qualified IDM.Navigator.Table as Table
import System.Environment (getArgs, getProgName)
import System.Exit (ExitCode (..), exitFailure, exitWith)
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, hSetEncoding, stderr, stdout, utf8)
import System.Posix.Process (getProcessID)
import System.Posix.Signals (Handler (..), installHandler, sigHUP, sigINT, sigTERM)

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
  hPutStrLn stderr "  in this order. It writes nothing unless the controller runs the"
  hPutStrLn stderr "  software the table describes, data/navigator-10-software.tsv."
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
  putStrLn ("final, in this order: " <> intercalate ", " [address t <> " = " <> value v | Command t v <- finalCommands (scheduleFinal s)])
  mapM_
    (\(i, p) -> putStrLn ("phase " <> show i <> ": " <> intercalate ", " [k <> " = " <> v | (k, v) <- phaseKeys p]))
    (zip [0 :: Int ..] (NE.toList (schedulePhases s)))

-- | An event line, at the time given.
type Emit = ZonedTime -> Entry -> IO ()

run :: String -> FilePath -> (T.Text, Schedule) -> IO ()
run host path (text, s) = do
  hSetBuffering stdout LineBuffering
  lock <- newMVar ()
  let line l = withMVar lock (const (putStrLn l))
      emitAt t entry = line (eventLine t entry)
      emit entry = getZonedTime >>= \t -> emitAt t entry
  driver <- either (\e -> hPutStrLn stderr e >> exitFailure) pure (traverse readable [1100, 4122])
  pid <- getProcessID
  myThreadId >>= interruptOnSignals emit
  emit (beginEntry pid path text)
  begun <- getMonotonicTime
  progress <- newIORef notBegun
  let -- A round whose commands could not go out is not stepped, so a phase's
      -- 88, which goes in its first round only, waits for one that can write.
      stepping r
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
      (Drive driver stepping (finalCommands (scheduleFinal s)))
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
    Just (Interruption signal) -> ExitFailure (128 + fromIntegral signal)
    Nothing -> ExitFailure 1

-- | What the schedule sees of a round: 1100 and 4122, and the time the read
-- of 1100 went out, on the monotonic clock, since the drive began.
observation :: Double -> Round -> IO Observation
observation begun r = do
  now <- getMonotonicTime
  pure
    Observation
      { observedAt = Instant (maybe now askedMonotonic (askedOf r 1100) - begun),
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
    at1100 = maybe getZonedTime (pure . askedAt) (askedOf r 1100) >>= \t -> emitAt t (stepEntry e)

-- | The line of what the drive did: a read as a watch writes it, and the
-- rest as events. The finals ignore SIGINT, SIGTERM and SIGHUP from their
-- beginning.
driveEvent :: (String -> IO ()) -> (Entry -> IO ()) -> DriveEvent -> IO ()
driveEvent line emit e = do
  case e of
    Drive.Finals -> ignoreSignals
    _ -> pure ()
  either line emit (driveEntry viewSoftware (isRight . viewWritable) e)

-- | On the first SIGINT, SIGTERM or SIGHUP, ignore all three from then on,
-- write a @signal@ line, and interrupt the drive, whose finals then run under the
-- ordinary mask, so that the timeouts of their requests still work. The
-- drive is interrupted also where the line cannot be written, as when
-- stdout is a pipe whose reader the same SIGINT ended.
interruptOnSignals :: (Entry -> IO ()) -> ThreadId -> IO ()
interruptOnSignals emit mainThread = do
  fired <- newIORef False
  let on signal name = void (installHandler signal (Catch (once fired signal name)) Nothing)
  on sigINT "SIGINT"
  on sigTERM "SIGTERM"
  -- a hangup, as where the ssh session the drive runs in drops, would
  -- otherwise end it without the finals
  on sigHUP "SIGHUP"
  where
    once fired signal name = do
      first <- atomicModifyIORef' fired (\f -> (True, not f))
      if first
        then do
          ignoreSignals
          void (try (emit (signalEntry name)) :: IO (Either IOException ()))
          throwTo mainThread (Interruption signal)
        else pure ()

-- | Ignore SIGINT, SIGTERM and SIGHUP, also for an exit that no signal began: under
-- the ordinary mask, a second interruption would arrive at the first wait
-- for an answer.
ignoreSignals :: IO ()
ignoreSignals = mapM_ (\signal -> void (installHandler signal Ignore Nothing)) [sigINT, sigTERM, sigHUP]
