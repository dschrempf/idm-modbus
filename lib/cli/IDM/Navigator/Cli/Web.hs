-- |
-- Module      :  IDM.Navigator.Cli.Web
-- Description :  The arguments of idm-web
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-web@ as the run they ask for, or why they ask for
-- none, without IO, so that the test suite reaches them. The PIN is no
-- argument: it comes from the environment.
module IDM.Navigator.Cli.Web
  ( Mode (..),
    Hold (..),
    LeaveLock (..),
    webArguments,
  )
where

import Data.Bits (toIntegralSized)
import Data.List (intercalate, isPrefixOf)
import Data.Maybe (fromMaybe)
import qualified Data.Text as T
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Capture.Tenacity (Tenacity, defaultTenacity)
import IDM.Navigator.Cli (Unparsed (..), orHelp, periodArg, tenacityArgs, tenacityFlags)
import IDM.Navigator.Duration (nonNegativeSeconds, positiveSeconds)
import IDM.Navigator.Rounds (Period)
import IDM.Navigator.Web.Clock (Force (..))
import IDM.Navigator.Web.Query (GraphId (..), Query (..), SettingId (..), Span (..))
import Text.Read (readMaybe)

-- | What a run does.
data Mode
  = -- | the user level, the controller's clock, the notices standing
    Report
  | -- | settings, read for a person, at installer level where the level
    -- refuses one
    Show [SettingId]
  | -- | the capture format of @captures\/navigator-10-notices-*.jsonl@: a
    -- line per notice of the display's log, which the installer level
    -- shows only
    Notices
  | -- | the capture format of @captures\/navigator-10-webwatch-*.jsonl@:
    -- a line per query of a round
    Watch Period [Query] Hold
  | -- | the capture format of @captures\/navigator-10-webapi-*.json@: the
    -- settings below the menus given, or where none is, every page, the
    -- graphs and the settings tree
    Walk Hold Tenacity [SettingId]
  | -- | the webapi format of @captures\/navigator-10-webgraph-*.json@: the
    -- graphs given, every graph where none is, over each span
    Graphs [GraphId] [Span] Hold Tenacity
  | Enter
  | Leave LeaveLock
  | -- | the controller's clock to the host's
    SetClock Force
  deriving (Show, Eq)

-- | Whether a leave by hand heeds the lock of the holders of the installer
-- level on the host.
data LeaveLock
  = -- | it leaves only where no holder holds the lock
    Heeded
  | -- | it leaves whoever holds it
    Overridden
  deriving (Show, Eq)

-- | What a watch, a walk or a read of the graphs does about the user level.
data Hold
  = -- | nothing: it reads at whatever level the controller is at
    AsItIs
  | -- | it enters the installer level, renews it, and leaves it on every
    -- exit where it is the last holder on the host
    HoldInstaller
  deriving (Show, Eq)

