-- |
-- Module      :  IDM.Navigator.Cli.Web
-- Description :  The arguments of idm-web
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The arguments of @idm-web@ as the run they ask for, or why they ask for
-- none, and its usage, without IO, so that the test suite reaches them. The
-- PIN is no argument: it comes from the environment, 'pinVariable'.
module IDM.Navigator.Cli.Web
  ( Mode (..),
    Hold (..),
    LeaveLock (..),
    webArguments,
    webFlags,
    webUsage,
    pinVariable,
    seconds,
    minutes,
  )
where

import Data.Bits (toIntegralSized)
import Data.List (intercalate, isPrefixOf)
import Data.Maybe (fromMaybe)
import qualified Data.Text as T
import Data.Time (NominalDiffTime)
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Capture.Tenacity (Tenacity, defaultTenacity)
import IDM.Navigator.Cli (Unparsed (..), periodArg, tenacityArgs, tenacityFlags, tenacityUsage, withFlags)
import IDM.Navigator.Duration (nonNegativeSeconds, positiveSeconds)
import IDM.Navigator.Rounds (Period)
import IDM.Navigator.Web.Clock (Force (..), clockBound, clockThreshold)
import IDM.Navigator.Web.Installer (Tries (..), holdPeriod, maxTries, renewAfter)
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
webArguments = withFlags webFlags $ \args -> case args of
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

-- | The flags 'webArguments' takes, those 'webUsage' names.
webFlags :: [String]
webFlags =
  [ "--status",
    "--show",
    "--notices",
    "--watch",
    "--reason",
    "--installer",
    "--walk",
    "--graphs",
    "--span",
    "--enter-installer",
    "--leave-installer",
    "--force",
    "--set-clock"
  ]
    <> tenacityFlags

-- | Where the PIN comes from, so that it stays out of the shell history and
-- the process list.
pinVariable :: String
pinVariable = "IDM_PIN"

-- | The usage, given the name the program is called by.
webUsage :: String -> [String]
webUsage name =
  [ "usage: " <> name <> " HOST --status",
    "       " <> name <> " HOST --show SETTING...",
    "       " <> name <> " HOST --notices",
    "       " <> name <> " HOST --watch SECONDS [--reason] [--installer] SETTING...",
    "       " <> name <> " HOST [TENACITY] --walk [--installer] [SETTING...]",
    "       " <> name <> " HOST [TENACITY] --graphs [--installer] [GRAPH...] --span FROM[:STEP[:TO]]...",
    "       " <> name <> " HOST --enter-installer | --leave-installer [--force]",
    "       " <> name <> " HOST --set-clock [--force]",
    "",
    "  " <> pinVariable <> " holds the PIN of the web interface.",
    "  --status prints the user level, the controller's clock, the",
    "  notices standing, and what the heat pump does and at whose",
    "  request, by the keys the web interface translates. --show reads",
    "  settings by the id the settings tree gives them, e.g. 4768 for the",
    "  sensor values, and says where the user level does not reach one. A",
    "  menu, or an id the settings tree lacks, gets no answer in time, which",
    "  it says; --walk reads a menu.",
    "  --notices prints the display's log of notices, its last 100, a line",
    "  per notice, newest first, each with the software and the time it was",
    "  asked; the controller shows it at installer level only.",
    "  --show and --notices read at whatever level the controller is at, and",
    "  what it refused once more at installer level: they enter it, trying",
    "  as --installer does, and leave it on exit where they entered it and no",
    "  other holder on this host holds it; an installer level standing they",
    "  read at, and neither renew nor leave. A change of level is a line, on",
    "  stderr for --show, among the notices for --notices.",
    "  --watch asks the given settings every SECONDS until interrupted,",
    "  and prints a line per request: the request, the local time it was",
    "  asked, and the responses, verbatim but for what names the machine.",
    "  --reason asks the system overview as well, first in every round;",
    "  its heatpump holds the mode and the request's reason.",
    "  --installer holds the installer level beside the rounds: it reads",
    "  the user level every " <> show (round holdPeriod :: Int) <> " s, whatever SECONDS, enters the level, renews",
    "  it " <> show (round (renewAfter / 60) :: Int) <> " minutes from each entry or renewal, and leaves it on every",
    "  exit where no other holder on this host holds it still; a line",
    "  records each change of level. A renewal sends the code again at",
    "  installer level, which never leaves the level. A level it finds open",
    "  it renews at once. It gives up after " <> show tries <> " tries in a row that did not take,",
    "  and reads on.",
    "  The holders on this host share a lock in $XDG_RUNTIME_DIR, which must",
    "  be set.",
    "  --walk asks every page of the web interface, every graph over the last",
    "  30 hours and the last eight days, and the settings tree, of which it",
    "  reads only the items that hold a value and opens no menu that acts on",
    "  the machine, and prints a JSON object: the software, an entry per",
    "  request with the responses, verbatim but for what names the machine,",
    "  and where the walk stopped, if it did. Given settings, it walks only",
    "  the settings tree below each, after the status, which names the user",
    "  level: each must be a menu the whole walk opens, which it finds as the",
    "  whole walk does, asking the menus above it; the capture names them.",
    "  --graphs asks the graphs given, or every graph the controller lists,",
    "  over each span, its seconds back from now as the controller takes them:",
    "  FROM, STEP 0 where not given, which lets the controller choose, and TO,",
    "  where given, where the span ends; it prints as --walk does. A graph",
    "  answers only its channels of the current level. --installer holds the",
    "  level as for --watch, its changes printed on stderr.",
    "  After the graphs, --walk and --graphs ask the log N2_LOG_HISTORY,",
    "  which dates the controller's last restart and answers at installer",
    "  level only, and warn where it did not answer.",
    "  --walk and --graphs are captures that read once."
  ]
    <> tenacityUsage
    <> [ "  --enter-installer sends the code of the controller's clock, from",
         "  customer level only; --leave-installer acknowledges the notice that",
         "  level raises, from installer level only, and refuses where a holder",
         "  on this host holds the lock, unless --force. The level holds, for",
         "  the display as well, until it is left or the controller ends it,",
         "  sixty minutes from the last entry or renewal.",
         "  --set-clock sets the controller's clock to the host's local time, at",
         "  customer or installer level, where it is surely more than " <> seconds clockThreshold <> " off and less",
         "  than " <> minutes clockBound <> "; --force writes it whatever the offset. Where the hour",
         "  turns too soon on either clock, it waits for the hour first, since",
         "  the code of the installer level is spelled from the controller's",
         "  clock. It prints the offset, the controller's clock less the host's,",
         "  before and after, and fails where the clock is still off after it.",
         "  Each session first reads the controller's software, which every",
         "  mode prints and every line of a watch records. Where it is not the",
         "  software the table describes, a read warns on stderr and the level",
         "  is left as it is."
       ]
  where
    Tries tries = maxTries

seconds :: NominalDiffTime -> String
seconds t = show (round t :: Int) <> " s"

minutes :: NominalDiffTime -> String
minutes t = show (round (t / 60) :: Int) <> " min"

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
