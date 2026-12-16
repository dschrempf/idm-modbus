-- |
-- Module      :  IDM.Navigator.Cli.Runtable
-- Description :  The arguments of idm-runtable
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-runtable@ as the table they ask for, or why they ask
-- for none, without IO, so that the test suite reaches them.
module IDM.Navigator.Cli.Runtable
  ( Files (..),
    runtableArguments,
  )
where

import Data.Bits (toIntegralSized)
import Data.List (isPrefixOf)
import Data.Time (TimeOfDay, defaultTimeLocale, parseTimeM)
import IDM.Navigator.Cli (Unparsed (..))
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
runtableArguments = go (Given Nothing Nothing Nothing (Options defaultMean Nothing Nothing AllRows))
  where
    go given args = case args of
      [] -> case givenRun given of
        Just run -> Right (Files run (givenWeb given) (givenWrites given), givenOptions given)
        Nothing -> Left Usage
      ("--last" : rest) -> go given {givenOptions = (givenOptions given) {optionRows = LastRow}} rest
      (a : rest)
        | Just (flag, value, rest') <- valued a rest -> flagged given flag value >>= (`go` rest')
        | "-" `isPrefixOf` a, a /= "-" -> Left Usage
        | Nothing <- givenRun given -> go given {givenRun = Just a} rest
        | otherwise -> Left (Invalid (a <> ": one capture of a run only; a webwatch goes after --web"))
    valued a rest = case break (== '=') a of
      (flag, '=' : value) | flag `elem` flags -> Just (flag, value, rest)
      _ | a `elem` flags -> case rest of
        value : rest' -> Just (a, value, rest')
        [] -> Nothing
      _ -> Nothing
    flags = ["--web", "--writes", "--mean", "--from", "--to"]
    flagged given flag value = case flag of
      "--web" -> Right given {givenWeb = Just value}
      "--writes" -> Right given {givenWrites = Just value}
      "--mean" -> case (readMaybe value :: Maybe Integer) >>= toIntegralSized of
        Just n | n > 0 -> Right given {givenOptions = (givenOptions given) {optionMean = n}}
        _ -> Left (Invalid ("--mean " <> value <> ": not a positive whole number of seconds"))
      "--from" -> (\t -> given {givenOptions = (givenOptions given) {optionFrom = Just t}}) <$> clock flag value
      _ -> (\t -> given {givenOptions = (givenOptions given) {optionTo = Just t}}) <$> clock flag value

-- | A time of day, @H:MM:SS@ or @HH:MM:SS@.
clock :: String -> String -> Either Unparsed TimeOfDay
clock flag value = maybe (Left (Invalid (flag <> " " <> value <> ": not a time of day HH:MM:SS"))) Right (parseTimeM False defaultTimeLocale "%-H:%M:%S" value)
