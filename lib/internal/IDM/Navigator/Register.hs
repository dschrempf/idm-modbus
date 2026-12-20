{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DeriveFunctor #-}
{-# LANGUAGE DeriveLift #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StandaloneDeriving #-}

-- |
-- Module      :  IDM.Navigator.Register
-- Description :  What a Navigator register is
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The vocabulary of the manufacturer's parameter list, as types. Every
-- distinction the manual draws in prose or in a footnote is a constructor here,
-- so that a caller cannot silently ignore it. So is what a source other than
-- the manual leaves unstated.
--
-- 'Value' and 'encode' share their names with aeson's, "Data.Aeson": import
-- one of the two qualified where both are in scope.
module IDM.Navigator.Register
  ( Datatype (..),
    registerWidth,
    Access (..),
    isReadable,
    Persistence (..),
    eepromCycles,
    Cost (..),
    costOf,
    SCost (..),
    Unit (..),
    unitSpellings,
    unitText,
    unitOfText,
    Scale (..),
    Source (..),
    Range (..),
    Presence (..),
    ParameterId (..),
    Register (..),
    registerRead,
    Reading (..),
    reading,
    DriveSignal (..),
    Value (..),
    asWritten,
    decode,
    Refusal (..),
    parseValue,
    encode,
    toWire,
    wire,
  )
where

import Data.Bits (shiftL, shiftR, toIntegralSized, (.&.), (.|.))
import qualified Data.ByteString as B
import Data.Int (Int16)
import Data.List (find)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Word (Word16, Word32)
import GHC.Float (castFloatToWord32, castWord32ToFloat, double2Float, float2Double)
import IDM.Modbus.TCP (Address, Quantity, ReadRequest (..), Registers (..), registerPair, singleRegister)
import Language.Haskell.TH.Syntax (Lift)
import Text.Read (readMaybe)

-- | Datatype as printed in the parameter list, or as far as a read measured it
-- where the list does not name the address.
--
-- The names are the manufacturer's.
data Datatype
  = -- | IEEE 754 single precision across two registers, low word first
    Float32
  | -- | one register, a byte by the manual's name, signed by the controller's
    -- reading
    UChar
  | -- | one register; signed as 'signedWord' says
    Word
  | -- | one register, 0 or 1
    Boolean
  | -- | two registers, low word first, unsigned. No row of 812663 revision 0
    -- has it; it is kept so that a later revision can be transcribed without
    -- changing this type.
    DWord
  | -- | one register of an encoding no source states. Read unsigned, with no
    -- sentinel claimed.
    OneRegister
  deriving (Show, Eq, Ord, Lift)

-- | How many 16-bit registers the datatype occupies.
registerWidth :: Datatype -> Quantity
registerWidth Float32 = registerPair
registerWidth DWord = registerPair
registerWidth UChar = singleRegister
registerWidth Word = singleRegister
registerWidth Boolean = singleRegister
registerWidth OneRegister = singleRegister

-- | Access right. Write-only registers exist and reading them is not an error
-- worth reporting to a user, it is a mistake in the caller.
data Access
  = ReadOnly
  | ReadWrite
  | WriteOnly
  | -- | a value the building management system may supply to the heat pump,
    -- and may read back. Printed @RW\/RO@, which chapter 4.1 does not define;
    -- whether the pump uses what is written depends on a menu setting.
    Supplied
  deriving (Show, Eq, Ord, Lift)

isReadable :: Access -> Bool
isReadable WriteOnly = False
isReadable _ = True

-- | Whether writing the register wears out the controller.
--
-- The manual marks these with a star and warns of at most 'eepromCycles'
-- write cycles before the EEPROM is destroyed. Keeping it in the type is the whole point:
-- an automation that nudges a setpoint every minute would exhaust a starred
-- register in about seven months.
data Persistence
  = Volatile
  | Eeprom
  | -- | a register the manual does not list, so no star says either way; a
    -- writer must assume the EEPROM
    UnknownPersistence
  deriving (Show, Eq, Ord, Lift)

-- | The write cycles the manual rates the EEPROM at.
eepromCycles :: Int
eepromCycles = 300000

-- | What a write costs, as a kind: a target of a write carries it in its
-- type, so that code writing an EEPROM register says so in its signature.
data Cost
  = Free
  | -- | one of the EEPROM's 'eepromCycles', where the value changes
    EepromCycle
  deriving (Show, Eq, Ord, Lift)

-- | The cost of writing a register of this persistence. Unknown is
-- 'EepromCycle' until measured.
costOf :: Persistence -> Cost
costOf Volatile = Free
costOf Eeprom = EepromCycle
costOf UnknownPersistence = EepromCycle

-- | The cost, as a value, for code that only learns it at run time.
data SCost (c :: Cost) where
  SFree :: SCost 'Free
  SEepromCycle :: SCost 'EepromCycle

deriving instance Show (SCost c)

-- | The unit the parameter list prints for a register, or @N2_GLTMON@ states.
data Unit
  = DegreeCelsius
  | Percent
  | RelativeHumidity
  | Kilowatt
  | KilowattHour
  | Hour
  | Bar
  | Liter
  | LiterPerHour
  | LiterPerMinute
  | Minute
  | -- | the electricity price at 1048
    EuroPerMegawattHour
  | -- | a unit string the transcription does not know yet
    UnknownUnit Text
  deriving (Show, Eq, Ord, Lift)

-- | Each unit but 'UnknownUnit', as the parameter list prints it.
unitSpellings :: [(Unit, Text)]
unitSpellings =
  [ (DegreeCelsius, "°C"),
    (Percent, "%"),
    (RelativeHumidity, "%rF"),
    (Kilowatt, "kW"),
    (KilowattHour, "kWh"),
    (Hour, "h"),
    (Bar, "bar"),
    (Liter, "l"),
    (LiterPerHour, "l/h"),
    (LiterPerMinute, "l/min"),
    (Minute, "min"),
    (EuroPerMegawattHour, "€/MWh")
  ]

-- | A unit as the parameter list prints it; a unit 'unitSpellings' misses
-- as Haskell shows it.
unitText :: Unit -> Text
unitText u = case u of
  UnknownUnit t -> t
  _ -> fromMaybe (T.pack (show u)) (lookup u unitSpellings)

-- | The unit the parameter list prints so, 'UnknownUnit' where
-- 'unitSpellings' has none.
unitOfText :: Text -> Unit
unitOfText t = maybe (UnknownUnit t) fst (find ((== t) . snd) unitSpellings)

-- | What a register's whole number is.
data Scale
  = -- | an amount, or a reading of the controller's own scale
    Magnitude
  | -- | a code of an enumeration, which 'IDM.Navigator.Table.enumLabel' names.
    -- The transcription gives it to a register with labels, but for a @BOOL@
    -- and a percentage, whose labels mark points of its scale.
    Enumeration
  deriving (Show, Eq, Ord, Lift)

-- | The bounds the parameter list prints for a register, or those measured,
-- within any it prints (@data\/navigator-10-measured-ranges.tsv@).
--
-- A read-only register carries them as much as a writable one, and 'decode'
-- reads by them: whether a @FLOAT@'s -1 is a value, a negative @UCHAR@ a
-- code, a @WORD@ signed.
data Range = Range
  { rangeMinimum :: Double,
    -- | Infinity where a measured range states no maximum, as 4122's
    rangeMaximum :: Double
  }
  deriving (Show, Eq, Lift)

-- | Whether the reference machine, the one the table was measured on,
-- answered for this address: the table's @observed@ column. It says nothing
-- of another installation, whose hardware answers for other addresses.
--
-- The parameter list describes every option the Navigator supports, including
-- zone modules, solar and cascade. An address for absent hardware answers with
-- 'IDM.Modbus.TCP.IllegalDataAddress'. Recording what was observed keeps the
-- documented table and one machine's reality separate, rather than pretending
-- the table is wrong.
data Presence
  = -- | the reference machine answered for it
    Present
  | -- | the reference machine answered it with a Modbus exception
    Absent
  | -- | not read on the reference machine
    Untested
  deriving (Show, Eq, Ord, Lift)

-- | The manufacturer's identifier of a parameter, the @FW030@ and @BV002@ of the
-- parameter list. The one place the register table and the web backend's
-- settings tree ('IDM.Navigator.Web.settingParameter') speak the same
-- vocabulary, so a join of the two compares these.
newtype ParameterId = ParameterId Text
  deriving (Show, Eq, Ord, Lift)

-- | Which document describes a register.
data Source
  = -- | the parameter list, document 812663, the Navigator 10's Modbus manual
    Manual
  | -- | the controller's own list of the addresses it serves, the web page
    -- @N2_GLTMON@. It states a name, a unit and an access right, and nothing
    -- else; the datatype is measured. See @doc\/verification\/2026-10-14-gltmon.md@.
    -- The parameter identifier is joined by hand, where moving a setting
    -- showed which register followed it; see
    -- @doc\/verification\/2026-10-15-flow-temperature.md@.
    GltMonitor
  deriving (Show, Eq, Ord, Lift)

-- | A row of the register table, "IDM.Navigator.Table": what the parameter
-- list, or @N2_GLTMON@, says of an address.
data Register = Register
  { -- | the first of the registers it occupies, as many as 'registerWidth'
    -- of its datatype
    registerAddress :: Address,
    registerDatatype :: Datatype,
    registerAccess :: Access,
    -- | whether a write costs an EEPROM cycle, the manual's star
    registerPersistence :: Persistence,
    -- | the German name as the source prints it, verbatim
    registerName :: Text,
    -- | identifier of the same parameter in the controller menu, e.g. @FW030@
    registerParameter :: Maybe ParameterId,
    -- | where the source prints one or one was measured
    registerRange :: Maybe Range,
    -- | the default the parameter list prints; its sign decides a read-only
    -- @WORD@'s
    registerDefault :: Maybe Double,
    registerUnit :: Maybe Unit,
    -- | whether its whole number is an amount or a code, which 'decode' and
    -- 'encode' read
    registerScale :: Scale,
    registerSource :: Source,
    registerPresence :: Presence
  }
  deriving (Show, Eq, Lift)

-- | The read of a register: every register its datatype occupies.
registerRead :: Register -> ReadRequest
registerRead reg = ReadRequest (registerAddress reg) (registerWidth (registerDatatype reg))

-- | A register that holds no value answers with a datatype-specific sentinel.
-- That is not a measurement, and this type refuses to let it be mistaken for
-- one.
--
-- The sentinels are not documented. They were determined by reading every
-- address of a machine whose configuration is known; see
-- @doc\/verification\/2026-09-19-scan.md@.
data Reading a
  = -- | the sentinel, where no value the register may hold equals it. It says
    -- that the register holds no value, not why: an unfitted sensor answers
    -- it, and so do the fitted B33 and B34 at 1050 and 1052.
    NoValue
  | -- | the sentinel, where a value the register may hold equals it: no value,
    -- or this one. An outdoor temperature passes through -1 °C, and no
    -- documented range tells it from an unfitted sensor.
    NoValueOr a
  | Measured a
  deriving (Show, Eq, Functor)

-- | Eliminator for 'Reading'.
reading :: b -> (a -> b) -> (a -> b) -> Reading a -> b
reading none noneOr just r = case r of
  NoValue -> none
  NoValueOr a -> noneOr a
  Measured a -> just a

-- | How hard a pump is being driven.
--
-- The controller's scale, printed on its own service page: @-1@ the pump is
-- not being driven, @0@ it runs at its minimum speed, @100@ at its maximum.
-- 'NotDriven' and @'Driven' 0@ are therefore different states, and neither is
-- the absence of a pump: a fitted pump that nothing is calling for and a pump
-- that was never installed both answer @-1@. See
-- @doc\/verification\/2026-09-20-display.md@. On this machine 1104, the
-- charge pump's status, answers @-1@ while the pump is driven too, and 1074
-- carries its signal; see @doc\/verification\/2026-10-16-charge-pump.md@.
data DriveSignal
  = NotDriven
  | -- | per cent of the pump's speed range
    Driven Int
  deriving (Show, Eq, Ord)

-- | What a register holds, as 'decode' reads it and 'encode' writes it. Each
-- constructor goes with a datatype and a 'Scale'; 'encode' refuses another
-- pairing as a 'Mismatch'.
data Value
  = -- | a @FLOAT@
    Real Double
  | -- | a whole number: a 'Magnitude' @UCHAR@ or @WORD@ but for a pump's
    -- control signal, a @DWORD@, a 'OneRegister'. 'asWritten', which reads no
    -- scale, gives it for every datatype but @FLOAT@.
    Count Int
  | -- | a code of an 'Enumeration' @UCHAR@ or @WORD@, which
    -- 'IDM.Navigator.Table.enumLabel' names
    Code Int
  | -- | a @BOOL@, from 0 or 1
    Flag Bool
  | -- | a @BOOL@'s number other than 0, 1 and the sentinels, which no source
    -- gives a meaning; 'encode' refuses it
    Undocumented Int
  | -- | a signed @WORD@ in percent, a pump's control signal
    DriveSignal DriveSignal
  deriving (Show, Eq)

-- | The number the machine sent, as the datatype alone describes it.
--
-- Two things about the wire format are easy to get wrong and are handled here.
-- A 32-bit float arrives low word first, against the usual Modbus habit. And a
-- @UCHAR@ occupies a whole register, which the controller reads as a signed
-- word: its own register page prints @fffe@ as -2. See
-- @doc\/verification\/2026-10-15-web-app.md@.
--
-- None of the conventions the manual leaves out are applied: a sentinel is
-- still a -1 here, and a temperature-carrying @WORD@ is still unsigned. This
-- is what a capture records, so that the evidence for a convention does not
-- rest on the convention.
asWritten :: Register -> B.ByteString -> Maybe Value
asWritten reg bytes = case registerDatatype reg of
  Float32 -> withWords 2 $ \ws -> case ws of
    [lo, hi] -> Just (Real (float2Double (castWord32ToFloat (wide lo hi))))
    _ -> Nothing
  DWord -> withWords 2 $ \ws -> case ws of
    [lo, hi] -> Just (Count (fromIntegral (wide lo hi)))
    _ -> Nothing
  UChar -> withWords 1 $ \ws -> case ws of
    [w] -> Just (Count (fromIntegral (fromIntegral w :: Int16)))
    _ -> Nothing
  Word -> withWords 1 $ \ws -> case ws of
    [w] -> Just (Count (fromIntegral w))
    _ -> Nothing
  Boolean -> withWords 1 $ \ws -> case ws of
    [w] -> Just (Count (fromIntegral w))
    _ -> Nothing
  OneRegister -> withWords 1 $ \ws -> case ws of
    [w] -> Just (Count (fromIntegral w))
    _ -> Nothing
  where
    wide lo hi = (fromIntegral hi `shiftL` 16) .|. fromIntegral lo :: Word32
    withWords n k
      | B.length bytes == 2 * n = k (toWords bytes)
      | otherwise = Nothing

-- | Read the bytes of a read the way the Navigator means them.
decode :: Register -> B.ByteString -> Maybe (Reading Value)
decode reg bytes = navigator reg <$> asWritten reg bytes

-- | The conventions the parameter list does not state: the sentinel a
-- register without a value answers with, the sign of a @WORD@, and the 0 or 1
-- of a @BOOL@, which leaves any other number 'Undocumented'.
navigator :: Register -> Value -> Reading Value
navigator reg v = case (registerDatatype reg, v) of
  -- No @FLOAT@ documents a negative minimum, and most document none at all,
  -- so only a range, printed or measured, can rule -1 out.
  (Float32, Real x)
    | x /= -1 -> Measured v
    | outOfRange x -> NoValue
    | otherwise -> NoValueOr v
  (DWord, Count n) -> sentinel (n == 0xFFFFFFFF) v
  -- -1 answers for an unfitted sensor, and -2 at 1714 and 1715, whose meaning
  -- is unknown. A range reaches below zero only where a code was measured
  -- there: 1005 holds -1 for "Aus".
  (UChar, Count n) -> sentinel (n < 0 && not (inRange (fromIntegral n))) (whole n)
  (Boolean, Count n) -> sentinel (n >= 254) $ case n of
    0 -> Flag False
    1 -> Flag True
    _ -> Undocumented n
  (Word, Count n)
    | signedWord reg -> Measured (meaning (n - if n > 0x7FFF then 65536 else 0))
    | otherwise -> sentinel (n == 0xFFFF) (whole n)
  -- 'OneRegister' claims no sentinel; 'asWritten' pairs each other datatype
  -- with one constructor, so nothing else arises
  _ -> Measured v
  where
    sentinel isSentinel w = if isSentinel then NoValue else Measured w
    whole n = case registerScale reg of
      Magnitude -> Count n
      Enumeration -> Code n
    outOfRange x =
      maybe False (\r -> x < rangeMinimum r || x > rangeMaximum r) (registerRange reg)
    inRange x =
      maybe False (\r -> rangeMinimum r <= x && x <= rangeMaximum r) (registerRange reg)
    -- A signed percentage is a pump's control signal, and -1 is a state of it.
    meaning n
      | registerUnit reg == Just Percent =
          DriveSignal (if n < 0 then NotDriven else Driven n)
      | otherwise = whole n

-- | Why 'encode' refused a value. Nothing is sent for it.
data Refusal
  = -- | a value of another kind than the datatype holds
    Mismatch Datatype Value
  | -- | outside the documented range, the value and a @FLOAT@'s bounds as
    -- the register would hold them
    OutOfRange Range Double
  | -- | a whole number the datatype cannot hold
    Unrepresentable Datatype Integer
  | -- | not a number, or infinite as a @FLOAT@: 1e39 is
    NotFinite Double
  | -- | a register nothing may write
    NotWritable Access
  deriving (Show, Eq)

-- | A value spelled as the register's datatype reads it: a number for a
-- @FLOAT@, a whole number for the integral datatypes, a code for an
-- enumeration, 0 or 1 for a @BOOL@. Whether the register takes it is
-- for 'encode' to say.
parseValue :: Register -> Text -> Maybe Value
parseValue reg t = case registerDatatype reg of
  Float32 -> Real <$> readMaybe s
  Boolean -> case s of
    "0" -> Just (Flag False)
    "1" -> Just (Flag True)
    _ -> Nothing
  _ -> case registerScale reg of
    Magnitude -> Count <$> whole
    Enumeration -> Code <$> whole
  where
    s = T.unpack t
    -- a number past 'Int' does not read, where reading it as one would wrap it
    whole = (readMaybe s :: Maybe Integer) >>= toIntegralSized

-- | The registers that write a value, as 'wire' sends them: the inverse of
-- 'asWritten', so a @FLOAT@ goes low word first and a @UCHAR@ or a signed
-- @WORD@ in two's complement. A @BOOL@ is written from a 'Flag', a pump's
-- control signal from a v'DriveSignal', and an 'Enumeration' from a 'Code'.
-- A -1 is an ordinary value here: what writing a sentinel means is not
-- documented. A read-only register, and a value outside the documented
-- range, are refused; 'toWire' encodes both.
encode :: Register -> Value -> Either Refusal Registers
encode reg v = case registerAccess reg of
  ReadOnly -> Left (NotWritable ReadOnly)
  _ -> do
    rs <- represent reg v
    rs <$ mapM_ inRange magnitude
  where
    inRange x = case registerRange reg of
      Just r | x < held (rangeMinimum r) || x > held (rangeMaximum r) -> Left (OutOfRange r x)
      _ -> Right ()
    -- a @FLOAT@ and its bounds as the register holds them, in single
    -- precision, so that a bound such as 0.7, which it rounds to below
    -- 0.7, is a value it takes
    held x = case registerDatatype reg of
      Float32 -> float2Double (double2Float x)
      _ -> x
    magnitude = case v of
      Real x -> Just (held x)
      Count n -> Just (fromIntegral n)
      Code n -> Just (fromIntegral n)
      DriveSignal NotDriven -> Just (-1)
      DriveSignal (Driven n) -> Just (fromIntegral n)
      Flag _ -> Nothing
      Undocumented _ -> Nothing

-- | The bytes in wire order a register holding the value answers with, as
-- 'encode' writes it but with no check of the access or the documented
-- range: what a fixture of a read needs, of a read-only register too.
toWire :: Register -> Value -> Either Refusal B.ByteString
toWire reg v = wire <$> represent reg v

-- | The registers of a value, whatever the register's access and range.
represent :: Register -> Value -> Either Refusal Registers
represent reg v = case (registerDatatype reg, v) of
  (Float32, Real x)
    | isNaN f || isInfinite f -> Left (NotFinite x)
    | otherwise -> do
        let w = castFloatToWord32 f
        Right (Two (fromIntegral w) (fromIntegral (w `shiftR` 16)))
    where
      -- -0.0, which a clamp such as @max 0@ makes, as 0.0, so that it
      -- matches a 0 the register holds
      f = double2Float (if x == 0 then 0 else x)
  (DWord, Count n) -> do
    w <- whole 0 0xFFFFFFFF n
    Right (Two (fromIntegral w) (fromIntegral (w `shiftR` 16)))
  (UChar, Count n) | registerScale reg == Magnitude -> word16 <$> whole (-32768) 32767 n
  (UChar, Code n) | registerScale reg == Enumeration -> word16 <$> whole (-32768) 32767 n
  (Word, Count n) | registerScale reg == Magnitude -> wordOf n
  (Word, Code n) | registerScale reg == Enumeration -> wordOf n
  (Word, DriveSignal d)
    | signedWord reg && registerUnit reg == Just Percent ->
        word16 <$> whole (-32768) 32767 (case d of NotDriven -> -1; Driven n -> n)
  (Boolean, Flag b) -> Right (word16 (if b then 1 else 0))
  (OneRegister, Count n) -> word16 <$> whole 0 65535 n
  (d, _) -> Left (Mismatch d v)
  where
    whole :: Integer -> Integer -> Int -> Either Refusal Integer
    whole lo hi n
      | i < lo || i > hi = Left (Unrepresentable (registerDatatype reg) i)
      | otherwise = Right i
      where
        i = toInteger n
    wordOf n
      | signedWord reg = word16 <$> whole (-32768) 32767 n
      | otherwise = word16 <$> whole 0 65535 n
    word16 :: Integer -> Registers
    word16 i = One (fromIntegral (i .&. 0xFFFF))

-- | Whether a @WORD@ is two's complement. The manual's own minimum and
-- default decide the sign, and with it which words are reachable. A
-- bivalence point is documented down to -40, so it is two's complement and
-- 65535 is a value it may legitimately hold, not a sentinel. A pump's control
-- signal is documented from 0 with a default of -1, which a read-only
-- register holds as a state of the machine, so it is two's complement too. A
-- default of a register the building management system supplies is what it
-- holds before anything is supplied: the -1 of the battery level at 86 is
-- absence. Every other @WORD@ is documented from 0 up, leaving 65535 out of
-- range and free to mean absence.
signedWord :: Register -> Bool
signedWord reg = negativeMinimum || (registerAccess reg == ReadOnly && negativeDefault)
  where
    negativeMinimum = maybe False ((< 0) . rangeMinimum) (registerRange reg)
    negativeDefault = maybe False (< 0) (registerDefault reg)

-- | Registers as bytes in wire order, as a read returns them.
wire :: Registers -> B.ByteString
wire rs = B.pack (concatMap bytes (case rs of One v -> [v]; Two v w -> [v, w]))
  where
    bytes w = [fromIntegral (w `shiftR` 8), fromIntegral (w .&. 0xFF)]

toWords :: B.ByteString -> [Word16]
toWords bs
  | B.length bs < 2 = []
  | otherwise =
      let hi = B.index bs 0
          lo = B.index bs 1
       in (fromIntegral hi `shiftL` 8 .|. fromIntegral lo) : toWords (B.drop 2 bs)
