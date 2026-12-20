{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Capture.Web
-- Description :  The lines a webwatch capture records of what the web backend answered
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The format of @captures\/navigator-10-webwatch-*.jsonl@: a line per
-- request, and a line per change of the user level beside them; and of
-- @captures\/navigator-10-notices-*.jsonl@: a line per notice of the
-- display's log, and a line per change of the user level beside them. The
-- messages are what the session handed over, which
-- "IDM.Navigator.Web.Connection" redacted as they arrived, and a request's
-- reply is the one the connection read as its reply. Each line is a
-- record, which its writer takes and its parser returns, as
-- "IDM.Navigator.Capture" says.
module IDM.Navigator.Capture.Web
  ( -- * Lines
    RequestLine (..),
    LineReply (..),
    lineReplyOf,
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
    NoticeLine (..),
    noticeLine,
    parseNoticeLine,
    NoticesLine (..),
    noticesLine,
    parseNoticesLine,

    -- * Fields
    failureText,
    openFailureText,
    unreadText,
    mismatchLine,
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
import Data.Aeson (Object, Value, (.:), (.=))
import qualified Data.Aeson as A
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Text (encodeToLazyText)
import Data.Aeson.Types (Parser)
import Data.Bifunctor (first)
import Data.List (find)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import Data.Time (ZonedTime)
import IDM.Navigator.Capture (LineSoftware (..))
import IDM.Navigator.Capture.Fields (abandonedText, closedText, endedBeforeText, lineSoftwareField, noAnswerText, parseLineSoftware, parseSpelled, parseStamp, stamp)
import IDM.Navigator.Named (NoticeCode (..))
import IDM.Navigator.Software (Mismatch, WebVersion (..), mismatchText, webVersion)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web.Installer (Change (..), Untaken (..))
import IDM.Navigator.Web.Query (Query, SettingId (..), parseQuery, queryJSON)
import IDM.Navigator.Web.Session (BadAnswer (..), Ending (..), Failure (..), OpenFailure (..), SessionView, SessionViewOn (..), Timed (..), Unread (..))
import IDM.Navigator.Web.Setting (Setting (..))
import IDM.Navigator.Web.Status (LoggedNotice (..), OtherLevel, UserLevel (..), noticeTimeText, parseNoticeTime, userLevel, userLevelNumber)

-- | A line of a watch: an entry of a @webapi@ capture, with the time to the
-- millisecond, the software of the session, and what went wrong if nothing
-- came back.
data RequestLine = RequestLine
  { requestCaptured :: ZonedTime,
    -- | the software of the session the query went out on
    requestSoftware :: LineSoftware WebSoftware,
    requestQuery :: Query,
    -- | the reply, or what went wrong
    requestResult :: Either String LineReply
  }
  deriving (Show)

-- | A query's reply, and what arrived before it.
data LineReply = LineReply
  { -- | what arrived before the reply, in the order it arrived
    lineEarlier :: [Value],
    -- | the message the connection read as the query's reply
    lineReply :: Value
  }
  deriving (Show)

-- | What a line keeps of a query's reply.
lineReplyOf :: Timed t -> LineReply
lineReplyOf t = LineReply (timedEarlier t) (timedReply t)

-- | A request's line: its @reply@, null where none came, and @earlier@,
-- what arrived before it. Its fields stand in the order of their keys.
watchLine :: RequestLine -> Encoding
watchLine l =
  E.pairs $
    E.pair "captured" (stamp (requestCaptured l))
      <> "earlier" .= either (const []) lineEarlier (requestResult l)
      <> "error" .= either Just (const Nothing) (requestResult l)
      <> "reply" .= either (const Nothing) (Just . lineReply) (requestResult l)
      <> "request" .= queryJSON (requestQuery l)
      <> foldMap (uncurry E.pair) (lineSoftwareField software (requestSoftware l))

-- | Read what 'watchLine' writes, and a line written before 2026-12-20,
-- whose @responses@ hold every message, the reply last.
parseRequestLine :: Object -> Parser RequestLine
parseRequestLine o = do
  t <- o .: "captured" >>= parseStamp
  sw <- parseLineSoftware parseWebSoftware o
  q <- o .: "request" >>= parseQuery
  e <- o .: "error"
  messages <-
    if KM.member "reply" o
      then (,) <$> o .: "earlier" <*> o .: "reply"
      else replyLast <$> o .: "responses"
  result <- case (e, messages) of
    (Nothing, (earlier, Just reply)) -> pure (Right (LineReply earlier reply))
    (Nothing, _) -> fail "neither a reply nor an error"
    (Just why, ([], Nothing)) -> pure (Left why)
    (Just _, _) -> fail "messages beside an error"
  pure (RequestLine t sw q result)
  where
    replyLast rs = case rs of
      [] -> ([], Nothing)
      _ -> (init rs, Just (last rs))

-- | A line for a change of level, beside the lines of the reads. It has no
-- @request@ and no @reply@.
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
  | -- | the session runs other software than the table describes, so the
    -- level is not changed, and why in words; 'Nothing' on a line written
    -- before 2026-12-17, which gave no reason
    ChangeNotWritable (Maybe String)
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

-- | A change of the hold, as its line names it, given why the session may
-- not change the level, for a 'LevelNotWritable'.
levelChange :: String -> Change -> LevelChange
levelChange unwritable c = case c of
  LevelEntered -> ChangeEntered
  LevelRenewed -> ChangeRenewed
  LevelFellBack -> ChangeFellBack
  LevelFailed u -> ChangeFailed (untakenText u)
  LevelGaveUp -> ChangeGaveUp
  LevelNotWritable -> ChangeNotWritable (Just unwritable)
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
    (name, why) = changeSpelling (levelChanged l)

-- | A change of level, as its line spells it by its @level@ and its
-- @error@.
changeSpelling :: LevelChange -> (String, Maybe String)
changeSpelling c = case c of
  ChangeEntered -> ("entered", Nothing)
  ChangeRenewed -> ("renewed", Nothing)
  ChangeFellBack -> ("fell-back", Nothing)
  ChangeFailed w -> ("failed", Just w)
  ChangeGaveUp -> ("gave-up", Nothing)
  ChangeNotWritable w -> ("not-writable", w)
  ChangeLeft -> ("left", Nothing)
  ChangeUnread w -> ("unread", Just w)
  ChangeRead -> ("read", Nothing)
  ChangeLeaving -> ("leaving", Nothing)

-- | The changes a line with the @error@ given may hold.
changesWith :: Maybe String -> [LevelChange]
changesWith why =
  [ChangeEntered, ChangeRenewed, ChangeFellBack, ChangeGaveUp, ChangeNotWritable why, ChangeLeft, ChangeRead, ChangeLeaving]
    <> [change w | Just w <- [why], change <- [ChangeFailed, ChangeUnread]]

-- | Read what 'levelLine' writes.
parseLevelLine :: Object -> Parser LevelLine
parseLevelLine o = do
  t <- o .: "captured" >>= parseStamp
  sw <- o .: "software" >>= traverse parseWebSoftware
  name <- o .: "level"
  why <- o .: "error"
  change <- parseSpelled "a change of level" changeSpelling (changesWith why) (name, why)
  level <- o .: "userLevel" >>= traverse parseLevelText
  pure (LevelLine t sw change level)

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

-- | A notice of the display's log, as a line of a notices capture holds it.
data NoticeLine = NoticeLine
  { -- | when the log was asked
    noticeCaptured :: ZonedTime,
    -- | the software of the session the log was asked on
    noticeSoftware :: WebSoftware,
    noticeLogged :: LoggedNotice
  }
  deriving (Show)

-- | A notice's line: the stamp and the software, then the notice's fields
-- as the controller names them, @null@ where it gives none.
noticeLine :: NoticeLine -> Encoding
noticeLine l =
  E.pairs $
    E.pair "captured" (stamp (noticeCaptured l))
      <> E.pair "software" (software (noticeSoftware l))
      <> "code" .= code
      <> "textEnum" .= loggedText n
      <> "textEnum2" .= loggedText2 n
      <> "info" .= loggedInfo n
      <> "dateTime" .= noticeTimeText (loggedAt n)
  where
    n = noticeLogged l
    NoticeCode code = loggedCode n

-- | Read what 'noticeLine' writes.
parseNoticeLine :: Object -> Parser NoticeLine
parseNoticeLine o =
  NoticeLine
    <$> (o .: "captured" >>= parseStamp)
    <*> (o .: "software" >>= parseWebSoftware)
    <*> ( LoggedNotice
            <$> (NoticeCode <$> o .: "code")
            <*> o .: "textEnum"
            <*> o .: "textEnum2"
            <*> o .: "info"
            <*> (o .: "dateTime" >>= parseNoticeTime)
        )

-- | A line of a notices capture.
data NoticesLine
  = NoticesNotice NoticeLine
  | NoticesLevel LevelLine
  deriving (Show)

-- | A line of a notices capture.
noticesLine :: NoticesLine -> Encoding
noticesLine l = case l of
  NoticesNotice n -> noticeLine n
  NoticesLevel v -> levelLine v

-- | Read what 'noticesLine' writes: a change of level has a @level@.
parseNoticesLine :: Value -> Parser NoticesLine
parseNoticesLine = A.withObject "notices line" $ \o ->
  if KM.member "level" o then NoticesLevel <$> parseLevelLine o else NoticesNotice <$> parseNoticeLine o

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
  Ended e -> endingText e
  Unsent e -> endedBeforeText (endingText e)
  BadAnswer a -> answerText a

-- | What the controller answered, as 'failureText' says it.
answerText :: BadAnswer -> String
answerText a = case a of
  Unrecognized v -> "an answer not recognized: " <> json v
  Refused (SettingId i) -> "setting " <> T.unpack i <> " is not accessible at this user level"

-- | Why no session was opened, as a capture or a person reads it.
openFailureText :: OpenFailure -> String
openFailureText f = case f of
  NotAuthorized Nothing -> "the PIN was refused"
  NotAuthorized (Just greeting) -> "the PIN was refused: " <> json greeting
  OpeningEnded e -> endingText e

-- | A message as JSON writes it, redacted as it arrived.
json :: Value -> String
json = TL.unpack . encodeToLazyText

-- | Why a session's version was not read, as a capture or a person reads it:
-- the controller's answer as 'failureText' says it, or what the page lacked.
unreadText :: Unread -> String
unreadText u = case u of
  UnreadAnswer a -> answerText a
  NoVersionRow st -> "the page " <> T.unpack (settingName st) <> ", setting " <> T.unpack i <> ", has no row Software Version"
    where
      SettingId i = settingId st
  Unspelled t -> "a version spelled otherwise than expected: " <> T.unpack t

-- | Both versions, for a person, where a web session read other software
-- than the table describes.
mismatchLine :: Mismatch Unread WebVersion -> String
mismatchLine = T.unpack . mismatchText (T.pack . unreadText) webVersionText navigator10Software

-- | Why a session ended, as 'IDM.Navigator.Capture.Fields.endingText' says
-- it of a Modbus connection, in the same words where the two share an
-- ending.
endingText :: Ending -> String
endingText e = case e of
  NoAnswer -> noAnswerText
  NotJson n -> "a message that is not JSON, " <> show n <> " bytes"
  SendCut -> "a send was cut short"
  Abandoned -> abandonedText
  Lost why -> why
  Closed -> closedText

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
