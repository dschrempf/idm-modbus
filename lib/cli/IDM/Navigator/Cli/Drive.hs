-- |
-- Module      :  IDM.Navigator.Cli.Drive
-- Description :  The arguments of idm-drive
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-drive@ as the run they ask for, or why they ask for
-- none, and its usage, without IO, so that the test suite reaches them: scripts call it,
-- and send SIGTERM to the pid its first line names.
module IDM.Navigator.Cli.Drive
  ( Mode (..),
    driveArguments,
    driveFlags,
    driveUsage,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import qualified Data.Text as T
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Cli (Unparsed (..), withFlags)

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
driveArguments = withFlags driveFlags $ \args -> case args of
  ["--check", path] -> Right (Check path)
  "--steer" : socket' : p : ps -> Right (Steer socket' (fmap T.pack (p :| ps)))
  ["--control", socket', host, path] | operand host -> Right (Run (Just socket') (Host host) path)
  [host, path] | operand host -> Right (Run Nothing (Host host) path)
  _ -> Left Usage
  where
    operand a = take 1 a /= "-"

-- | The flags 'driveArguments' takes, those 'driveUsage' names.
driveFlags :: [String]
driveFlags = ["--control", "--check", "--steer"]

-- | The usage, given the name the program is called by.
driveUsage :: String -> [String]
driveUsage name =
  [ "usage: " <> name <> " [--control SOCKET] HOST SCHEDULE",
    "       " <> name <> " --check SCHEDULE",
    "       " <> name <> " --steer SOCKET PHASE...",
    "",
    "  Runs the schedule, a TOML file such as those in schedules/, on",
    "  the controller at HOST: every round it reads the registers the",
    "  schedule watches and 1100, 4122, 74 and 4108, and writes what the",
    "  current phase says to 74, 88 and 4108. On every exit after a write,",
    "  the end of the schedule, the compressor's stop, SIGINT, SIGTERM,",
    "  SIGHUP or an error, it writes the schedule's final values, to 88,",
    "  4108 and 74 in this order. It gives way to a run already going:",
    "  where the first round that read 1100, 74 and 4108 shows the",
    "  compressor on, 74 above 0 or 4108 other than -1.0, it writes",
    "  nothing, the final values included, says so on stderr and exits 1.",
    "  It writes nothing, and steps no phase, unless the",
    "  controller runs the software the table describes,",
    "  data/navigator-10-software.tsv. On other software a warning on",
    "  stderr names both, and it reads on until a signal stops it.",
    "  It prints one JSONL stream: a line per read, as idm-dump --watch",
    "  prints it, and a line per event, with an \"event\" field. The",
    "  first event names the pid to send SIGTERM to. Every round reads",
    "  the alarm codes 1950 to 1958 first; after one that read 20101,",
    "  the display's notice that it has lost the central unit and",
    "  serves stale values, or one not read on a standing session, it",
    "  steps nothing and writes nothing, and says so in an",
    "  \"unstepped\" line.",
    "  --control listens on SOCKET, a path no file holds yet, which only",
    "  its owner may open, for a change of phases while the drive runs.",
    "  --steer sends one there: the PHASEs, each the keys of a phase as",
    "  a schedule states it, as one argument, such as",
    "  'surplus = 1.0, until = \"stop\"', replace the current phase and",
    "  every later one, from the next round, unless another change or",
    "  the drive's end comes first. A change whose phases would all end",
    "  in that round, as until = \"start\" after the start, is refused:",
    "  it would end the run. The finals stay the schedule's. It prints",
    "  the reply, and exits 1 where the drive refused the change; the",
    "  stream records it in a \"steer\" line.",
    "  --check reads the schedule and prints its phases, and connects",
    "  to nothing."
  ]
