-- |
-- Module      :  IDM.Navigator.Schedule.Parse
-- Description :  A schedule from its TOML file
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The parser refuses rather than ignores, as the table's does: a key the
-- format does not name, a phase with two ends or two values for 74, a bound
-- beside a constant, @min@ above @max@, @every@ below @round@, a phase after
-- @until = "stop"@, a number that is not finite, and a value outside its
-- register's 'Range', in a phase and in the finals alike, a value of 4108
-- between -1.0, no limit, and 'limitFloor' among them.
--
-- @toml-parser@ 2.0 reports a key that no matcher took as a warning in
-- a successful result, @Success [\"2:1: unexpected key: b in \<top-level\>\"] x@,
-- for a nested table too (@in phase[0]@), so a document fails on any
-- warning. A key given twice in one table is an error of TOML itself, and
-- fails before any matcher runs.
--
-- 'parseSteer' reads the phases a person gives a running schedule
-- ("IDM.Navigator.Schedule.Step.steer") by the same rules.
module IDM.Navigator.Schedule.Parse
  ( parseSchedule,
    parseSteer,
  )
where

import Control.Monad (when)
import Data.Foldable (for_)
import Data.List (intercalate)
import qualified Data.List.NonEmpty as NE
import Data.Maybe (catMaybes, fromMaybe, isJust, mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Duration (PositiveSeconds, positiveSeconds, wholeSeconds)
import IDM.Navigator.Register (Range (..), Register (..))
import IDM.Navigator.Schedule
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target (Target (..), targetRegister)
import Toml (Position (..), Result (..), Value' (Table'), parse, prettyMatchMessage, valueAnn)
import Toml.Schema (FromValue (..), Matcher, ParseTable, failAt, listOf, optKeyOf, parseTableFromValue, reqKeyOf, runMatcher)

-- | The schedule a file states, or every message of why it states none.
parseSchedule :: Text -> Either [String] Schedule
parseSchedule = document schedule

-- | The phases a document of the key @phase@ alone states, as a schedule
-- of this round would state them, or every message of why it states none.
parseSteer :: PositiveSeconds -> Text -> Either [String] Phases
parseSteer r = document (reqKeyOf (T.pack "phase") (phases r))

-- | What a document states by these keys, failing on a warning too.
document :: ParseTable Position a -> Text -> Either [String] a
document keys src = case parse src of
  Left e -> Left [e]
  Right t -> case runMatcher (parseTableFromValue keys (Table' (Position 0 1 1) t)) of
    Success [] x -> Right x
    Success warnings _ -> Left (map prettyMatchMessage warnings)
    Failure errors -> Left (map prettyMatchMessage errors)

schedule :: ParseTable l Schedule
schedule = do
  r <- reqKeyOf (T.pack "round") seconds
  w <- fromMaybe [] <$> optKeyOf (T.pack "watch") (listOf (const watched))
  f <- reqKeyOf (T.pack "final") (parseTableFromValue finals)
  ps <- reqKeyOf (T.pack "phase") (phases r)
  pure (Schedule r w f ps)

-- | A readable address of the parameter list.
watched :: Value' l -> Matcher l Register
watched v = do
  n <- fromValue v
  case Table.readableAt n of
    Right reg -> pure reg
    Left Table.Unlisted -> failAt (valueAnn v) (show n <> ": not an address in the parameter list")
    Left Table.WriteOnlyRegister -> failAt (valueAnn v) (show n <> ": write-only")

finals :: ParseTable l Finals
finals =
  Finals
    <$> reqKeyOf (T.pack "surplus") to74
    <*> reqKeyOf (T.pack "target") to88
    <*> reqKeyOf (T.pack "limit") to4108

phases :: PositiveSeconds -> Value' l -> Matcher l Phases
phases r v = do
  ps <- listOf (const (parseTableFromValue (phase r))) v
  case NE.nonEmpty ps of
    Nothing -> failAt (valueAnn v) "no phase"
    Just ne -> do
      before <- traverse earlier (zip [0 :: Int ..] (NE.init ne))
      pure (Phases before (NE.last ne))
  where
    earlier (i, p) = flip traverse p $ \e -> case e of
      Ends end -> pure end
      AtStop -> failAt (valueAnn v) ("phase " <> show i <> ": until = " <> foldMap show (untilText AtStop) <> " ends the run, so no phase may follow it")

phase :: PositiveSeconds -> ParseTable l (Phase LastEnd)
phase r = do
  constant <- opt "surplus" to74
  pv <- opt "pv" to74
  lo <- opt "min" to74
  hi <- opt "max" to74
  every <- opt "every" seconds
  target <- opt "target" to88
  limit <- opt "limit" to4108
  untilEnd <- opt "until" startOrStop
  afterStart <- opt "after-start" seconds
  for' <- opt "for" seconds
  surplus <- case (constant, pv) of
    (Just x, Nothing)
      | isJust lo || isJust hi -> fail "min and max bound the export of pv, not a constant surplus"
      | otherwise -> pure (Constant x)
    (Nothing, Just x) -> maybe (fail "min is above max") (pure . Export x) (bounds lo hi)
    (Nothing, Nothing) -> fail "a phase needs surplus or pv"
    (Just _, Just _) -> fail "a phase takes one of surplus and pv"
  end <- case catMaybes [untilEnd, Ends . AfterStart <$> afterStart, Ends . For <$> for'] of
    [e] -> pure e
    [] -> fail "a phase needs one end: until, after-start or for"
    _ -> fail "a phase takes one end of until, after-start and for"
  for_ every $ \e ->
    when (e < r) $ fail ("every = " <> show (wholeSeconds e) <> " is below round = " <> show (wholeSeconds r))
  pure (Phase surplus every target limit end)
  where
    opt = optKeyOf . T.pack

startOrStop :: Value' l -> Matcher l LastEnd
startOrStop v = do
  s <- T.unpack <$> fromValue v
  maybe (failAt (valueAnn v) ("until is " <> intercalate " or " (map show (mapMaybe untilText untilEnds)) <> ", not " <> show s)) pure (untilOf s)

-- | A positive whole number.
seconds :: Value' l -> Matcher l PositiveSeconds
seconds v = do
  n <- integer v
  maybe (failAt (valueAnn v) (show n <> " is not a positive whole number of seconds")) pure (positiveSeconds n)

integer :: Value' l -> Matcher l Integer
integer = fromValue

-- | A value of 74, and of 88, in the register's range.
to74, to88 :: Value' l -> Matcher l Double
to74 = within PvSurplus surplusRange
to88 = within PvTarget targetRange

-- | A value of 4108, as 'isLimit' takes it.
to4108 :: Value' l -> Matcher l Double
to4108 v = do
  x <- finite v
  if isLimit x
    then pure x
    else failAt (valueAnn v) (show x <> " is neither " <> show noLimit <> ", no limit, nor " <> kW limitRange <> mayWrite HeatPumpPowerLimit <> "; a limit below " <> show limitFloor <> " ends a run")

-- | A number in the range of the target, both ends included.
within :: Target c -> Range -> Value' l -> Matcher l Double
within t range@(Range lo hi) v = do
  x <- finite v
  if x >= lo && x <= hi
    then pure x
    else failAt (valueAnn v) (show x <> " is outside " <> kW range <> mayWrite t)

-- | A range, and the target it is of, as a refusal names them.
kW :: Range -> String
kW (Range lo hi) = show lo <> " to " <> show hi <> " kW"

mayWrite :: Target c -> String
mayWrite t = ", what a schedule may write to " <> show address
  where
    Address address = registerAddress (targetRegister t)

-- | A finite number; TOML has @inf@ and @nan@.
finite :: Value' l -> Matcher l Double
finite v = do
  x <- fromValue v
  if isNaN x || isInfinite x
    then failAt (valueAnn v) (show x <> " is not a finite number")
    else pure x
