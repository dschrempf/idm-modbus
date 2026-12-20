{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  Cli
-- Description :  Checks of the executables' arguments
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Cli (cliChecks, outputChecks) where

import Check (Check, expect, that, timedOut)
import qualified Data.ByteString as B
import Data.Char (isAsciiLower)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf, nub, sort)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Text as T
import IDM.Modbus.TCP.Internal (Address (..), BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..), Host (..))
import IDM.Navigator.Capture.Tenacity (Captured (..), Cause (..), Failed (..), Fatal (..), Incomplete (..), Tenacity (..), Texts (..), Unsent (..), defaultTenacity)
import IDM.Navigator.Cli (Unparsed (..), captureEnding, periodArg, tenacityArgs)
import qualified IDM.Navigator.Cli.Drive as Drive
import qualified IDM.Navigator.Cli.Dump as Dump
import IDM.Navigator.Cli.Output (Printed (..), withOutput)
import IDM.Navigator.Cli.Runtable (runtableArguments, runtableFlags, runtableUsage)
import qualified IDM.Navigator.Cli.Web as WebCli
import IDM.Navigator.Cli.Write (Consent (..), MissingConsent (..), Plan (..), Unplanned (..), consentFor, plan, writeArguments, writeFlags, writeUsage)
import IDM.Navigator.Client (ReadFailure (..))
import IDM.Navigator.Duration (delayFor, microseconds, monotonicNow, timeoutAfter)
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Signals (Interruption (..))
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import IDM.Navigator.Web
import IDM.Navigator.Web.Clock (Force (..))
import Support (register, spanOf)
import System.Exit (ExitCode (..))
import System.Posix.Signals (sigINT, sigTERM)

-- | The checks of the executables' arguments.
cliChecks :: [Check]
cliChecks = helpChecks <> writeChecks <> driveChecks <> readArguments

-- | An executable's arguments as the checks see them.
data Program = Program
  { programName :: String,
    programParse :: [String] -> Either Unparsed (),
    programFlags :: [String],
    programUsage :: String -> [String],
    -- | arguments it takes, which together name every flag it takes
    programExamples :: [[String]]
  }

programs :: [Program]
programs =
  [ Program
      "idm-dump"
      (fmap (const ()) . Dump.dumpArguments)
      Dump.dumpFlags
      Dump.dumpUsage
      [["h", "--all"], ["h", "--json"], ["h", "--watch", "10", "1066"], ["h", "--widths", "1534"], ["h", "--give-up-after", "1", "--pause-after-failure", "1"]],
    Program
      "idm-web"
      (fmap (const ()) . WebCli.webArguments)
      WebCli.webFlags
      WebCli.webUsage
      [ ["h", "--status"],
        ["h", "--show", "4768"],
        ["h", "--notices"],
        ["h", "--watch", "10", "--reason", "--installer", "4768"],
        ["h", "--give-up-after", "1", "--pause-after-failure", "1", "--walk", "--installer"],
        ["h", "--graphs", "--span", "7200"],
        ["h", "--enter-installer"],
        ["h", "--leave-installer", "--force"],
        ["h", "--set-clock"]
      ],
    Program "idm-write" (fmap (const ()) . writeArguments) writeFlags writeUsage [["h", "74", "3.0", "--eeprom"]],
    Program
      "idm-drive"
      (fmap (const ()) . Drive.driveArguments)
      Drive.driveFlags
      Drive.driveUsage
      [["--control", "c.sock", "h", "s.toml"], ["--check", "s.toml"], ["--steer", "c.sock", "p"]],
    Program
      "idm-runtable"
      (fmap (const ()) . runtableArguments)
      runtableFlags
      runtableUsage
      [["r", "--web", "w", "--writes", "l", "--mean", "60", "--from", "10:00:00", "--to=11:00:00", "--last"]]
  ]

