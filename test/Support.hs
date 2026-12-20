-- |
-- Module      :  Support
-- Description :  Values the checks of several layers share
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Support
  ( register,
    decodeRaw,
    boundsOf,
    seconds,
    spanOf,
    json,
    zoned,
    rendered,
    surplusOf,
    targetOf,
    limitOf,
    versionEnded,
    refusedConnect,
    fakeWaitClocks,
    tableView,
    writableWhere,
    Signalled (..),
  )
where

import Control.Exception (Exception)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime, ZonedTime, defaultTimeLocale, parseTimeOrError)
import IDM.Modbus.TCP.Internal (Address (..), Ending (..))
import IDM.Navigator.Client (OpenFailure (..), SessionView, SessionViewOn (..))
import IDM.Navigator.Drive (Command (..))
import IDM.Navigator.Duration (Clocks (..), Instant (..), PositiveSeconds, addInstant, nonNegativeSeconds, positiveSeconds)
import IDM.Navigator.Register
import IDM.Navigator.Schedule (Bounds, bounds)
import IDM.Navigator.Software (ModbusVersion (..), Patch (..), Software (..), Writability (..))
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import IDM.Navigator.Web (Span (..))
import System.IO.Error (doesNotExistErrorType, ioeSetErrorString, mkIOError)

-- | The register of the table at the address given.
register :: Int -> Register
register a = case filter ((== Address (fromIntegral a)) . registerAddress) Table.navigator10 of
  (r : _) -> r
  [] -> error ("no register " <> show a)

-- | The bytes given, decoded as the register at the address given.
decodeRaw :: Int -> B.ByteString -> Maybe (Reading Value)
decodeRaw a = decode (register a)

-- | The bounds of an export, the lower at most the upper.
boundsOf :: Maybe Double -> Maybe Double -> Bounds
boundsOf lo hi = case bounds lo hi of
  Just b -> b
  Nothing -> error ("min above max: " <> show (lo, hi))

-- | The seconds given, positive.
seconds :: Integer -> PositiveSeconds
seconds n = case positiveSeconds n of
  Just s -> s
  Nothing -> error ("not positive: " <> show n)

-- | The span from the seconds given, at the step given, to the seconds
-- given or now.
spanOf :: Integer -> Integer -> Maybe Integer -> Span
spanOf from step to = case Span <$> positiveSeconds from <*> nonNegativeSeconds step <*> traverse nonNegativeSeconds to of
  Just s -> s
  Nothing -> error ("not a span: " <> show (from, step, to))

-- | The view of a session on the software the table describes; a fake
-- reads on it.
tableView :: SessionView
tableView = SessionView (Right (ModbusVersion major minor (case patch of Patch n -> n; UnknownPatch -> 0)))
  where
    Software _ major minor patch = Table.navigator10Software

-- | A fake's writability, by a predicate on its session's view.
writableWhere :: (v -> Bool) -> v -> Writability
writableWhere p v = if p v then CanWrite else CannotWrite

-- | The JSON the text spells.
json :: String -> A.Value
json s = case A.decode (BL.pack s) of
  Just v -> v
  Nothing -> error ("not JSON: " <> s)

-- | The time an ISO 8601 stamp with an offset states, as a capture writes it.
zoned :: String -> ZonedTime
zoned = parseTimeOrError False defaultTimeLocale "%Y-%m-%dT%H:%M:%S%Q%Ez"

-- | A line as the executables print it.
rendered :: E.Encoding -> String
rendered = T.unpack . TE.decodeUtf8 . BL.toStrict . E.encodingToLazyByteString

-- | A write of the value given to a drive's target.
surplusOf, targetOf, limitOf :: Double -> Command
surplusOf = Command PvSurplus . Real
targetOf = Command PvTarget . Real
limitOf = Command HeatPumpPowerLimit . Real

-- | What an opening whose version read got no answer comes to through
-- 'IDM.Navigator.Link.Internal.sessionRequests', as the loopback checks find.
versionEnded :: OpenFailure
versionEnded = VersionReadEnded NoAnswer

-- | An opening whose connect the host refused, as 'IDM.Navigator.Client.open'
-- reports it.
refusedConnect :: OpenFailure
refusedConnect = CouldNotConnect (ioeSetErrorString (mkIOError doesNotExistErrorType "connect" Nothing Nothing) "Connection refused")

-- | What a check throws at a thread, or a fake out of a request, where a
-- signal's handler would throw.
data Signalled = Signalled
  deriving (Show, Eq)

instance Exception Signalled

-- | Clocks whose monotonic one only their sleeps advance, from 0, and whose
-- local time stands still, and the sleeps they were asked for, in order.
fakeWaitClocks :: IO (Clocks IO, IO [NominalDiffTime])
fakeWaitClocks = do
  now <- newIORef (Instant 0)
  slept <- newIORef []
  let clocks =
        Clocks
          { monotonic = readIORef now,
            sleep = \d -> atomicModifyIORef' now (\t -> (addInstant d t, ())) >> atomicModifyIORef' slept (\ds -> (d : ds, ())),
            local = pure (zoned "2026-11-10T12:00:00.000+01:00")
          }
  pure (clocks, reverse <$> readIORef slept)
