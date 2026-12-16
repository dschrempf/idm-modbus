{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Capture.Web
-- Description :  The lines a webwatch capture records of what the web backend answered
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The format of @captures\/navigator-10-webwatch-*.jsonl@: a line per
-- request, and a line per change of the user level beside them. The
-- responses are what the session handed over, which
-- "IDM.Navigator.Web.Connection" redacted as they arrived. Each line is a
-- record, which its writer takes and its parser returns, as
-- "IDM.Navigator.Capture" says.
module IDM.Navigator.Capture.Web
  ( -- * Lines
    RequestLine (..),
    watchLine,
    parseRequestLine,
    LevelLine (..),
    LevelChange (..),
    levelChange,
    levelLine,
    parseLevelLine,
    WebLine (..),
    webLine,
    parseWebLine,

    -- * Fields
    parseQuery,
    failureText,
    unreadText,
    nothingSent,
    unreadAfter,
    levelText,
    parseLevelText,
    declined,
    WebSoftware,
    webSoftware,
    sessionSoftware,
    software,
    parseWebSoftware,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (unless)
import Data.Aeson (Object, Value, (.:), (.:?), (.=))
import qualified Data.Aeson as A
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Text (encodeToLazyText)
import Data.Aeson.Types (Parser)
import Data.Bifunctor (first)
import Data.List (find)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import Data.Time (ZonedTime)
import IDM.Navigator.Capture (LineSoftware (..), lineSoftwareField, parseLineSoftware, parseStamp, stamp)
import IDM.Navigator.Software (WebVersion (..), webVersion)
import IDM.Navigator.Web (GraphId (..), OtherLevel, Query (..), Setting (..), SettingId (..), Span (..), StatisticType (..), UserLevel (..), circuitOfLetter, queryJSON, userLevel, userLevelNumber)
import IDM.Navigator.Web.Installer (Change (..), Untaken (..))
import IDM.Navigator.Web.Session (Ending (..), Failure (..), SessionView (..), Unread (..))

-- | A line of a watch: an entry of a @webapi@ capture, with the time to the
-- millisecond, the software of the session, and what went wrong if nothing
-- came back.
data RequestLine = RequestLine
  { requestCaptured :: ZonedTime,
    -- | the software of the session the query went out on
    requestSoftware :: LineSoftware WebSoftware,
    requestQuery :: Query,
    -- | the responses, or what went wrong
    requestResult :: Either String [Value]
  }
  deriving (Show)

-- | A request's line. Its fields stand in the order of their keys.
watchLine :: RequestLine -> Encoding
watchLine l =
  E.pairs $
    E.pair "captured" (stamp (requestCaptured l))
      <> "error" .= either Just (const Nothing) (requestResult l)
      <> "request" .= queryJSON (requestQuery l)
      <> "responses" .= either (const []) id (requestResult l)
      <> foldMap (uncurry E.pair) (lineSoftwareField software (requestSoftware l))

-- | Read what 'watchLine' writes.
parseRequestLine :: Object -> Parser RequestLine
parseRequestLine o = do
  t <- o .: "captured" >>= parseStamp
  sw <- parseLineSoftware parseWebSoftware o
  q <- o .: "request" >>= parseQuery
  e <- o .: "error"
  responses <- o .: "responses"
  result <- case e of
    Nothing -> pure (Right responses)
    Just why
      | null responses -> pure (Left why)
      | otherwise -> fail "responses beside an error"
  pure (RequestLine t sw q result)

-- | A line for a change of level, beside the lines of the reads. It has no
-- @request@ and no @responses@.
data LevelLine = LevelLine
  { levelCaptured :: ZonedTime,
    -- | the session the change went out on
    levelSoftware :: Maybe WebSoftware,
    levelChanged :: LevelChange,
    -- | the level the controller reported after the change
    levelUser :: Maybe UserLevel
  }
  deriving (Show)

-- | A change of level, as its line names it, by its @level@ and its @error@.
data LevelChange
  = ChangeEntered
  | ChangeRenewed
  | ChangeFellBack
  | -- | a try that did not take, and why
    ChangeFailed String
  | ChangeGaveUp
  | ChangeNotWritable
  | ChangeLeft
  | -- | a read of the level that failed, and why: the level is not known
    -- until a 'ChangeRead'
    ChangeUnread String
  | -- | the level read, where the read before failed
    ChangeRead
  | -- | the leave of an installer level a hold found open as it began,
    -- which it renews since 2026-12-16
    ChangeLeaving
  deriving (Show, Eq)

-- | A change of the hold, as its line names it.
levelChange :: Change -> LevelChange
levelChange c = case c of
  LevelEntered -> ChangeEntered
  LevelRenewed -> ChangeRenewed
  LevelFellBack -> ChangeFellBack
  LevelFailed u -> ChangeFailed (untakenText u)
  LevelGaveUp -> ChangeGaveUp
  LevelNotWritable -> ChangeNotWritable
  LevelLeft -> ChangeLeft
  LevelUnread failure -> ChangeUnread (failureText failure)
  LevelReadAgain -> ChangeRead
  where
    untakenText u = case u of
      AnsweredAt _ -> "answered, but the level did not change"
      Declined o -> declined o
      FailedWith failure -> nothingSent failure
      UnreadAfter failure -> unreadAfter failure

-- | A change of level's line.
levelLine :: LevelLine -> Encoding
levelLine l =
  E.pairs $
    E.pair "captured" (stamp (levelCaptured l))
      <> E.pair "software" (maybe E.null_ software (levelSoftware l))
      <> "level" .= name
      <> "userLevel" .= fmap levelText (levelUser l)
      <> "error" .= why
  where
    (name, why) = case levelChanged l of
      ChangeEntered -> ("entered", Nothing)
      ChangeRenewed -> ("renewed", Nothing)
      ChangeFellBack -> ("fell-back", Nothing)
      ChangeFailed w -> ("failed", Just w)
      ChangeGaveUp -> ("gave-up", Nothing)
      ChangeNotWritable -> ("not-writable", Nothing)
      ChangeLeft -> ("left", Nothing)
      ChangeUnread w -> ("unread", Just w)
      ChangeRead -> ("read", Nothing)
      ChangeLeaving -> ("leaving" :: String, Nothing)

-- | Read what 'levelLine' writes.
parseLevelLine :: Object -> Parser LevelLine
parseLevelLine o = do
  t <- o .: "captured" >>= parseStamp
  sw <- o .: "software" >>= traverse parseWebSoftware
  name <- o .: "level"
  why <- o .: "error"
  change <- case (name :: String, why) of
    ("failed", Just w) -> pure (ChangeFailed w)
    ("unread", Just w) -> pure (ChangeUnread w)
    (_, Nothing) -> maybe (fail (name <> ": not a change of level")) pure (lookup name plain)
    _ -> fail (name <> " with an error")
  level <- o .: "userLevel" >>= traverse parseLevelText
  pure (LevelLine t sw change level)
  where
    plain =
      [ ("entered", ChangeEntered),
        ("renewed", ChangeRenewed),
        ("fell-back", ChangeFellBack),
        ("gave-up", ChangeGaveUp),
        ("not-writable", ChangeNotWritable),
        ("left", ChangeLeft),
        ("read", ChangeRead),
        ("leaving", ChangeLeaving)
      ]

-- | A line of a webwatch.
data WebLine
  = WebRequest RequestLine
  | WebLevel LevelLine
  deriving (Show)

-- | A line of a webwatch.
webLine :: WebLine -> Encoding
webLine l = case l of
  WebRequest r -> watchLine r
  WebLevel v -> levelLine v

-- | Read what 'webLine' writes: a change of level has a @level@.
parseWebLine :: Value -> Parser WebLine
parseWebLine = A.withObject "webwatch line" $ \o ->
  if KM.member "level" o then WebLevel <$> parseLevelLine o else WebRequest <$> parseRequestLine o

-- | Read a request as 'queryJSON' writes it, and only so.
parseQuery :: Value -> Parser Query
parseQuery v = do
  q <- flip (A.withObject "request") v $ \o -> do
    controller <- o .: "controller"
    command <- o .: "command"
    d <- o .:? "data" >>= maybe (pure KM.empty) pure
    let field k = d .: k
    case (controller :: Text, command :: Text) of
      ("status", "overview") -> pure StatusOverview
      ("notification", "overview") -> pure NotificationOverview
      ("setting", "overview") -> SettingOverview . SettingId <$> field "settingId"
      ("setting", "detail") -> SettingDetail . SettingId <$> field "settingId"
      ("graph", "overview") -> pure GraphOverview
      ("graph", "traverse") -> pure GraphTraverse
      ("graph", "detail") -> GraphDetail <$> (GraphId <$> field "id") <*> (Span <$> field "fromSecs" <*> field "stepSecs" <*> d .:? "toSecs")
      ("system", "overview") -> pure SystemOverview
      ("system.heatingcircuit", "detail") -> field "hcId" >>= maybe (fail "not a circuit") (pure . HeatingCircuitDetail) . circuitOfLetter
      ("home", "overview") -> pure HomeOverview
      ("home", "detail") -> pure HomeDetail
      ("system.freshwater", "detail") -> pure FreshwaterDetail
      ("system.heatpump.performance", "detail") -> pure PerformanceDetail
      ("energyflow", "overview") -> pure EnergyFlowOverview
      ("statistic", "overview") -> pure StatisticOverview
      ("statistic", "detail") -> StatisticDetail . StatisticType <$> field "statisticType"
      ("weather", "detail") -> pure WeatherDetail
      _ -> fail ("not a query: " <> T.unpack controller <> " " <> T.unpack command)
  unless (queryJSON q == v) (fail ("a request otherwise than the query writes it: " <> show v))
  pure q

-- | Why a change of level failed before anything was sent.
nothingSent :: Failure -> String
nothingSent failure = "nothing sent: " <> failureText failure

-- | Why the level is not known after a change that went out, or may have.
unreadAfter :: Failure -> String
unreadAfter failure = "sent, but the level was not read after it: " <> failureText failure

-- | Why a request did not produce its answer, as a capture or a person reads
-- it. What it quotes of the controller's messages was redacted as they
-- arrived.
failureText :: Failure -> String
failureText f = case f of
  NotAuthorized Nothing -> "the PIN was refused"
  NotAuthorized (Just greeting) -> "the PIN was refused: " <> json greeting
  Ended e -> endingText e
  Unsent e -> "not sent, the session had ended: " <> endingText e
  Unrecognized v -> "an answer not recognized: " <> json v
  Refused (SettingId i) -> "setting " <> T.unpack i <> " is not accessible at this user level"
  where
    json = TL.unpack . encodeToLazyText

-- | Why a session's version was not read, as a capture or a person reads it:
-- the controller's answer as 'failureText' says it, or what the page lacked.
unreadText :: Unread -> String
unreadText u = case u of
  UnreadRefused i -> failureText (Refused i)
  UnreadUnrecognized v -> failureText (Unrecognized v)
  NoVersionRow st -> "the page " <> T.unpack (settingName st) <> ", setting " <> T.unpack i <> ", has no row Software Version"
    where
      SettingId i = settingId st
  Unspelled t -> "a version spelled otherwise than expected: " <> T.unpack t

-- | Why a session ended, as 'IDM.Navigator.Capture.endingText' says it of a
-- Modbus connection.
endingText :: Ending -> String
endingText e = case e of
  NoAnswer -> "no answer in time"
  NotJson n -> "a message that is not JSON, " <> show n <> " bytes"
  SendCut -> "a send was cut short"
  Abandoned -> "the request was interrupted"
  Lost why -> why
  Closed -> "closed at this end"

-- | Read what 'levelText' writes, and the spellings @Kunde (0)@ and
-- @Fachmann (2)@ of the lines before 2026-12-11.
parseLevelText :: String -> Parser UserLevel
parseLevelText s = maybe (fail (s <> ": not a user level")) pure (find ((== s) . levelText) spelled <|> lookup s older)
  where
    spelled = [Customer, Installer] <> [userLevel n | [(n, "")] <- [reads s]]
    older = [("Kunde (0)", Customer), ("Fachmann (2)", Installer)]

-- | A user level, as a line records it and a person reads it.
levelText :: UserLevel -> String
levelText l = case l of
  Customer -> named "Customer"
  Installer -> named "Installer"
  OtherLevel _ -> number
  where
    number = show (userLevelNumber l)
    named n = n <> " (" <> number <> ")"

-- | Why an entry or a renewal was not sent at the level given.
declined :: OtherLevel -> String
declined level = "user level " <> levelText (OtherLevel level) <> ": the code is sent from " <> levelText Customer <> " or " <> levelText Installer <> " only"

-- | The version a session read, as a line holds it: why it was not read,
-- as 'unreadText' says, or the version.
type WebSoftware = Either String WebVersion

webSoftware :: Either Unread WebVersion -> WebSoftware
webSoftware = first unreadText

-- | The software a line records of the session a request went out on, where
-- it went out on one.
sessionSoftware :: Maybe SessionView -> LineSoftware WebSoftware
sessionSoftware = maybe NoSessionSoftware (SessionSoftware . webSoftware . viewSoftware)

-- | The version a session read, as a capture records it: the page's string,
-- or why it was not read, an object with its 'unreadText'.
software :: WebSoftware -> Encoding
software = either (\u -> E.pairs ("error" .= u)) (E.text . webVersionText)

-- | Read what 'software' writes.
parseWebSoftware :: Value -> Parser WebSoftware
parseWebSoftware v = case v of
  A.String t -> maybe (fail ("not a version: " <> T.unpack t)) (pure . Right) (webVersion t)
  _ -> A.withObject "software" (fmap Left . (.: "error")) v
