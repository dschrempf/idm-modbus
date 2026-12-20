-- |
-- Module      :  IDM.Navigator.Cli.Dump
-- Description :  The arguments of idm-dump
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-dump@ as the run they ask for, or why they ask for
-- none, and how the table counts a read that got no value, without IO, so
-- that the test suite reaches them.
module IDM.Navigator.Cli.Dump
  ( Mode (..),
    Scope (..),
    dumpArguments,
    Miss (..),
    miss,
  )
where

import Data.List (intercalate, isPrefixOf)
import Data.Maybe (fromMaybe)
import IDM.Modbus.TCP (Address (..), ExceptionCode (..), Failure (..), Host (..), addressOf)
import IDM.Navigator.Capture.Tenacity (Tenacity, defaultTenacity)
import IDM.Navigator.Cli (Unparsed (..), orHelp, periodArg, tenacityArgs, tenacityFlags)
import IDM.Navigator.Client (ReadFailure (..))
import IDM.Navigator.Register (Register)
import IDM.Navigator.Rounds (Period)
import qualified IDM.Navigator.Table as Table
import Text.Read (readMaybe)

-- | What a run produces.
data Mode
  = -- | a line per register, for a person
    Report Scope Tenacity
  | -- | the capture format of @captures\/navigator-10-scan-*.json@
    Capture Tenacity
  | -- | the capture format of @captures\/navigator-10-watch-*.jsonl@: the
    -- same registers, round after round, until interrupted
    Watch Period [Register]
  | -- | the capture format of @captures\/navigator-10-widths-*.json@: how
    -- wide the registers at addresses the parameter list does not name are
    Widths [Address] Tenacity
  deriving (Show, Eq)

-- | Which registers to ask.
data Scope
  = -- | those the reference machine answered for
    Fitted
  | -- | every readable address in the parameter list
    Documented
  | -- | these, in this order
    Named [Register]
  deriving (Show, Eq)

-- | The host and the run the arguments ask for. The flags of
-- 'tenacityArgs' come right after the host, for every run but a watch.
dumpArguments :: [String] -> Either Unparsed (Host, Mode)
dumpArguments = orHelp $ \args -> case args of
  (host : rest) -> do
    (tenacity, rest') <- tenacityArgs rest
    mode <- modeArg (fromMaybe defaultTenacity tenacity) rest'
    case (tenacity, mode) of
      (Just _, Watch {}) -> Left (Invalid (intercalate " and " tenacityFlags <> ": not for --watch"))
      _ -> pure (Host host, mode)
  [] -> Left Usage

modeArg :: Tenacity -> [String] -> Either Unparsed Mode
modeArg tenacity args = case args of
  [] -> Right (Report Fitted tenacity)
  ["--all"] -> Right (Report Documented tenacity)
  ["--json"] -> Right (Capture tenacity)
  ("--watch" : period : addrs@(_ : _)) -> Watch <$> periodArg period <*> traverse registerArg addrs
  ("--widths" : addrs@(_ : _)) -> (`Widths` tenacity) <$> traverse addressArg addrs
  addrs@(first : _)
    | not ("-" `isPrefixOf` first) -> (\rs -> Report (Named rs) tenacity) <$> traverse registerArg addrs
  _ -> Left Usage

registerArg :: String -> Either Unparsed Register
registerArg a = case Table.readableAt <$> (readMaybe a :: Maybe Integer) of
  Just (Right r) -> Right r
  Just (Left Table.WriteOnlyRegister) -> Left (Invalid (a <> ": write-only"))
  _ -> Left (Invalid (a <> ": not an address in the parameter list"))

-- | Any address; the one after it is read too, so the last cannot be 65535.
addressArg :: String -> Either Unparsed Address
addressArg a = case readMaybe a of
  Just n | Just addr <- addressOf n, Just _ <- addressOf (n + 1) -> Right addr
  _ -> Left (Invalid (a <> ": not an address below 65535"))

-- | Why a read got no answer, as the summary of the table counts it.
data Miss
  = -- | 'IllegalDataAddress', as an address of hardware not fitted answers
    AbsentAddress
  | -- | the controller answered with another exception
    Refused
  | -- | no answer, or one that does not read as the register: what a
    -- capture records as the status @error@, which says nothing about the
    -- address
    Failed
  deriving (Show, Eq)

miss :: ReadFailure -> Miss
miss f = case f of
  ReadFailed (DeviceException IllegalDataAddress) -> AbsentAddress
  ReadFailed (DeviceException _) -> Refused
  _ -> Failed
