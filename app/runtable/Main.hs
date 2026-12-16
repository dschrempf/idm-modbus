-- |
-- Module      :  Main
-- Description :  Line up a run's captures by time
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import qualified Data.ByteString.Lazy as BL
import Data.List (intercalate)
import IDM.Navigator.Capture.Web (parseWebLine)
import IDM.Navigator.Cli (Unparsed (..))
import IDM.Navigator.Cli.Runtable (Files (..), runtableArguments)
import IDM.Navigator.Runtable (Run (..), jsonLines, parseWriteLog, refusalText, runtable)
import IDM.Navigator.Schedule.Log (parseDriveLine)
import System.Environment (getArgs, getProgName)
import System.Exit (ExitCode (..), exitWith)
import System.IO (Handle, hPutStrLn, hSetEncoding, stderr, stdout, utf8)

main :: IO ()
main = do
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  case runtableArguments args of
    Left Help -> usage stdout
    Left Usage -> usage stderr >> exitWith (ExitFailure 2)
    Left (Invalid e) -> failWith 2 e
    Right (files, opts) -> do
      run <- readLines parseDriveLine (filesRun files)
      web <- maybe (pure []) (readLines parseWebLine) (filesWeb files)
      writes <- traverse (fmap parseWriteLog . readFile) (filesWrites files)
      case runtable opts (Run run web writes) of
        Left r -> failWith 2 (refusalText r)
        Right table -> mapM_ (putStrLn . intercalate "\t") table
  where
    readLines parse path = BL.readFile path >>= either (\e -> failWith 1 (path <> ": " <> e)) pure . jsonLines parse
    failWith :: Int -> String -> IO a
    failWith code e = hPutStrLn stderr e >> exitWith (ExitFailure code)

usage :: Handle -> IO ()
usage h = do
  name <- getProgName
  mapM_
    (hPutStrLn h)
    [ "usage: " <> name <> " RUN [--web WEBWATCH] [--writes LOG] [--mean SECONDS]",
      "         [--from HH:MM:SS] [--to HH:MM:SS] [--last]",
      "",
      "  Lines up a run's captures by time, a row per round of RUN, a watch of",
      "  idm-dump or the drive file of idm-drive: every address it reads, the",
      "  mean of what 74 held over SECONDS (120), and, given a webwatch of",
      "  idm-web, the compressor's speed and motor power, the PV page's",
      "  forecast, the heat pump's mode and the bits of its info, and the user",
      "  level. LOG is the write log of drivepv.py, for a watch. --from and --to",
      "  keep the rows from and to a time of day, each the first the run",
      "  reaches; --last prints the newest row only."
    ]
