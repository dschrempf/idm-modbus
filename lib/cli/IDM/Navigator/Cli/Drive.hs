-- |
-- Module      :  IDM.Navigator.Cli.Drive
-- Description :  The arguments of idm-drive
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-drive@ as the run they ask for, or why they ask for
-- none, without IO, so that the test suite reaches them: scripts call it,
-- and send SIGTERM to the pid its first line names.
module IDM.Navigator.Cli.Drive
  ( Mode (..),
    driveArguments,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import qualified Data.Text as T
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Cli (Unparsed (..), orHelp)

-- | What @idm-drive@ is asked to do.
data Mode
  = -- | @--check SCHEDULE@: print the schedule's phases, connecting to
    -- nothing
    Check FilePath
  | -- | @--steer SOCKET PHASE...@: send the phases, each the keys of a phase
    -- as a schedule states them, to the drive listening at the socket
    Steer FilePath (NonEmpty Text)
  | -- | @[--control SOCKET] HOST SCHEDULE@: run the schedule, taking a change
    -- of phases on the socket where one is given
    Run (Maybe FilePath) Host FilePath
  deriving (Show, Eq)

-- | The mode the arguments ask for. A host does not begin with @-@, so that
-- a flag is never taken for one.
driveArguments :: [String] -> Either Unparsed Mode
driveArguments = orHelp $ \args -> case args of
  ["--check", path] -> Right (Check path)
  "--steer" : socket' : p : ps -> Right (Steer socket' (fmap T.pack (p :| ps)))
  ["--control", socket', host, path] | operand host -> Right (Run (Just socket') (Host host) path)
  [host, path] | operand host -> Right (Run Nothing (Host host) path)
  _ -> Left Usage
  where
    operand a = take 1 a /= "-"
