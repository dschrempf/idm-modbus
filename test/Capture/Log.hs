{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture.Log
-- Description :  Checks of the lines idm-drive writes
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture.Log
  ( logChecks,
  )
where

import Check (Check, expect, inCase, that)
import Control.Exception (toException)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (parseEither, (.:))
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Text as T
import FakeController (FakeSession (..))
import IDM.Modbus.TCP.Internal (BadAnswer (..), Ending (..), ExceptionCode (..), Failure (..))
import IDM.Navigator.Capture (watchLine)
import IDM.Navigator.Client (sampleOf)
import IDM.Navigator.Drive (DriveEventOn (RoundEvent, Skipped, Wrote), Finish (Finished), SkipReason (..))
import qualified IDM.Navigator.Drive as Drive
import IDM.Navigator.Link (LinkEventOn (..))
import qualified IDM.Navigator.Link as ML
import IDM.Navigator.Register
import IDM.Navigator.Rounds
import IDM.Navigator.Schedule
import IDM.Navigator.Schedule.Drive (Steered (..))
import qualified IDM.Navigator.Schedule.Log as Log
import IDM.Navigator.Schedule.Parse (parseSteer)
import IDM.Navigator.Schedule.Step
import IDM.Navigator.Signals (Interruption (..))
import IDM.Navigator.Software
import IDM.Navigator.Target
import IDM.Navigator.Write.Core
import Support (boundsOf, limitOf, refusedConnect, register, rendered, seconds, surplusOf, tableView, targetOf, zoned)

-- | The checks of the lines idm-drive writes: each event kind built from
-- literal values, against the line of @tools/fixtures/drive.jsonl@ that
-- @idm-runtable@ is tested on, where it has one.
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
      entry = Log.driveEntry (const version) (const CanWrite)
      event e = either (Left . ("a watch line, not an entry: " <>) . rendered . watchLine) Right (entry e)
      writeOf c o = event (Wrote c o)
      phase0 = Phase (Constant 2.0) Nothing (Just 0.0) Nothing (Ends AtStart)
      phase1 = Phase (Export 2.0 (boundsOf (Just (-0.1)) (Just 0.1))) Nothing Nothing Nothing AtStop
      readOf = Asked (register 74) (ML.SentAt (zoned (t' "00:01.000")) (Instant 0)) (Just (FakeSession 1, sampleOf tableView (register 74) (Right (B.pack [0, 0, 0xbf, 0]))))
      -- the line of an event at a time, its fields given as the JSON they are
      -- written as
      line' t name fields = "{\"time\": \"" <> t <> "\", \"event\": \"" <> name <> "\"" <> concatMap (\(k, v) -> ", \"" <> k <> "\": " <> v) fields <> "}"
      renderedAt t = rendered . Log.eventLine (zoned t)
      t0 = t' "00:00.000"
      text =
        "round = 10\nwatch = [74]\n\n[final]\nsurplus = -0.5\ntarget = 0.0\nlimit = -1.0\n\n\
        \[[phase]]\nsurplus = 2.0\ntarget = 0.0\nuntil = \"start\"\n\n\
        \[[phase]]\npv = 2.0\nmin = -0.1\nmax = 0.1\nuntil = \"stop\"\n"
      escaped = "a\"b\\c\n\t\r\x01\x7f é ∑ 😀"
      -- every kind Log writes; the last check asks the fixture for a line
      -- of each
      kinds = Log.entryNames
      unended = "phase = [{surplus = 1.0}]\n"
  pure
    [ ( "idm-drive's begin, session, unopened, lost and retired lines are the fixture's",
        do
          exactly (t' "00:00.000") (Log.beginEntry 4242 "schedules/example.toml" (Just "drive.sock") (T.pack text))
          event (RoundEvent (LinkDid (SessionOpened (FakeSession 1)))) >>= exactly (t' "00:00.100")
          event (RoundEvent (LinkDid (SessionNotOpened refusedConnect))) >>= exactly (t' "00:51.000")
          event (RoundEvent (LinkDid (SessionDropped NoAnswer))) >>= exactly (t' "00:46.950")
          event (RoundEvent (LinkDid (SessionRetired (FakeSession 1) 10.05))) >>= exactly (t' "00:41.500")
          expect
            (either (Left . rendered . watchLine) (Right . renderedAt (t' "00:00.100")) (Log.driveEntry (const version) (const CannotWrite) (RoundEvent (LinkDid (SessionOpened (FakeSession 1))))))
            (Right (line' (t' "00:00.100") "session" [("software", "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"), ("writable", "false")]))
      ),
      ( "a session line's writable reads as whether the drive may write on the session",
        mapM_
          ( \(spelled, expected) ->
              inCase spelled $ do
                v <- A.eitherDecode (BL.pack (line' t0 "session" [("software", "{\"status\": \"ok\", \"exception\": null, \"major\": 24, \"minor\": 2608, \"patch\": 0}"), ("writable", spelled)]))
                l <- parseEither Log.parseDriveLine v
                case l of
                  Log.DriveEvent _ (Log.SessionLine _ w) -> expect w expected
                  other -> Left ("not a session line: " <> show other)
          )
          [("true", CanWrite), ("false", CannotWrite)]
      ),
      ( "idm-drive writes a read as the watch line, and it is the fixture's",
        either
          (\l -> that ("not in the fixture: " <> rendered (watchLine l)) (rendered (watchLine l) `elem` fixture))
          (\e -> Left ("expected a watch line\n      got " <> show e))
          (entry (RoundEvent (ReadDone readOf)))
      ),
      ( "idm-drive's phase, start, stop, export and skip lines of the step are the fixture's",
        do
          exactly (t' "00:01.450") (Log.stepEntry (BeganPhase 0 phase0))
          exactly (t' "00:11.500") (Log.stepEntry (BeganPhase 1 phase1))
          exactly (t' "00:11.200") (Log.stepEntry CompressorStarted)
          exactly (t' "01:11.200") (Log.stepEntry CompressorStopped)
          exactly (t' "00:11.500") (Log.stepEntry (Exported (Computation 2.0 1.85 0.15 0.1)))
          asJSON (t' "00:21.500") (Log.stepEntry (Exported (Computation 2.0 2.03 (-0.03) (-0.03))))
          exactly (t' "00:31.500") (Log.stepEntry (NoDraw PvSurplus))
      ),
      ( "idm-drive's write lines of each outcome in the fixture are the fixture's",
        do
          writeOf (targetOf 0) (Sent Confirmed) >>= exactly (t' "00:01.500")
          writeOf (surplusOf 2) (Sent Confirmed) >>= exactly (t' "00:01.600")
          writeOf (surplusOf (-0.03)) (Sent (DidNotStick (B.pack [0, 0, 0xbf, 0]))) >>= asJSON (t' "00:21.600")
          writeOf (surplusOf (-0.1)) (Failed (Ended NoAnswer)) >>= exactly (t' "00:41.950")
          writeOf (limitOf (-1)) (Sent Confirmed) >>= exactly (t' "01:11.700")
          writeOf (surplusOf (-0.5)) (Sent (ReadBackFailed (BadAnswer (DeviceException ServerDeviceFailure)))) >>= exactly (t' "01:11.800")
      ),
      ( "idm-drive's write lines of the outcomes the fixture lacks have its fields, and the outcomes idm-runtable reads",
        do
          expect
            (fmap (renderedAt (t' "00:00.000")) (writeOf (surplusOf 1) (Sent Unconfirmed)))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"unconfirmed\""), ("detail", "null")]))
          expect
            (fmap (renderedAt (t' "00:00.000")) (writeOf (surplusOf (1 / 0)) (Refused (NotFinite (1 / 0)))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "null"), ("outcome", "\"refused\""), ("detail", "\"NotFinite Infinity\"")]))
          expect
            (fmap (renderedAt (t' "00:00.000")) (writeOf (surplusOf 1) (Failed (Unsent ConnectionClosed))))
            (Right (line' (t' "00:00.000") "write" [("address", "74"), ("value", "1.0"), ("outcome", "\"failed\""), ("detail", "\"Unsent ConnectionClosed; nothing was sent\"")]))
      ),
      ( "idm-drive's skip lines name the target and why",
        do
          expect (renderedAt t0 <$> event (Skipped (surplusOf 1) NoSession)) (Right (line' t0 "skip" [("address", "74"), ("why", "\"no-session\"")]))
          expect (renderedAt t0 <$> event (Skipped (limitOf 1) (NotWritableOn (FakeSession 1)))) (Right (line' t0 "skip" [("address", "4108"), ("why", "\"not-writable\"")]))
      ),
      ( "idm-drive's unstepped line of an outage is the fixture's, and one of an unknown mark has its field",
        do
          event (Drive.Unstepped InOutage) >>= exactly (t' "01:01.450")
          expect (renderedAt t0 <$> event (Drive.Unstepped OutageUnknown)) (Right (line' t0 "unstepped" [("outage", "\"unknown\"")]))
      ),
      ( "idm-drive's steer line of a refusal is the fixture's, and one of an acceptance, of an ending drive or of phases that would end on arrival has its fields",
        do
          case parseSteer (seconds 10) (T.pack unended) of
            Right ps -> Left ("parsed as " <> show ps)
            Left why -> exactly (t' "00:35.000") (Log.steerEntry (T.pack unended) (Left why))
          expect
            (renderedAt t0 (Log.steerEntry (T.pack "phase = [{surplus = 1.0, until = \"stop\"}]\n") (Right Accepted)))
            (line' t0 "steer" [("text", "\"phase = [{surplus = 1.0, until = \\\"stop\\\"}]\\n\""), ("outcome", "\"accepted\""), ("detail", "null")])
          expect
            (renderedAt t0 (Log.steerEntry (T.pack unended) (Right Ending)))
            (line' t0 "steer" [("text", "\"phase = [{surplus = 1.0}]\\n\""), ("outcome", "\"refused\""), ("detail", "\"the drive is ending\"")])
          expect
            (renderedAt t0 (Log.steerEntry (T.pack unended) (Right (EndsOnArrival AtStart))))
            (line' t0 "steer" [("text", "\"phase = [{surplus = 1.0}]\\n\""), ("outcome", "\"refused\""), ("detail", "\"the compressor has started, so until = \\\"start\\\" ends the last phase in the round that begins it, and the schedule with it, which writes the finals\"")])
          expect
            (fmap parsed (lines (rendered (Log.eventLine (zoned (t' "00:00.000")) (Log.beginEntry 4242 "s.toml" Nothing (T.pack ""))))))
            [parsed "{\"time\": \"2026-11-10T12:00:00.000+01:00\", \"event\": \"begin\", \"pid\": 4242, \"schedule\": \"s.toml\", \"control\": null, \"text\": \"\"}"]
      ),
      ( "idm-drive's signal, final and end lines are the fixture's, and an end names a signal, an error or the signs the drive gave way to",
        do
          exactly (t' "01:11.450") (Log.signalEntry "SIGTERM")
          event Drive.Finals >>= exactly (t' "01:11.500")
          exactly (t' "01:11.900") (Log.endEntry (Finished Stopped))
          expect (renderedAt t0 (Log.endEntry (Finished ScheduleDone))) (line' t0 "end" [("why", "\"schedule\""), ("detail", "null")])
          expect
            (renderedAt t0 (Log.endEntry (Finished (GaveWay (CompressorRuns :| [SurplusStands 3, LimitStands 2])))))
            (line' t0 "end" [("why", "\"gave-way\""), ("detail", "\"1100 reads 1, the compressor on, 74 reads 3.0 kW, above 0, 4108 reads 2.0 kW, not -1.0\"")])
          expect (renderedAt t0 (Log.endEntry (Drive.Interrupted (toException (Interruption 15))))) (line' t0 "end" [("why", "\"signal\""), ("detail", "null")])
          expect (renderedAt t0 (Log.endEntry (Drive.Interrupted (toException (userError "step"))))) (line' t0 "end" [("why", "\"error\""), ("detail", "\"user error (step)\"")])
      ),
      ( "a capture's and idm-drive's JSON strings read back as the text they escape",
        let line = E.encodingToLazyByteString (Log.eventLine (zoned (t' "00:00.000")) (Log.beginEntry 4242 escaped Nothing (T.pack escaped)))
            field k = parseEither (\o -> o .: K.fromString k) =<< A.eitherDecode line
         in expect (map field ["schedule", "text"]) (replicate 2 (Right (T.pack escaped)))
      ),
      ( "every outcome of a write, a skip, a steer and an end reads back as its line spells it",
        mapM_
          ( \e -> inCase (rendered (Log.eventLine (zoned t0) e)) $ do
              v <- maybe (Left "not JSON") Right (parsed (renderedAt t0 e))
              l <- parseEither Log.parseDriveLine v
              case l of
                Log.DriveEvent _ e' -> expect e' e
                other -> Left ("not an event: " <> show other)
          )
          ( [ Log.WriteLine PvSurplus (Real 1) o
            | o <-
                [ Log.WriteConfirmed,
                  Log.WriteDidNotStick (B.pack [0, 0, 0xbf, 0]),
                  Log.WriteUnconfirmed,
                  Log.WriteReadBackFailed "DeviceException ServerDeviceFailure",
                  Log.WriteRefused "NotFinite Infinity",
                  Log.WriteFailed "Unsent ConnectionClosed" Log.NothingSent,
                  Log.WriteFailed "Ended NoAnswer" Log.WentOut
                ]
            ]
              <> [Log.SkipLine PvSurplus w | w <- [minBound ..]]
              <> [Log.SteerLine (T.pack "t") o | o <- [Log.SteerAccepted, Log.SteerRefused "why"]]
              <> [Log.EndLine w | w <- [Log.EndSchedule, Log.EndStop, Log.EndSignal, Log.EndGaveWay "74 reads 3.0 kW, above 0", Log.EndError "user error (step)"]]
          )
      ),
      ( "the drive fixture has a line of every kind IDM.Navigator.Schedule.Log writes, and of no other",
        let written = [T.unpack k | Just (A.Object o) <- map parsed fixture, Just (A.String k) <- [KM.lookup (K.fromString "event") o]]
         in do
              mapM_ (\k -> that ("a line of the kind " <> show k <> ", which the log does not write") (k `elem` kinds)) written
              mapM_ (\k -> that ("no line of the kind " <> show k) (k `elem` written)) kinds
      )
    ]
  where
    parsed :: String -> Maybe A.Value
    parsed = A.decode . BL.pack
    isPrefixOf' p l = take (length p) l == p
