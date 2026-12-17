-- |
-- Module      :  Main
-- Description :  The leak check over every commit
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Runs @tools\/check-leaks.py history@, so that a clone without the hooks
-- fails too, and exits as it does. Outside a git checkout, as in the build
-- of the flake, there is no history to check, and it passes.
module Main (main) where

import System.Directory (doesPathExist)
import System.Exit (exitWith)
import System.Process (rawSystem)

main :: IO ()
main = do
  checkout <- doesPathExist ".git"
  if checkout
    then exitWith =<< rawSystem "python3" ["tools/check-leaks.py", "history"]
    else putStrLn "leaks: not a git checkout, so no history to check"
