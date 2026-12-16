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
-- "IDM.Navigator.Web.Connection" redacted as they arrived.
module IDM.Navigator.Capture.Web
  ( -- * Lines
    watchLine,
    levelLine,

    -- * Fields
    changeText,
    changeError,
    failureText,
    unreadText,
    nothingSent,
    unreadAfter,
    levelText,
    declined,
    software,
  )
where

import Data.Aeson (Value, (.=))
import Data.Aeson.Encoding (Encoding)
import qualified Data.Aeson.Encoding as E
import Data.Aeson.Text (encodeToLazyText)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import Data.Time (ZonedTime)
import IDM.Navigator.Capture (stamp)
import IDM.Navigator.Software (WebVersion (..))
import IDM.Navigator.Web (OtherLevel, Query, Setting (..), SettingId (..), UserLevel (..), queryJSON, userLevelNumber)
import IDM.Navigator.Web.Installer (Change (..), Untaken (..))
import IDM.Navigator.Web.Session (Ending (..), Failure (..), SessionView (..), Unread (..))

-- | A line of a watch: an entry of a @webapi@ capture, with the time to the
-- millisecond, the software of the session, and what went wrong if nothing
-- came back. Its fields stand in the order of their keys.
watchLine ::
  ZonedTime ->
  -- | the session the query went out on
  Maybe SessionView ->
  Query ->
  -- | the responses, or what went wrong
  Either String [Value] ->
  Encoding
watchLine t v q r =
  E.pairs $
    E.pair "captured" (stamp t)
      <> "error" .= either Just (const Nothing) r
      <> "request" .= queryJSON q
      <> "responses" .= either (const []) id r
      <> E.pair "software" (maybe E.null_ (software . viewSoftware) v)

-- | A line for a change of level, beside the lines of the reads. It has no
-- @request@ and no @responses@, so that a reader of the reads skips it.
levelLine ::
  ZonedTime ->
  -- | the session the change went out on
  Maybe SessionView ->
  Change ->
  -- | the level the controller reported after the change
  Maybe UserLevel ->
  Encoding
levelLine t v change level =
  E.pairs $
    E.pair "captured" (stamp t)
      <> E.pair "software" (maybe E.null_ (software . viewSoftware) v)
      <> "level" .= changeText change
      <> "userLevel" .= fmap levelText level
      <> "error" .= changeError change

changeText :: Change -> String
changeText c = case c of
  LevelEntered -> "entered"
  LevelRenewed -> "renewed"
  LevelFellBack -> "fell-back"
  LevelFailed _ -> "failed"
  LevelGaveUp -> "gave-up"
  LevelNotWritable -> "not-writable"
  LevelLeft -> "left"

-- | What went wrong in a change, where something did.
changeError :: Change -> Maybe String
changeError c = case c of
  LevelFailed (AnsweredAt _) -> Just "answered, but the level did not change"
  LevelFailed (Declined o) -> Just (declined o)
  LevelFailed (FailedWith failure) -> Just (nothingSent failure)
  LevelFailed (UnreadAfter failure) -> Just (unreadAfter failure)
  _ -> Nothing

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

-- | The version a session read, as a capture records it: the page's string,
-- or why it was not read, an object with its 'unreadText'.
software :: Either Unread WebVersion -> Encoding
software = either (\u -> E.pairs ("error" .= unreadText u)) (E.text . webVersionText)
