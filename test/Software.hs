{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  Software
-- Description :  Checks of a version, as the table states it and as each channel reads it
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Software (softwareChecks) where

import Check (Check, expect, that)
import qualified Data.ByteString as B
import Data.Maybe (isJust)
import qualified Data.Text as T
import IDM.Modbus.TCP.Internal (Direction (..), Ending (..), ExceptionCode (..), Failure (..))
import IDM.Navigator.Client (Answer (..), ReadFailure (..), Sample (..), SessionView (..), Unread (..), sampleOf, viewWritable)
import IDM.Navigator.Software
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Web
import IDM.Navigator.Web.Session (softwareOf)
import IDM.Navigator.Writability (Writability (..))
import Link (tableView)
import Support (json, register)

-- | The checks of a version, as the table states it and as each channel reads it.
softwareChecks :: [Check]
softwareChecks =
  [ ( "the system page's version reads as series, major and minor",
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
    ( "a session's view is writable on the software the table describes only, and its writability says so",
      let Software _ major minor patch = Table.navigator10Software
          described = ModbusVersion major minor (case patch of Patch n -> n; UnknownPatch -> 0)
          other = described {modbusPatch = modbusPatch described + 1}
       in do
            that "the table states no patch" (patch /= UnknownPatch)
            expect (viewWritable (SessionView (Right described))) (Right ())
            expect (viewWritable (SessionView (Right other))) (Left (OtherSoftware other))
            expect (viewWritable (SessionView (Left (UnreadCount 4)))) (Left (NotRead (UnreadCount 4)))
            expect
              (map (writability . viewWritable . SessionView) [Right described, Right other, Left (UnreadCount 4)])
              [CanWrite, CannotWrite, CannotWrite]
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
    )
  ]