-- | What every executable does with @--help@ and @-h@, and how its usage
-- and its parser agree on the flags.
helpChecks :: [Check]
helpChecks =
  [ ( "every executable takes --help and -h, wherever they stand, for its usage",
      mapM_
        (\p -> mapM_ (\args -> that (programName p <> " " <> unwords args) (programParse p args == Left Help)) asking)
        programs
    ),
    ( "every executable's usage names the flags its parser takes, and no other",
      mapM_ (\p -> expect (programName p, usageFlags (programUsage p "PROGRAM")) (programName p, sorted (programFlags p))) programs
    ),
    ( "every executable's parser takes each of its flags, and refuses one it does not name wherever it stands",
      do
        mapM_
          ( \p -> do
              mapM_ (\args -> expect (programName p, args, programParse p args) (programName p, args, Right ())) (programExamples p)
              expect (programName p, sorted [takeWhile (/= '=') a | args <- programExamples p, a <- args, "--" `isPrefixOf` a]) (programName p, sorted (programFlags p))
              mapM_ (\args -> expect (programName p, args, programParse p args) (programName p, args, Left Usage)) [a <> ["--bogus"] | a <- programExamples p]
          )
          programs
        -- an argument a mode takes, where a strict parser would not refuse
        -- it as an extra one but read it as a setting id
        expect (WebCli.webArguments ["h", "--show", "--x"]) (Left Usage)
    )
  ]
  where
    asking = [["--help"], ["-h"], ["h", "--help"], ["h", "74", "3.0", "-h"]]
    sorted = nub . sort

-- | The flags a usage names: each word that begins with @--@, after a
-- bracket, a bar or a quote, up to what no flag spells; but for one that
-- follows another executable's name, which is that executable's flag.
usageFlags :: [String] -> [String]
usageFlags ls = nub (sort [f | l <- ls, let ws = words l, (before, w) <- zip ("" : ws) ws, not ("idm-" `isPrefixOf` before), Just f <- [flag w]])
  where
    flag w = case dropWhile (`elem` "[(|'\"") w of
      '-' : '-' : rest@(c : _) | isAsciiLower c -> Just ("--" <> takeWhile (\x -> isAsciiLower x || x == '-') rest)
      _ -> Nothing

