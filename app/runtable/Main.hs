-- |
-- Module      :  Main
-- Description :  Line up a run's captures by time
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import qualified Data.ByteString.Lazy as BL
import Data.List (intercalate)
import IDM.Navigator.Capture.Web (parseWebLine)
import IDM.Navigator.Cli (runMain, usageError)
import IDM.Navigator.Cli.Runtable (Files (..), runtableArguments, runtableUsage)
import IDM.Navigator.Runtable (Run (..), jsonLines, parseWriteLog, refusalText, runtable)
import IDM.Navigator.Schedule.Log (parseDriveLine)
import System.Exit (die)

main :: IO ()
main = runMain runtableArguments runtableUsage $ \(files, opts) -> do
  run <- readLines parseDriveLine (filesRun files)
  web <- maybe (pure []) (readLines parseWebLine) (filesWeb files)
  writes <- traverse (fmap parseWriteLog . readFile) (filesWrites files)
  case runtable opts (Run run web writes) of
    Left r -> usageError (refusalText r)
    Right table -> mapM_ (putStrLn . intercalate "\t") table
  where
    readLines parse path = BL.readFile path >>= either (\e -> die (path <> ": " <> e)) pure . jsonLines parse
