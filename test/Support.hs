-- |
-- Module      :  Support
-- Description :  Values the checks of several layers share
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Support
  ( register,
    decodeRaw,
    json,
    zoned,
    rendered,
    surplusOf,
    targetOf,
    limitOf,
    versionEnded,
    refusedConnect,
    Signalled (..),
  )
where

import Control.Exception (Exception)
import qualified Data.Aeson as A
import qualified Data.Aeson.Encoding as E
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy.Char8 as BL
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (ZonedTime, defaultTimeLocale, parseTimeOrError)
import IDM.Modbus.TCP.Internal (Address (..), Ending (..))
import IDM.Navigator.Client (OpenFailure (..))
import IDM.Navigator.Drive (Command (..))
import IDM.Navigator.Register
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target
import System.IO.Error (doesNotExistErrorType, ioeSetErrorString, mkIOError)

-- | The register of the table at the address given.
register :: Int -> Register
register a = case filter ((== Address (fromIntegral a)) . registerAddress) Table.navigator10 of
  (r : _) -> r
  [] -> error ("no register " <> show a)

-- | The bytes given, decoded as the register at the address given.
decodeRaw :: Int -> B.ByteString -> Maybe (Reading Value)
decodeRaw a = decode (register a)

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
-- 'IDM.Navigator.Link.sessionRequests', as the loopback checks find.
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
