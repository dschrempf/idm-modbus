-- |
-- Module      :  Main
-- Description :  Checks that do not need a heat pump
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Runs the checks of every layer, or those whose name contains one of the
-- arguments.
--
-- The suite is a list of @(name, Outcome)@ pairs, grouped by layer in the
-- modules of @test\/@. A new invariant is a new entry in its layer's group:
-- @Modbus@ the framing and a connection, @Register@ the table, decoding,
-- encoding and the targets, @Software@ a version, @WriteCore@ a write's
-- decision, @Link@ a link, @Rounds@ rounds and their cadence, @Drive@ the
-- drive loop and a schedule's drive, @Runtable@ @idm-runtable@'s table and
-- arguments, @Schedule@ a schedule's parser and step and the socket that
-- steers it, @Capture@ a line the executables print, the walk, how a
-- capture that reads once goes on past a failure, and the fixtures of
-- @tools\/@, @Cli@ the executables' arguments, how a capture's end reads and
-- exits, and their output, @WebProtocol@ the web protocol and a web session,
-- @Web@ a web link, a web round and the hold in IO, @Hold@ the hold's
-- decisions, @Signals@ the signal handlers.
--
-- A check against a fake reuses its layer's: @FakeController@'s controller
-- in @State@, which rounds and drives read through a link, @WriteCore@'s for
-- a write, @Link@'s for a link from several threads, @Web.Fake@'s web link
-- and lock and @Web.Hold@'s controller for a web link and the hold.
-- @Support@ holds what several groups share. @Check@ builds an @Outcome@:
-- @expect actual expected@ prints both values where they differ, @that@
-- names a condition with nothing worth printing, and @inCase@ names the case
-- a failure is of.
--
-- The suite needs no heat pump. It opens listeners on the loopback
-- interface, for Modbus and as fake web backends, each under a time limit,
-- so that a defect fails its checks (@timedOut@) rather than hanging the
-- suite; it raises SIGHUP and SIGTERM on its own process; and it reads
-- @schedules\/@, @data\/navigator-10-targets.tsv@ and @tools\/fixtures\/@, and
-- @captures\/@ where it holds write logs, each with its watch, to check that
-- a write log and the same writes as a drive file's give one table.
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
