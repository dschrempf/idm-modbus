-- |
-- Module      :  Main
-- Description :  Checks that do not need a heat pump
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Runs the checks of every layer, or those whose name contains one of the
-- arguments.
module Main (main) where

import Capture (captureChecks)
import Check (runChecks)
import Cli (cliChecks, outputChecks)
import Drive (driveChecks)
import Hold (holdChecks)
import Link (linkChecks)
import Modbus (modbusChecks)
import Register (registerChecks)
import Rounds (roundsChecks)
import Runtable (runtableChecks)
import Schedule (scheduleChecks)
import Signals (signalChecks)
import Software (softwareChecks)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import Web (webLinkChecks, webRoundChecks)
import WebProtocol (webProtocolChecks)
import WriteCore (writeCoreChecks)

main :: IO ()
main = do
  groups <-
    sequence
      [ modbusChecks,
        registerChecks,
        pure softwareChecks,
        pure writeCoreChecks,
        linkChecks,
        roundsChecks,
        driveChecks,
        scheduleChecks,
        captureChecks,
        runtableChecks,
        pure cliChecks,
        outputChecks,
        webProtocolChecks,
        webLinkChecks,
        pure webRoundChecks,
        pure holdChecks,
        signalChecks
      ]
  patterns <- getArgs
  passed <- runChecks patterns (concat groups)
  if passed then putStrLn "all checks passed" else exitFailure
