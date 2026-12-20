-- |
-- Module      :  IDM.Navigator.Cli.Runtable
-- Description :  The arguments of idm-runtable
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-runtable@ as the table they ask for, or why they ask
-- for none, and its usage, without IO, so that the test suite reaches them.
module IDM.Navigator.Cli.Runtable
  ( Files (..),
    runtableArguments,
    runtableFlags,
    runtableUsage,
  )
where

import Data.List (isPrefixOf)
import Data.Time (TimeOfDay, defaultTimeLocale, parseTimeM)
import IDM.Navigator.Cli (Unparsed (..), withFlags)
import IDM.Navigator.Duration (positiveSeconds, wholeSeconds)
import IDM.Navigator.Runtable (Options (..), Rows (..), defaultMean)
import Text.Read (readMaybe)

-- | The captures the table is of.
data Files = Files
  { -- | a watch, or a drive file
    filesRun :: FilePath,
    -- | a webwatch
    filesWeb :: Maybe FilePath,
    -- | a @drivepv.py@ write log
    filesWrites :: Maybe FilePath
  }
  deriving (Show, Eq)

data Given = Given
  { givenRun :: Maybe FilePath,
    givenWeb :: Maybe FilePath,
    givenWrites :: Maybe FilePath,
    givenOptions :: Options
  }

-- | The captures and the table the arguments ask for: one positional
-- argument, the run, and the flags in any order, each as @--flag VALUE@ or
-- @--flag=VALUE@; a flag given twice takes the last.
runtableArguments :: [String] -> Either Unparsed (Files, Options)
runtableArguments = withFlags runtableFlags $ go (Given Nothing Nothing Nothing (Options defaultMean Nothing Nothing AllRows))
  where
    go given args = case args of
      [] -> case givenRun given of
        Just run -> Right (Files run (givenWeb given) (givenWrites given), givenOptions given)
        Nothing -> Left Usage
      (a : rest) | a == lastFlag -> go given {givenOptions = (givenOptions given) {optionRows = LastRow}} rest
      (a : rest)
        | Just (flag, value, rest') <- valued a rest -> flagged given flag value >>= (`go` rest')
        | "-" `isPrefixOf` a, a /= "-" -> Left Usage
        | Nothing <- givenRun given -> go given {givenRun = Just a} rest
        | otherwise -> Left (Invalid (a <> ": one capture of a run only; a webwatch goes after --web"))
    valued a rest = case break (== '=') a of
      (spelled, '=' : value) | Just flag <- flagNamed spelled -> Just (flag, value, rest)
      _ | Just flag <- flagNamed a -> case rest of
        value : rest' -> Just (flag, value, rest')
        [] -> Nothing
      _ -> Nothing
    flagged given flag value = case flag of
      Web -> Right given {givenWeb = Just value}
      Writes -> Right given {givenWrites = Just value}
      Mean -> case (readMaybe value :: Maybe Integer) >>= positiveSeconds of
        Just n -> Right given {givenOptions = (givenOptions given) {optionMean = n}}
        Nothing -> Left (Invalid (flagText flag <> " " <> value <> ": not a positive whole number of seconds"))
      From -> (\t -> given {givenOptions = (givenOptions given) {optionFrom = Just t}}) <$> clock flag value
      To -> (\t -> given {givenOptions = (givenOptions given) {optionTo = Just t}}) <$> clock flag value

-- | The flags 'runtableArguments' takes, those 'runtableUsage' names.
runtableFlags :: [String]
runtableFlags = lastFlag : map flagText [minBound .. maxBound]

lastFlag :: String
lastFlag = "--last"

-- | The usage, given the name the program is called by.
runtableUsage :: String -> [String]
runtableUsage name =
  [ "usage: " <> name <> " RUN [--web WEBWATCH] [--writes LOG] [--mean SECONDS]",
    "         [--from HH:MM:SS] [--to HH:MM:SS] [--last]",
    "",
    "  Lines up a run's captures by time, a row per round of RUN, a watch of",
    "  idm-dump or the drive file of idm-drive: every address it reads, the",
    "  mean of what 74 held over SECONDS (" <> show (wholeSeconds defaultMean) <> "), and, given a webwatch of",
    "  idm-web, the compressor's speed and motor power, the PV page's",
    "  forecast, the heat pump's mode and the bits of its info, and the user",
    "  level. LOG is the write log of drivepv.py, for a watch. --from and --to",
    "  keep the rows from and to a time of day, each the first the run",
    "  reaches; --last prints the newest row only."
  ]

-- | A flag that takes a value.
data Flag
  = -- | a webwatch
    Web
  | -- | a write log
    Writes
  | -- | the seconds the mean of 74 is over
    Mean
  | -- | the time of day the rows begin at
    From
  | -- | the time of day the rows end at
    To
  deriving (Show, Eq, Enum, Bounded)

-- | A flag as an argument spells it.
flagText :: Flag -> String
flagText flag = case flag of
  Web -> "--web"
  Writes -> "--writes"
  Mean -> "--mean"
  From -> "--from"
  To -> "--to"

-- | The flag an argument spells, where it spells one.
flagNamed :: String -> Maybe Flag
flagNamed a = lookup a [(flagText f, f) | f <- [minBound .. maxBound]]

-- | A time of day, @H:MM:SS@ or @HH:MM:SS@.
clock :: Flag -> String -> Either Unparsed TimeOfDay
clock flag value = maybe (Left (Invalid (flagText flag <> " " <> value <> ": not a time of day HH:MM:SS"))) Right (parseTimeM False defaultTimeLocale "%-H:%M:%S" value)
