{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Redact
-- Description :  Removing what names the machine from a web backend's message
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The hidden "IDM.Navigator.Web.Connection" redacts every message as it
-- arrives, so that no session, and no capture, holds what names the
-- machine.
module IDM.Navigator.Web.Redact
  ( redact,
    redacted,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard)
import Data.Aeson (Value (..))
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import Data.Char (isDigit, isHexDigit)
import Data.Text (Text)
import qualified Data.Text as T
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Table (myIdmAddress)

-- | Strip a response of what identifies the machine: the code that opens the controller and the mainboard's serial number,
-- the myIDM identifier and the MAC address, in keys and values alike, and the
-- session identifier the controller stamps on every message, at any depth. The
-- marker stays, so a reader can tell a removal from an absence, and a redacted
-- setting keeps its shape, so 'setting' still reads it.
redact :: Value -> Value
redact v = case v of
  Object o ->
    Object . KM.fromList $
      [(K.fromText (redactText (K.toText k)), field k x) | (k, x) <- KM.toList (hide o), k /= "remoteSessionId"]
  Array a -> Array (fmap redact a)
  String t -> String (redactText t)
  _ -> v
  where
    field k x
      | k == "myidmInfo" = String redacted
      | otherwise = redact x
    -- the code and the serial each appear twice: as @param@ on its own
    -- detail, and under its translation key in the menu that lists it, where
    -- it carries no @param@
    hide o
      | any (\p -> KM.lookup "param" o == Just (String p)) ["SSYSLPIN", "SSYSHSERIAL"]
          || any (\n -> KM.lookup "name" o == Just (String n)) ["N2_NETWORK_LOCAL_CODE", "N2_MAINBOARD_SERIAL_NUMBER"] =
          KM.mapWithKey hideValue o
      | otherwise = o
    hideValue k x
      | k `elem` ["value", "displayValue"] = String redacted
      | k == "types", Array entries <- x = Array (fmap hideChoice entries)
      | otherwise = x
    -- the serial's detail is a chooselist whose one entry spells the value as
    -- its @key@ and @name@; the entry and its @idx@ stay
    hideChoice (Object e) = Object (KM.mapWithKey (\k x -> if k `elem` ["key", "name"] then String redacted else x) e)
    hideChoice e = e

redacted :: Text
redacted = "<redacted>"

-- | Replace every myIDM identifier, @m@ digits @\@@ hex, and every MAC
-- address, hex in six pairs joined by @:@ or @-@. Hex in either case.
redactText :: Text -> Text
redactText = redactGltMonitor . T.concat . go
  where
    go s = case T.uncons s of
      Nothing -> []
      Just (c, rest) -> case myIdm s <|> mac s of
        Just n -> redacted : go (T.drop n s)
        Nothing -> let (plain, more) = T.break starts rest in T.cons c plain : go more
    starts c = c == 'm' || isHexDigit c
    myIdm s = do
      rest <- T.stripPrefix "m" s
      let digits = T.takeWhile isDigit rest
      hex <- T.takeWhile isHexDigit <$> T.stripPrefix "@" (T.drop (T.length digits) rest)
      if T.null digits || T.null hex then Nothing else Just (2 + T.length digits + T.length hex)
    mac s =
      let candidate = T.unpack (T.take 17 s)
          fits i c = if i `mod` 3 == 2 then c `elem` [':', '-'] else isHexDigit c
       in if length candidate == 17 && and (zipWith fits [0 :: Int ..] candidate)
            then Just 17
            else Nothing

-- | @N2_GLTMON@ prints the myIDM identifier as a number, in the value cell of
-- the row of its register: address, name, access, value.
redactGltMonitor :: Text -> Text
redactGltMonitor t
  | T.null found = t
  | otherwise = case valueCell after of
      Just (kept, rest) -> before <> row <> kept <> redacted <> redactGltMonitor rest
      Nothing -> before <> row <> redactGltMonitor after
  where
    row = "<tr><td>" <> T.pack (show idAddress) <> "</td><td>"
    Address idAddress = myIdmAddress
    (before, found) = T.breakOn row t
    after = T.drop (T.length row) found
    -- the name, the access and the opening of the value cell, and what
    -- follows the value
    valueCell s = do
      s1 <- T.stripPrefix "</td><td>" (T.dropWhile (/= '<') s)
      s2 <- T.stripPrefix "</td><td" (T.dropWhile (/= '<') s1)
      s3 <- T.stripPrefix ">" (T.dropWhile (/= '>') s2)
      let rest = T.dropWhile (/= '<') s3
      guard ("</td>" `T.isPrefixOf` rest)
      pure (T.take (T.length s - T.length s3) s, rest)