-- | What @idm-write@ decides before it connects.
writeChecks :: [Check]
writeChecks =
  [ ( "idm-write sends nothing for an EEPROM target without --eeprom, and needs it for no other",
      do
        expect (consentFor NotConsented SEepromCycle) (Left MissingConsent)
        expect (consentFor Consented SEepromCycle) (Right ())
        expect (consentFor NotConsented SFree) (Right ())
        expect (consentFor Consented SFree) (Right ())
    ),
    ( "idm-write takes a target's address and a value its datatype spells",
      do
        planned "74" "3.0" (Address 74, Real 3)
        planned "74" "-0.5" (Address 74, Real (-0.5))
        planned "4108" "2" (Address 4108, Real 2)
        refused "75" "3.0" notATarget
        refused "-74" "3.0" notATarget
        refused "65610" "3.0" notATarget
        refused "74" "three" notAValue
    ),
    ( "idm-write reads a host, an address, a value and --eeprom last, and says why it plans no write",
      do
        written ["h", "74", "3.0"] (Host "h", Address 74, Real 3)
        written ["h", "74", "3.0", "--eeprom"] (Host "h", Address 74, Real 3)
        mapM_
          (\args -> refusedWith args Usage)
          [[], ["h"], ["h", "74"], ["h", "74", "3.0", "--bogus"], ["h", "74", "--eeprom", "3.0"], ["--eeprom", "h", "74", "3.0"], ["h", "74", "3.0", "--eeprom", "--eeprom"]]
        refusedWith ["h", "75", "3.0"] (Invalid "75: not a target; see the usage for the list")
        refusedWith ["h", "74", "three"] (Invalid "three: not a value of 74 Aktueller PV-Überschuss")
    ),
    ( "a whole number past Int reads as itself or not at all, never wrapped, and a duration past Int's microseconds waits the longest it can",
      -- 2^64 + 46, 2^64 + 102 and 2^64 + 10 wrap to 46, 102 and 10 as an Int
      do
        expect (parseValue (register 1032) (T.pack "18446744073709551662")) Nothing
        expect (WebCli.webArguments ["h", "--graphs", "18446744073709551718", "--span", "7200"]) (Left (Invalid "18446744073709551718: not a graph id"))
        expect (WebCli.webArguments ["h", "--graphs", "--span", "18446744073709551626"]) (Left (Invalid "18446744073709551626: not FROM[:STEP[:TO]] in seconds"))
        expect (periodArg "18446744073709551626") (Right (period (positiveSecondsOf @18446744073709551626)))
        expect (microseconds 1e14) maxBound
        expect (microseconds (-1e14)) minBound
    ),
    ( "whole seconds are built checked: positive ones from 1, not negative ones from 0, each its seconds as a duration",
      do
        expect (positiveSeconds 0) Nothing
        expect (positiveSeconds (-1)) Nothing
        expect (toDuration <$> positiveSeconds 1) (Just 1)
        expect (positiveSeconds 120) (Just (positiveSecondsOf @120))
        expect (nonNegativeSeconds (-1)) Nothing
        expect (toDuration <$> nonNegativeSeconds 0) (Just 0)
        expect (nonNegativeSeconds 15) (Just (nonNegativeSecondsOf @15))
        expect (wholeSeconds <$> positiveSeconds 18446744073709551626) (Just 18446744073709551626)
    ),
    ( "a value is parsed as its register's datatype spells it",
      let at a = case filter ((== Address a) . registerAddress) Table.navigator10 of
            r : _ -> r
            [] -> error ("no register at " <> show a)
       in do
            -- 1005, the operating mode, an enumeration; 1710, a BOOL request
            expect (registerScale (at 1005)) Enumeration
            expect (parseValue (at 1005) (T.pack "2")) (Just (Code 2))
            expect (registerDatatype (at 1710)) Boolean
            expect (map (parseValue (at 1710) . T.pack) ["0", "1", "2", "true"]) [Just (Flag False), Just (Flag True), Nothing, Nothing]
            expect (parseValue (at 74) (T.pack "1")) (Just (Real 1))
    )
  ]
  where
    planned a v expected = case plan a v NotConsented of
      Right (Plan t x) -> expect (registerAddress (targetRegister t), x) expected
      Left u -> Left ("refused: " <> show u)
    refused a v (what, kind) = case plan a v NotConsented of
      Right (Plan t x) -> Left ("planned " <> show (registerAddress (targetRegister t), x) <> ", expected " <> what)
      Left u -> that ("expected " <> what <> ", got " <> show u) (kind u)
    written args (h, a, v) = case writeArguments args of
      Right (h', Plan t x) -> expect (h', registerAddress (targetRegister t), x) (h, a, v)
      Left u -> Left ("refused: " <> show u)
    refusedWith args u = case writeArguments args of
      Right (h, Plan t x) -> Left ("planned " <> show (h, registerAddress (targetRegister t), x) <> ", expected " <> show u)
      Left u' -> expect u' u
    notATarget = ("not a target", \case NotATarget _ -> True; _ -> False)
    notAValue = ("not a value", \case NotAValue _ _ -> True; _ -> False)

-- | How @idm-drive@ reads its arguments, which scripts call.
driveChecks :: [Check]
driveChecks =
  [ ( "idm-drive reads a run, a run with a socket, a check, and a change of phases",
      do
        expect (Drive.driveArguments ["h", "s.toml"]) (Right (Drive.Run Nothing (Host "h") "s.toml"))
        expect (Drive.driveArguments ["h", "-s.toml"]) (Right (Drive.Run Nothing (Host "h") "-s.toml"))
        expect (Drive.driveArguments ["--control", "c.sock", "h", "s.toml"]) (Right (Drive.Run (Just "c.sock") (Host "h") "s.toml"))
        expect (Drive.driveArguments ["--check", "s.toml"]) (Right (Drive.Check "s.toml"))
        expect (Drive.driveArguments ["--check", "--steer"]) (Right (Drive.Check "--steer"))
        expect (Drive.driveArguments ["--steer", "c.sock", "surplus = 1.0, until = \"stop\""]) (Right (Drive.Steer "c.sock" (T.pack "surplus = 1.0, until = \"stop\"" :| [])))
        expect (Drive.driveArguments ["--steer", "c.sock", "a", "b"]) (Right (Drive.Steer "c.sock" (T.pack "a" :| [T.pack "b"])))
    ),
    ( "idm-drive refuses what fits no form, and a host that begins with -",
      mapM_
        (\args -> expect (Drive.driveArguments args) (Left Usage))
        [ [],
          ["h"],
          ["h", "s.toml", "x"],
          ["-x", "s.toml"],
          ["--check"],
          ["--check", "a", "b"],
          ["--steer"],
          ["--steer", "c.sock"],
          ["--control", "c.sock", "h"],
          ["--control", "c.sock", "-x", "s.toml"],
          ["--control", "c.sock", "h", "s.toml", "x"],
          ["h", "s.toml", "--control", "c.sock"]
        ]
    )
  ]

