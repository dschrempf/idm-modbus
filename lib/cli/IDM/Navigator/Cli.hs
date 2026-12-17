-- |
-- Module      :  IDM.Navigator.Cli
-- Description :  What the executables share in reading their arguments and warning
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Why arguments ask for no run, the period of a watch, how a capture that
-- reads once goes on past a failure, and the warning a session on other
-- software than the table describes prints.
--
-- The sublibrary @cli@ reads the arguments of every executable, which
-- services and scripts call, so that a change to them fails a check, and
-- decides that @idm-write@ refuses an EEPROM target without @--eeprom@,
-- where the test suite reaches it.
module IDM.Navigator.Cli
  ( Unparsed (..),
    orHelp,
    periodArg,
    tenacityArgs,
    tenacityFlags,
    tenacityUsage,
    captureEnding,
    warn,
    warnWeb,
  )
where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import IDM.Navigator.Capture.Tenacity (Captured (..), Cause (..), Incomplete (..), Tenacity (..), Texts, causeText, defaultTenacity)
import qualified IDM.Navigator.Client as Modbus
import IDM.Navigator.Duration (nonNegativeSeconds, positiveSeconds, toDuration)
import IDM.Navigator.Rounds (Period (..))
import IDM.Navigator.Signals (interruptionExitCode)
import IDM.Navigator.Software (Mismatch, mismatchText, modbusVersionText, webVersionText)
import IDM.Navigator.Table (navigator10Software)
import qualified IDM.Navigator.Web.Session as Web
import System.Exit (ExitCode (..))
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

-- | Why the arguments ask for no run.
data Unparsed
  = -- | an argument asks for the usage, @--help@ or @-h@, which the executable
    -- prints on stdout then, and exits with success
    Help
  | -- | they fit no form the usage names, which the executable prints on
    -- stderr then, and fails
    Usage
  | -- | an argument in its place that does not read, and why
    Invalid String
  deriving (Show, Eq)

-- | 'Help' where an argument is @--help@ or @-h@, wherever it stands, and
-- otherwise what the parser given reads of the arguments.
orHelp :: ([String] -> Either Unparsed a) -> [String] -> Either Unparsed a
orHelp parse args
  | any (`elem` ["--help", "-h"]) args = Left Help
  | otherwise = parse args

-- | The time from one round to the next, in whole seconds.
periodArg :: String -> Either Unparsed Period
periodArg a = case readMaybe a >>= positiveSeconds of
  Just n -> Right (Period (toDuration n))
  Nothing -> Left (Invalid (a <> ": not a positive whole number of seconds"))

-- | The flags of how a capture that reads once goes on past a failure,
-- 'giveUpAfter' and 'pauseAfterFailure', each at most once, in either
-- order, before the other arguments: the tenacity they state, the default's
-- field where one is not given, 'Nothing' where neither is, and the
-- arguments after them.
tenacityArgs :: [String] -> Either Unparsed (Maybe Tenacity, [String])
tenacityArgs = go (Nothing, Nothing)
  where
    go given@(giveUp, pause) args = case args of
      (f : n : rest)
        | f == giveUpFlag, Nothing <- giveUp -> seconds f n >>= \d -> go (Just d, pause) rest
        | f == pauseFlag, Nothing <- pause -> seconds f n >>= \d -> go (giveUp, Just d) rest
      (f : _) | f `elem` tenacityFlags -> Left (Invalid (f <> ": given twice, or without SECONDS"))
      rest -> Right (stated given, rest)
    stated (Nothing, Nothing) = Nothing
    stated (giveUp, pause) =
      Just
        Tenacity
          { giveUpAfter = fromMaybe (giveUpAfter defaultTenacity) giveUp,
            pauseAfterFailure = fromMaybe (pauseAfterFailure defaultTenacity) pause
          }
    seconds f n = case readMaybe n >>= nonNegativeSeconds of
      Just k -> Right (toDuration k)
      Nothing -> Left (Invalid (f <> " " <> n <> ": not a whole number of seconds"))

giveUpFlag, pauseFlag :: String
giveUpFlag = "--give-up-after"
pauseFlag = "--pause-after-failure"

-- | The flags 'tenacityArgs' reads.
tenacityFlags :: [String]
tenacityFlags = [giveUpFlag, pauseFlag]

-- | The lines of a usage that say how a capture that reads once goes on
-- past a failure, and the flags of 'tenacityArgs'.
tenacityUsage :: [String]
tenacityUsage =
  [ "  TENACITY is " <> giveUpFlag <> " SECONDS, " <> pauseFlag <> " SECONDS, or both.",
    "  A capture that reads once goes on past a request that fails: one that",
    "  got no reply is recorded and not sent again, one that found no session",
    "  is asked again, and after either it waits "
      <> seconds (pauseAfterFailure defaultTenacity)
      <> " s, or as "
      <> pauseFlag,
    "  says. It gives up once nothing has replied for " <> seconds (giveUpAfter defaultTenacity) <> " s, or as",
    "  " <> giveUpFlag <> " says, and stops where its first request does not go",
    "  out, so that a host down from the start is not waited for, where the",
    "  controller refuses the PIN of the web interface, where a new session",
    "  runs other software, and on SIGINT, SIGTERM or SIGHUP. However it",
    "  ends, it prints what it read, counts on stderr the requests that got no",
    "  reply, and exits with 0 where it got to its end, else with 1, or 128",
    "  and the signal."
  ]
  where
    seconds d = show (round d :: Int)

-- | What a capture that reads once says on stderr once it is done, a line
-- each, given how a request and the channel's views and failures read, and
-- the status it exits with: 0 where it got to its end, also with requests
-- that got no reply, which it counts; the signal's where one stopped it; 1
-- where anything else did.
captureEnding :: (q -> String) -> Texts v o e -> Captured q v o e r -> ([String], ExitCode)
captureEnding requestText texts c = (counted <> stopped, code)
  where
    n = capturedUnreplied c
    counted = [show n <> (if n == 1 then " request" else " requests") <> " got no reply; the capture records each" | n > 0]
    (stopped, code) = case capturedIncomplete c of
      Nothing -> ([], ExitSuccess)
      Just i ->
        ( [ "the capture stopped at "
              <> maybe "no request" requestText (incompleteRequest i)
              <> ": "
              <> causeText texts (incompleteCause i)
              <> "; it holds what it read before"
          ],
          case incompleteCause i of
            Interrupted signal -> interruptionExitCode signal
            _ -> ExitFailure 1
        )

-- | On the terminal, both versions, where a Modbus session read another
-- software than the table describes.
warn :: Modbus.SessionView -> IO ()
warn = warnOf "write" (T.pack . show) modbusVersionText . Modbus.viewWritable

-- | 'warn' for a web session.
warnWeb :: Web.SessionView -> IO ()
warnWeb = warnOf "write or change the user level" (T.pack . show) webVersionText . Web.viewWritable

-- | The warning, given what the program refuses on other software.
warnOf :: String -> (e -> Text) -> (v -> Text) -> Either (Mismatch e v) () -> IO ()
warnOf refused unread version =
  either
    (\m -> hPutStrLn stderr ("warning: " <> T.unpack (mismatchText unread version navigator10Software m) <> "; so this program reads, but does not " <> refused <> " until its table describes the software the controller runs"))
    pure
