-- |
-- Module      :  IDM.Navigator.Cli.Dump
-- Description :  The arguments of idm-dump
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-dump@ as the run they ask for, or why they ask for
-- none, and whether a run that reads once got its answers, without IO, so
-- that the test suite reaches them.
module IDM.Navigator.Cli.Dump
  ( Mode (..),
    Scope (..),
    dumpArguments,
    Miss (..),
    miss,
    Completeness (..),
    completeness,
  )
where

import Data.List (isPrefixOf)
import IDM.Modbus.TCP (Address (..), ExceptionCode (..), Failure (..), Host (..))
import IDM.Navigator.Cli (Unparsed (..), periodArg)
import IDM.Navigator.Client (ReadFailure (..))
import IDM.Navigator.Register (Register)
import IDM.Navigator.Rounds (Period)
import qualified IDM.Navigator.Table as Table
import Text.Read (readMaybe)

-- | What a run produces.
data Mode
  = -- | a line per register, for a person
    Report Scope
  | -- | the capture format of @captures\/navigator-10-scan-*.json@
    Capture
  | -- | the capture format of @captures\/navigator-10-watch-*.jsonl@: the
    -- same registers, round after round, until interrupted
    Watch Period [Register]
  | -- | the capture format of @captures\/navigator-10-widths-*.json@: how
    -- wide the registers at addresses the parameter list does not name are
    Widths [Address]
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

-- | The host and the run the arguments ask for.
dumpArguments :: [String] -> Either Unparsed (Host, Mode)
dumpArguments args = case args of
  [host] -> Right (Host host, Report Fitted)
  [host, "--all"] -> Right (Host host, Report Documented)
  [host, "--json"] -> Right (Host host, Capture)
  (host : "--watch" : period : addrs@(_ : _)) ->
    (,) (Host host) <$> (Watch <$> periodArg period <*> traverse registerArg addrs)
  (host : "--widths" : addrs@(_ : _)) ->
    (,) (Host host) . Widths <$> traverse addressArg addrs
  (host : addrs@(first : _))
    | not ("-" `isPrefixOf` first) -> (,) (Host host) . Report . Named <$> traverse registerArg addrs
  _ -> Left Usage

registerArg :: String -> Either Unparsed Register
registerArg a = case Table.readableAt <$> (readMaybe a :: Maybe Integer) of
  Just (Right r) -> Right r
  Just (Left Table.WriteOnlyRegister) -> Left (Invalid (a <> ": write-only"))
  _ -> Left (Invalid (a <> ": not an address in the parameter list"))

-- | Any address; the one after it is read too, so the last cannot be 65535.
addressArg :: String -> Either Unparsed Address
addressArg a = case readMaybe a :: Maybe Integer of
  Just n | n >= 0, n < 65535 -> Right (Address (fromInteger n))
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

-- | Whether a run that reads once, the table, a scan or a widths probe, has
-- what the machine says of every address it asked: a refusal says
-- something, a read that 'Failed' nothing. A run on a bare session reads
-- through to the end, and a read that ends its connection leaves every
-- later one failed, so a run with a failed read is partial.
data Completeness
  = Complete
  | -- | this many reads failed
    Incomplete Int
  deriving (Show, Eq)

completeness :: [ReadFailure] -> Completeness
completeness fs = case length (filter ((== Failed) . miss) fs) of
  0 -> Complete
  n -> Incomplete n