-- | The host and the run the arguments ask for. The flags of
-- 'tenacityArgs' come right after the host, for a walk and a read of the
-- graphs only.
webArguments :: [String] -> Either Unparsed (Host, Mode)
webArguments = orHelp $ \args -> case args of
  (h : rest) -> do
    (tenacity, rest') <- tenacityArgs rest
    mode <- modeArg (fromMaybe defaultTenacity tenacity) rest'
    case (tenacity, mode) of
      (Just _, Walk {}) -> pure ()
      (Just _, Graphs {}) -> pure ()
      (Just _, _) -> Left (Invalid (intercalate " and " tenacityFlags <> ": for --walk and --graphs only"))
      (Nothing, _) -> pure ()
    pure (Host h, mode)
  [] -> Left Usage

modeArg :: Tenacity -> [String] -> Either Unparsed Mode
modeArg tenacity args = case args of
  ["--status"] -> Right Report
  ("--show" : ids@(_ : _)) -> Show <$> traverse settingArg ids
  ["--notices"] -> Right Notices
  ("--watch" : period : rest) -> do
    p <- periodArg period
    (queries, hold) <- watchArgs rest
    pure (Watch p queries hold)
  ("--walk" : "--installer" : ids) -> Walk HoldInstaller tenacity <$> walkArgs ids
  ("--walk" : ids) -> Walk AsItIs tenacity <$> walkArgs ids
  ("--graphs" : rest) -> ($ tenacity) <$> graphsArgs rest
  ["--enter-installer"] -> Right Enter
  ["--leave-installer"] -> Right (Leave Heeded)
  ["--leave-installer", "--force"] -> Right (Leave Overridden)
  ["--set-clock"] -> Right (SetClock Judged)
  ["--set-clock", "--force"] -> Right (SetClock Forced)
  _ -> Left Usage

-- | The reason is asked first in a round, and makes the settings optional.
watchArgs :: [String] -> Either Unparsed ([Query], Hold)
watchArgs = flags [] AsItIs
  where
    -- the flags come in either order, each at most once
    flags reason hold args = case args of
      ("--reason" : rest) | null reason -> flags [SystemOverview] hold rest
      ("--installer" : rest) | AsItIs <- hold -> flags reason HoldInstaller rest
      (f : _) | f `elem` watchFlags -> Left (Invalid (f <> ": given twice"))
      ids
        | null ids && null reason -> Left Usage
        | f : _ <- filter (`elem` watchFlags) ids -> Left (Invalid (f <> ": a flag goes before the settings"))
        | otherwise -> (\qs -> (reason <> qs, hold)) <$> traverse (fmap SettingDetail . settingArg) ids
    watchFlags = ["--reason", "--installer"]

-- | The menus a walk walks below, none for the whole walk.
walkArgs :: [String] -> Either Unparsed [SettingId]
walkArgs ids
  | "--installer" `elem` ids = Left (Invalid "--installer: a flag goes before the settings")
  | any ("-" `isPrefixOf`) ids = Left Usage
  | otherwise = traverse settingArg ids

-- | @[--installer] [ID...] --span SPAN...@, a span at least.
graphsArgs :: [String] -> Either Unparsed (Tenacity -> Mode)
graphsArgs args = case args of
  ("--installer" : rest) -> chosen HoldInstaller rest
  _ -> chosen AsItIs args
  where
    chosen hold rest = case break (== "--span") rest of
      (_, []) -> Left Usage
      (_, [_]) -> Left Usage
      (ids, _ : spans) -> Graphs <$> traverse graphArg ids <*> traverse spanArg spans <*> pure hold

graphArg :: String -> Either Unparsed GraphId
graphArg a = case whole a of
  Just n | n >= 0 -> Right (GraphId n)
  _ -> Left (Invalid (a <> ": not a graph id"))

-- | @FROM[:STEP[:TO]]@, in seconds back from now, as the controller takes
-- them: a step of 0 where none is given, and the span ending now where no
-- @TO@ is.
spanArg :: String -> Either Unparsed Span
spanArg a = case map whole (splitOn ':' a) of
  [Just from] -> valid from 0 Nothing
  [Just from, Just step] -> valid from step Nothing
  [Just from, Just step, Just to] -> valid from step (Just to)
  _ -> invalid "not FROM[:STEP[:TO]] in seconds"
  where
    valid :: Int -> Int -> Maybe Int -> Either Unparsed Span
    valid from step to = case (positiveSeconds (toInteger from), nonNegativeSeconds (toInteger step), traverse (nonNegativeSeconds . toInteger) to) of
      (Nothing, _, _) -> invalid "FROM is not positive"
      (_, Nothing, _) -> invalid "STEP is negative"
      (Just from', Just step', Just to')
        | maybe True (< from) to -> Right (Span from' step' to')
      _ -> invalid "TO is not from 0 to less than FROM"
    invalid why = Left (Invalid (a <> ": " <> why))
    splitOn c s = case break (== c) s of
      (x, []) -> [x]
      (x, _ : more) -> x : splitOn c more

-- | A whole number 'Int' holds; one past it does not read, where reading
-- it as an 'Int' would wrap it.
whole :: String -> Maybe Int
whole a = (readMaybe a :: Maybe Integer) >>= toIntegralSized

settingArg :: String -> Either Unparsed SettingId
settingArg a = case readMaybe a :: Maybe Integer of
  -- the controller names a setting in its answer as it spells the id
  Just n | n >= 0 -> Right (SettingId (T.pack (show n)))
  _ -> Left (Invalid (a <> ": not a setting id"))