-- | How @idm-dump@ and @idm-web@ read their arguments.
readArguments :: [Check]
readArguments =
  [ ( "idm-dump reads a host and a mode",
      do
        expect (Dump.dumpArguments ["h"]) (Right (Host "h", Dump.Report Dump.Fitted defaultTenacity))
        expect (Dump.dumpArguments ["h", "--all"]) (Right (Host "h", Dump.Report Dump.Documented defaultTenacity))
        expect (Dump.dumpArguments ["h", "1090", "1012"]) (Right (Host "h", Dump.Report (Dump.Named [register 1090, register 1012]) defaultTenacity))
        expect (Dump.dumpArguments ["h", "--json"]) (Right (Host "h", Dump.Capture defaultTenacity))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1066", "1012"]) (Right (Host "h", Dump.Watch (period (positiveSecondsOf @10)) [register 1066, register 1012]))
        expect (Dump.dumpArguments ["h", "--widths", "1534", "65534"]) (Right (Host "h", Dump.Widths [Address 1534, Address 65534] defaultTenacity))
    ),
    ( "idm-dump refuses what fits no form, a period that is not positive, an address it cannot read",
      do
        mapM_ (\args -> expect (Dump.dumpArguments args) (Left Usage)) [[], ["h", "--watch", "10"], ["h", "--widths"], ["h", "--all", "--json"], ["h", "--bogus"], ["h", "--all", "1000"], ["h", "-1"]]
        expect (Dump.dumpArguments ["h", "--watch", "0", "1000"]) (Left (Invalid "0: not a positive whole number of seconds"))
        -- the period is read first
        expect (Dump.dumpArguments ["h", "--watch", "x", "1"]) (Left (Invalid "x: not a positive whole number of seconds"))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1650"]) (Left (Invalid "1650: write-only"))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1"]) (Left (Invalid "1: not an address in the parameter list"))
        expect (Dump.dumpArguments ["h", "1090", "1650"]) (Left (Invalid "1650: write-only"))
        expect (Dump.dumpArguments ["h", "1090", "1"]) (Left (Invalid "1: not an address in the parameter list"))
        expect (Dump.dumpArguments ["h", "--widths", "65535"]) (Left (Invalid "65535: not an address below 65535"))
        expect (Dump.dumpArguments ["h", "--widths", "-1"]) (Left (Invalid "-1: not an address below 65535"))
    ),
    ( "idm-dump counts an absent address and a refusal apart from a read that failed",
      let ended = ReadFailed (Ended NoAnswer)
          unsent = ReadFailed (Unsent NoAnswer)
          absent = ReadFailed (BadAnswer (DeviceException IllegalDataAddress))
          refused = ReadFailed (BadAnswer (DeviceException IllegalDataValue))
       in expect (map Dump.miss [absent, refused, ended, unsent, WidthDiffers (B.pack [0])]) [Dump.AbsentAddress, Dump.Refused, Dump.Failed, Dump.Failed, Dump.Failed]
    ),
    ( "a capture that reads once exits 0 where it got to its end, counting what got no reply, 1 where it stopped, and 128 and the signal on one",
      let ended unreplied incomplete = captureEnding id (Texts id id id id) (Captured (Just "v") ([] :: [()]) unreplied incomplete)
          stoppedAt q c = Just (Incomplete q c)
       in do
            expect (ended 0 Nothing) ([], ExitSuccess)
            expect (ended 1 Nothing) (["1 request got no reply; the capture records each"], ExitSuccess)
            expect (ended 3 Nothing) (["3 requests got no reply; the capture records each"], ExitSuccess)
            expect
              (ended 2 (stoppedAt (Just "q") (GaveUp 300 (FailedUnreplied "no answer"))))
              ( [ "2 requests got no reply; the capture records each",
                  "the capture stopped at q: nothing replied for 300 s, the last failure: no answer; it holds what it read before"
                ],
                ExitFailure 1
              )
            expect
              (ended 0 (stoppedAt Nothing (SessionChanged "a" "b")))
              (["the capture stopped at no request: a session runs b, the capture began on a; it holds what it read before"], ExitFailure 1)
            expect (snd (ended 0 (stoppedAt (Just "q") (Fatally (OpeningRefused "PIN refused"))))) (ExitFailure 1)
            expect (snd (ended 0 (stoppedAt (Just "q") (NeverSent (NoSessionHeld Nothing))))) (ExitFailure 1)
            expect (snd (ended 0 (stoppedAt (Just "q") (Threw "boom")))) (ExitFailure 1)
            expect (snd (ended 0 (stoppedAt (Just "q") (Interrupted (Interruption sigTERM))))) (ExitFailure (128 + fromIntegral sigTERM))
            expect (snd (ended 0 (stoppedAt Nothing (Interrupted (Interruption sigINT))))) (ExitFailure (128 + fromIntegral sigINT))
    ),
    ( "the flags of a capture that reads once come right after the host, each once, in either order, the default's field where one is not given",
      do
        expect (tenacityArgs ["--all"]) (Right (Nothing, ["--all"]))
        expect (tenacityArgs ["--give-up-after", "60", "--all"]) (Right (Just defaultTenacity {giveUpAfter = 60}, ["--all"]))
        expect (tenacityArgs ["--pause-after-failure", "0"]) (Right (Just defaultTenacity {pauseAfterFailure = 0}, []))
        expect (tenacityArgs ["--give-up-after", "0"]) (Right (Just defaultTenacity {giveUpAfter = 0}, []))
        let both = Right (Just (Tenacity {giveUpAfter = 60, pauseAfterFailure = 2}), ["--walk"])
        expect (tenacityArgs ["--give-up-after", "60", "--pause-after-failure", "2", "--walk"]) both
        expect (tenacityArgs ["--pause-after-failure", "2", "--give-up-after", "60", "--walk"]) both
        expect (tenacityArgs ["--give-up-after", "60", "--give-up-after", "60"]) (Left (Invalid "--give-up-after: given twice, or without SECONDS"))
        expect (tenacityArgs ["--pause-after-failure"]) (Left (Invalid "--pause-after-failure: given twice, or without SECONDS"))
        expect (tenacityArgs ["--give-up-after", "-1"]) (Left (Invalid "--give-up-after -1: not a whole number of seconds"))
        expect (tenacityArgs ["--give-up-after", "x"]) (Left (Invalid "--give-up-after x: not a whole number of seconds"))
    ),
    ( "idm-dump takes those flags for every run but a watch",
      do
        let quick = defaultTenacity {giveUpAfter = 30}
        expect (Dump.dumpArguments ["h", "--give-up-after", "30"]) (Right (Host "h", Dump.Report Dump.Fitted quick))
        expect (Dump.dumpArguments ["h", "--give-up-after", "30", "--json"]) (Right (Host "h", Dump.Capture quick))
        expect (Dump.dumpArguments ["h", "--give-up-after", "30", "--widths", "1534"]) (Right (Host "h", Dump.Widths [Address 1534] quick))
        expect (Dump.dumpArguments ["h", "--give-up-after", "30", "--watch", "10", "1066"]) (Left (Invalid "--give-up-after and --pause-after-failure: not for --watch"))
        expect (Dump.dumpArguments ["h", "--json", "--give-up-after", "30"]) (Left Usage)
    ),
    ( "idm-web takes those flags for --walk and --graphs only",
      do
        let quick = defaultTenacity {pauseAfterFailure = 1}
        expect (WebCli.webArguments ["h", "--pause-after-failure", "1", "--walk", "--installer"]) (Right (Host "h", WebCli.Walk WebCli.HoldInstaller quick []))
        expect
          (WebCli.webArguments ["h", "--pause-after-failure", "1", "--graphs", "--span", "7200"])
          (Right (Host "h", WebCli.Graphs [] [spanOf 7200 0 Nothing] WebCli.AsItIs quick))
        let refused = Left (Invalid "--give-up-after and --pause-after-failure: for --walk and --graphs only")
        mapM_ (\mode -> expect (WebCli.webArguments (["h", "--pause-after-failure", "1"] <> mode)) refused) [["--status"], ["--show", "4768"], ["--notices"], ["--watch", "10", "4768"], ["--enter-installer"], ["--leave-installer"], ["--set-clock"]]
        expect (WebCli.webArguments ["h", "--walk", "--pause-after-failure", "1"]) (Left Usage)
    ),
    ( "idm-web reads a host and a mode",
      do
        expect (WebCli.webArguments ["h", "--status"]) (Right (Host "h", WebCli.Report))
        expect (WebCli.webArguments ["h", "--show", "4768", "5888"]) (Right (Host "h", WebCli.Show [idOf "4768", idOf "5888"]))
        expect (WebCli.webArguments ["h", "--watch", "10", "4768"]) (Right (Host "h", WebCli.Watch (period (positiveSecondsOf @10)) [SettingDetail (idOf "4768")] WebCli.AsItIs))
        expect (WebCli.webArguments ["h", "--notices"]) (Right (Host "h", WebCli.Notices))
        expect (WebCli.webArguments ["h", "--enter-installer"]) (Right (Host "h", WebCli.Enter))
        expect (WebCli.webArguments ["h", "--leave-installer"]) (Right (Host "h", WebCli.Leave WebCli.Heeded))
        expect (WebCli.webArguments ["h", "--leave-installer", "--force"]) (Right (Host "h", WebCli.Leave WebCli.Overridden))
        expect (WebCli.webArguments ["h", "--set-clock"]) (Right (Host "h", WebCli.SetClock Judged))
        expect (WebCli.webArguments ["h", "--set-clock", "--force"]) (Right (Host "h", WebCli.SetClock Forced))
    ),
    ( "idm-web --watch takes --reason and --installer in either order, each once, before the settings, which --reason makes optional",
      do
        let watching args = WebCli.webArguments (["h", "--watch", "10"] <> args)
            both = Right (Host "h", WebCli.Watch (period (positiveSecondsOf @10)) [SystemOverview, SettingDetail (idOf "4768")] WebCli.HoldInstaller)
        expect (watching ["--reason", "--installer", "4768"]) both
        expect (watching ["--installer", "--reason", "4768"]) both
        expect (watching ["--reason"]) (Right (Host "h", WebCli.Watch (period (positiveSecondsOf @10)) [SystemOverview] WebCli.AsItIs))
        expect (watching ["--installer", "4768"]) (Right (Host "h", WebCli.Watch (period (positiveSecondsOf @10)) [SettingDetail (idOf "4768")] WebCli.HoldInstaller))
        expect (watching []) (Left Usage)
        expect (watching ["--installer"]) (Left Usage)
        expect (watching ["--reason", "--reason", "4768"]) (Left (Invalid "--reason: given twice"))
        expect (watching ["--installer", "--reason", "--installer"]) (Left (Invalid "--installer: given twice"))
        expect (watching ["4768", "--reason"]) (Left (Invalid "--reason: a flag goes before the settings"))
        expect (watching ["--reason", "4768", "--installer"]) (Left (Invalid "--installer: a flag goes before the settings"))
    ),
    ( "idm-web refuses what fits no form, a period that is not positive, a setting id that is not a whole number from 0",
      do
        mapM_ (\args -> expect (WebCli.webArguments args) (Left Usage)) [[], ["h"], ["h", "--show"], ["h", "--status", "--show", "1"], ["h", "--watch"], ["h", "--bogus"], ["h", "--force"], ["h", "--force", "--set-clock"], ["h", "--set-clock", "--force", "--force"]]
        expect (WebCli.webArguments ["h", "--watch", "-1", "4768"]) (Left (Invalid "-1: not a positive whole number of seconds"))
        expect (WebCli.webArguments ["h", "--show", "-1"]) (Left (Invalid "-1: not a setting id"))
        expect (WebCli.webArguments ["h", "--watch", "10", "--reason", "x"]) (Left (Invalid "x: not a setting id"))
    ),
    ( "idm-web --walk takes --installer and the menus to walk below, none for the whole walk, and --graphs the graphs, none for every graph, and a span at least, FROM[:STEP[:TO]]",
      do
        expect (WebCli.webArguments ["h", "--walk"]) (Right (Host "h", WebCli.Walk WebCli.AsItIs defaultTenacity []))
        expect (WebCli.webArguments ["h", "--walk", "--installer"]) (Right (Host "h", WebCli.Walk WebCli.HoldInstaller defaultTenacity []))
        expect (WebCli.webArguments ["h", "--walk", "10256"]) (Right (Host "h", WebCli.Walk WebCli.AsItIs defaultTenacity [idOf "10256"]))
        expect (WebCli.webArguments ["h", "--walk", "--installer", "10256", "9941"]) (Right (Host "h", WebCli.Walk WebCli.HoldInstaller defaultTenacity [idOf "10256", idOf "9941"]))
        expect (WebCli.webArguments ["h", "--walk", "10256", "--installer"]) (Left (Invalid "--installer: a flag goes before the settings"))
        expect (WebCli.webArguments ["h", "--walk", "x"]) (Left (Invalid "x: not a setting id"))
        expect (WebCli.webArguments ["h", "--graphs", "--span", "7200"]) (Right (Host "h", WebCli.Graphs [] [spanOf 7200 0 Nothing] WebCli.AsItIs defaultTenacity))
        expect
          (WebCli.webArguments ["h", "--graphs", "--installer", "102", "106", "--span", "7200", "86400:0:79200", "691200:15"])
          (Right (Host "h", WebCli.Graphs [GraphId 102, GraphId 106] [spanOf 7200 0 Nothing, spanOf 86400 0 (Just 79200), spanOf 691200 15 Nothing] WebCli.HoldInstaller defaultTenacity))
        mapM_ (\args -> expect (WebCli.webArguments ("h" : args)) (Left Usage)) [["--walk", "--reason"], ["--graphs"], ["--graphs", "102"], ["--graphs", "102", "--span"], ["--installer", "--walk"]]
        expect (WebCli.webArguments ["h", "--graphs", "x", "--span", "7200"]) (Left (Invalid "x: not a graph id"))
        expect (WebCli.webArguments ["h", "--graphs", "--span", "7200:0:7200"]) (Left (Invalid "7200:0:7200: TO is not from 0 to less than FROM"))
        expect (WebCli.webArguments ["h", "--graphs", "--span", "0"]) (Left (Invalid "0: FROM is not positive"))
        expect (WebCli.webArguments ["h", "--graphs", "--span", "1:2:3:4"]) (Left (Invalid "1:2:3:4: not FROM[:STEP[:TO]] in seconds"))
    )
  ]
  where
    idOf = SettingId . T.pack

