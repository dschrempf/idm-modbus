-- |
-- Module      :  IDM.Navigator.Cli
-- Description :  What the executables share in reading their arguments and warning
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Why arguments ask for no run, the period of a watch, and the warning a
-- session on other software than the table describes prints.
module IDM.Navigator.Cli
  ( Unparsed (..),
    periodArg,
    warn,
    warnWeb,
  )
where

import Data.Text (Text)
import qualified Data.Text as T
import qualified IDM.Navigator.Client as Modbus
import IDM.Navigator.Rounds (Period (..))
import IDM.Navigator.Software (Mismatch, mismatchText, modbusVersionText, webVersionText)
import IDM.Navigator.Table (navigator10Software)
import qualified IDM.Navigator.Web.Session as Web
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

-- | Why the arguments ask for no run.
data Unparsed
  = -- | they fit no form the usage names, which the executable prints then
    Usage
  | -- | an argument in its place that does not read, and why
    Invalid String
  deriving (Show, Eq)

-- | The time from one round to the next, in whole seconds.
periodArg :: String -> Either Unparsed Period
periodArg a = case readMaybe a :: Maybe Int of
  Just n | n > 0 -> Right (Period (fromIntegral n))
  _ -> Left (Invalid (a <> ": not a positive whole number of seconds"))

-- | On the terminal, both versions, where a Modbus session read another
-- software than the table describes.
warn :: Modbus.SessionView -> IO ()
warn = warnOf (T.pack . show) modbusVersionText . Modbus.viewWritable

-- | 'warn' for a web session.
warnWeb :: Web.SessionView -> IO ()
warnWeb = warnOf (T.pack . show) webVersionText . Web.viewWritable

warnOf :: (e -> Text) -> (v -> Text) -> Either (Mismatch e v) () -> IO ()
warnOf unread version =
  either
    (hPutStrLn stderr . ("warning: " <>) . T.unpack . mismatchText unread version navigator10Software)
    pure
