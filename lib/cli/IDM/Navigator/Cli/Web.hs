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

import qualified Data.Text as T
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Cli (Unparsed (..), periodArg)
import IDM.Navigator.Rounds (Period)
import IDM.Navigator.Web (Query (..), SettingId (..))
import IDM.Navigator.Web.Clock (Force (..))
import Text.Read (readMaybe)

-- | What a run does.
data Mode
  = -- | the user level, the controller's clock, the notices standing
    Report
  | -- | settings, read for a person
    Show [SettingId]
  | -- | the capture format of @captures\/navigator-10-webwatch-*.jsonl@:
    -- a line per query of a round
    Watch Period [Query] Hold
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

-- | What a watch does about the user level.
data Hold
  = -- | nothing: it reads at whatever level the controller is at
    AsItIs
  | -- | it enters the installer level, renews it, and leaves it on every exit
    HoldInstaller
  deriving (Show, Eq)

-- | The host and the run the arguments ask for.
webArguments :: [String] -> Either Unparsed (Host, Mode)
webArguments args = case args of
  (h : rest) -> (,) (Host h) <$> modeArg rest
  [] -> Left Usage

modeArg :: [String] -> Either Unparsed Mode
modeArg args = case args of
  ["--status"] -> Right Report
  ("--show" : ids@(_ : _)) -> Show <$> traverse settingArg ids
  ("--watch" : period : rest) -> do
    p <- periodArg period
    (queries, hold) <- watchArgs rest
    pure (Watch p queries hold)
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

settingArg :: String -> Either Unparsed SettingId
settingArg a = case readMaybe a :: Maybe Int of
  -- the controller names a setting in its answer as it spells the id
  Just n | n >= 0 -> Right (SettingId (T.pack (show n)))
  _ -> Left (Invalid (a <> ": not a setting id"))