-- | The checks of the output, which prints on a thread of its own.
outputChecks :: IO [Check]
outputChecks = do
  printed <- newIORef []
  let record x = atomicModifyIORef' printed (\xs -> (xs <> [x :: Int], ()))
  ordered <- timeoutAfter 2 . withOutput 1 $ \output -> do
    output (record 1)
    output (ioError (userError "the reader is gone"))
    output (record 2)
  inOrder <- readIORef printed
  late <- newIORef []
  started <- monotonicNow
  stalled <- timeoutAfter 2 . withOutput 0.2 $ \output -> do
    output (delayFor 10)
    output (atomicModifyIORef' late (\xs -> (() : xs, ())))
    monotonicNow
  ended <- monotonicNow
  dropped <- readIORef late
  pure
    [ ( "the output prints in the order queued, and passes over a print that fails",
        do
          expect ordered (Just ((), AllPrinted))
          expect inOrder [1, 2]
      ),
      ( "a print that waits holds back neither the program nor its exit past the grace, and what is left is dropped",
        case stalled of
          Nothing -> timedOut
          Just (returned, drained) -> do
            expect drained Dropped
            that "the program waited for the print" (diffInstant returned started < 0.1)
            that "the exit did not wait for the grace" (diffInstant ended started >= 0.2)
            expect dropped []
      )
    ]
