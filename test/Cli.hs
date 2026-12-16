{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Cli
-- Description :  Checks of the executables' arguments
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Cli (cliChecks, outputChecks) where

import Check (Check, expect, that, timedOut)
import qualified Data.ByteString as B
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import qualified Data.Text as T
import IDM.Modbus.TCP.Internal (Address (..), Ending (..), ExceptionCode (..), Failure (..), Host (..))
import IDM.Navigator.Cli (Unparsed (..))
import qualified IDM.Navigator.Cli.Dump as Dump
import IDM.Navigator.Cli.Output (Printed (..), withOutput)
import qualified IDM.Navigator.Cli.Web as WebCli
import IDM.Navigator.Cli.Write (Consent (..), MissingConsent (..), Plan (..), Unplanned (..), consentFor, plan)
import IDM.Navigator.Client (ReadFailure (..))
import IDM.Navigator.Duration (delayFor, monotonicNow, timeoutAfter)
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import IDM.Navigator.Web
import IDM.Navigator.Web.Clock (Force (..))
import Support (register)

-- | The checks of the executables' arguments.
cliChecks :: [Check]
cliChecks = writeArguments <> readArguments

-- | What @idm-write@ decides before it connects.
writeArguments :: [Check]
writeArguments =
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
        refused "74" "three" notAValue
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
    notATarget = ("not a target", \case NotATarget _ -> True; _ -> False)
    notAValue = ("not a value", \case NotAValue _ _ -> True; _ -> False)

-- | How @idm-dump@ and @idm-web@ read their arguments.
readArguments :: [Check]
readArguments =
  [ ( "idm-dump reads a host and a mode",
      do
        expect (Dump.dumpArguments ["h"]) (Right (Host "h", Dump.Report Dump.Fitted))
        expect (Dump.dumpArguments ["h", "--all"]) (Right (Host "h", Dump.Report Dump.Documented))
        expect (Dump.dumpArguments ["h", "1090", "1012"]) (Right (Host "h", Dump.Report (Dump.Named [register 1090, register 1012])))
        expect (Dump.dumpArguments ["h", "--json"]) (Right (Host "h", Dump.Capture))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1066", "1012"]) (Right (Host "h", Dump.Watch (Period 10) [register 1066, register 1012]))
        expect (Dump.dumpArguments ["h", "--widths", "1534", "65534"]) (Right (Host "h", Dump.Widths [Address 1534, Address 65534]))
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
    ),
    ( "idm-dump fails a run where a read got no answer, or one that does not read as the register, and not where the controller refused one",
      let ended = ReadFailed (Ended NoAnswer)
          unsent = ReadFailed (Unsent NoAnswer)
          absent = ReadFailed (DeviceException IllegalDataAddress)
          refused = ReadFailed (DeviceException IllegalDataValue)
       in do
            expect (map Dump.miss [absent, refused, ended, unsent, WidthDiffers (B.pack [0])]) [Dump.AbsentAddress, Dump.Refused, Dump.Failed, Dump.Failed, Dump.Failed]
            expect (Dump.completeness []) Dump.Complete
            expect (Dump.completeness [absent, refused]) Dump.Complete
            expect (Dump.completeness [absent, ended, unsent, refused, unsent]) (Dump.Incomplete 3)
            expect (Dump.completeness [WidthDiffers (B.pack [0, 1])]) (Dump.Incomplete 1)
    ),
    ( "idm-web reads a host and a mode",
      do
        expect (WebCli.webArguments ["h", "--status"]) (Right (Host "h", WebCli.Report))
        expect (WebCli.webArguments ["h", "--show", "4768", "5888"]) (Right (Host "h", WebCli.Show [idOf "4768", idOf "5888"]))
        expect (WebCli.webArguments ["h", "--watch", "10", "4768"]) (Right (Host "h", WebCli.Watch (Period 10) [SettingDetail (idOf "4768")] WebCli.AsItIs))
        expect (WebCli.webArguments ["h", "--enter-installer"]) (Right (Host "h", WebCli.Enter))
        expect (WebCli.webArguments ["h", "--leave-installer"]) (Right (Host "h", WebCli.Leave WebCli.Heeded))
        expect (WebCli.webArguments ["h", "--leave-installer", "--force"]) (Right (Host "h", WebCli.Leave WebCli.Overridden))
        expect (WebCli.webArguments ["h", "--set-clock"]) (Right (Host "h", WebCli.SetClock Judged))
        expect (WebCli.webArguments ["h", "--set-clock", "--force"]) (Right (Host "h", WebCli.SetClock Forced))
    ),
    ( "idm-web --watch takes --reason and --installer in either order, each once, before the settings, which --reason makes optional",
      do
        let watching args = WebCli.webArguments (["h", "--watch", "10"] <> args)
            both = Right (Host "h", WebCli.Watch (Period 10) [SystemOverview, SettingDetail (idOf "4768")] WebCli.HoldInstaller)
        expect (watching ["--reason", "--installer", "4768"]) both
        expect (watching ["--installer", "--reason", "4768"]) both
        expect (watching ["--reason"]) (Right (Host "h", WebCli.Watch (Period 10) [SystemOverview] WebCli.AsItIs))
        expect (watching ["--installer", "4768"]) (Right (Host "h", WebCli.Watch (Period 10) [SettingDetail (idOf "4768")] WebCli.HoldInstaller))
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
          Just (returned, printed) -> do
            expect printed Dropped
            that "the program waited for the print" (returned - started < 0.1)
            that "the exit did not wait for the grace" (ended - started >= 0.2)
            expect dropped []
      )
    ]
