{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture.Lines
-- Description :  Checks of a watch line, and of a drive log's line of a retirement
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture.Lines
  ( lineChecks,
  )
where

import Check (Check, expect, inCase, that)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (parseMaybe)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import qualified Data.Text as T
import FakeController (FakeSession (..))
import IDM.Modbus.TCP.Internal (BadAnswer (..), Direction (..), Ending (..), ExceptionCode (..), Failure (..), TransactionId (..), UnitId (..))
import IDM.Navigator.Capture (watchLine, watchRead)
import IDM.Navigator.Capture.Fields (Status (..), failureText, mismatchLine, object, parseStatus, parseValueOf, refusalText, statusOf, value)
import IDM.Navigator.Capture.Web (LevelChange (..), LevelLine (..), levelLine, parseLevelLine)
import qualified IDM.Navigator.Capture.Web as CaptureWeb
import IDM.Navigator.Client (Unread, sampleOf)
import IDM.Navigator.Drive (DriveEventOn (RoundEvent))
import IDM.Navigator.Link (LinkEventOn (..))
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Software
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web (SettingId (..), UserLevel (..))
import qualified IDM.Navigator.Web.Session as Web
import Support (register, rendered, zoned)

-- | The checks of a watch line, and of a drive log's line of a retirement.
lineChecks :: [Check]
lineChecks =
  [ ( "a write's failure and refusal are spelled as the derived Show spelled them, a bad answer as its answer alone",
      do
        expect (failureText (Unsent ConnectionClosed :: Failure 'Writing)) "Unsent ConnectionClosed"
        expect (failureText (Ended (Lost "reset by peer") :: Failure 'Writing)) "Ended (Lost \"reset by peer\")"
        expect (failureText (Ended (UnexpectedTransaction (TransactionId 7)) :: Failure 'Writing)) "Ended (UnexpectedTransaction (TransactionId 7))"
        expect (failureText (BadAnswer (UnexpectedUnit (UnitId 2)) :: Failure 'Reading)) "UnexpectedUnit (UnitId 2)"
        expect (failureText (BadAnswer (DeviceException (OtherException 11)) :: Failure 'Reading)) "DeviceException (OtherException 11)"
        expect (failureText (BadAnswer (UnexpectedEcho (B.pack [0, 74])))) "UnexpectedEcho \"\\NULJ\""
        expect (failureText (BadAnswer (ShortResponse (-1)) :: Failure 'Reading)) "ShortResponse (-1)"
        expect (refusalText (NotFinite (1 / 0))) "NotFinite Infinity"
        expect (refusalText (Mismatch Boolean (Undocumented 2))) "Mismatch Boolean (Undocumented 2)"
        expect (refusalText (Mismatch Float32 (DriveSignal (Driven (-3))))) "Mismatch Float32 (DriveSignal (Driven (-3)))"
        expect (refusalText (OutOfRange (Range (-1) 1) (-2))) "OutOfRange (Range {rangeMinimum = -1.0, rangeMaximum = 1.0}) (-2.0)"
        expect (refusalText (Unrepresentable UChar 300)) "Unrepresentable UChar 300"
        expect (refusalText (NotWritable ReadOnly)) "NotWritable ReadOnly"
    ),
    ( "a mismatch states both versions, a Modbus version not read by its answer as a failure spells it, a web one in words",
      do
        let described = "; the table describes " <> T.unpack (softwareText navigator10Software)
        expect (mismatchLine (NotRead (DeviceException IllegalDataAddress))) ("the controller's software could not be read (DeviceException IllegalDataAddress)" <> described)
        expect
          (CaptureWeb.mismatchLine (NotRead (Web.UnreadAnswer (Web.Refused (SettingId (T.pack "N2_SYSTEM_INFO"))))))
          ("the controller's software could not be read (setting N2_SYSTEM_INFO is not accessible at this user level)" <> described)
    ),
    ( "every status reads back as its fields spell it, and a status with an exception it does not take is refused",
      do
        let back fields = A.decode (E.encodingToLazyByteString (object fields)) >>= parseMaybe (A.withObject "status" (`parseStatus` const (pure ())))
        mapM_
          (\s -> inCase (show s) (expect (back (statusOf s)) (Just s)))
          [StatusOk (), StatusException IllegalDataAddress, StatusException (OtherException 11), StatusError]
        expect (back [(K.fromString "status", E.string "ok"), (K.fromString "exception", E.int 2)]) Nothing
        expect (back [(K.fromString "status", E.string "exception"), (K.fromString "exception", E.null_)]) Nothing
    ),
    ( "every change of level reads back as its line spells it",
      mapM_
        ( \c ->
            let l = LevelLine (zoned "2026-11-10T12:00:41.500+01:00") Nothing c (Just Customer)
                back = A.decode (E.encodingToLazyByteString (levelLine l)) >>= parseMaybe (A.withObject "level line" parseLevelLine)
             in inCase (show c) (expect (levelChanged <$> back) (Just c))
        )
        ( [ChangeEntered, ChangeRenewed, ChangeFellBack, ChangeGaveUp, ChangeLeft, ChangeRead, ChangeLeaving]
            <> [ChangeFailed "why", ChangeUnread "why", ChangeNotWritable (Just "why"), ChangeNotWritable Nothing]
        )
    ),
    ( "a drive capture records a retired session with the seconds it had been idle",
      expect
        (either (Left . rendered . watchLine) (Right . rendered . Log.eventLine (zoned "2026-11-10T12:00:41.500+01:00")) (Log.driveEntry (const (Left (ShortResponse 0))) (const CannotWrite) (RoundEvent (LinkDid (SessionRetired (FakeSession 1) 11)))))
        (Right "{\"time\": \"2026-11-10T12:00:41.500+01:00\", \"event\": \"retired\", \"idle\": 11.0}")
    ),
    ( "a drive capture records a session lost to a malformed frame by the frame's length, not its bytes",
      expect
        (either (Left . rendered . watchLine) (Right . rendered . Log.eventLine (zoned "2026-11-10T12:00:41.500+01:00")) (Log.driveEntry (const (Left (ShortResponse 0))) (const CannotWrite) (RoundEvent (LinkDid (SessionDropped (Malformed (B.pack [0, 7, 0, 0, 0, 7, 1, 3, 4, 0x42, 0x34, 0, 0])))))))
        (Right "{\"time\": \"2026-11-10T12:00:41.500+01:00\", \"event\": \"lost\", \"why\": \"a malformed frame of 13 bytes\"}")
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
          (watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (DeviceException IllegalDataAddress))) 1110 (Just (Left (BadAnswer (DeviceException IllegalDataAddress)))))
          "{\"time\": \"2026-10-15T14:18:57.571+02:00\", \"software\": {\"status\": \"exception\", \"exception\": 2}, \"address\": 1110, \"status\": \"exception\", \"exception\": 2, \"raw\": null, \"value\": null}"
        expect
          (watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnexpectedUnit (UnitId 2)))) 500 (Just (Right (B.pack [0, 0, 0x42, 0x34]))))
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
              watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (DeviceException IllegalDataAddress))) 1110 (Just (Left (BadAnswer (DeviceException IllegalDataAddress)))),
              watchLineAt "2026-10-15T14:18:57.571+02:00" (Just (Left (UnexpectedUnit (UnitId 2)))) 500 (Just (Right (B.pack [0, 0, 0x42, 0x34])))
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
    ( "a flag and a BOOL's undocumented number read back as the value written",
      mapM_
        (\v -> expect (A.decode (E.encodingToLazyByteString (value v)) >>= parseMaybe (parseValueOf (register 1710))) (Just v))
        [Flag False, Flag True, Undocumented 2]
    )
  ]

-- | The watch line of a read at the stamp given, on a session that read the
-- software given, of the register at the address given: its bytes or its
-- failure, or 'Nothing' where it was not asked.
watchLineAt :: String -> Maybe (Either Unread ModbusVersion) -> Int -> Maybe (Either (Failure 'Reading) B.ByteString) -> String
watchLineAt t version a result =
  rendered . watchLine . watchRead id $
    Asked
      { askedKey = register a,
        askedTime = ML.SentAt (zoned t) (Instant 0),
        askedSent = (\v r -> (v, sampleOf (SessionView v) (register a) r)) <$> version <*> result
      }
