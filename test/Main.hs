{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE RankNTypes #-}

-- |
-- Module      :  Main
-- Description :  Checks that do not need a heat pump
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Main (main) where

import Check (Check, expect, runChecks, that)
import qualified Check
import Control.Concurrent (forkIO, killThread, newEmptyMVar, putMVar, takeMVar, threadDelay, throwTo)
import Control.Exception (Exception, IOException, SomeException, bracket, finally, fromException, throwIO, toException, try)
import Control.Monad (foldM, forever, join, void, when)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (State, StateT (..), gets, modify, runState, state)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseEither, (.:))
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.List (find, group, intercalate, isInfixOf, nub, sort)
import qualified Data.List.NonEmpty as NE
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust, listToMaybe)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Text.IO as T
import Data.Time (NominalDiffTime, ZonedTime, defaultTimeLocale, parseTimeOrError)
import Data.Word (Word16)
import GHC.Float (double2Float, float2Double)
import IDM.Modbus.TCP.Internal (Address (..), Direction (..), Ending (..), ExceptionCode (..), Failure (..), FunctionCode (..), Host (..), Patience (..), Port (..), Quantity, Registers (..), TransactionId (..), UnitId (..), Write (..), connect, defaultPatience, disconnect, exceptionByte, exceptionCode, openFirst, parseResponse, parseWriteResponse, quantity, quantityCount, readRegisters, registerPair, singleRegister)
import qualified IDM.Modbus.TCP.Internal as TCP
import IDM.Navigator.Capture (WidthRead (..), scanCapture, value, watchLineOn, widthsCapture)
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Cli (Unparsed (..))
import qualified IDM.Navigator.Cli.Dump as Dump
import qualified IDM.Navigator.Cli.Web as WebCli
import IDM.Navigator.Cli.Write (Consent (..), MissingConsent (..), Plan (..), Unplanned (..), consentFor, plan)
import IDM.Navigator.Client (Answer (..), OpenFailure (..), Poll (..), ReadFailure (..), Sample (..), SessionView (..), Unread (..), defaultPoll, sampleOf, viewWritable)
import qualified IDM.Navigator.Client as Client
import IDM.Navigator.Drive (Command (..), DriveEventOn (RoundEvent, Skipped, Wrote), DriveOn (..), DriveRequests (..), Finish (..), ReleasedOn (..), Reopening (..), SkipReason (..), WrittenOn (..), defaultReopening, driveWith, release)
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Duration (delayFor, monotonicNow, timeoutAfter)
import IDM.Navigator.Link (LinkEventOn (..), LinkRequests (..), LinkState, Sessions (..), Writer (..), closeLink, newLink, readStep, sessionRequests, withLinkOn)
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Link.Core (holding)
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Drive
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Schedule.Parse (parseSchedule)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Signals (Interruption (..), interruptOnSignals, interruptionExitCode)
import IDM.Navigator.Software
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import IDM.Navigator.Web
import IDM.Navigator.Web.Fachmann hiding (HoldEventOn (..))
import IDM.Navigator.Web.Fachmann.Core
import IDM.Navigator.Web.Level (Entry (..), fachmannCode)
import qualified IDM.Navigator.Web.Level as Level
import IDM.Navigator.Web.Session (softwareOf)
import qualified IDM.Navigator.Web.Session as Web
import IDM.Navigator.Write.Core
import Link (linkChecks, tableView)
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB
import qualified Network.WebSockets as WS
import System.Directory (listDirectory)
import System.Environment (getArgs)
import System.Exit (ExitCode (..), exitFailure)
import System.FilePath (takeExtension, (</>))
import System.IO.Error (doesNotExistErrorType, ioeSetErrorString, mkIOError)
import System.Posix.Signals (Handler (..), installHandler, raiseSignal, sigHUP, sigINT, sigTERM)
import System.Timeout (timeout)
import Text.Read (readMaybe)
import Web (otherLevel, webLinkChecks, webRoundChecks)

main :: IO ()
main = do
  files <- scheduleFiles
  drives <- driveChecks
  cadences <- cadenceChecks
  logs <- logChecks
  fixtures <- fixtureChecks
  connections <- connectionChecks
  addresses <- addressChecks
  idles <- idleChecks
  written <- phasesWrittenBack
  listedTargets <- targetsListed
  web <- webChecks
  links <- linkChecks
  webLinks <- webLinkChecks
  signals <- signalChecks
  patterns <- getArgs
  passed <- runChecks patterns (checks <> files <> drives <> cadences <> logs <> fixtures <> connections <> addresses <> idles <> writeArguments <> readArguments <> written <> listedTargets <> web <> links <> webLinks <> webRoundChecks <> signals)
  if passed then putStrLn "all checks passed" else exitFailure

-- | The checks of 'interruptOnSignals' on the test process itself, whose
-- handlers are the defaults again afterwards.
signalChecks :: IO [Check]
signalChecks = do
  seen <- newIORef []
  result <- flip finally restore $ do
    caught <- newEmptyMVar
    worker <- forkIO (try (threadDelay 10000000) >>= putMVar caught)
    interruptOnSignals (\signal -> atomicModifyIORef' seen (\ss -> (ss <> [signal], ()))) worker
    raiseSignal sigHUP
    first <- timeout 2000000 (takeMVar caught)
    -- ignored now, so it neither runs the action nor ends the process
    raiseSignal sigTERM
    threadDelay 100000
    pure first
  signalled <- readIORef seen
  pure
    [ ( "the first of SIGINT, SIGTERM and SIGHUP runs the action and interrupts the thread, and the next is ignored",
        do
          expect (either fromException (const Nothing) <$> result) (Just (Just (Interruption sigHUP)))
          expect signalled [sigHUP]
      ),
      ("a signal ends a process with 128 and its number", expect (interruptionExitCode (Interruption sigTERM)) (ExitFailure 143))
    ]
  where
    restore = mapM_ (\signal -> installHandler signal Default Nothing) [sigINT, sigTERM, sigHUP]

-- | The checks of a web session against two fake backends on the loopback
-- interface. Both refuse the version read. The first refuses the PIN @bad@
-- and takes any other, answers a notifications overview with a message that
-- is not JSON, and nothing else; the second takes any PIN and reads nothing
-- after it.
webChecks :: IO [Check]
webChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let pace = Web.defaultPace {Web.paceInterval = 0, Web.pacePatience = 2}
        opening pin = bracket (Web.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Web.Pin pin)) (either (const (pure ())) Web.close)
        unopened e = pure (Left ("the session did not open: " <> show e))
    bracket (forkIO (backend lsock)) killThread $ \_ -> do
      interrupted <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          done <- newEmptyMVar
          asker <- forkIO (try (Web.askStatus s) >>= putMVar done)
          -- the request is out, and its answer will not come
          threadDelay 200000
          throwTo asker Signalled
          first <- takeMVar done
          lost <- Web.ended s
          second <- timeout 1000000 (Web.askStatus s)
          pure $ do
            expect (either fromException (const Nothing) first) (Just Signalled)
            expect lost (Just Web.Abandoned)
            expect second (Just (Left (Web.Unsent Web.Abandoned)))
      garbled <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> do
          r <- Web.askNotifications s
          lost <- Web.ended s
          pure $ do
            expect r (Left (Web.Ended (Web.NotJson (length garbage))))
            expect lost (Just (Web.NotJson (length garbage)))
            expect (either CaptureWeb.failureText (const "answered") r) "a message that is not JSON, 21 bytes"
      refused <- opening "bad" $ \r ->
        pure (expect (either CaptureWeb.failureText (const "opened") r) "the PIN was refused: {\"authorized\":false,\"mac\":\"<redacted>\"}")
      unread <- opening "0000" $ \case
        Left e -> unopened e
        Right s -> pure $ do
          expect (Web.sessionSoftware s) (Left (Web.UnreadRefused (SettingId (T.pack "4754"))))
          expect
            (E.encodingToLazyByteString (CaptureWeb.software (Web.sessionSoftware s)))
            (BL.pack "{\"error\":\"setting 4754 is not accessible at this user level\"}")
      pure [interrupted, garbled, refused, unread]
  closing <- timeout 30000000 $ bracket listener N.close $ \lsock -> do
    -- a small receive window, so that the client's send buffer fills soon
    N.setSocketOption lsock N.RecvBuffer 4096
    port <- N.socketPort lsock
    let patience = 0.5
        pace = Web.defaultPace {Web.paceInterval = 0, Web.pacePatience = patience}
    bracket (forkIO (deaf lsock)) killThread $ \_ ->
      Web.open pace (Host "127.0.0.1") (Port (fromIntegral port)) (Web.Pin "0000") >>= \case
        Left e -> pure (Left ("the session did not open: " <> show e))
        Right s -> do
          filled <- fill s (0 :: Int)
          lost <- Web.ended s
          started <- monotonicNow
          closed <- timeoutAfter (4 * patience) (Web.close s)
          took <- subtract started <$> monotonicNow
          pure $ do
            that ("the requests did not fill the send buffer: " <> show filled) (isJust lost)
            that ("the close took " <> show took) (isJust closed)
  pure $
    zip
      [ "an exception that interrupts a web request ends the session, and the next request fails unsent",
        "a web message that is not JSON ends the session, and only its length is kept",
        "a refused PIN keeps the controller's greeting, redacted",
        "a web version read the controller refuses opens a session whose version is unread, refused, as a capture records it",
        "a web session closes within its patience where the peer reads nothing"
      ]
      (fromMaybe (repeat timedOut) results <> [fromMaybe timedOut closing])
  where
    garbage = "MAC 00:1A:2B:3C:4D:5E"
    -- a setting id long enough that a few requests fill a send buffer
    long = replicate 50000 '1'
    -- ask until a request is not refused: the one whose send the full
    -- buffer cut
    fill s n
      | n > 10000 = pure (n, Nothing)
      | otherwise =
          Web.askSetting s (SettingId (T.pack long)) >>= \case
            Left (Web.Refused _) -> fill s (n + 1)
            other -> pure (n, Just (show other))
    -- Accept one connection, take the PIN, and read nothing after it, but
    -- refuse the version's setting and the long one every 10 ms, an answer
    -- to whatever was asked since.
    deaf lsock = do
      (sock, _) <- N.accept lsock
      void (try (refuseAll sock) :: IO (Either SomeException ())) `finally` N.close sock
    refuseAll sock = do
      conn <- WS.acceptRequest =<< WS.makePendingConnection sock WS.defaultConnectionOptions
      WS.sendTextData conn (BL.pack "{\"authorized\":true}")
      forever $ do
        mapM_ (WS.sendTextData conn . BL.pack . refusal) ["4754", long]
        threadDelay 10000
    refusal i = "{\"setting\":{\"note\":{\"text\":\"setting item [" <> i <> "] is not accessible!\"}}}"
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 1
      pure sock
    backend lsock = forever $ do
      (sock, _) <- N.accept lsock
      forkIO . void $ (try (serve sock) :: IO (Either SomeException ())) `finally` N.close sock
    serve sock = do
      pending <- WS.makePendingConnection sock WS.defaultConnectionOptions
      let refusing = TE.encodeUtf8 (T.pack "auth_code=bad") `B.isInfixOf` WS.requestPath (WS.pendingRequest pending)
      conn <- WS.acceptRequest pending
      if refusing
        then WS.sendTextData conn (BL.pack "{\"authorized\":false,\"mac\":\"00:1A:2B:3C:4D:5E\"}")
        else do
          WS.sendTextData conn (BL.pack "{\"authorized\":true}")
          _ <- WS.receiveDataMessage conn
          WS.sendTextData conn (BL.pack "{\"setting\":{\"note\":{\"text\":\"setting item [4754] is not accessible!\"}}}")
          forever $ do
            m <- WS.receiveData conn
            when (T.pack "\"notification\"" `T.isInfixOf` m) (WS.sendTextData conn (BL.pack garbage))
      forever (WS.receiveDataMessage conn)

-- | Each phase of the schedules in @schedules/@, as @idm-drive@'s log and
-- @--check@ write it, parses again to the same phase.
phasesWrittenBack :: IO [Check]
phasesWrittenBack = do
  names <- filter ((== ".toml") . takeExtension) <$> listDirectory "schedules"
  texts <- mapM (T.readFile . ("schedules" </>)) names
  pure
    [ ( "a phase written back as its keys parses again to the same phase",
        do
          that "schedules/ holds a schedule" (not (null names))
          mapM_ phasesOf (zip names texts)
      )
    ]
  where
    phasesOf (name, text) = case parseSchedule text of
      Left e -> Left (name <> ": " <> show e)
      Right sch -> mapM_ (again name) (NE.toList (schedulePhases sch))
    again name p =
      let keys = [K.toString k <> " = " <> rendered v | (k, v) <- Log.phaseKeys p]
       in case parseSchedule (T.pack (withPhases [keys])) of
            Left e -> Left (name <> ": " <> unwords keys <> ": " <> show e)
            Right sch -> expect (NE.toList (schedulePhases sch)) [p]

-- | The targets of @data\/navigator-10-targets.tsv@ are those of
-- "IDM.Navigator.Target", which @tools\/transcribe.py@ writes from it: a row
-- added without running the script fails here.
targetsListed :: IO [Check]
targetsListed = do
  rows <- map (T.splitOn (T.pack "\t")) . T.lines <$> T.readFile "data/navigator-10-targets.tsv"
  pure
    [ ( "the targets of data/navigator-10-targets.tsv are the constructors of IDM.Navigator.Target",
        case rows of
          header : listed -> do
            a <- column header "address"
            n <- column header "name"
            expect
              (sort [(cellAt n r, cellAt a r) | r <- listed])
              (sort [(show t, show (let Address x = registerAddress (targetRegister t) in x)) | SomeTarget t <- targets])
          [] -> Left "data/navigator-10-targets.tsv is empty"
      )
    ]
  where
    column header name =
      maybe (Left ("no column " <> name)) Right (lookup (T.pack name) (zip header [0 ..]))
    cellAt i r = maybe "" T.unpack (listToMaybe (drop i r))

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
        expect (Dump.dumpArguments ["h", "--json"]) (Right (Host "h", Dump.Capture))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1066", "1012"]) (Right (Host "h", Dump.Watch (Period 10) [register 1066, register 1012]))
        expect (Dump.dumpArguments ["h", "--widths", "1534", "65534"]) (Right (Host "h", Dump.Widths [Address 1534, Address 65534]))
    ),
    ( "idm-dump refuses what fits no form, a period that is not positive, an address it cannot read",
      do
        mapM_ (\args -> expect (Dump.dumpArguments args) (Left Usage)) [[], ["h", "--watch", "10"], ["h", "--widths"], ["h", "--all", "--json"], ["h", "--bogus"]]
        expect (Dump.dumpArguments ["h", "--watch", "0", "1000"]) (Left (Invalid "0: not a positive whole number of seconds"))
        -- the period is read first
        expect (Dump.dumpArguments ["h", "--watch", "x", "1"]) (Left (Invalid "x: not a positive whole number of seconds"))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1650"]) (Left (Invalid "1650: write-only"))
        expect (Dump.dumpArguments ["h", "--watch", "10", "1"]) (Left (Invalid "1: not an address in the parameter list"))
        expect (Dump.dumpArguments ["h", "--widths", "65535"]) (Left (Invalid "65535: not an address below 65535"))
    ),
    ( "idm-web reads a host and a mode",
      do
        expect (WebCli.webArguments ["h", "--status"]) (Right (Host "h", WebCli.Report))
        expect (WebCli.webArguments ["h", "--show", "4768", "5888"]) (Right (Host "h", WebCli.Show [idOf "4768", idOf "5888"]))
        expect (WebCli.webArguments ["h", "--watch", "10", "4768"]) (Right (Host "h", WebCli.Watch (Period 10) [SettingDetail (idOf "4768")] WebCli.AsItIs))
        expect (WebCli.webArguments ["h", "--enter-fachmann"]) (Right (Host "h", WebCli.Enter))
        expect (WebCli.webArguments ["h", "--leave-fachmann"]) (Right (Host "h", WebCli.Leave))
    ),
    ( "idm-web --watch takes --reason and --fachmann in either order, each once, before the settings, which --reason makes optional",
      do
        let watching args = WebCli.webArguments (["h", "--watch", "10"] <> args)
            both = Right (Host "h", WebCli.Watch (Period 10) [SystemOverview, SettingDetail (idOf "4768")] WebCli.HoldFachmann)
        expect (watching ["--reason", "--fachmann", "4768"]) both
        expect (watching ["--fachmann", "--reason", "4768"]) both
        expect (watching ["--reason"]) (Right (Host "h", WebCli.Watch (Period 10) [SystemOverview] WebCli.AsItIs))
        expect (watching ["--fachmann", "4768"]) (Right (Host "h", WebCli.Watch (Period 10) [SettingDetail (idOf "4768")] WebCli.HoldFachmann))
        expect (watching []) (Left Usage)
        expect (watching ["--fachmann"]) (Left Usage)
        expect (watching ["--reason", "--reason", "4768"]) (Left (Invalid "--reason: given twice"))
        expect (watching ["--fachmann", "--reason", "--fachmann"]) (Left (Invalid "--fachmann: given twice"))
        expect (watching ["4768", "--reason"]) (Left (Invalid "--reason: a flag goes before the settings"))
        expect (watching ["--reason", "4768", "--fachmann"]) (Left (Invalid "--fachmann: a flag goes before the settings"))
    ),
    ( "idm-web refuses what fits no form, a period that is not positive, a setting id that is not a whole number from 0",
      do
        mapM_ (\args -> expect (WebCli.webArguments args) (Left Usage)) [[], ["h"], ["h", "--show"], ["h", "--status", "--show", "1"], ["h", "--watch"], ["h", "--bogus"]]
        expect (WebCli.webArguments ["h", "--watch", "-1", "4768"]) (Left (Invalid "-1: not a positive whole number of seconds"))
        expect (WebCli.webArguments ["h", "--show", "-1"]) (Left (Invalid "-1: not a setting id"))
        expect (WebCli.webArguments ["h", "--watch", "10", "--reason", "x"]) (Left (Invalid "x: not a setting id"))
    )
  ]
  where
    idOf = SettingId . T.pack

