{-# LANGUAGE GADTs #-}

-- |
-- Module      :  Register
-- Description :  Checks of the table, of decoding and encoding its registers, and of the targets
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Register (registerChecks) where

import Check (Check, expect, inCase, that)
import qualified Check
import qualified Data.ByteString as B
import Data.List (group, sort)
import qualified Data.Map.Strict as M
import Data.Maybe (isJust, listToMaybe)
import qualified Data.Text as T
import qualified Data.Text.IO as T
import GHC.Float (double2Float, float2Double)
import IDM.Modbus.TCP.Internal (Address (..), ReadRequest (..), Registers (..), registerPair, singleRegister)
import IDM.Navigator.Register
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import IDM.Navigator.Write (freeTarget, targetAt)
import Support (decodeRaw, register)

-- | The checks of the table, its registers and its targets.
registerChecks :: IO [Check]
registerChecks = (tableChecks <>) <$> targetsListed

-- | The checks of the table, of decoding and encoding its registers, and of
-- a target's cost.
tableChecks :: [Check]
tableChecks =
  [ ( "the controller's register page adds to the manual, and states only what it states",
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
    ( "a unit reads back from its spelling, and one the spellings miss is unknown",
      do
        mapM_ (\(u, t) -> inCase (show u) (expect (unitOfText (unitText u)) u >> expect (unitText u) t)) unitSpellings
        that "a spelling names two units" (all ((== 1) . length) (group (sort (map snd unitSpellings))))
        expect (unitOfText (T.pack "kV")) (UnknownUnit (T.pack "kV"))
        expect (unitText (UnknownUnit (T.pack "kV"))) (T.pack "kV")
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
    ( "a flag is 0 or 1, and another number short of the sentinels is no flag",
      do
        expect (decodeRaw 1710 (B.pack [0x00, 0x00])) (Just (Measured (Flag False)))
        expect (decodeRaw 1710 (B.pack [0x00, 0x01])) (Just (Measured (Flag True)))
        expect (decodeRaw 1710 (B.pack [0x00, 0x02])) (Just (Measured (Undocumented 2)))
        expect (decodeRaw 1710 (B.pack [0x00, 0xfd])) (Just (Measured (Undocumented 253)))
        expect (decodeRaw 1710 (B.pack [0x00, 0xfe])) (Just NoValue)
        expect (encode (register 1710) (Undocumented 2)) (Left (Mismatch Boolean (Undocumented 2)))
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
    ( "a register's read asks from its address for as many registers as its datatype occupies",
      do
        expect (registerRead (register 4122)) (ReadRequest (Address 4122) registerPair)
        expect (registerRead (register 1100)) (ReadRequest (Address 1100) singleRegister)
    ),
    ( "presence was recorded for every register",
      expect [registerAddress r | r <- Table.navigator10, registerPresence r == Untested] []
    ),
    ( "a read takes in the myiDM identifier where it covers either of its two registers",
      do
        that "a read of 500 misses it" (Table.readsMyIdm (Address 500) singleRegister)
        that "a read of 501 misses it" (Table.readsMyIdm (Address 501) singleRegister)
        that "a read of 499 and 500 misses it" (Table.readsMyIdm (Address 499) registerPair)
        that "a read of 498 and 499 takes it in" (not (Table.readsMyIdm (Address 498) registerPair))
        that "a read of 502 takes it in" (not (Table.readsMyIdm (Address 502) singleRegister))
    ),
    ( "a FLOAT is written low word first",
      expect (encode (register 74) (Real 3.0)) (Right (Two 0 0x4040))
    ),
    ( "a FLOAT's bounds are those the register holds, in single precision, at both ends",
      -- single precision rounds 0.7 down and 1.1 up; the values refused as
      -- the register would hold them
      let r = (register 74) {registerRange = Just (Range 0.7 1.1)}
       in do
            expect (encode r (Real 0.7)) (Right (Two 0x3333 0x3f33))
            expect (encode r (Real 1.1)) (Right (Two 0xcccd 0x3f8c))
            expect (encode r (Real 0.6999999)) (Left (OutOfRange (Range 0.7 1.1) 0.6999999284744263))
            expect (encode r (Real 1.1000001)) (Left (OutOfRange (Range 0.7 1.1) 1.1000001430511475))
    ),
    ( "-0.0 is written as 0.0",
      expect (encode (register 74) (Real (-0.0))) (Right (Two 0 0))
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
    ( "a target is found at its address, and by its cost",
      do
        mapM_
          ( \(SomeTarget t) -> inCase (show t) $ do
              expect ((\(SomeTarget s) -> show s) <$> targetAt (registerAddress (targetRegister t))) (Just (show t))
              expect (isJust (freeTarget t)) (sameCost (targetCost t) Free)
          )
          targets
        expect ((\(SomeTarget s) -> show s) <$> targetAt (Address 1000)) Nothing
    )
  ]

-- | The targets of @data\/navigator-10-targets.tsv@ are those of
-- "IDM.Navigator.Target", which @tools\/transcribe.py@ writes from it: a row
-- added without running the script fails here.
targetsListed :: IO [Check]
targetsListed = do
  rows <- tsv "data/navigator-10-targets.tsv"
  table <- tsv "data/navigator-10-registers.tsv"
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
      ),
      ( "each target of data/navigator-10-targets.tsv is of the datatype the table gives its register",
        case (rows, table) of
          (header : listed, tableHeader : registers) -> do
            a <- column header "address"
            d <- column header "datatype"
            ta <- column tableHeader "address"
            td <- column tableHeader "datatype"
            let typed = [(cellAt ta r, cellAt td r) | r <- registers]
            mapM_ (\r -> inCase (cellAt a r) (expect (Just (cellAt d r)) (lookup (cellAt a r) typed))) listed
          _ -> Left "a TSV is empty"
      )
    ]
  where
    tsv path = map (T.splitOn (T.pack "\t")) . T.lines <$> T.readFile path
    column header name =
      maybe (Left ("no column " <> name)) Right (lookup (T.pack name) (zip header [0 ..]))
    cellAt i r = maybe "" T.unpack (listToMaybe (drop i r))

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

gltmon :: [Register]
gltmon = filter ((== GltMonitor) . registerSource) Table.navigator10

decodeAt :: Int -> B.ByteString -> Maybe Double
decodeAt a bs = case decodeRaw a bs of
  Just (Measured (Real x)) -> Just x
  _ -> Nothing

-- | Within 0.01 of the value expected, as 'expect' takes its arguments.
approximately :: Maybe Double -> Double -> Check.Outcome
approximately actual expected = case actual of
  Just x | abs (x - expected) < 0.01 -> Right ()
  _ -> Left ("expected about " <> show expected <> "\n      got " <> show actual)

-- | The parameter list prints a footnote marker exactly like the tail of a
-- sensor designator, so a transcription that confuses the two leaves
-- @Außentemperatur (B32)@ as @Außentemperatur (B3@.
balanced :: T.Text -> Bool
balanced t = T.count (T.pack "(") t == T.count (T.pack ")") t

wellOrdered :: Register -> Bool
wellOrdered r = case registerRange r of
  Just (Range lo hi) -> lo <= hi
  Nothing -> True
