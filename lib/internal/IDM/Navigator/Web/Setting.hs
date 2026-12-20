{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Setting
-- Description :  A setting of the web backend's settings tree, as its detail answers it
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The payload of a @settingDetail@ answer, its value read by the @type@ the
-- controller gives it, and an info table's rows read off its HTML.
module IDM.Navigator.Web.Setting
  ( ParameterId (..),
    Setting (..),
    SettingValue (..),
    Choice (..),
    InfoRow (..),
    InfoValue (..),
    setting,
    infoRows,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (guard)
import Data.Aeson (Value (..), (.:), (.:?))
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseMaybe, withObject)
import Data.Char (chr)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Read as TR
import IDM.Navigator.Register (ParameterId (..))
import IDM.Navigator.Web.Query (SettingId (..))
import Text.Read (readMaybe)

-- | A setting of the settings tree, as its @detail@ answers it.
data Setting = Setting
  { settingId :: SettingId,
    -- | the translation key, e.g. @N2_SENSORS@
    settingName :: Text,
    -- | the parameter list's identifier, where the controller sends one,
    -- which joins the setting to its register's
    -- 'IDM.Navigator.Register.registerParameter'
    settingParameter :: Maybe ParameterId,
    settingValue :: SettingValue
  }
  deriving (Show, Eq)

-- | A value by the @type@ the controller gives it.
data SettingValue
  = SettingFloat Double
  | SettingInt Integer
  | SettingBool Bool
  | SettingChoice Choice
  | -- | a table of live readings, one row per line of the page
    SettingInfo [InfoRow]
  | -- | a type this module does not read, and the whole detail
    SettingOther Text Value
  deriving (Show, Eq)

-- | The chosen entry of a list. A language is chosen by key, everything the
-- captures have seen else by number.
data Choice
  = ChoiceIndex Integer
  | ChoiceKey Text
  deriving (Show, Eq)

-- | A row of an info table. The sensor pages print four cells, the other
-- tables what they please.
data InfoRow
  = InfoReading
      { -- | the sensor designator, e.g. @B86v@
        infoDesignator :: Maybe Text,
        infoLabel :: Text,
        infoValue :: InfoValue,
        infoUnit :: Text
      }
  | -- | the cells of a row in any other shape, markup removed
    InfoCells [Text]
  deriving (Show, Eq)

-- | A value as the page prints it, at the precision the page prints.
data InfoValue
  = InfoNumber Double
  | InfoText Text
  deriving (Show, Eq)

-- | Read the payload of a @settingDetail@ answer.
setting :: Value -> Maybe Setting
setting v = flip parseMaybe v $ withObject "settingDetail" $ \o -> do
  i <- o .: "id"
  name <- o .: "name"
  param <- o .:? "param"
  kind <- o .: "type"
  value <- settingValueOf kind o <|> pure (SettingOther kind v)
  pure
    Setting
      { settingId = SettingId i,
        settingName = name,
        settingParameter = ParameterId <$> param,
        settingValue = value
      }
  where
    settingValueOf :: Text -> KM.KeyMap Value -> Parser SettingValue
    settingValueOf kind o = case kind of
      "float" -> SettingFloat <$> o .: "value"
      "int" -> SettingInt <$> o .: "value"
      "bool" -> SettingBool <$> o .: "value"
      "chooselist" ->
        SettingChoice
          <$> ((ChoiceIndex <$> o .: "value") <|> (ChoiceKey <$> o .: "value"))
      "info" -> SettingInfo . infoRows <$> o .: "value"
      _ -> fail "unknown type"

-- | The rows of an info table. The page is HTML, one @tr@ per row and one @td@
-- per cell, and nothing outside a row is a value.
infoRows :: Text -> [InfoRow]
infoRows = map (row . cells . fst . T.breakOn "</tr>") . drop 1 . T.splitOn "<tr"
  where
    -- a cell opens with a tag that may carry attributes, @<td colspan = "4">@
    cells = map (T.strip . decodeEntities . stripTags . T.drop 1 . T.dropWhile (/= '>')) . drop 1 . T.splitOn "<td"
    row [d, l, v, u]
      | not (T.null l) = InfoReading (if T.null d then Nothing else Just d) l (valueOf v) u
    row cs = InfoCells cs
    valueOf t = maybe (InfoText t) InfoNumber (readMaybe (T.unpack t))
    stripTags t = case T.breakOn "<" t of
      (before, rest)
        | T.null rest -> before
        | otherwise -> before <> stripTags (T.drop 1 (T.dropWhile (/= '>') rest))

-- | Replace an entity a cell may hold: a no-break space, which a label holds
-- only to keep its words on one line, and the escapes of markup. The controller
-- also writes @&nbsp@ without its semicolon, as browsers accept. Any other
-- entity stays as it is.
decodeEntities :: Text -> Text
decodeEntities t = case T.breakOn "&" t of
  (before, rest)
    | T.null rest -> before
    | otherwise ->
        let s = T.drop 1 rest
         in before <> maybe ("&" <> decodeEntities s) (\(c, more) -> c <> decodeEntities more) (named s <|> numeric s)
  where
    named s = listToMaybe [(c, more) | (n, c) <- names, Just more <- [T.stripPrefix n s]]
    names =
      [ ("nbsp;", " "),
        ("nbsp", " "),
        ("amp;", "&"),
        ("lt;", "<"),
        ("gt;", ">"),
        ("quot;", "\""),
        ("apos;", "'")
      ]
    numeric s = do
      body <- T.stripPrefix "#" s
      (n, more) <- either (const Nothing) Just $ case T.uncons body of
        Just (x, hex) | x `elem` ['x', 'X'] -> TR.hexadecimal hex
        _ -> TR.decimal body
      more' <- T.stripPrefix ";" more
      guard (n <= (0x10FFFF :: Integer))
      pure (T.singleton (chr (fromInteger n)), more')