-- | The checks that read the repository's files.
scheduleFiles :: IO [Check]
scheduleFiles = do
  names <- filter ((== ".toml") . takeExtension) <$> listDirectory "schedules"
  texts <- mapM (T.readFile . ("schedules" </>)) names
  pure
    [ ( "every file in schedules/ parses",
        do
          that "schedules/ holds no schedule" (not (null names))
          mapM_ (\(name, text) -> inCase name (parses (parseSchedule text))) (zip names texts)
      )
    ]

checks :: [Check]
checks =
  [ ( "an answer is read only as the answer to its own request",
      -- transaction 7, unit 1, two bytes from function code 3
      let frame = B.pack [0, 7, 0, 0, 0, 5, 1, 3, 2, 0x12, 0x34]
       in do
            expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Right (B.pack [0x12, 0x34]))
            expect (parseResponse (TransactionId 8) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (Ended (UnexpectedTransaction (TransactionId 7))))
    ),
    ( "an exception code round-trips through its number",
      mapM_ (\n -> expect (exceptionByte (exceptionCode n)) n) [minBound .. maxBound]
    ),
    ( "a refusal is the device's, and leaves the connection open",
      expect
        (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 3, 1, 0x83, 2]))
        (Left (DeviceException IllegalDataAddress))
    ),
    ( "a frame whose length field disagrees with its length ends the connection",
      mapM_
        (\frame -> expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (Ended (Malformed frame))))
        [ B.pack [0, 7, 0, 0, 0, 1, 1, 3],
          B.pack [0, 7, 0, 0, 0, 5, 1, 3, 2, 0x12],
          B.pack [0, 7, 0, 0]
        ]
    ),
    ( "a refusal of another function is no refusal of this request, and leaves the connection open",
      -- 0x84 refuses function code 4, not the 3 that was sent
      do
        expect
          (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 3, 1, 0x84, 2]))
          (Left (UnexpectedFunctionCode 0x84))
        expect
          (parseWriteResponse (TransactionId 7) (UnitId 1) (Write (Address 74) (Two 0 0x4040)) (B.pack [0, 7, 0, 0, 0, 3, 1, 0x86, 2]))
          (Left (UnexpectedFunctionCode 0x86))
    ),
    ( "an answer from another unit is refused, and leaves the connection open",
      do
        expect
          (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 5, 2, 3, 2, 0x12, 0x34]))
          (Left (UnexpectedUnit (UnitId 2)))
        expect
          (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister (B.pack [0, 7, 0, 0, 0, 3, 0, 0x83, 2]))
          (Left (UnexpectedUnit (UnitId 0)))
        expect
          (parseWriteResponse (TransactionId 7) (UnitId 1) (Write (Address 1710) (One 1)) (B.pack [0, 7, 0, 0, 0, 6, 2, 6, 0x06, 0xAE, 0, 1]))
          (Left (UnexpectedUnit (UnitId 2)))
    ),
    ( "a read answered with another number of registers than asked is refused, and leaves the connection open",
      let frame = B.pack [0, 7, 0, 0, 0, 7, 1, 3, 4, 0x12, 0x34, 0x56, 0x78]
       in do
            expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (UnexpectedCount 4))
            expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters registerPair frame) (Right (B.pack [0x12, 0x34, 0x56, 0x78]))
    ),
    ( "a frame of another protocol, or a read whose byte count disagrees with its length, ends the connection",
      do
        mapM_
          (\frame -> expect (parseResponse (TransactionId 7) (UnitId 1) ReadHoldingRegisters singleRegister frame) (Left (Ended (Malformed frame))))
          [ B.pack [0, 7, 0, 1, 0, 5, 1, 3, 2, 0x12, 0x34],
            B.pack [0, 7, 0, 0, 0, 5, 1, 3, 4, 0x12, 0x34],
            B.pack [0, 7, 0, 0, 0, 7, 1, 3, 2, 0x12, 0x34, 0x56, 0x78],
            B.pack [0, 7, 0, 0, 0, 3, 1, 3, 2]
          ]
        expect
          (parseWriteResponse (TransactionId 7) (UnitId 1) (Write (Address 1710) (One 1)) (B.pack [0, 7, 0x80, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 1]))
          (Left (Ended (Malformed (B.pack [0, 7, 0x80, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 1]))))
    ),
    ( "the controller's register page adds to the manual, and states only what it states",
      do
        expect (length gltmon) 30
        mapM_
          ( \r -> inCase (show (registerAddress r)) $ do
              expect (registerPersistence r) UnknownPersistence
              expect (registerRange r) Nothing
              expect (registerDefault r) Nothing
          )
          gltmon
        mapM_
          (\r -> that (show (registerAddress r) <> " of the manual has no persistence") (registerPersistence r /= UnknownPersistence))
          (filter ((== Manual) . registerSource) Table.navigator10)
    ),
    ( "the maximum flow temperature is a float the manual does not list",
      -- 45.0, as circuit A read on 2026-10-14
      do
        expect (registerSource (register 1534)) GltMonitor
        decodeAt 1534 (B.pack [0x00, 0x00, 0x42, 0x34]) `approximately` 45
    ),
    ( "of the page's rows, only the flow temperatures a moved setting joined carry an identifier",
      expect
        [(registerAddress r, p) | r <- gltmon, Just p <- [registerParameter r]]
        ( zip
            (map Address [1520, 1524, 1526, 1534, 1538, 1540])
            (map (ParameterId . T.pack) ["HSA05", "HSC05", "HSD05", "HSA04", "HSC04", "HSD04"])
        )
    ),
    ( "a register of unstated encoding is read as it came, never as absence",
      do
        expect (decodeRaw 504 (B.pack [0xff, 0xff])) (Just (Measured (Count 65535)))
        expect (registerWidth (registerDatatype (register 504))) singleRegister
    ),
    ( "the page's row stands where the manual's datatype contradicts the width read",
      -- revision 12 prints the flow at 1072 as a UCHAR; it reads two registers
      do
        expect (registerSource (register 1072)) GltMonitor
        expect (registerDatatype (register 1072)) Float32
    ),
    ( "a manual row the width read contradicts goes, even where the page names nothing",
      -- revision 12 prints 4112 as a FLOAT; on 20.24-2608 4112 and 4113 each
      -- answer alone, and the page lists 4112 without a name
      do
        that "the table lists 4112" (M.notMember (Address 4112) Table.byAddress)
        expect (registerSource (register 4113)) GltMonitor
        expect (registerWidth (registerDatatype (register 4113))) singleRegister
    ),
    ( "a name the page prints without a unit keeps its parentheses",
      do
        expect (registerName (register 520)) (T.pack "Softwaretype (bitcodiert)")
        expect (registerUnit (register 520)) Nothing
        expect (registerUnit (register 4126)) (Just Kilowatt)
    ),
    ( "addresses are unique",
      -- a group of equal addresses is unique where it is its first alone
      mapM_ (\g -> expect g (take 1 g)) (group (sort (map registerAddress Table.navigator10)))
    ),
    ( "every register has a name",
      mapM_ (\r -> that (show (registerAddress r) <> " has no name") (not (T.null (registerName r)))) Table.navigator10
    ),
    ( "a name carries its sensor designator whole",
      mapM_
        (\r -> that (show (registerAddress r) <> "'s name is unbalanced: " <> show (registerName r)) (balanced (registerName r)))
        Table.navigator10
    ),
    ( "a documented range is well ordered",
      mapM_
        (\r -> that (show (registerAddress r) <> "'s range is not well ordered: " <> show (registerRange r)) (wellOrdered r))
        Table.navigator10
    ),
    ( "write-only registers are not offered for reading",
      mapM_ (\r -> that (show (registerAddress r) <> " is write-only") (registerAccess r /= WriteOnly)) Table.readable
    ),
    ( "every unit the table states is known",
      expect [u | r <- Table.navigator10, Just (UnknownUnit u) <- [registerUnit r]] []
    ),
    ( "enumerations resolve",
      expect (Table.enumLabel (Address 1005) 4) (Just (T.pack "Nur Warmwasser"))
    ),
    ( "an enumeration printed once reaches every circuit it describes",
      -- the list prints the operating modes beside heating circuit A only
      do
        expect (Table.enumLabel (Address 1395) 1) (Just (T.pack "Zeitprogramm"))
        expect (Table.enumLabel (Address 1504) 0) (Just (T.pack "Aus"))
        expect (Table.enumLabel (Address 1103) 1) (Just (T.pack "Ein"))
    ),
    ( "an enumeration printed for zone module 1 reaches the other nine",
      do
        expect (Table.enumLabel (Address 2072) 1) (Just (T.pack "Automatik"))
        expect (Table.enumLabel (Address 2585) 1) (Just (T.pack "Heizen"))
    ),
    ( "a float arrives low word first",
      -- 0x41ab4a89 is 21.41; the machine sends 4a89 41ab
      decodeAt 1000 (B.pack [0x4a, 0x89, 0x41, 0xab]) `approximately` 21.41
    ),
    ( "minus one degree is no value or a temperature",
      -- an unfitted sensor answers -1.0, and so does an outdoor temperature
      -- averaged to hundredths when it stands at -1 degree
      do
        expect (decodeRaw 1000 (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just (NoValueOr (Real (-1))))
        expect (decodeRaw 1002 (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just (NoValueOr (Real (-1))))
    ),
    ( "a float documented above minus one has no value at minus one",
      -- a room temperature supplied from 15 to 30 degrees, a humidity from 0
      do
        expect (decodeRaw 1650 (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just NoValue)
        expect (decodeRaw 1392 (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just NoValue)
    ),
    ( "a word documented below zero is signed",
      -- 65531 is the documented -5 degree bivalence point
      expect (decodeRaw 1120 (B.pack [0xff, 0xfb])) (Just (Measured (Count (-5))))
    ),
    ( "a bivalence point may be set to minus one",
      -- documented down to -40, so all ones is in range and cannot be absence
      expect (decodeRaw 1120 (B.pack [0xff, 0xff])) (Just (Measured (Count (-1))))
    ),
    ( "a capture records the number, not the reading",
      do
        expect (asWritten (register 1120) (B.pack [0xff, 0xfb])) (Just (Count 65531))
        expect (asWritten (register 1000) (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just (Real (-1)))
    ),
    ( "a pump that is not driven is not a pump that is missing",
      -- the list documents the control signal with a default of -1, so all
      -- ones is -1, at the charge pump's status and at its signal alike
      do
        expect (decodeRaw 1104 (B.pack [0xff, 0xff])) (Just (Measured (DriveSignal NotDriven)))
        expect (decodeRaw 1074 (B.pack [0xff, 0xff])) (Just (Measured (DriveSignal NotDriven)))
    ),
    ( "a pump at its minimum speed is not a pump at rest",
      do
        expect (decodeRaw 1104 (B.pack [0x00, 0x00])) (Just (Measured (DriveSignal (Driven 0))))
        expect (decodeRaw 1104 (B.pack [0x00, 0x64])) (Just (Measured (DriveSignal (Driven 100))))
    ),
    ( "a word documented from zero up keeps the sentinel",
      do
        -- the circulation pump runs or does not; a percentage it is not
        expect (decodeRaw 1118 (B.pack [0xff, 0xff])) (Just NoValue)
        -- and a battery charge level is not a pump, for all it is in per cent
        expect (decodeRaw 86 (B.pack [0xff, 0xff])) (Just NoValue)
    ),
    ( "a byte-sized register reads the whole word, signed",
      do
        expect (decodeRaw 1032 (B.pack [0x00, 0x2e])) (Just (Measured (Count 46)))
        -- the controller's own page prints 1714's fffe as -2
        expect (asWritten (register 1714) (B.pack [0xff, 0xfe])) (Just (Count (-2)))
        expect (asWritten (register 1006) (B.pack [0xff, 0xff])) (Just (Count (-1)))
    ),
    ( "a byte-sized register answers -1 and -2 for no value",
      do
        expect (decodeRaw 1006 (B.pack [0xff, 0xff])) (Just NoValue)
        expect (decodeRaw 1714 (B.pack [0xff, 0xfe])) (Just NoValue)
    ),
    ( "a machine switched off holds a code, not no value",
      -- 1005 read ffff in "Aus" and 0003 in "Urlaub", which the manual does
      -- not print, so its range reaches down to the measured -1
      do
        expect (decodeRaw 1005 (B.pack [0xff, 0xff])) (Just (Measured (Code (-1))))
        expect (Table.enumLabel (Address 1005) (-1)) (Just (T.pack "Aus"))
        expect (decodeRaw 1005 (B.pack [0x00, 0x03])) (Just (Measured (Code 3)))
        expect (Table.enumLabel (Address 1005) 3) (Just (T.pack "Urlaub"))
    ),
    ( "a code is not a count, and a scale's labeled points are neither",
      do
        expect (decodeRaw 1110 (B.pack [0x00, 0x01])) (Just (Measured (Code 1)))
        expect (decodeRaw 1032 (B.pack [0x00, 0x2e])) (Just (Measured (Count 46)))
        expect (registerScale (register 1104)) Magnitude
        expect (registerScale (register 1712)) Magnitude
    ),
    ( "an enumeration is written from a code, and a count from a count",
      do
        expect (encode (register 1005) (Code (-1))) (Right (One 0xFFFF))
        expect (encode (register 1005) (Count 1)) (Left (Mismatch UChar (Count 1)))
        expect (encode (register 1032) (Code 46)) (Left (Mismatch UChar (Code 46)))
    ),
    ( "widths match the datatypes",
      do
        expect (registerWidth Float32) registerPair
        expect (registerWidth UChar) singleRegister
    ),
    ( "presence was recorded for every register",
      expect [registerAddress r | r <- Table.navigator10, registerPresence r == Untested] []
    ),
    ( "a setting is asked for by its id as a string",
      do
        expect
          (queryJSON (SettingDetail (SettingId (T.pack "4768"))))
          (json "{\"controller\":\"setting\",\"command\":\"detail\",\"data\":{\"settingId\":\"4768\"}}")
        expect (queryJSON StatusOverview) (json "{\"controller\":\"status\",\"command\":\"overview\"}")
    ),
    ( "an answer is found under its key",
      do
        expect (replyTo (SettingDetail settingsRoot) (json "{\"settingDetail\":{\"id\":\"-1\"}}")) (Just (Answered (json "{\"id\":\"-1\"}")))
        expect (replyTo (SettingDetail settingsRoot) (json "{\"setting\":{\"id\":\"-1\"}}")) Nothing
        expect (replyTo StatusOverview (json "{\"status\":{}}")) (Just (Answered (json "{}")))
    ),
    ( "a refusal replies to the setting it names, a detail or an overview",
      let refusal n =
            json $
              "{\"setting\":{\"note\":{\"text\":\"setting item ["
                <> n
                <> "] is not accessible!\",\"type\":\"danger\"},\"redirect\":{\"command\":\"overview\",\"controller\":\"setting\",\"data\":{\"settingId\":\"10508\"}}}}"
          glt = SettingId (T.pack "12763")
       in do
            expect (replyTo (SettingDetail glt) (refusal "12763")) (Just (Inaccessible glt))
            expect (replyTo (SettingOverview glt) (refusal "12763")) (Just (Inaccessible glt))
            expect (replyTo (SettingDetail glt) (refusal "10564")) Nothing
            expect (replyTo StatusOverview (refusal "12763")) Nothing
    ),
    ( "a graph's answer is its own only if it names the graph and the span",
      let detail name from to =
            json $
              "{\"graphDetail\":{\"name\":\""
                <> name
                <> "\",\"graphs\":[{\"id\":1,\"name\":\"System\"},{\"id\":100,\"name\":\"WW\"}],\"navigation\":{\"from\":"
                <> show (from :: Int)
                <> ",\"to\":"
                <> show (to :: Int)
                <> ",\"step\":0}}}"
          asked = GraphDetail (GraphId 1) (Span 108000 0)
       in do
            that "the graph's own answer is no reply" (replyTo asked (detail "System" 844063227 844171227) /= Nothing)
            expect (replyTo asked (detail "WW" 844063227 844171227)) Nothing
            expect (replyTo asked (detail "System" 843480027 844171227)) Nothing
    ),
    ( "a graph's answer is taken on its span where its list does not name it, and by id where it names it twice",
      -- the shape of graph 2 at Kunde, which answers as Kältewerte, a name
      -- its own list leaves out
      let detail name graphs to =
            json $
              "{\"graphDetail\":{\"channels\":[],\"graphs\":["
                <> intercalate "," ["{\"id\":" <> show (i :: Int) <> ",\"name\":\"" <> n <> "\",\"userLevel\":0}" | (i, n) <- graphs]
                <> "],\"name\":\""
                <> name
                <> "\",\"navigation\":{\"from\":847658257,\"step\":0,\"to\":"
                <> show (to :: Int)
                <> "},\"userLevel\":2}}"
          listed = [(1, "System"), (100, "Warmwasser"), (106, "Temperatures (Fachmann)"), (107, "Pressures and actuators (Fachmann)")]
          kaeltewerte = "K\\u00e4ltewerte"
          hour g = GraphDetail (GraphId g) (Span 3600 0)
       in do
            that "graph 2 answers as a name its list leaves out" (replyTo (hour 2) (detail kaeltewerte listed 847661857) /= Nothing)
            expect (replyTo (hour 2) (detail kaeltewerte listed 847665457)) Nothing
            expect (replyTo (hour 2) (detail "System" listed 847661857)) Nothing
            that "either of two graphs of one name" (all (\g -> replyTo (hour g) (detail "PV" [(1, "System"), (100, "PV"), (101, "PV")] 847661857) /= Nothing) [100, 101])
            expect (replyTo (hour 1) (detail "PV" [(1, "System"), (100, "PV"), (101, "PV")] 847661857)) Nothing
    ),
    ( "a setting's answer is its own only if it names the setting",
      do
        expect (replyTo (SettingDetail (SettingId (T.pack "4768"))) (json "{\"settingDetail\":{\"id\":\"5888\"}}")) Nothing
        expect (replyTo (SettingOverview settingsRoot) (json "{\"setting\":{}}")) Nothing
    ),
    ( "the status carries the level and the controller's clock",
      -- the controller sends its wall clock as if it were UTC
      expect
        (fmap (\st -> (statusUserLevel st, show (statusClock st), statusProtocol st)) (status statusPayload))
        (Just (Fachmann, "2026-09-29 13:34:38", 11))
    ),
    ( "a status without a level is not read as one",
      expect (status (json "{\"jsonVersion\":11,\"timestamp\":1790688878000}")) Nothing
    ),
    ( "the code is spelled from the controller's clock",
      do
        -- the two examples of the house document, and the code of 2026-09-29 15:52
        expect (map (fmap (fachmannCode . statusClock) . status . clockedAt) [1700832180000, 1790697120000]) [Just 31314, Just 51699]
        -- a number, as the web interface sends it: 01294
        expect (fachmannCode . statusClock <$> status (clockedAt 1663150560000)) (Just 1294)
    ),
    ( "the notice of an open level is found by its text",
      expect
        (notifications (json "{\"current\":[{\"code\":\"20005\",\"dateTime\":\"2026-09-29 13:34:19\",\"index\":0,\"level\":1,\"quitType\":2,\"textEnum\":\"N2_USERLEVELACTIVE\",\"textEnum2\":\"\"}]}"))
        (Just [Notification (NotificationCode (T.pack "20005")) userLevelNotice 2])
    ),
    ( "the system overview names a PV request, and keeps the bit it does not name",
      -- the heat pump of the system overview during the PV run of 2026-11-09
      let hp = "\"heatpump\":{\"active\":true,\"info\":33,\"operationMode\":1,\"systemMode\":1}"
       in do
            expect (fmap (replyTo SystemOverview) [json ("{\"system\":{" <> hp <> "}}")]) [Just (Answered (json ("{" <> hp <> "}")))]
            expect (operation (json ("{" <> hp <> "}"))) (Just (Operation Heating [Unnamed 1, PV]))
    ),
    ( "a heat pump at rest sends no reason, and a circuit's request is lettered",
      do
        expect (operation (json "{\"heatpump\":{\"active\":false,\"operationMode\":0,\"systemMode\":1}}")) (Just (Operation Ready []))
        -- 2026-11-05 16:24
        expect (operation (json "{\"heatpump\":{\"active\":true,\"info\":513,\"operationMode\":1}}")) (Just (Operation Heating [Unnamed 1, CircuitRequest CircuitC]))
        expect
          (fmap (map reasonKey . operationReasons) (operation (json "{\"heatpump\":{\"info\":513,\"operationMode\":1}}")))
          (Just [Nothing, Just (T.pack "RD_REQ_HK_C")])
    ),
    ( "a bit names a reason by the mode, and none in a mode without a table",
      let reasons mode info = operationReasons <$> operation (json ("{\"heatpump\":{\"info\":" <> show (info :: Int) <> ",\"operationMode\":" <> show (mode :: Int) <> "}}"))
       in do
            expect (reasons 2 16) (Just [PV])
            expect (reasons 4 32) (Just [PV])
            expect (reasons 4 16) (Just [ExternalBus])
            expect (reasons 2 64) (Just [Unnamed 64])
            expect (reasons 8 32) (Just [Unnamed 32])
            expect (fmap operationMode (operation (json "{\"heatpump\":{\"operationMode\":3}}"))) (Just (OtherMode 3))
    ),
    ( "each mode names a bit once, each a single bit, by a key of its own",
      let modes = [Ready, Heating, Cooling, HotWater, Defrost]
          single b = b > 0 && (b :: Int) `elem` takeWhile (<= b) (iterate (* 2) 1)
          reasons = [r | m <- modes, (_, r) <- reasonBits m]
          keys = map reasonKey reasons
       in do
            mapM_
              ( \m ->
                  let bits = map fst (reasonBits m)
                   in inCase (show m) $ do
                        mapM_ (\b -> that (show b <> " is not a single bit") (single b)) bits
                        that "a bit is named twice" (unique bits)
                        that "a reason is named twice" (unique (map snd (reasonBits m)))
              )
              modes
            mapM_ (\r -> that (show r <> " has no key") (reasonKey r /= Nothing)) reasons
            expect (length (group (sort keys))) (length (group (sort (map show reasons))))
    ),
    ( "a setting carries the parameter identifier and the double as sent",
      expect
        (fmap (\st -> (settingParameter st, settingValue st)) (setting (json "{\"id\":\"6784\",\"name\":\"N2_HEATCURVE\",\"param\":\"HKA10\",\"type\":\"float\",\"value\":0.4000000059604645}")))
        (Just (Just (ParameterId (T.pack "HKA10")), SettingFloat 0.4000000059604645))
    ),
    ( "a choice is a number or, for the language, a key",
      do
        expect (fmap settingValue (setting (json "{\"id\":\"1\",\"name\":\"N2_X\",\"type\":\"chooselist\",\"value\":3}"))) (Just (SettingChoice (ChoiceIndex 3)))
        expect
          (fmap settingValue (setting (json "{\"id\":\"4530\",\"name\":\"N2_LANGUAGE\",\"type\":\"chooselist\",\"value\":\"de\"}")))
          (Just (SettingChoice (ChoiceKey (T.pack "de"))))
    ),
    ( "a setting of a type not known keeps the whole detail",
      case setting (json "{\"id\":\"4537\",\"name\":\"N2_SETDATETIME\",\"type\":\"setdt\",\"value\":\"2026-09-29 13:35:36\"}") of
        Just st | SettingOther kind (A.Object o) <- settingValue st -> do
          expect kind (T.pack "setdt")
          that "the detail has no value" (KM.member (K.fromString "value") o)
        other -> Left ("expected a setting of another type, with its detail\n      got " <> show (settingValue <$> other))
    ),
    ( "an info table reads a sensor per row",
      expect
        (infoRows sensorTable)
        [ InfoCells [T.pack "K1:"],
          InfoReading Nothing (T.pack "Überhitzung 1") (InfoNumber 20.7) (T.pack "K"),
          InfoReading (Just (T.pack "B86v")) (T.pack "Kondensationstemp. 1") (InfoNumber 22.8) (T.pack "°C"),
          InfoCells [T.pack ""]
        ]
    ),
    ( "what names the machine is redacted, and nothing else",
      expect
        (redact (json "{\"remoteSessionId\":\"x\",\"a\":{\"param\":\"SSYSLPIN\",\"value\":\"1234\"},\"b\":\"MAC 00:1A:2B:3C:4D:5E, m42@0a1b idm\",\"myidmInfo\":{\"k\":1},\"c\":\"B32 21.5\"}"))
        (json "{\"a\":{\"param\":\"SSYSLPIN\",\"value\":\"<redacted>\"},\"b\":\"MAC <redacted>, <redacted> idm\",\"myidmInfo\":\"<redacted>\",\"c\":\"B32 21.5\"}")
    ),
    ( "redaction reaches keys, any depth, and hex in either case",
      expect
        (redact (json "{\"a\":{\"remoteSessionId\":\"x\",\"00-1a-2b-3c-4d-5e\":\"m42@0A1B\"},\"b\":[\"ff:ee:dd:cc:bb:aa\",\"12:34\"]}"))
        (json "{\"a\":{\"<redacted>\":\"<redacted>\"},\"b\":[\"<redacted>\",\"12:34\"]}")
    ),
    ( "the page of the GLT values loses the value of 500, and only that",
      let page v5000 v500 =
            json $
              "{\"value\":\"<table><tr><td>5000</td><td>a </td><td>RO</td><td align=\\\"center\\\">"
                <> v5000
                <> "</td><td></td></tr><tr><td>500</td><td>myiDM-ID </td><td>RO</td><td align=\\\"center\\\">"
                <> v500
                <> "</td><td align=\\\"right\\\"></td></tr></table>\"}"
       in expect (redact (page "123456.0" "123456.0")) (page "123456.0" "<redacted>")
    ),
    ( "a read takes in the myiDM identifier where it covers either of its two registers",
      do
        that "a read of 500 misses it" (Table.readsMyIdm (Address 500) singleRegister)
        that "a read of 501 misses it" (Table.readsMyIdm (Address 501) singleRegister)
        that "a read of 499 and 500 misses it" (Table.readsMyIdm (Address 499) registerPair)
        that "a read of 498 and 499 takes it in" (not (Table.readsMyIdm (Address 498) registerPair))
        that "a read of 502 takes it in" (not (Table.readsMyIdm (Address 502) singleRegister))
    ),
    ( "an info cell decodes the entities the controller writes",
      expect
        (infoRows (T.pack "<tr><td>B5</td><td>Taupunktwächter&nbsp;Heizkreis A</td><td>1</td><td></td></tr><tr><td>Laufzeit Stufe&nbsp1</td><td>39.9h</td></tr><tr><td>a &amp; b &#x41;&#66; &copy; &</td></tr>"))
        [ InfoReading (Just (T.pack "B5")) (T.pack "Taupunktwächter Heizkreis A") (InfoNumber 1) T.empty,
          InfoCells [T.pack "Laufzeit Stufe 1", T.pack "39.9h"],
          InfoCells [T.pack "a & b AB &copy; &"]
        ]
    ),
    ( "a write of one register is acknowledged by its echo, and only by it",
      let w = Write (Address 1710) (One 1)
       in do
            expect (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 1])) (Right ())
            expect
              (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 6, 0x06, 0xAE, 0, 0]))
              (Left (UnexpectedEcho (B.pack [0x06, 0xAE, 0, 0])))
            expect
              (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 3, 1, 0x86, 2]))
              (Left (DeviceException IllegalDataAddress))
    ),
    ( "a write of several registers is acknowledged by its address and quantity",
      let w = Write (Address 74) (Two 0 0x4040)
       in do
            expect (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 16, 0, 74, 0, 2])) (Right ())
            expect
              (parseWriteResponse (TransactionId 7) (UnitId 1) w (B.pack [0, 7, 0, 0, 0, 6, 1, 16, 0, 74, 0, 1]))
              (Left (UnexpectedEcho (B.pack [0, 74, 0, 1])))
    ),
    ( "a FLOAT is written low word first",
      expect (encode (register 74) (Real 3.0)) (Right (Two 0 0x4040))
    ),
    ( "every writable register reads back what encode writes",
      mapM_ roundTrips (filter ((/= ReadOnly) . registerAccess) Table.navigator10)
    ),
    ( "every register reads back what toWire encodes, a read-only one too",
      mapM_ (roundTripsWith toWire) Table.navigator10
    ),
    ( "toWire encodes what encode refuses for its access or range only, and agrees with it otherwise",
      do
        expect (toWire (register 1000) (Real 1)) (Right (B.pack [0, 0, 0x3f, 0x80]))
        expect (toWire (register 1694) (Count 70)) (Right (B.pack [0, 70]))
        expect (toWire (register 1694) (Real 40)) (Left (Mismatch UChar (Real 40)))
        expect (toWire (register 74) (Real 1e39)) (Left (NotFinite 1e39))
        expect (toWire (register 74) (Real 3.0)) (wire <$> encode (register 74) (Real 3.0))
    ),
    ( "a write the register cannot hold is refused before anything is sent",
      let nan = encode (register 74) (Real (0 / 0))
       in do
            expect (encode (register 1694) (Count 70)) (Left (OutOfRange (Range 20 65) 70))
            expect (encode (register 1694) (Real 40)) (Left (Mismatch UChar (Real 40)))
            that ("NaN is not refused as not finite: " <> show nan) (either isNotFinite (const False) nan)
            expect (encode (register 74) (Real 1e39)) (Left (NotFinite 1e39))
            expect (encode (register 1000) (Real 1)) (Left (NotWritable ReadOnly))
            expect (encode (register 1710) (Count 1)) (Left (Mismatch Boolean (Count 1)))
    ),
    ( "a target is the table's register, at the cost its persistence implies",
      mapM_
        ( \(SomeTarget t) ->
            let r = targetRegister t
             in inCase (show t) $ do
                  expect (M.lookup (registerAddress r) Table.byAddress) (Just r)
                  that ("its cost is not that of " <> show (registerPersistence r)) (sameCost (targetCost t) (costOf (registerPersistence r)))
        )
        targets
    ),
    ( "a read asks for 1 to 125 registers, as Modbus allows",
      do
        expect (quantity 0) Nothing
        expect (fmap quantityCount (quantity 1)) (Just 1)
        expect (fmap quantityCount (quantity 125)) (Just 125)
        expect (quantity 126) Nothing
    ),
    ( "an EEPROM write sends nothing to a register that holds the value already",
      expect
        (writeAgainst [Right (B.pack [0, 46])] [] SEepromCycle (register 1032) (Count 46))
        (Unchanged, [ReadOf (Address 1032) singleRegister])
    ),
    ( "an EEPROM write that changes the value reads, writes and reads back, pausing between",
      expect
        (writeAgainst [Right (B.pack [0, 45]), Right (B.pack [0, 46])] [Right ()] SEepromCycle (register 1032) (Count 46))
        ( Sent Confirmed,
          [ ReadOf (Address 1032) singleRegister,
            Pause,
            WriteOf (Write (Address 1032) (One 46)),
            Pause,
            ReadOf (Address 1032) singleRegister
          ]
        )
    ),
    ( "an EEPROM write whose check fails sends nothing",
      expect
        (writeAgainst [Left (DeviceException ServerDeviceFailure)] [] SEepromCycle (register 1032) (Count 46))
        (CheckFailed (DeviceException ServerDeviceFailure), [ReadOf (Address 1032) singleRegister])
    ),
    ( "a volatile write is sent without a check, and read back",
      expect
        (writeAgainst [Right (B.pack [0, 0, 0x40, 0x40])] [Right ()] SFree (register 74) (Real 3.0))
        ( Sent Confirmed,
          [WriteOf (Write (Address 74) (Two 0 0x4040)), Pause, ReadOf (Address 74) registerPair]
        )
    ),
    ( "a read-back tells another value from a failure",
      do
        expect
          (fst (writeAgainst [Right (B.pack [0, 0, 0x40, 0])] [Right ()] SFree (register 74) (Real 3.0)))
          (Sent (DidNotStick (B.pack [0, 0, 0x40, 0])))
        expect
          (fst (writeAgainst [Left (Ended NoAnswer)] [Right ()] SFree (register 74) (Real 3.0)))
          (Sent (ReadBackFailed (Ended NoAnswer)))
    ),
    ( "a write that fails is not read back",
      expect
        (writeAgainst [] [Left (Ended NoAnswer)] SFree (register 74) (Real 3.0))
        (Failed (Ended NoAnswer), [WriteOf (Write (Address 74) (Two 0 0x4040))])
    ),
    ( "a write-only register is not read back",
      expect
        (writeAgainst [] [Right ()] SFree (register 1650) (Real 21.5))
        (Sent Unconfirmed, [WriteOf (Write (Address 1650) (Two 0 0x41AC))])
    ),
    ( "a value the register cannot hold sends nothing, not even a check",
      expect
        (writeAgainst [] [] SEepromCycle (register 1032) (Count 20))
        (Refused (OutOfRange (Range 35 95) 20), [])
    ),
    ( "the system page's version reads as series, major and minor",
      -- N2_SYSTEM_INFO as 20.24-2608 printed it on 2026-11-05, ASCII rows only
      let page =
            json
              "{\"id\":\"4754\",\"name\":\"N2_SYSTEM_INFO\",\"type\":\"info\",\"value\":\
              \\"<table id=\\\"idm_info\\\"><tr><td>Software Version</td><td>T_NAV10_20.24-2608-g0c686ed41</td></tr>\
              \<tr><td>myIDMID</td><td><redacted></td></tr><tr><td>Regler Online</td><td>3047.0h</td></tr></table>\"}"
          version = T.pack "T_NAV10_20.24-2608-g0c686ed41"
       in do
            expect (fmap softwareOf (setting page)) (Just (Right (WebVersion version 20 24 2608)))
            expect (webVersion (T.pack "T_NAV10_20.24")) Nothing
            expect (webVersion (T.pack "T_NAV10_20.x-2608-g0")) Nothing
    ),
    ( "over Modbus, a version agrees in major, minor and patch",
      let expected = Software 20 24 2608 (Patch 0)
       in do
            expect (modbusAgreement expected (ModbusVersion 24 2608 0)) Agrees
            expect (modbusAgreement expected (ModbusVersion 24 2608 1)) Disagrees
            expect (modbusAgreement expected (ModbusVersion 24 1574 0)) Disagrees
            expect (modbusAgreement expected (ModbusVersion 25 2608 0)) Disagrees
    ),
    ( "an unknown patch confirms no version, but refutes one of another minor",
      let expected = Software 20 24 1574 UnknownPatch
       in do
            expect (modbusAgreement expected (ModbusVersion 24 1574 0)) Undecided
            expect (modbusAgreement expected (ModbusVersion 24 2608 0)) Disagrees
            expect
              (checked modbusAgreement expected (Right (ModbusVersion 24 1574 0) :: Either () ModbusVersion))
              (Left (Unconfirmable (ModbusVersion 24 1574 0)))
    ),
    ( "over the web, a version agrees in series, major and minor",
      let expected = Software 20 24 2608 UnknownPatch
          at s ma mi = WebVersion (T.pack "") s ma mi
       in do
            expect (webAgreement expected (at 20 24 2608)) Agrees
            expect (webAgreement expected (at 21 24 2608)) Disagrees
            expect (webAgreement expected (at 20 24 1574)) Disagrees
    ),
    ( "a version that could not be read refuses a write",
      expect
        (checked modbusAgreement (Software 20 24 2608 (Patch 0)) (Left (Ended NoAnswer)))
        (Left (NotRead (Ended NoAnswer) :: Mismatch (Failure 'Reading) ModbusVersion))
    ),
    ( "a session's view is writable on the software the table describes only",
      let Software _ major minor patch = Table.navigator10Software
          described = ModbusVersion major minor (case patch of Patch n -> n; UnknownPatch -> 0)
          other = described {modbusPatch = modbusPatch described + 1}
       in do
            that "the table states no patch" (patch /= UnknownPatch)
            expect (viewWritable (SessionView (Right described))) (Right ())
            expect (viewWritable (SessionView (Right other))) (Left (OtherSoftware other))
            expect (viewWritable (SessionView (Left (UnreadCount 4)))) (Left (NotRead (UnreadCount 4)))
    ),
    ( "a reading says whether the table describes the software it was read on, and is kept where it does not",
      let other = case viewSoftware tableView of
            Right v -> v {modbusMinor = modbusMinor v - 1034}
            Left _ -> ModbusVersion 0 0 0
          bytes = Right (B.pack [0, 0, 0xbf, 0])
          on view = sampleOf view (register 74) bytes
          readingOn = fmap answerReading . either (const Nothing) Just . sampleResult
       in do
            expect (sampleAgreement (on tableView)) (Just Agrees)
            expect (sampleAgreement (on (SessionView (Right other)))) (Just Disagrees)
            expect (sampleAgreement (on (SessionView (Left (UnreadRefused IllegalDataAddress))))) Nothing
            expect (readingOn (on (SessionView (Right other)))) (readingOn (on tableView))
            that "the reading on other software is decoded" (isJust (readingOn (on (SessionView (Right other)))))
    ),
    ( "a replay whose bytes are not the register's width keeps them",
      -- a FLOAT, 1072, given one register
      let bytes = B.pack [0, 1]
       in expect (sampleResult (sampleOf tableView (register 1072) (Right bytes))) (Left (WidthDiffers bytes))
    ),
    ( "a loss in mid-round closes the session and asks nothing more",
      let (rs, c) = roundsAgainst [] [Right (B.pack [0, 0, 0xbf, 0]), Left (Ended NoAnswer)] (Just (FakeSession 0)) [[register 74, register 88, register 4108]]
          s0 = Just (FakeSession 0)
       in do
            expect
              (seenOf c)
              [ SawRead (Address 74) s0 (Just (Right (B.pack [0, 0, 0xbf, 0]))),
                SawRead (Address 88) s0 (Just (Left (ReadFailed (Ended NoAnswer)))),
                SawDropped NoAnswer,
                SawRead (Address 4108) Nothing Nothing
              ]
            expect (requestsOf c) [ReadOn (FakeSession 0) (Address 74), ReadOn (FakeSession 0) (Address 88), Closing (FakeSession 0)]
            expect (map roundSession rs) [Nothing]
            -- one clock, a quarter on at every look: 74 asked at 0 and sent
            -- at 0.25, answered at 0.5; 88 asked at 0.75, paced at 1 and
            -- sent at 1.25, answered at 1.5; 4108 asked at 1.75, unsent
            expect (map (map (ML.sentMonotonic . askedTime) . roundReads) rs) [[0.25, 1.25, 1.75]]
            expect
              [sampleResult <$> roundSample r (Address a) | r <- rs, a <- [88, 4108]]
              [Just (Left (ReadFailed (Ended NoAnswer))), Nothing]
    ),
    ( "a request left unsent ends the session as a loss does",
      let (_, c) = roundsAgainst [] [Left (Unsent ConnectionClosed)] (Just (FakeSession 0)) [[register 74, register 88]]
       in do
            expect
              (seenOf c)
              [ SawRead (Address 74) (Just (FakeSession 0)) (Just (Left (ReadFailed (Unsent ConnectionClosed)))),
                SawDropped ConnectionClosed,
                SawRead (Address 88) Nothing Nothing
              ]
            expect (requestsOf c) [ReadOn (FakeSession 0) (Address 74), Closing (FakeSession 0)]
    ),
    ( "the round after a loss opens a session anew, reports it, and reads on it",
      let (rs, c) = roundsAgainst [] [Left (Ended NoAnswer), Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100], [register 1100]]
       in do
            expect
              (seenOf c)
              [ SawRead (Address 1100) (Just (FakeSession 0)) (Just (Left (ReadFailed (Ended NoAnswer)))),
                SawDropped NoAnswer,
                SawOpened (FakeSession 1),
                SawRead (Address 1100) (Just (FakeSession 1)) (Just (Right (B.pack [0, 1])))
              ]
            expect (requestsOf c) [ReadOn (FakeSession 0) (Address 1100), Closing (FakeSession 0), Opening, ReadOn (FakeSession 1) (Address 1100)]
            expect (map roundSession rs) [Nothing, Just (FakeSession 1)]
    ),
    ( "a held session idle past its limit is closed before it is asked anything, and the round reads on a new one",
      let (rs, c) = roundsIdle [FakeSession 0] [] [Right (B.pack [0, 1])] (Just (FakeSession 0)) [[register 1100]]
       in do
            expect
              (seenOf c)
              [ SawRetired (FakeSession 0) 11,
                SawOpened (FakeSession 1),
                SawRead (Address 1100) (Just (FakeSession 1)) (Just (Right (B.pack [0, 1])))
              ]
            expect (requestsOf c) [Closing (FakeSession 0), Opening, ReadOn (FakeSession 1) (Address 1100)]
            expect (map roundSession rs) [Just (FakeSession 1)]
    ),
    ( "a drive capture records a retired session with the seconds it had been idle",
      expect
        (Log.driveEntry (const (Left UnreadShort)) (const False) (RoundEvent (LinkDid (SessionRetired (FakeSession 1) 11))))
        (Right (entryOf "retired" [("idle", "11.0")]))
    ),
    ( "a session that does not open asks nothing, and the next round tries again",
      let (rs, c) = roundsAgainst [Left refusedConnect] [Right (B.pack [0, 0, 0xbf, 0])] Nothing [[register 74, register 88], [register 74]]
       in do
            expect
              (seenOf c)
              [ SawNotOpened refusedConnect,
                SawRead (Address 74) Nothing Nothing,
                SawRead (Address 88) Nothing Nothing,
                SawOpened (FakeSession 1),
                SawRead (Address 74) (Just (FakeSession 1)) (Just (Right (B.pack [0, 0, 0xbf, 0])))
              ]
            expect (requestsOf c) [Opening, Opening, ReadOn (FakeSession 1) (Address 74)]
            expect (map roundSession rs) [Nothing, Just (FakeSession 1)]
    ),
    ( "a round reads what every need names, each register once, in the order of first mention",
      let ignore = const (pure ())
       in expect
            (map registerAddress (needed [need [register 74, register 88] ignore, need [register 4108, register 74] ignore, need [register 88, register 1100] ignore]))
            (map Address [74, 88, 4108, 1100])
    ),
    ( "a need is due in every so many rounds, the first included, and one below 1 in every round",
      let ignore = const (pure ())
          needs = [need [register 74] ignore, needEvery (Every 3) [register 88] ignore, needEvery (Every 0) [register 4108] ignore]
       in expect
            [map registerAddress (needed (dueAt n needs)) | n <- [0 .. 3]]
            [map Address [74, 88, 4108], map Address [74, 4108], map Address [74, 4108], map Address [74, 88, 4108]]
    ),
    ( "a watch line is the line of a capture, byte for byte",
      -- lines of captures/navigator-10-watch-20.24-2608-2026-11-09-1235.jsonl
      -- and -2026-11-07-2120.jsonl, which the watch wrote before it read in
      -- rounds
      let ok = Just (Right (ModbusVersion 24 2608 0))
          okText = "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"
       in do
            expect
              (watchLineAt "2026-11-09T12:38:34.026+01:00" ok 4122 (Just (Right (B.pack [0x3d, 0x65, 0x3e, 0x0a]))))
              ("{\"time\": \"2026-11-09T12:38:34.026+01:00\", \"software\": " <> okText <> ", \"address\": 4122, \"status\": \"ok\", \"exception\": null, \"raw\": \"3d653e0a\", \"value\": 0.1349998265504837}")
            expect
              (watchLineAt "2026-11-09T12:38:33.709+01:00" ok 1100 (Just (Right (B.pack [0, 1]))))
              ("{\"time\": \"2026-11-09T12:38:33.709+01:00\", \"software\": " <> okText <> ", \"address\": 1100, \"status\": \"ok\", \"exception\": null, \"raw\": \"0001\", \"value\": 1}")
            expect
              (watchLineAt "2026-11-07T21:20:51.605+01:00" ok 1074 (Just (Right (B.pack [0xff, 0xff]))))
              ("{\"time\": \"2026-11-07T21:20:51.605+01:00\", \"software\": " <> okText <> ", \"address\": 1074, \"status\": \"ok\", \"exception\": null, \"raw\": \"ffff\", \"value\": 65535}")
            expect
              (watchLineAt "2026-11-07T21:39:39.960+01:00" ok 74 (Just (Left (Ended NoAnswer))))
              ("{\"time\": \"2026-11-07T21:39:39.960+01:00\", \"software\": " <> okText <> ", \"address\": 74, \"status\": \"error\", \"exception\": null, \"raw\": null, \"value\": null}")
            expect
              (watchLineAt "2026-11-07T21:39:41.735+01:00" Nothing 88 Nothing)
              "{\"time\": \"2026-11-07T21:39:41.735+01:00\", \"software\": null, \"address\": 88, \"status\": \"error\", \"exception\": null, \"raw\": null, \"value\": null}"
    ),
    ( "a watch line states a refusal's code, a software not read, and hides the myiDM identifier",
      do
        expect
          (watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadRefused IllegalDataAddress))) 1110 (Just (Left (DeviceException IllegalDataAddress))))
          "{\"time\": \"2026-10-15T14:18:57.571+02:00\", \"software\": {\"status\": \"exception\", \"exception\": 2}, \"address\": 1110, \"status\": \"exception\", \"exception\": 2, \"raw\": null, \"value\": null}"
        expect
          (watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadUnit (UnitId 2)))) 500 (Just (Right (B.pack [0, 0, 0x42, 0x34]))))
          "{\"time\": \"2026-10-15T14:18:57.571+02:00\", \"software\": {\"status\": \"error\", \"exception\": null}, \"address\": 500, \"status\": \"ok\", \"exception\": null, \"raw\": \"<redacted>\", \"value\": \"<redacted>\"}"
    ),
    ( "every watch line is JSON, and a NaN or an infinity is a null value with its raw bytes",
      -- a FLOAT arrives low word first: 7fc00000, 7f800000, ff800000, ffc00001
      let ok = Just (Right (ModbusVersion 24 2608 0))
          lineOf raw = watchLineAt "2026-11-09T12:38:34.026+01:00" ok 1000 (Just (Right (B.pack raw)))
          nonFinite = [[0, 0, 0x7f, 0xc0], [0, 0, 0x7f, 0x80], [0, 0, 0xff, 0x80], [0, 1, 0xff, 0xc0]]
          others =
            [ lineOf [0x3d, 0x65, 0x3e, 0x0a],
              watchLineAt "2026-11-07T21:39:39.960+01:00" ok 74 (Just (Left (Ended NoAnswer))),
              watchLineAt "2026-11-07T21:39:41.735+01:00" Nothing 88 Nothing,
              watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadRefused IllegalDataAddress))) 1110 (Just (Left (DeviceException IllegalDataAddress))),
              watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnreadUnit (UnitId 2)))) 500 (Just (Right (B.pack [0, 0, 0x42, 0x34])))
            ]
          fieldOf k l = case A.decode (BL.pack l) of
            Just (A.Object o) -> KM.lookup (K.fromString k) o
            _ -> Nothing
       in do
            mapM_ (\l -> that ("not JSON: " <> l) ((A.decode (BL.pack l) :: Maybe A.Value) /= Nothing)) (others <> map lineOf nonFinite)
            mapM_
              ( \raw -> inCase (lineOf raw) $ do
                  expect (fieldOf "value" (lineOf raw)) (Just A.Null)
                  expect (fieldOf "status" (lineOf raw)) (Just (A.String (T.pack "ok")))
              )
              nonFinite
            expect (map (fieldOf "raw" . lineOf) nonFinite) (map (Just . A.String . T.pack) ["00007fc0", "00007f80", "0000ff80", "0001ffc0"])
            expect (map (rendered . value) [Real (0 / 0), Real (1 / 0), Real (-1 / 0), Real 0.5]) ["null", "null", "null", "0.5"]
    ),
    ( "the phases advance on each kind of end, and several in one round",
      let ends =
            stepping
              [ ["surplus = 1.0", "until = \"start\""],
                ["surplus = 2.0", "after-start = 30"],
                ["surplus = 3.0", "for = 20"],
                ["surplus = 4.0", "until = \"stop\""]
              ]
              [running t c | (t, c) <- [(0, Aus), (10, Ein), (20, Ein), (30, Ein), (40, Ein), (50, Ein), (60, Ein), (70, Aus)]]
          several =
            stepping
              [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"start\""], ["surplus = 3.0", "for = 20"]]
              [running t Ein | t <- [0, 10, 20]]
       in do
            expect (map (began . fst) ends) [[0], [1], [], [], [2], [], [3], []]
            expect (map snd (drop 7 ends)) [Left Stopped]
            expect (map (began . fst) several) [[0, 1, 2], [], []]
            expect (map snd several) [Right [surplusOf 3], Right [surplusOf 3], Left ScheduleDone]
    ),
    ( "a span passes at a round that comes a moment early",
      let rs =
            stepping
              [["surplus = 1.0", "for = 30"], ["surplus = 2.0", "until = \"stop\""]]
              [running t Ein | t <- [0.3, 10.2, 19.9, 30.1, 39.8]]
       in do
            expect (map snd rs) (map (Right . pure . surplusOf) [1, 1, 1, 2, 2])
            expect (map (began . fst) rs) [[0], [], [], [1], []]
    ),
    ( "the start in a first round that reads Ein; a round without 1100 changes nothing",
      let first' = stepping [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]] [running 0 Ein]
          without =
            stepping
              [["surplus = 1.0", "until = \"start\""], ["surplus = 2.0", "until = \"stop\""]]
              [Observation (Instant t) c Nothing | (t, c) <- [(0, Nothing), (10, Just Ein), (20, Nothing), (30, Just Aus)]]
       in do
            expect (map fst first') [[CompressorStarted, BeganPhase 0 constantUntilStart, BeganPhase 1 constantUntilStop]]
            expect (map (filter (`elem` [CompressorStarted, CompressorStopped]) . fst) without) [[], [CompressorStarted], [], [CompressorStopped]]
            expect (map (began . fst) without) [[0], [1], [], []]
            expect (map snd without) [Right [surplusOf 1], Right [surplusOf 2], Right [surplusOf 2], Left Stopped]
    ),
    ( "88 goes before the phase's first 74, only once, and also when that 74 is skipped",
      let pv = ["pv = 2.0", "target = 0.5", "until = \"stop\""]
          skipped = stepping [pv] [drawing 0 Nothing, drawing 10 (Just 1.5), drawing 20 (Just 1.5)]
          written = stepping [pv] [drawing 0 (Just 1.5), drawing 10 (Just 1.5)]
       in do
            expect (map snd skipped) [Right [targetOf 0.5], Right [surplusOf 0.5], Right [surplusOf 0.5]]
            expect (map (elem (NoDraw PvSurplus) . fst) skipped) [True, False, False]
            expect (map snd written) [Right [targetOf 0.5, surplusOf 0.5], Right [surplusOf 0.5]]
    ),
    ( "4108 goes before each 74, and not with a skipped one",
      expect
        (map snd (stepping [["pv = 2.0", "limit = 1.0", "until = \"stop\""]] [drawing 0 (Just 1.0), drawing 10 Nothing, drawing 20 (Just 1.5)]))
        [Right [limitOf 1, surplusOf 1], Right [], Right [limitOf 1, surplusOf 0.5]]
    ),
    ( "the bounds clamp the export, after it is rounded to 0.01 kW",
      let rs =
            stepping
              [["pv = 2.0", "min = -0.1", "max = 0.105", "until = \"stop\""]]
              [drawing 0 (Just 1.88), drawing 10 (Just 2.5), drawing 20 (Just 1.9667)]
       in do
            expect (map snd rs) (map (Right . pure . surplusOf) [0.105, -0.1, 0.03])
            expect [computationWritten e | (es, _) <- rs, Exported e <- es] [0.105, -0.1, 0.03]
    ),
    ( "a round without 4122, or with -1.0 there, writes no 74 in a pv phase, and the write stays due",
      let sentinel = drawOf =<< decodeRaw 4122 (B.pack [0x00, 0x00, 0xbf, 0x80])
          rs =
            stepping
              [["pv = 2.0", "every = 30", "until = \"stop\""]]
              [drawing 0 Nothing, drawing 10 sentinel, drawing 20 (Just 1.0), drawing 30 (Just 1.0), drawing 50 (Just 1.0)]
       in do
            expect (decodeRaw 4122 (B.pack [0x00, 0x00, 0xbf, 0x80])) (Just NoValue)
            expect (map snd rs) [Right [], Right [], Right [surplusOf 1], Right [], Right [surplusOf 1]]
            expect (map (elem (NoDraw PvSurplus) . fst) rs) [True, True, False, False, False]
    ),
    ( "an Aus after an Ein ends the drive, and one before an Ein does not",
      expect
        (map snd (stepping [["surplus = 1.0", "until = \"stop\""]] [running t c | (t, c) <- [(0, Aus), (10, Aus), (20, Ein), (30, Aus)]]))
        [Right [surplusOf 1], Right [surplusOf 1], Right [surplusOf 1], Left Stopped]
    ),
    ( "the parser refuses an unknown key, two ends, a bound beside surplus, min above max, every below round, and a phase after until = \"stop\"",
      let stop = ["surplus = 1.0", "until = \"stop\""]
       in do
            parses (parseSchedule (T.pack (withPhases [stop])))
            mapM_
              (\t -> inCase t (refuses (parseSchedule (T.pack t))))
              [ "colour = 1\n" <> withPhases [stop],
                withPhases [stop <> ["colour = 1"]],
                withPhases [["surplus = 1.0", "for = 60", "until = \"stop\""]],
                withPhases [["surplus = 1.0", "min = 0", "until = \"stop\""]],
                withPhases [["pv = 2.0", "min = 0.2", "max = 0.1", "until = \"stop\""]],
                withPhases [["surplus = 1.0", "every = 5", "until = \"stop\""]],
                withPhases [stop, ["surplus = 2.0", "for = 60"]]
              ]
    ),
    ( "a schedule watches only readable addresses of the parameter list",
      let watching w = parseSchedule (T.pack ("watch = " <> w <> "\n" <> withPhases [["surplus = 1.0", "until = \"stop\""]]))
       in do
            expect (fmap (map registerAddress . scheduleWatch) (watching "[74, 1100]")) (Right [Address 74, Address 1100])
            mapM_ (\w -> inCase ("watch = " <> w) (refuses (watching w))) ["[1]", "[70000]", "[-74]"]
            expect (Table.readableAt 1) (Left Table.Unlisted)
            expect (Table.readableAt 65536) (Left Table.Unlisted)
    ),
    ( "the hold decides to renew the level 55 minutes from its entry, and to enter 30 s after the leave",
      let at level = decide CanWrite (Just level) . Holding (Tries 0)
       in do
            expect (at Fachmann (Entered (55 * 60 - 1))) Hold
            expect (at Fachmann (Entered (55 * 60))) Renew
            expect (at Kunde (Paused 29)) Hold
            expect (at Kunde (Paused 30)) Try
            -- an entry of the watch that took late
            expect (at Fachmann (Tried 40)) Renew
    ),
    ( "the hold decides to send nothing at a Fachmann level it did not enter",
      let at = decide CanWrite (Just Fachmann) . Holding (Tries 0)
       in mapM_ (\since -> inCase (show since) (expect (at since) Hold)) [Unentered, Barred, Paused 30]
    ),
    ( "the hold renews in time only with a period shorter than the margin left of the sixty minutes, as its own",
      do
        expect (renewAfter + renewalMargin) (60 * 60)
        that "the hold's period does not fit" (periodFits holdPeriod)
        that "a period a second shorter than the margin does not fit" (periodFits (renewalMargin - 1))
        that "a period of the margin fits" (not (periodFits renewalMargin))
    ),
    ( "a level that fell back is entered again at the next round",
      do
        expect (decide CanWrite (Just Kunde) (Holding (Tries 0) (Entered 600))) FellBack
        expect (decide CanWrite (Just Kunde) (Holding (Tries 0) Unentered)) Try
    ),
    ( "an entry that answered but left the level at Kunde is a failed try, as one unread after it, declined or failed; only one that went out may take late",
      -- the answer of 2026-11-10 20:56, seconds after a leave
      let ignored =
            EntrySent
              ( Level.LevelSent
                  Kunde
                  (Right Kunde)
                  (Right [json "{\"settingSave\":{\"note\":{\"text\":\"action has been executed successfully!\",\"type\":\"success\"}}}"])
              )
          unread = EntrySent (Level.LevelSent Kunde (Left (Web.Unsent Web.NoAnswer)) (Left (Web.Ended Web.NoAnswer)))
          untaken = [Right ignored, Right unread]
          unsent = [Right (EntryDeclined otherLevel), Left (Web.Ended Web.NoAnswer)]
       in do
            mapM_ (\r -> inCase (show r) (expect (afterTry (60 :: Int) (Tries 1) (attempt r)) (Holding (Tries 2) (Tried 60)))) untaken
            mapM_ (\r -> inCase (show r) (expect (afterTry (60 :: Int) (Tries 1) (attempt r)) (Holding (Tries 2) Unentered))) unsent
            expect (attempt (Right ignored)) (Untaken (AnsweredAt Kunde))
            expect (attempt (Right unread)) (Untaken (UnreadAfter (Web.Unsent Web.NoAnswer)))
            expect
              (afterTry (60 :: Int) (Tries 2) (attempt (Right (EntrySent (Level.LevelSent Kunde (Right Fachmann) (Right []))))))
              (Holding (Tries 0) (Entered 60))
    ),
    ( "the hold decides to try 30 s apart, to give up after three, and to try no more",
      let failed = Untaken (AnsweredAt Kunde)
          third = foldl (\h t -> afterTry t (holdingTries h) failed) (Holding (Tries 0) Unentered) [0, 30, 60 :: NominalDiffTime]
          sinces = [Unentered, Entered 0, Entered 4000, Paused 0, Paused 40, Tried 0, Tried 40, Barred]
          levels = [Nothing, Just Kunde, Just Fachmann, Just (OtherLevel otherLevel)]
       in do
            expect (decide CanWrite (Just Kunde) (Holding (Tries 2) (Tried 29))) Hold
            expect (decide CanWrite (Just Kunde) (Holding (Tries 2) (Tried 30))) Try
            expect (holdingTries third) maxTries
            sequence_
              [ inCase (unwords [show w, show l, show h]) (expect (decide w l h) GiveUp)
              | w <- [CanWrite, CannotWrite],
                l <- levels,
                s <- sinces,
                n <- [3, 4],
                let h = Holding (Tries n) s
              ]
    ),
    ( "the hold claims the level after an entry that went out or may have, and not after one it did not send",
      let sent after = Right (EntrySent (Level.LevelSent Kunde after (Right [])))
       in do
            expect (map (claimAfter . attempt) [sent (Right Fachmann), sent (Right Kunde), sent (Left (Web.Ended Web.NoAnswer))]) [Held, Pending, Pending]
            -- a failure before the save, as a status read that got no answer
            expect (map (claimAfter . attempt) [Left (Web.Ended Web.NoAnswer), Right (EntryDeclined otherLevel), Right AlreadyFachmann]) (replicate 3 Unclaimed)
    ),
    ( "the hold decides to try nothing without a Writable, and to say so once",
      let sinces = [Unentered, Entered 0, Entered 4000, Paused 0, Paused 40, Tried 0, Tried 40]
          levels = [Nothing, Just Kunde, Just Fachmann, Just (OtherLevel otherLevel)]
       in do
            sequence_
              [ inCase (unwords [show l, show h]) (expect (decide CannotWrite l h) Unwritable)
              | l <- levels,
                s <- sinces,
                n <- [0, 2],
                let h = Holding (Tries n) s
              ]
            sequence_ [inCase (show l) (expect (decide CannotWrite l (Holding (Tries 0) Barred)) Hold) | l <- levels]
    )
  ]

-- | What a signal's handler throws, in a drive against the fake controller.
data Signalled = Signalled
  deriving (Show, Eq)

instance Exception Signalled

-- | A session of the fake controller: the how-manyth opening made it. A
-- round given a session at the start is given the 0th.
newtype FakeSession = FakeSession Int
  deriving (Show, Eq)

-- | A request a round made of the fake controller.
data RoundRequest
  = Opening
  | ReadOn FakeSession Address
  | Closing FakeSession
  | -- | a drive's write
    WriteOn FakeSession Address Value
  | -- | a drive's wait
    SleepFor NominalDiffTime
  deriving (Show, Eq)

-- | What a round or a drive reported, as far as the checks look.
data Seen
  = SawRead Address (Maybe FakeSession) (Maybe (Either ReadFailure B.ByteString))
  | SawOpened FakeSession
  | SawNotOpened OpenFailure
  | SawOpeningThrew String
  | SawDropped Ending
  | SawRetired FakeSession NominalDiffTime
  | SawWrote Command (Outcome 'Free)
  | SawSkipped Command (SkipReason FakeSession)
  | SawFinals
  | -- | what the step was handed of the commands before
    SawHanded [WrittenOn FakeSession]
  deriving (Show, Eq)

-- | A controller that answers each opening and each read with the next of
-- its answers: once they run out, an opening succeeds and a read is not
-- answered.
data Controller = Controller
  { controllerOpenings :: [Either OpenFailure ()],
    controllerAnswers :: [Either (Failure 'Reading) B.ByteString],
    controllerSessions :: Int,
    -- | the sessions idle past their limit
    controllerIdle :: [FakeSession],
    -- | a quarter of a second more at every look
    controllerClock :: NominalDiffTime,
    -- | latest first
    controllerRequests :: [RoundRequest],
    -- | latest first
    controllerSeen :: [Seen],
    -- | the sessions whose connection a request ended, as a connection
    -- records it
    controllerEnded :: [(FakeSession, Ending)]
  }

-- | Rounds read one after another off the fake controller, each from the
-- session the one before it ended with.
roundsAgainst :: [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsAgainst = roundsIdle []

-- | 'roundsAgainst', with the sessions given idle past their limit.
roundsIdle :: [FakeSession] -> [Either OpenFailure ()] -> [Either (Failure 'Reading) B.ByteString] -> Maybe FakeSession -> [[Register]] -> ([RoundOn FakeSession], Controller)
roundsIdle idle openings answers held regss =
  let ((done, _), c) = runState (foldM next ([], holding held) regss) (Controller openings answers 0 idle 0 [] [] [])
   in (reverse done, c)
  where
    next (done, st) regs = do
      (r, st') <- runStateT (readRound fakeRounds (lift . saw . seenRound) regs) st
      pure (r : done, st')

-- | The requests of a round of the fake controller, through a link to it.
fakeRounds :: RoundRequests (StateT (LinkState FakeSession OpenFailure Ending) (State Controller)) FakeSession
fakeRounds =
  RoundRequests
    { readThrough = \r -> StateT (\st -> (\(st', reply) -> (reply, st')) <$> readStep fakeLink st r),
      localClock = lift fakeLocalClock,
      monotonicClock = lift fakeMonotonicClock,
      sleepUntilDue = lift . requested . SleepFor
    }

fakeLocalClock :: State Controller ZonedTime
fakeLocalClock = pure (zoned "2026-11-10T12:00:00.000+01:00")

fakeMonotonicClock :: State Controller NominalDiffTime
fakeMonotonicClock = state (\c -> (controllerClock c, c {controllerClock = controllerClock c + 0.25}))

-- | A link's requests of the fake controller, which writes nowhere and
-- does not pause.
fakeLink :: LinkRequests (State Controller) FakeSession FakeSession
fakeLink =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = requested Opening >> state opening,
            closeSession = requested . Closing,
            viewOf = id,
            endedOf = \s -> gets (lookup s . controllerEnded),
            idleFor = \s -> gets (\c -> if s `elem` controllerIdle c then 11 else 0),
            idleLimit = const (Just 10),
            pauseBetween = const 0,
            pacingClock = fakeMonotonicClock,
            pacingSleep = requested . SleepFor,
            wallClock = fakeLocalClock
          },
      readSample = \s r -> do
        requested (ReadOn s (registerAddress r))
        a <- state answer
        either (mapM_ (endedWith s) . endingOf) (const (pure ())) a
        pure (sampleOf tableView r a),
      writerOn = const Nothing
    }
  where
    opening c = case controllerOpenings c of
      Left why : rest -> (Left why, c {controllerOpenings = rest})
      rest -> let n = controllerSessions c + 1 in (Right (FakeSession n), c {controllerOpenings = drop 1 rest, controllerSessions = n})
    answer c = case controllerAnswers c of
      a : rest -> (a, c {controllerAnswers = rest})
      [] -> (Left (Ended NoAnswer), c)

-- | Why a failure ended the connection, where it did.
endingOf :: Failure d -> Maybe Ending
endingOf f = case f of
  Ended why -> Just why
  Unsent why -> Just why
  _ -> Nothing

endedWith :: FakeSession -> Ending -> State Controller ()
endedWith s why = modify (\c -> c {controllerEnded = (s, why) : controllerEnded c})

requested :: RoundRequest -> State Controller ()
requested q = modify (\c -> c {controllerRequests = q : controllerRequests c})

saw :: Seen -> State Controller ()
saw e = modify (\c -> c {controllerSeen = e : controllerSeen c})

seenRound :: RoundEventOn FakeSession -> Seen
seenRound e = case e of
  ReadDone a -> SawRead (registerAddress (askedRegister a)) (fst <$> askedSent a) (fmap answerRaw . sampleResult . snd <$> askedSent a)
  LinkDid (SessionOpened s) -> SawOpened s
  LinkDid (SessionNotOpened why) -> SawNotOpened why
  LinkDid (SessionOpeningThrew what) -> SawOpeningThrew what
  LinkDid (SessionDropped why) -> SawDropped why
  LinkDid (SessionRetired s idle) -> SawRetired s idle

-- | A drive against the fake controller, at a period of 10 s, with no need
-- beside the step, which reads the registers given. The step makes the next
-- of the steps given in each round, and ends the drive once they run out. A
-- write on one of the sessions given as writable comes to the next of the
-- outcomes given, and is confirmed once they run out.
driveAgainst ::
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  [Outcome 'Free] ->
  [Register] ->
  [IO (Either String [Command])] ->
  [Command] ->
  IO (Finish String, Controller)
driveAgainst writables openings answers outcomes regs steps finals = do
  (r, c) <- driveRigged (Rigged (const False) (map Right outcomes) [] []) writables openings answers regs steps finals
  either throwIO (\f -> pure (f, c)) r

-- | What throws in a rigged drive.
data Rigged = Rigged
  { -- | the reports that throw, once seen
    riggedReport :: Seen -> Bool,
    -- | the writes, in order: an outcome, or what the write throws once
    -- asked; confirmed once they run out
    riggedWrites :: [Either SomeException (Outcome 'Free)],
    -- | the openings, in order: what one throws once asked, or 'Nothing'
    -- where it goes to the controller; all go there once they run out
    riggedOpenings :: [Maybe SomeException],
    -- | the sessions idle past their limit
    riggedIdle :: [FakeSession]
  }

-- | 'driveAgainst' with what throws rigged, and what 'driveWith' threw.
driveRigged ::
  Rigged ->
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  [Register] ->
  [IO (Either String [Command])] ->
  [Command] ->
  IO (Either SomeException (Finish String), Controller)
driveRigged = driveRiggedWith defaultReopening

-- | 'driveRigged' with the finals' openings given.
driveRiggedWith ::
  Reopening ->
  Rigged ->
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  [Register] ->
  [IO (Either String [Command])] ->
  [Command] ->
  IO (Either SomeException (Finish String), Controller)
driveRiggedWith reopening rigged writables openings answers regs steps finals = do
  pending <- newIORef steps
  rig rigged writables openings answers $ \run rq report ->
    let stepNext handed _ = run (saw (SawHanded handed)) >> join (atomicModifyIORef' pending (\xs -> case xs of x : rest -> (rest, x); [] -> ([], pure (Left "no more steps"))))
     in driveWith rq report (Period 10) [] (Drive regs stepNext finals reopening)

-- | An action on the fake controller through a link of drive requests,
-- with what throws rigged, handed the way into the controller's state and
-- the report of a drive; and what the action threw.
rig ::
  Rigged ->
  [FakeSession] ->
  [Either OpenFailure ()] ->
  [Either (Failure 'Reading) B.ByteString] ->
  ((forall b. State Controller b -> IO b) -> DriveRequests FakeSession FakeSession -> (DriveEventOn FakeSession -> IO ()) -> IO a) ->
  IO (Either SomeException a, Controller)
rig rigged writables openings answers act = do
  controller <- newIORef (Controller openings answers 0 (riggedIdle rigged) 0 [] [] [])
  written <- newIORef (riggedWrites rigged)
  opened <- newIORef (riggedOpenings rigged)
  let run :: State Controller b -> IO b
      run m = atomicModifyIORef' controller (\c -> let (a, c') = runState m c in (c', a))
      next ref end = atomicModifyIORef' ref (\xs -> case xs of x : rest -> (rest, x); [] -> ([], end))
      -- as a connection does, an exception in a write ends it Abandoned
      writer s = Writer $ \t v -> do
        run (requested (WriteOn s (registerAddress (targetRegister t)) v))
        o <- next written (Right (Sent Confirmed)) >>= either (\e -> run (endedWith s Abandoned) >> throwIO e) pure
        case o of
          Failed f -> mapM_ (run . endedWith s) (endingOf f)
          _ -> pure ()
        pure $ case o of
          Sent c -> Sent c
          Refused r -> Refused r
          Failed f -> Failed f
      opening =
        next opened Nothing >>= \o -> case o of
          Just e -> run (requested Opening) >> throwIO e
          Nothing -> run (openSession (linkSessions fakeLink))
      fake = linkSessions fakeLink
      linkRequests =
        LinkRequests
          { linkSessions =
              Sessions
                { openSession = opening,
                  closeSession = run . closeSession fake,
                  viewOf = viewOf fake,
                  endedOf = run . endedOf fake,
                  idleFor = run . idleFor fake,
                  idleLimit = idleLimit fake,
                  pauseBetween = pauseBetween fake,
                  pacingClock = run (pacingClock fake),
                  pacingSleep = run . pacingSleep fake,
                  wallClock = run (wallClock fake)
                },
            readSample = \s r -> run (readSample fakeLink s r),
            writerOn = \s -> if s `elem` writables then Just (writer s) else Nothing
          }
      requests link = DriveRequests link (run fakeLocalClock) (run fakeMonotonicClock) (run . requested . SleepFor)
      report e = do
        let seen = case e of
              RoundEvent r -> seenRound r
              Wrote c o -> SawWrote c o
              Skipped c why -> SawSkipped c why
              Drive.Finals -> SawFinals
        run (saw seen)
        when (riggedReport rigged seen) (throwIO (userError "report"))
  finish <- try (withLinkOn linkRequests (\link -> act run (requests link) report))
  (,) finish <$> readIORef controller

-- | What an opening whose version read got no answer comes to through
-- 'sessionRequests', as the loopback checks find.
versionEnded :: OpenFailure
versionEnded = VersionReadEnded NoAnswer

-- | An opening whose connect the host refused, as 'IDM.Navigator.Client.open'
-- reports it.
refusedConnect :: OpenFailure
refusedConnect = CouldNotConnect (ioeSetErrorString (mkIOError doesNotExistErrorType "connect" Nothing Nothing) "Connection refused")

-- | The writes a drive made of the fake controller, in order.
writesOf :: Controller -> [(FakeSession, Word16, Value)]
writesOf c = [(s, a, v) | WriteOn s (Address a) v <- requestsOf c]

-- | The finals of the example schedule, in the order they go out.
exampleFinals :: [Command]
exampleFinals = finalCommands (Finals (-0.5) 0 (-1))

-- | The checks of a drive against the fake controller.
driveChecks :: IO [Check]
driveChecks = do
  (ended, c0) <- driveAgainst [s1] [] ein [] [register 1100] [pure (Left "done")] exampleFinals
  (thrown, c1) <- driveAgainst [s1] [] ein [] [register 1100] [pure (Right [surplusOf 1]), throwIO (userError "step")] exampleFinals
  (unopened, c2) <- driveAgainst [] (replicate 5 (Left refusedConnect)) [] [] [register 1100] [pure (Right [surplusOf 1])] exampleFinals
  (other, c3) <- driveAgainst [] [] ein [] [register 1100] [pure (Right [surplusOf 1])] exampleFinals
  (_, c4) <- driveAgainst [s1, s2] [] ein [Failed (Ended NoAnswer)] [register 1100] [] exampleFinals
  let firstFinal = SawWrote (Command PvTarget (Real 0)) (Sent Confirmed)
      signalled = toException Signalled
      throwing = Rigged (const False) [Left signalled] [Nothing, Just signalled, Just signalled] []
      done = [pure (Left "done")]
  (reported, c5) <- driveRigged (Rigged (\e -> e == SawFinals || e == firstFinal) [] [] []) [s1] [] ein [register 1100] done exampleFinals
  (interrupted, c6) <- driveRigged (Rigged (const False) [Left signalled] [] []) [s1, s2] [] ein [register 1100] done exampleFinals
  (reopened, c7) <- driveRigged throwing [s1, s2] [] ein [register 1100] done exampleFinals
  (_, c8) <- driveRigged throwing {riggedOpenings = Nothing : replicate 3 (Just signalled)} [s1] [] ein [register 1100] done exampleFinals
  (idled, c9) <- driveRigged (Rigged (const False) [] [] [s1]) [s1, s2] [] ein [register 1100] done exampleFinals
  let twoRounds = [pure (Right []), pure (Right [])]
  (_, c11) <- driveRigged (Rigged (== SawRetired s1 11) [] [] [s1]) [s1, s2] [] ein [register 1100] twoRounds exampleFinals
  (_, c12) <- driveRigged (Rigged (== SawDropped NoAnswer) [] [] []) [s1, s2] [] [Left (Ended NoAnswer)] [register 1100] twoRounds exampleFinals
  (_, c10) <- driveAgainst [s1, s2] [Right (), Left versionEnded] ein [Failed (Ended NoAnswer)] [register 1100] [] exampleFinals
  (_, c13) <- driveAgainst [s1, s2] [] ein [Sent Confirmed, Failed (Ended NoAnswer)] [register 1100] [pure (Right [surplusOf 1]), pure (Right [surplusOf 2]), pure (Left "done")] exampleFinals
  (readNothing, c18) <- driveAgainst [s1] [] [] [] [] [pure (Right [surplusOf 1]), pure (Left "done")] exampleFinals
  (_, c14) <- driveRiggedWith (Reopening 2 5) (Rigged (const False) [] [] []) [] (replicate 5 (Left refusedConnect)) [] [register 1100] [pure (Right [])] exampleFinals
  (released, c15) <- rig (Rigged (const False) [Right (Failed (Ended NoAnswer))] [] []) [s1, s2] [] [] (\_ rq report -> release rq defaultReopening report exampleFinals)
  counted <- newIORef (0 :: Int)
  let threeRounds _ _ = atomicModifyIORef' counted (\k -> (k + 1, if k >= 2 then Left "done" else Right []))
      float = Right (B.pack [0, 0, 0, 0])
      word = Right (B.pack [0, 1])
  (_, c17) <-
    rig (Rigged (const False) [] [] []) [s1] [] [float, word, word, float, word] $ \_ rq report ->
      driveWith rq report (Period 10) [needEvery (Every 2) [register 4108] (const (pure ()))] (Drive [register 1100] threeRounds [] defaultReopening)
  (releasedThrowing, c16) <- rig (Rigged (const False) [Left signalled] [] []) [s1, s2] [] [] (\_ rq report -> release rq defaultReopening report exampleFinals)
  let twoPhases =
        either (error . unlines) id . parseSchedule . T.pack $
          withPhases [["target = 1.0", "surplus = 1.0", "until = \"start\""], ["target = -0.5", "surplus = 2.0", "until = \"stop\""]]
      aus = Right (B.pack [0, 0])
      ein1 = Right (B.pack [0, 1])
      drawn = Right (B.pack [0, 0, 0, 0])
  steps <- newIORef []
  -- the second round reads Ein, then loses the session on 4122
  (scheduled, c19) <-
    rig (Rigged (const False) [] [] []) [s1, s2] [] [aus, drawn, ein1, Left (Ended NoAnswer), ein1, drawn, aus, drawn] $ \run rq report -> do
      begun <- run (gets controllerClock)
      d <- scheduleDrive (`elem` [s1, s2]) (driveMonotonicClock rq) (\st -> atomicModifyIORef' steps (\sts -> (st : sts, ()))) twoPhases
      (,) begun <$> driveWith rq report (roundPeriod twoPhases) [] d
  stepped <- reverse <$> readIORef steps
  othersSteps <- newIORef []
  -- on other software, until the report of a second session stops the drive
  (_, c20) <-
    rig (Rigged (== SawOpened s2) [] [] []) [] [] [aus, drawn, ein1, drawn] $ \_ rq report -> do
      d <- scheduleDrive (const False) (driveMonotonicClock rq) (\st -> atomicModifyIORef' othersSteps (\sts -> (st : sts, ()))) twoPhases
      driveWith rq report (roundPeriod twoPhases) [] d
  steppedOnOthers <- readIORef othersSteps
  pure
    [ ( "the finals go out in the order 88, 4108, 74, after the step's end, and the session is closed",
        do
          expect (reason ended) (Just "done")
          expect (writesOf c0) (finalsOn s1)
          expect (dropWhile (/= SawFinals) (seenOf c0)) (SawFinals : [SawWrote cmd (Sent Confirmed) | cmd <- exampleFinals])
          expect (lastOf 1 (requestsOf c0)) [Closing s1]
      ),
      ( "the finals go out after an exception from the step",
        do
          expect (thrownBy thrown) (Just (userError "step"))
          expect (writesOf c1) ((s1, 74, Real 1) : finalsOn s1)
          that "no finals were reported" (SawFinals `elem` seenOf c1)
      ),
      ( "a write with no session, or on a session of other software, is skipped; the finals try three openings, 10 s apart",
        do
          expect (reason unopened) (Just "no more steps")
          expect (writesOf c2) []
          expect (skipped c2) ((PvSurplus, NoSession) : [(t, NoSession) | Command t _ <- exampleFinals])
          expect (length [() | SawNotOpened _ <- seenOf c2]) 5
          expect (lastOf 5 (requestsOf c2)) [Opening, SleepFor 10, Opening, SleepFor 10, Opening]
          expect (reason other) (Just "no more steps")
          expect (writesOf c3) []
          expect (skipped c3) ((PvSurplus, NotWritableOn s1) : [(t, NotWritableOn s1) | Command t _ <- exampleFinals])
          expect (lastOf 1 (requestsOf c3)) [Closing s1]
      ),
      ( "a drive whose rounds read nothing writes, on a session the link opens for the write",
        do
          expect (reason readNothing) (Just "done")
          expect (writesOf c18) ((s1, 74, Real 1) : finalsOn s1)
          expect (skipped c18) []
      ),
      ( "a final whose write lost the session goes again on a session the finals open",
        do
          expect (writesOf c4) ((s1, 88, Real 0) : finalsOn s2)
          that "no loss was reported" (SawDropped NoAnswer `elem` seenOf c4)
          that "the lost session was not closed" (Closing s1 `elem` requestsOf c4)
          expect (lastOf 1 (requestsOf c4)) [Closing s2]
      ),
      ( "a report that throws in the finals stops none of them, and is thrown again after them",
        do
          expect (either fromException (const Nothing) reported) (Just (userError "report"))
          expect (writesOf c5) (finalsOn s1)
          expect (lastOf 1 (requestsOf c5)) [Closing s1]
      ),
      ( "a final whose write throws, as where a signal lands in its wait, goes again on a new session, and the drive ends Interrupted",
        do
          signalledBy interrupted
          expect (writesOf c6) ((s1, 88, Real 0) : finalsOn s2)
          that "no abandoned session was reported" (SawDropped Abandoned `elem` seenOf c6)
          that "the abandoned session was not closed" (Closing s1 `elem` requestsOf c6)
      ),
      ( "an opening in the finals that throws is a failed one, within the three",
        do
          signalledBy reopened
          expect (writesOf c7) ((s1, 88, Real 0) : finalsOn s2)
          expect (length [() | SawNotOpened _ <- seenOf c7] + length [() | SawOpeningThrew _ <- seenOf c7]) 2
          expect (length [() | Opening <- requestsOf c7]) 4
          expect (length [() | Opening <- requestsOf c8]) 4
          expect (writesOf c8) [(s1, 88, Real 0)]
          expect (skipped c8) [(t, NoSession) | Command t _ <- exampleFinals]
      ),
      ( "the finals retire a session idle past its limit, and write on a new one",
        do
          either (\e -> Left ("threw " <> show e)) (\f -> expect (reason f) (Just "done")) idled
          expect (writesOf c9) (finalsOn s2)
          that "no retirement was reported" (SawRetired s1 11 `elem` seenOf c9)
          that "the retired session was not closed" (Closing s1 `elem` requestsOf c9)
          expect (lastOf 1 (requestsOf c9)) [Closing s2]
      ),
      ( "the finals count a session whose version read ended the connection as a failed opening, and write on the next",
        do
          expect (writesOf c10) ((s1, 88, Real 0) : finalsOn s2)
          that "the failed opening was not reported" (SawNotOpened versionEnded `elem` seenOf c10)
          expect (skipped c10) []
          expect (lastOf 1 (requestsOf c10)) [Closing s2]
      ),
      ( "the finals wait 10 s before opening in place of a session they lost, and open at once in place of one they retired",
        do
          that ("no wait between the loss and the opening: " <> show (requestsOf c4)) (isInfixOf [Closing s1, SleepFor 10, Opening] (requestsOf c4))
          that ("no wait between the abandonment and the opening: " <> show (requestsOf c6)) (isInfixOf [SleepFor 10, Closing s1, Opening] (requestsOf c6))
          that ("no opening at once after the retirement: " <> show (requestsOf c9)) (isInfixOf [Closing s1, Opening] (requestsOf c9))
      ),
      ( "the step is handed what the commands of the round before came to: their outcomes, or why they were skipped",
        do
          expect [h | SawHanded h <- seenOf c13] [[], [Written (surplusOf 1) (Right (Sent Confirmed))], [Written (surplusOf 2) (Right (Failed (Ended NoAnswer)))]]
          expect [h | SawHanded h <- seenOf c2] [[], [Written (surplusOf 1) (Left NoSession)]]
          expect [h | SawHanded h <- seenOf c3] [[], [Written (surplusOf 1) (Left (NotWritableOn s1))]]
      ),
      ( "a drive reads a need in the rounds it is due in, and the step's registers in every round",
        expect [a | ReadOn _ (Address a) <- requestsOf c17] [4108, 1100, 1100, 4108, 1100]
      ),
      ( "the finals open as many sessions as the drive's reopening says, as far apart",
        do
          expect (length [() | Opening <- requestsOf c14]) 4
          expect (lastOf 3 (requestsOf c14)) [Opening, SleepFor 5, Opening]
          expect (skipped c14) [(t, NoSession) | Command t _ <- exampleFinals]
      ),
      ( "release alone writes the finals on a session of its own, again after a loss, and says what each came to",
        do
          case released of
            Left e -> Left ("threw " <> show e)
            Right r -> do
              expect (releasedWrites r) [Written c (Right (Sent Confirmed)) | c <- exampleFinals]
              expect (show (releasedThrown r)) (show (Nothing :: Maybe SomeException))
          expect (take 1 (seenOf c15)) [SawFinals]
          expect (writesOf c15) ((s1, 88, Real 0) : finalsOn s2)
          case releasedThrowing of
            Left e -> Left ("threw " <> show e)
            Right r -> do
              expect (fromException =<< releasedThrown r) (Just Signalled)
              expect (releasedWrites r) [Written c (Right (Sent Confirmed)) | c <- exampleFinals]
          expect (writesOf c16) ((s1, 88, Real 0) : finalsOn s2)
      ),
      ( "a schedule steps only in a round that can write, so a phase's 88 waits for one, and none on other software; its observation is stamped with the send time of 1100",
        do
          expect (map registerAddress observedRegisters) [Address 1100, Address 4122]
          expect (either (const Nothing) (reason . snd) scheduled) (Just Stopped)
          expect (writesOf c19) ([(s1, 88, Real 1), (s1, 74, Real 1), (s2, 88, Real (-0.5)), (s2, 74, Real 2)] <> finalsOn s2)
          expect (skipped c19) []
          expect (length steppedOnOthers) 0
          expect (writesOf c20) []
          expect (map fst (skipped c20)) [t | Command t _ <- exampleFinals]
          let phases = schedulePhases twoPhases
          expect (map steppedEvents stepped) [[BeganPhase 0 (NE.head phases)], [CompressorStarted, BeganPhase 1 (phases NE.!! 1)], [CompressorStopped]]
          case scheduled of
            Left e -> Left ("threw " <> show e)
            Right (begun, _) ->
              expect
                (map (observedAt . steppedObservation) stepped)
                [Instant (ML.sentMonotonic (askedTime a) - begun) | st <- stepped, a <- roundReads (steppedRound st), registerAddress (askedRegister a) == Address 1100]
      ),
      ( "a report that throws on a round's retirement or loss of a session leaves it closed",
        do
          that "the retired session was not closed" (Closing s1 `elem` requestsOf c11)
          that "no retirement was reported" (SawRetired s1 11 `elem` seenOf c11)
          that "the lost session was not closed" (Closing s1 `elem` requestsOf c12)
          that "no loss was reported" (SawDropped NoAnswer `elem` seenOf c12)
      )
    ]
  where
    s1 = FakeSession 1
    s2 = FakeSession 2
    ein = replicate 2 (Right (B.pack [0, 1]))
    finalsOn s = [(s, 88, Real 0), (s, 4108, Real (-1)), (s, 74, Real (-0.5))]
    reason f = case f of
      Finished r -> Just r
      Interrupted _ -> Nothing
    thrownBy f = case f of
      Finished _ -> Nothing
      Interrupted e -> fromException e
    signalledBy r = case r of
      Right (Interrupted e) -> expect (fromException e) (Just Signalled)
      _ -> Left ("expected Interrupted by Signalled\n      got " <> show r)
    skipped c = [(t, why) | SawSkipped (Command t _) why <- seenOf c]
    lastOf n xs = drop (length xs - n) xs

-- | The checks of the cadence of rounds, on a fake clock that a read and a
-- sleep advance, and nothing else.
cadenceChecks :: IO [Check]
cadenceChecks = do
  clock <- newIORef (0 :: NominalDiffTime)
  -- the time each read takes, in order
  costs <- newIORef [3, 3, 13, 3, 3, 3 :: NominalDiffTime]
  seen <- newIORef []
  started <- newIORef (0 :: Int)
  let note x = atomicModifyIORef' seen (\xs -> (x : xs, ()))
      advance t = atomicModifyIORef' clock (\c -> (c + t, ()))
      local = zoned "2026-11-10T12:00:00.000+01:00"
      answering r = do
        t <- readIORef clock
        note (Left (registerAddress r, t))
        atomicModifyIORef' costs (\cs -> (drop 1 cs, take 1 cs)) >>= mapM_ advance
        let sample = sampleOf tableView r (Right (B.pack [0, 0, 0, 0]))
        pure (ML.Reply [] (Right (ML.Exchange (FakeSession 1) (ML.SentAt local t) sample Nothing)))
      requests = RoundRequests answering (pure local) (readIORef clock) (\t -> note (Right t) >> advance t)
      -- the fourth round ends the rounds, once it has read
      counted _ = do
        n <- atomicModifyIORef' started (\k -> (k + 1, k + 1))
        when (n >= 4) (throwIO Signalled)
  ended <- try (roundsWith requests (const (pure ())) (Period 10) [need [register 74] counted, needEvery (Every 2) [register 88] (const (pure ()))])
  events <- reverse <$> readIORef seen
  pure
    [ ( "rounds start every period, the first at once, and one that overran its period starts the next at once, without catching up",
        do
          expect (either Just (const Nothing) (ended :: Either Signalled ())) (Just Signalled)
          expect
            events
            [ Right 0,
              Left (Address 74, 0),
              Left (Address 88, 3),
              Right 4,
              Left (Address 74, 10),
              Right 0,
              Left (Address 74, 23),
              Left (Address 88, 26),
              Right 4,
              Left (Address 74, 33)
            ]
      )
    ]

requestsOf :: Controller -> [RoundRequest]
requestsOf = reverse . controllerRequests

seenOf :: Controller -> [Seen]
seenOf = reverse . controllerSeen

-- | The watch line of a read at the stamp given, on a session that read the
-- software given, of the register at the address given: its bytes or its
-- failure, or 'Nothing' where it was not asked.
watchLineAt :: String -> Maybe (Either Unread ModbusVersion) -> Int -> Maybe (Either (Failure 'Reading) B.ByteString) -> String
watchLineAt t version a result =
  rendered . watchLineOn id $
    Asked
      { askedRegister = register a,
        askedTime = ML.SentAt (zoned t) 0,
        askedSent = (\v r -> (v, sampleOf (SessionView v) (register a) r)) <$> version <*> result
      }

zoned :: String -> ZonedTime
zoned = parseTimeOrError False defaultTimeLocale "%Y-%m-%dT%H:%M:%S%Q%Ez"

-- | A line as the executables print it.
rendered :: E.Encoding -> String
rendered = T.unpack . TE.decodeUtf8 . BL.toStrict . E.encodingToLazyByteString

-- | An entry of the drive log, its fields given as the JSON they are
-- written as.
entryOf :: String -> [(String, String)] -> Log.Entry
entryOf name fields = Log.Entry name [(K.fromString k, E.unsafeToEncoding (BB.stringUtf8 v)) | (k, v) <- fields]

-- | The checks of the fixtures of @tools/@, which @tools/runtable.py@ and
-- @tools/transcribe.py@ are tested on, against what the executables print:
-- each line of a watch, rebuilt from the values it states and printed again,
-- is the line, as JSON, and a scan and a widths capture are the capture of
-- the reads they were written from. The redaction fixture, which
-- @tools/test_webprobe.py@ checks too, keeps the two redactions in step.
fixtureChecks :: IO [Check]
fixtureChecks = do
  watch <- fixture "watch.jsonl"
  drive <- fixture "drive.jsonl"
  web <- fixture "webwatch.jsonl"
  scan <- BL.readFile "tools/fixtures/scan.json"
  widths <- BL.readFile "tools/fixtures/widths.json"
  redaction <- BL.readFile "tools/fixtures/redaction.json"
  let driveReads = [l | l <- drive, either (const True) (not . KM.member (K.fromString "event")) (A.eitherDecode l :: Either String A.Object)]
  pure
    [ ( "every line of the watch fixture, and every read of the drive fixture, is the watch line of what it states",
        mapM_ (againstFixture watchLineIn) (watch <> driveReads)
      ),
      ( "every line of the webwatch fixture is the line of what it states",
        mapM_ (againstFixture webLineIn) web
      ),
      ( "the scan fixture is the scan capture of its reads: a value, a code, the redacted myiDM identifier, a refusal, a NaN and an error",
        sameJSON (scanCapture (Right fixtureVersion) scanReads) scan
      ),
      ( "the widths fixture is the widths capture of its reads, on a software that was not read",
        sameJSON (widthsCapture (Left (UnreadRefused IllegalDataAddress)) widthReads) widths
      ),
      ( "the redaction fixture's message redacts to its redacted form, as tools/webprobe.py redacts it",
        do
          pair <- A.eitherDecode redaction
          (message, expected) <- parseEither (\o -> (,) <$> o .: K.fromString "message" <*> o .: K.fromString "redacted") pair
          expect (redact message) expected
      )
    ]
  where
    fixture name = BL.lines <$> BL.readFile ("tools/fixtures/" <> name)
    sameJSON e file = expect (A.eitherDecode (E.encodingToLazyByteString e) :: Either String A.Value) (A.eitherDecode file)
    againstFixture rebuild l = inCase (BL.unpack l) $ do
      o <- A.eitherDecode l
      e <- parseEither rebuild o
      expect (A.eitherDecode (E.encodingToLazyByteString e)) (Right (A.Object o))

-- | The software the scan fixture was read on.
fixtureVersion :: ModbusVersion
fixtureVersion = ModbusVersion 24 2608 0

-- | The reads of @tools/fixtures/scan.json@, which @tools/test_transcribe.py@
-- hands to @transcribe.py@. 500 takes in the myiDM identifier; its bytes are
-- invented, and the capture does not show them.
scanReads :: [Sample]
scanReads =
  [ at 1000 (Right (B.pack [0x00, 0x00, 0x41, 0x48])),
    at 1005 (Right (B.pack [0xff, 0xff])),
    at 500 (Right (B.pack [0x12, 0x34, 0x56, 0x78])),
    at 1010 (Left (DeviceException IllegalDataAddress)),
    at 1012 (Right (B.pack [0x00, 0x00, 0x7f, 0xc0])),
    at 1014 (Left (Ended NoAnswer))
  ]
  where
    at a = sampleOf (SessionView (Right fixtureVersion)) (register a)

-- | The reads of @tools/fixtures/widths.json@: 1000 two registers wide, 1074
-- one, and 500, the myiDM identifier, two by a read that failed after it.
widthReads :: [WidthRead]
widthReads =
  [ WidthRead (Address 1000) singleRegister (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 1000) registerPair (Right (B.pack [0x00, 0x00, 0x41, 0x48])),
    WidthRead (Address 1001) singleRegister (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 1074) singleRegister (Right (B.pack [0x00, 0x2d])),
    WidthRead (Address 1074) registerPair (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 1075) singleRegister (Left (DeviceException IllegalDataAddress)),
    WidthRead (Address 500) singleRegister (Right (B.pack [0x12, 0x34])),
    WidthRead (Address 500) registerPair (Right (B.pack [0x12, 0x34, 0x56, 0x78])),
    WidthRead (Address 501) singleRegister (Left (Ended NoAnswer))
  ]

-- | A watch line's read, on a session whose software is what it read.
watchLineIn :: A.Object -> Parser E.Encoding
watchLineIn o = do
  t <- o .: K.fromString "time"
  a <- o .: K.fromString "address"
  version <- o .: K.fromString "software" >>= traverse softwareIn
  result <- failureIn o >>= either (pure . Left) (const (Right <$> (o .: K.fromString "raw" >>= unhex)))
  pure (watchLineOn id (Asked (register a) (ML.SentAt (zoned t) 0) ((\v -> (v, sampleOf (SessionView v) (register a) result)) <$> version)))
  where
    -- a software not read is a refusal where the line states one, and
    -- otherwise any other answer; the line does not say which
    softwareIn v =
      failureIn v
        >>= either
          (pure . Left . \f -> case f of DeviceException e -> UnreadRefused e; _ -> UnreadShort)
          (const (fmap Right (ModbusVersion <$> v .: K.fromString "major" <*> v .: K.fromString "minor" <*> v .: K.fromString "patch")))
    unhex = maybe (fail "raw: not hex") (pure . B.pack) . pairs
    pairs (x : y : rest) = (:) <$> byte x y <*> pairs rest
    pairs [] = Just []
    pairs _ = Nothing
    byte x y = (\h l -> fromIntegral (h * 16 + l)) <$> digit x <*> digit y
    digit c = lookup c (zip "0123456789abcdef" [0 :: Int ..])

-- | The failure a status and its exception state, 'Right' for @ok@. Where
-- the status is @error@ it is any failure but a refusal; the line does not
-- say which.
failureIn :: A.Object -> Parser (Either (Failure d) ())
failureIn o = do
  st <- o .: K.fromString "status"
  code <- o .: K.fromString "exception"
  case (st :: String, code) of
    ("ok", Nothing) -> pure (Right ())
    ("exception", Just n) -> pure (Left (DeviceException (exceptionCode n)))
    ("error", Nothing) -> pure (Left (Ended NoAnswer))
    _ -> fail "a status and an exception that do not go together"

-- | A webwatch line: a change of level, or a request with its responses.
webLineIn :: A.Object -> Parser E.Encoding
webLineIn o = do
  t <- zoned <$> o .: K.fromString "captured"
  version <- fmap Web.SessionView <$> (o .: K.fromString "software" >>= traverse softwareIn)
  e <- o .: K.fromString "error"
  if KM.member (K.fromString "level") o
    then do
      name <- o .: K.fromString "level"
      level <- o .: K.fromString "userLevel" >>= traverse levelIn
      let -- a failure the line spells only as text, of those without an argument
          failures = [LevelFailed (AnsweredAt l) | Just l <- [level]] <> [LevelFailed (Declined other) | Just (OtherLevel other) <- [level]] <> [LevelFailed (failed (Web.Ended Web.NoAnswer)) | failed <- [FailedWith, UnreadAfter]]
          changes = [LevelEntered, LevelLeaving, LevelRenewed, LevelFellBack, LevelGaveUp, LevelNotWritable, LevelLeft] <> failures
      change <- maybe (fail (name <> ": not a change, or an error the check cannot rebuild")) pure (find (\c -> CaptureWeb.changeText c == name && CaptureWeb.changeError c == e) changes)
      pure (CaptureWeb.levelLine t version change level)
    else do
      request <- o .: K.fromString "request"
      responses <- o .: K.fromString "responses"
      q <- maybe (fail "a request the watch does not ask") pure (find ((== request) . queryJSON) (queries request))
      pure (CaptureWeb.watchLine t version q (maybe (Right responses) Left e))
  where
    softwareIn v = case v of
      A.String s -> maybe (fail "software: not a version") (pure . Right) (webVersion s)
      _ -> fail "software: not read, which the check cannot rebuild"
    levelIn s = maybe (maybe (fail (s <> ": not a level")) pure (find ((== s) . CaptureWeb.levelText) [Kunde, Fachmann])) (pure . userLevel) (readMaybe s)
    queries request =
      [StatusOverview, NotificationOverview, GraphOverview, GraphTraverse, SystemOverview]
        <> concat [[SettingOverview (SettingId i), SettingDetail (SettingId i)] | Just i <- [settingIdIn request]]
    settingIdIn = either (const Nothing) Just . parseEither (A.withObject "request" (\r -> r .: K.fromString "data" >>= (.: K.fromString "settingId")))

-- | A schedule of these phases, each given by its lines, at a round of 10 s.
withPhases :: [[String]] -> String
withPhases ps =
  unlines $
    ["round = 10", "[final]", "surplus = -0.5", "target = 0.0", "limit = -1.0"]
      <> concatMap ("[[phase]]" :) ps

-- | What each round of a schedule of these phases did, up to its end.
stepping :: [[String]] -> [Observation] -> [([Event], Either Done [Command])]
stepping ps = go notBegun
  where
    s = either (error . unlines) id (parseSchedule (T.pack (withPhases ps)))
    go _ [] = []
    go p (o : os) =
      let (p', es, r) = step s p o
       in (es, r) : either (const []) (const (go p' os)) r

-- | A round in which 1100 read this, and 4122 nothing.
running :: NominalDiffTime -> Compressor -> Observation
running t c = Observation (Instant t) (Just c) Nothing

-- | A round in which the compressor ran and drew this.
drawing :: NominalDiffTime -> Maybe Double -> Observation
drawing t = Observation (Instant t) (Just Ein)

began :: [Event] -> [Int]
began es = [i | BeganPhase i _ <- es]

surplusOf, targetOf, limitOf :: Double -> Command
surplusOf = Command PvSurplus . Real
targetOf = Command PvTarget . Real
limitOf = Command HeatPumpPowerLimit . Real

constantUntilStart, constantUntilStop :: Phase
constantUntilStart = Phase (Constant 1) Nothing Nothing Nothing AtStart
constantUntilStop = Phase (Constant 2) Nothing Nothing Nothing AtStop

-- | A request a write made of the fake controller.
data Request
  = ReadOf Address Quantity
  | WriteOf Write
  | Pause
  deriving (Show, Eq)

-- | A controller that answers each read and each write with the next of its
-- answers, and does not answer once they run out.
data Fake = Fake
  { fakeReads :: [Either (Failure 'Reading) B.ByteString],
    fakeWrites :: [Either (Failure 'Writing) ()],
    -- | latest first
    fakeLog :: [Request]
  }

-- | What a write came to against the fake, and the requests it made.
writeAgainst :: [Either (Failure 'Reading) B.ByteString] -> [Either (Failure 'Writing) ()] -> SCost c -> Register -> Value -> (Outcome c, [Request])
writeAgainst readAnswers writeAnswers cost reg v =
  reverse . fakeLog <$> runState (writeWith fake cost reg v) (Fake readAnswers writeAnswers [])
  where
    fake :: Requests (State Fake)
    fake =
      Requests
        { requestRead = \a q -> logged (ReadOf a q) >> state (next fakeReads (\rs f -> f {fakeReads = rs})),
          requestWrite = \w -> logged (WriteOf w) >> state (next fakeWrites (\ws f -> f {fakeWrites = ws})),
          requestPause = logged Pause
        }
    logged r = modify (\f -> f {fakeLog = r : fakeLog f})
    next :: (Fake -> [Either (Failure d) a]) -> ([Either (Failure d) a] -> Fake -> Fake) -> Fake -> (Either (Failure d) a, Fake)
    next answers rest f = case answers f of
      a : as -> (a, rest as f)
      [] -> (Left (Ended NoAnswer), f)

-- | 'encode' then 'decode' gives the value back, for a value the register's
-- range allows: its maximum, or a value of the datatype where none is
-- documented.
roundTrips :: Register -> Check.Outcome
roundTrips = roundTripsWith (\r v -> wire <$> encode r v)

-- | 'roundTrips' for an encoding to bytes in wire order.
roundTripsWith :: (Register -> Value -> Either Refusal B.ByteString) -> Register -> Check.Outcome
roundTripsWith encoding r = inCase (show (registerAddress r)) $ case registerDatatype r of
  Float32 ->
    let x = case registerRange r of
          Nothing -> 21.5
          -- a measured range that states no maximum, as 4122's
          Just range | isInfinite (rangeMaximum range) -> max 21.5 (rangeMinimum range)
          Just range -> rangeMaximum range
     in expect (back (Real x)) (Right (Just (Measured (Real (float2Double (double2Float x))))))
  Boolean -> expect (back (Flag True)) (Right (Just (Measured (Flag True))))
  _ ->
    let n = maybe 1 (round . rangeMaximum) (registerRange r)
        v
          | registerUnit r == Just Percent && signed = DriveSignal (Driven n)
          | registerScale r == Enumeration = Code n
          | otherwise = Count n
     in expect (back v) (Right (Just (Measured v)))
  where
    back v = decode r <$> encoding r v
    -- as 'decode' reads a @WORD@
    signed =
      maybe False ((< 0) . rangeMinimum) (registerRange r)
        || (registerAccess r == ReadOnly && maybe False (< 0) (registerDefault r))

isNotFinite :: Refusal -> Bool
isNotFinite (NotFinite _) = True
isNotFinite _ = False

sameCost :: SCost c -> Cost -> Bool
sameCost SFree c = c == Free
sameCost SEepromCycle c = c == EepromCycle

json :: String -> A.Value
json s = case A.decode (BL.pack s) of
  Just v -> v
  Nothing -> error ("not JSON: " <> s)

-- | A status at the given controller clock.
clockedAt :: Integer -> A.Value
clockedAt millis = json ("{\"userlevel\":0,\"jsonVersion\":11,\"timestamp\":" <> show millis <> "}")

statusPayload :: A.Value
statusPayload = json "{\"authenticationEnabled\":true,\"jsonVersion\":11,\"language\":\"de\",\"notificationCount\":2,\"timestamp\":1790688878000,\"userlevel\":2}"

-- | The shape of @N2_EVR_OVERVIEW@: a heading, readings with and without a
-- designator, an empty spacer row.
sensorTable :: T.Text
sensorTable =
  T.pack
    "<table id=\"idm_info\"> <tr><td colspan = \"4\" style=\"height:20px;\"><b>K1: </b></td></tr> \
    \<tr><td> </td><td>Überhitzung 1</td><td>20.7</td><td>K</td></tr> \
    \<tr><td>B86v</td><td>Kondensationstemp. 1</td><td>22.8</td><td>°C</td></tr> <tr><td></td></tr> </table>"

gltmon :: [Register]
gltmon = filter ((== GltMonitor) . registerSource) Table.navigator10

register :: Int -> Register
register a = case filter ((== Address (fromIntegral a)) . registerAddress) Table.navigator10 of
  (r : _) -> r
  [] -> error ("no register " <> show a)

decodeRaw :: Int -> B.ByteString -> Maybe (Reading Value)
decodeRaw a = decode (register a)

decodeAt :: Int -> B.ByteString -> Maybe Double
decodeAt a bs = case decodeRaw a bs of
  Just (Measured (Real x)) -> Just x
  _ -> Nothing

-- | Within 0.01 of the value expected, as 'expect' takes its arguments.
approximately :: Maybe Double -> Double -> Check.Outcome
approximately actual expected = case actual of
  Just x | abs (x - expected) < 0.01 -> Right ()
  _ -> Left ("expected about " <> show expected <> "\n      got " <> show actual)

-- | The outcome, its failure preceded by the case it failed in.
inCase :: String -> Check.Outcome -> Check.Outcome
inCase what = either (Left . ((what <> "\n") <>)) Right

-- | A schedule that parses; one refused fails with the parser's reasons.
parses :: Either [String] Schedule -> Check.Outcome
parses = either (Left . unlines) (const (Right ()))

-- | A schedule refused; one that parses fails with what it parsed as.
refuses :: Either [String] Schedule -> Check.Outcome
refuses = either (const (Right ())) (\s -> Left ("parsed as " <> show s))

-- | Checks against a listener that did not finish within their time limit.
timedOut :: Check.Outcome
timedOut = Left "the checks did not finish in their time limit"

-- | The parameter list prints a footnote marker exactly like the tail of a
-- sensor designator, so a transcription that confuses the two leaves
-- @Außentemperatur (B32)@ as @Außentemperatur (B3@.
balanced :: T.Text -> Bool
balanced t = T.count (T.pack "(") t == T.count (T.pack ")") t

wellOrdered :: Register -> Bool
wellOrdered r = case registerRange r of
  Just (Range lo hi) -> lo <= hi
  Nothing -> True

unique :: (Eq a) => [a] -> Bool
unique xs = length (nub xs) == length xs

-- | The checks of the lines idm-drive writes: each event kind built from
-- literal values, against the line of @tools/fixtures/drive.jsonl@ that
-- @tools/runtable.py@ is tested on, where it has one.
logChecks :: IO [Check]
logChecks = do
  fixture <- lines <$> readFile "tools/fixtures/drive.jsonl"
  let at t name = [l | l <- fixture, ("{\"time\": \"" <> t <> "\", \"event\": \"" <> name <> "\"") `isPrefixOf'` l]
      -- the line, as the fixture has it
      exactly t e = expect (at t (Log.entryName e)) [rendered (Log.eventLine (zoned t) e)]
      -- the line, as JSON, where a number is spelled otherwise
      asJSON t e = expect (map parsed (at t (Log.entryName e))) [parsed (rendered (Log.eventLine (zoned t) e))]
      t' = ("2026-11-10T12:" <>) . (<> "+01:00")
      version = Right (ModbusVersion 24 2608 0)
      entry = Log.driveEntry (const version) (const True)
      event e = either (Left . ("a watch line, not an entry: " <>) . rendered) Right (entry e)
      writeOf c o = event (Wrote c o)
      phase0 = Phase (Constant 2.0) Nothing (Just 0.0) Nothing AtStart
      phase1 = Phase (Export 2.0 (Bounds (Just (-0.1)) (Just 0.1))) Nothing Nothing Nothing AtStop
      readOf = Asked (register 74) (ML.SentAt (zoned (t' "00:01.000")) 0) (Just (FakeSession 1, sampleOf tableView (register 74) (Right (B.pack [0, 0, 0xbf, 0]))))
      line' t name fields = Log.eventLine (zoned t) (entryOf name fields)
      text =
        "round = 10\nwatch = [74]\n\n[final]\nsurplus = -0.5\ntarget = 0.0\nlimit = -1.0\n\n\
        \[[phase]]\nsurplus = 2.0\ntarget = 0.0\nuntil = \"start\"\n\n\
        \[[phase]]\npv = 2.0\nmin = -0.1\nmax = 0.1\nuntil = \"stop\"\n"
      escaped = "a\"b\\c\n\t\r\x01\x7f é ∑ 😀"
      kinds = ["begin", "session", "unopened", "lost", "phase", "start", "stop", "export", "skip", "write", "signal", "final", "end"]
  pure
    [ ( "idm-drive's begin, session, unopened and lost lines are the fixture's",
        do
          exactly (t' "00:00.000") (Log.beginEntry 4242 "schedules/example.toml" (T.pack text))
          event (RoundEvent (LinkDid (SessionOpened (FakeSession 1)))) >>= exactly (t' "00:00.100")
          event (RoundEvent (LinkDid (SessionNotOpened refusedConnect))) >>= exactly (t' "00:51.000")
          event (RoundEvent (LinkDid (SessionDropped NoAnswer))) >>= exactly (t' "00:46.600")
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.100"))) (Log.driveEntry (const version) (const False) (RoundEvent (LinkDid (SessionOpened (FakeSession 1))))))
            (Right (line' (t' "00:00.100") "session" [("software", "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"), ("writable", "false")]))
      ),
      ( "idm-drive writes a read as the watch line, and it is the fixture's",
        either
          (\l -> that ("not in the fixture: " <> rendered l) (rendered l `elem` fixture))
          (\e -> Left ("expected a watch line\n      got " <> show e))
          (entry (RoundEvent (ReadDone readOf)))
      ),
      ( "idm-drive's phase, start, stop, export and skip lines of the step are the fixture's",
        do
          exactly (t' "00:01.450") (Log.stepEntry (BeganPhase 0 phase0))
          exactly (t' "00:11.500") (Log.stepEntry (BeganPhase 1 phase1))
          exactly (t' "00:11.200") (Log.stepEntry CompressorStarted)
          exactly (t' "01:01.200") (Log.stepEntry CompressorStopped)
          exactly (t' "00:11.500") (Log.stepEntry (Exported (Computation 2.0 1.85 0.15 0.1)))
          asJSON (t' "00:21.500") (Log.stepEntry (Exported (Computation 2.0 2.03 (-0.03) (-0.03))))
          exactly (t' "00:31.500") (Log.stepEntry (NoDraw PvSurplus))
      ),
      ( "idm-drive's write lines of each outcome in the fixture are the fixture's",
        do
          writeOf (targetOf 0) (Sent Confirmed) >>= exactly (t' "00:01.500")
          writeOf (surplusOf 2) (Sent Confirmed) >>= exactly (t' "00:01.600")
          writeOf (surplusOf (-0.03)) (Sent (DidNotStick (B.pack [0, 0, 0xbf, 0]))) >>= asJSON (t' "00:21.600")
          writeOf (surplusOf (-0.1)) (Failed (Ended NoAnswer)) >>= exactly (t' "00:41.600")
          writeOf (limitOf (-1)) (Sent Confirmed) >>= exactly (t' "01:01.700")
          writeOf (surplusOf (-0.5)) (Sent (ReadBackFailed (DeviceException ServerDeviceFailure))) >>= exactly (t' "01:01.800")
      ),
      ( "idm-drive's write lines of the outcomes the fixture lacks have its fields, and the outcomes tools/runtable.py reads",
        do
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.000"))) (writeOf (surplusOf 1) (Sent Unconfirmed)))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"unconfirmed\""), ("detail", "null")]))
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.000"))) (writeOf (surplusOf (1 / 0)) (Refused (NotFinite (1 / 0)))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "null"), ("outcome", "\"refused\""), ("detail", "\"NotFinite Infinity\"")]))
          expect
            (fmap (Log.eventLine (zoned (t' "00:00.000"))) (writeOf (surplusOf 1) (Failed (Unsent ConnectionClosed))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"failed\""), ("detail", "\"Unsent ConnectionClosed; nothing was sent\"")]))
      ),
      ( "idm-drive's skip lines name the target and why",
        do
          expect (event (Skipped (surplusOf 1) NoSession)) (Right (entryOf "skip" [("address", "74"), ("why", "\"no-session\"")]))
          expect (event (Skipped (limitOf 1) (NotWritableOn (FakeSession 1)))) (Right (entryOf "skip" [("address", "4108"), ("why", "\"not-writable\"")]))
      ),
      ( "idm-drive's signal, final and end lines are the fixture's, and an end names a signal or an error",
        do
          exactly (t' "01:01.450") (Log.signalEntry "SIGTERM")
          event Drive.Finals >>= exactly (t' "01:01.500")
          exactly (t' "01:01.900") (Log.endEntry (Finished Stopped))
          expect (Log.endEntry (Finished ScheduleDone)) (entryOf "end" [("why", "\"schedule\""), ("detail", "null")])
          expect (Log.endEntry (Interrupted (toException (Interruption 15)))) (entryOf "end" [("why", "\"signal\""), ("detail", "null")])
          expect (Log.endEntry (Interrupted (toException (userError "step")))) (entryOf "end" [("why", "\"error\""), ("detail", "\"user error (step)\"")])
      ),
      ( "a capture's and idm-drive's JSON strings read back as the text they escape",
        let line = E.encodingToLazyByteString (Log.eventLine (zoned (t' "00:00.000")) (Log.beginEntry 4242 escaped (T.pack escaped)))
            field k = parseEither (\o -> o .: K.fromString k) =<< A.eitherDecode line
         in expect (map field ["schedule", "text"]) (replicate 2 (Right (T.pack escaped)))
      ),
      ( "the drive fixture has no line of a kind IDM.Navigator.Schedule.Log does not write",
        mapM_
          (\k -> that ("a line of the kind " <> show k <> ", which the log does not write") (k `elem` kinds))
          [T.unpack k | Just (A.Object o) <- map parsed fixture, Just (A.String k) <- [KM.lookup (K.fromString "event") o]]
      )
    ]
  where
    parsed :: String -> Maybe A.Value
    parsed = A.decode . BL.pack
    isPrefixOf' p l = take (length p) l == p

-- | The checks of a connection against a listener on the loopback interface
-- that accepts and never answers. The whole runs under a time limit, so a
-- defect fails the checks rather than hanging the suite.
connectionChecks :: IO [Check]
connectionChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let open p = connect (Patience p) (Host "127.0.0.1") (Port (fromIntegral port)) (UnitId 1)
        ask conn = readRegisters conn ReadHoldingRegisters (Address 1100) singleRegister
    interrupted <- serving lsock $ \(request, rest) -> bracket (open 10) disconnect $ \conn -> do
      done <- newEmptyMVar
      reader <- forkIO (try (ask conn) >>= putMVar done)
      sent <- takeMVar request
      throwTo reader Signalled
      first <- takeMVar done
      second <- ask conn
      after <- takeMVar rest
      pure $ do
        expect (B.length sent) 12
        expect (either fromException (const Nothing) first) (Just Signalled)
        expect second (Left (Unsent Abandoned))
        expect after B.empty
    unanswered <- serving lsock $ \(_, rest) -> do
      conn <- open 0.2
      first <- ask conn
      second <- ask conn
      disconnect conn
      why <- TCP.endedWith conn
      _ <- takeMVar rest
      pure $ do
        expect first (Left (Ended NoAnswer))
        expect second (Left (Unsent NoAnswer))
        expect why (Just NoAnswer)
    closed <- serving lsock $ \(request, rest) -> do
      conn <- open 10
      disconnect conn
      why <- TCP.endedWith conn
      r <- ask conn
      sent <- takeMVar request
      after <- takeMVar rest
      pure $ do
        expect why (Just Closed)
        expect r (Left (Unsent Closed))
        expect (sent, after) (B.empty, B.empty)
    -- the answer to 522 sends the opening into its pause, where the
    -- exception lands
    opening <- answeringFirst lsock $ \(answered, rest) -> do
      done <- newEmptyMVar
      let slow = defaultPoll {pollInterval = 10}
      opener <- forkIO (try (Client.open (Patience 10) slow (Host "127.0.0.1") (Port (fromIntegral port)) Client.navigatorUnit) >>= putMVar done)
      takeMVar answered
      threadDelay 100000
      throwTo opener Signalled
      thrown <- takeMVar done
      remaining <- timeout 2000000 (takeMVar rest)
      mapM_ Client.close (either (const Nothing) (either (const Nothing) Just) thrown)
      pure $ do
        expect (either fromException (const Nothing) thrown) (Just Signalled)
        expect remaining (Just B.empty)
    let opened p = openSession (linkSessions (sessionRequests (Client.open (Patience p) defaultPoll (Host "127.0.0.1") (Port (fromIntegral port)) Client.navigatorUnit)))
    ended <- serving lsock $ \(_, rest) -> do
      o <- opened 0.2
      after <- takeMVar rest
      mapM_ Client.close (either (const Nothing) Just o)
      pure $ do
        either (\why -> expect why versionEnded) (const (Left "the session opened")) o
        expect after B.empty
    let unwritable answer =
          answeringEvery lsock answer $ do
            o <- opened 10
            mapM_ Client.close (either (const Nothing) Just o)
            pure $ case Client.writable <$> o of
              Right (Left m) -> Right m
              Right (Right _) -> Left "the session can write"
              Left why -> Left ("the session did not open: " <> show why)
    -- 0x83, the refusal of a read of holding registers, with code 2
    refused <- unwritable (\unit -> [0, 3, unit, 0x83, 2])
    -- four bytes, where one register is two
    miscounted <- unwritable (\unit -> [0, 7, unit, 3, 4, 0, 0, 0, 0])
    let unread = do
          refused >>= \m -> expect m (NotRead (UnreadRefused IllegalDataAddress))
          miscounted >>= \m -> expect m (NotRead (UnreadCount 4))
    pure (interrupted, unanswered, opening, ended >> unread, closed)
  pure
    [ ( "an exception that interrupts a request goes on, and ends the connection Abandoned; a later request fails unsent",
        maybe timedOut (\(i, _, _, _, _) -> i) results
      ),
      ( "a request that gets no answer in time ends the connection NoAnswer, not Abandoned",
        maybe timedOut (\(_, u, _, _, _) -> u) results
      ),
      ( "an exception during an opening's version read goes on, and closes the connection",
        maybe timedOut (\(_, _, o, _, _) -> o) results
      ),
      ( "a version read that ends the connection is a failed opening, and closes it; one refused, or answered otherwise than as a register, opens a session that cannot write, its version unread as it was answered",
        maybe timedOut (\(_, _, _, v, _) -> v) results
      ),
      ( "a closed connection sends nothing, and a later request fails unsent Closed; one a request ended keeps its reason",
        maybe timedOut (\(_, _, _, _, c) -> c) results
      )
    ]
  where
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 1
      pure sock
    -- Accept one connection and answer nothing: hand over the first 12
    -- bytes, a read request, and then what else arrives until the client
    -- closes.
    serving lsock k = do
      request <- newEmptyMVar
      rest <- newEmptyMVar
      let serve = bracket (fst <$> N.accept lsock) N.close $ \sock -> do
            recvUpTo sock 12 B.empty >>= putMVar request
            recvUpTo sock maxBound B.empty >>= putMVar rest
      bracket (forkIO (void (try serve :: IO (Either SomeException ())))) killThread (const (k (request, rest)))
    -- Accept one connection, answer its first read request with a register
    -- of zeros, and say so; then hand over what else arrives until the
    -- client closes.
    answeringFirst lsock k = do
      answered <- newEmptyMVar
      rest <- newEmptyMVar
      let serve = bracket (fst <$> N.accept lsock) N.close $ \sock -> do
            req <- recvUpTo sock 12 B.empty
            NB.sendAll sock (B.take 4 req <> B.pack [0, 5, B.index req 6, 3, 2, 0, 0])
            putMVar answered ()
            recvUpTo sock maxBound B.empty >>= putMVar rest
      bracket (forkIO (void (try serve :: IO (Either SomeException ())))) killThread (const (k (answered, rest)))
    -- Accept one connection and answer every read request alike, until the
    -- client closes: the transaction and protocol ids, then the bytes given
    -- the unit id, from the length field on.
    answeringEvery lsock answer k = do
      let serve = bracket (fst <$> N.accept lsock) N.close each
          each sock =
            recvUpTo sock 12 B.empty >>= \req -> when (B.length req == 12) $ do
              NB.sendAll sock (B.take 4 req <> B.pack (answer (B.index req 6)))
              each sock
      bracket (forkIO (void (try serve :: IO (Either SomeException ())))) killThread (const k)
    recvUpTo sock n acc
      | B.length acc >= n = pure acc
      | otherwise = do
          chunk <- NB.recv sock (min 4096 (n - B.length acc))
          if B.null chunk then pure acc else recvUpTo sock n (acc <> chunk)

-- | The checks of trying the addresses a host resolves to, against a
-- listener on the loopback interface and a port bound there that refuses.
-- The whole runs under a time limit.
addressChecks :: IO [Check]
addressChecks = do
  results <- timeout 20000000 $ bracket (bound True) N.close $ \listening -> bracket (bound False) N.close $ \refusing -> do
    open <- addressOf <$> N.socketPort listening
    refused <- addressOf <$> N.socketPort refusing
    reached <- try (bracket (openFirst "test" [refused, open]) N.close N.getPeerName)
    none <- try (openFirst "test" [refused, refused] >>= N.close)
    unresolved <- try (openFirst "test" [] >>= N.close)
    pure
      ( either (\e -> Left ("no address connected: " <> show e)) (\a -> expect a (N.addrAddress open)) (reached :: Either IOException N.SockAddr),
        do
          either (const (Right ())) (const (Left "it connected where every address refuses")) (none :: Either IOException ())
          either (const (Right ())) (const (Left "it connected where there is no address")) (unresolved :: Either IOException ())
      )
  pure
    [ ( "a connection tries the next address where one refuses",
        maybe timedOut fst results
      ),
      ( "a connection fails where every address refuses, or there is none",
        maybe timedOut snd results
      )
    ]
  where
    loopback = N.tupleToHostAddress (127, 0, 0, 1)
    bound listening = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 loopback)
      when listening (N.listen sock 1)
      pure sock
    addressOf port = N.defaultHints {N.addrFamily = N.AF_INET, N.addrSocketType = N.Stream, N.addrAddress = N.SockAddrInet port loopback}

-- | The checks of rounds against a listener on the loopback interface that
-- answers every read with zeros and, as the controller does, closes a
-- connection idle for 0.3 s. The whole runs under a time limit.
idleChecks :: IO [Check]
idleChecks = do
  results <- timeout 20000000 $ bracket listener N.close $ \lsock -> do
    port <- N.socketPort lsock
    let opening limit =
          Client.open defaultPatience defaultPoll {pollInterval = 0, pollIdleLimit = limit} (Host "127.0.0.1") (Port (fromIntegral port)) Client.navigatorUnit
        -- a round that opens the link's session, the pause, and the round
        -- after it, with what the link did in it
        pausing limit pause = do
          seen <- newIORef []
          link <- newLink (sessionRequests (opening limit))
          let once = readRound (roundRequestsOn link) (\e -> atomicModifyIORef' seen (\es -> (e : es, ()))) [register 1100]
          _ <- once
          delayFor pause
          writeIORef seen []
          r <- once
          closeLink link
          (,) r . reverse <$> readIORef seen
        events = map (\e -> case e of ReadDone _ -> "read"; LinkDid (SessionOpened _) -> "opened"; LinkDid (SessionNotOpened _) -> "unopened"; LinkDid (SessionOpeningThrew _) -> "threw"; LinkDid (SessionDropped _) -> "dropped"; LinkDid (SessionRetired _ _) -> "retired")
        answered r = case [sampleResult . snd <$> askedSent a | a <- roundReads r] of
          [Just (Right _)] -> Right ()
          _ -> Left ("expected one read, answered\n      got " <> show r)
    bracket (forkIO (answering lsock)) killThread $ \_ -> do
      (rKept, eKept) <- pausing 0.2 0
      (rLost, eLost) <- pausing 10 0.5
      (rRetired, eRetired) <- pausing 0.2 0.5
      pure
        ( do
            answered rKept
            expect (events eKept) ["read"],
          do
            expect (map (fmap (sampleResult . snd) . askedSent) (roundReads rLost)) [Just (Left (ReadFailed (Ended ConnectionClosed)))]
            expect (events eLost) ["read", "dropped"],
          do
            answered rRetired
            expect (events eRetired) ["retired", "opened", "read"]
        )
  pure
    [ ( "a session asked within its idle limit is kept",
        maybe timedOut (\(k, _, _) -> k) results
      ),
      ( "a held session past the time the listener closes it loses the round's read, where its limit is longer",
        maybe timedOut (\(_, l, _) -> l) results
      ),
      ( "a held session idle past its limit is retired, and the round reads on a new one",
        maybe timedOut (\(_, _, r) -> r) results
      )
    ]
  where
    listener = do
      sock <- N.socket N.AF_INET N.Stream N.defaultProtocol
      N.bind sock (N.SockAddrInet 0 (N.tupleToHostAddress (127, 0, 0, 1)))
      N.listen sock 4
      pure sock
    answering lsock = forever $ do
      (sock, _) <- N.accept lsock
      forkIO (serve sock `finally` N.close sock)
    serve sock =
      timeout 300000 (recvExactly sock 12) >>= \case
        Just req | B.length req == 12 -> do
          let q = fromIntegral (B.index req 10) * 256 + fromIntegral (B.index req 11) :: Int
              body = B.pack [B.index req 6, 3, fromIntegral (2 * q)] <> B.replicate (2 * q) 0
          NB.sendAll sock (B.take 4 req <> B.pack [0, fromIntegral (B.length body)] <> body)
          serve sock
        _ -> pure ()
    recvExactly sock n = go B.empty
      where
        go acc
          | B.length acc >= n = pure acc
          | otherwise = do
              chunk <- NB.recv sock (n - B.length acc)
              if B.null chunk then pure acc else go (acc <> chunk)
