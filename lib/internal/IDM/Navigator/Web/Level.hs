{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Level
-- Description :  Opening, renewing and closing the installer level
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The writes of the user level, which with the one of
-- "IDM.Navigator.Web.Clock" are the only writes this library sends: the two
-- the web interface itself sends to change the user level, entering and
-- leaving, and the renewal, the code sent again at installer level. They
-- change no setting of the machine, but they do change what the controller
-- shows, on its display as well as here, and the level is the controller's,
-- not the connection's: it holds until it is left or the controller ends it,
-- sixty minutes from the last entry or renewal, however often it was read
-- meanwhile (@doc/verification/2026-11-09-heating-run-as-on-1574.md@). A
-- renewal never leaves the level, and restarts the sixty minutes
-- (@doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md@):
-- an entry sends the code from customer level only, a renewal from
-- installer level only.
--
-- The code changes on the hour, so an entry and a renewal come in two
-- steps: 'enterOnce' sends the code, or says that the hour turns too soon,
-- and 'enterAfterTheHour' sends it once the hour has turned. A program
-- sends them through its link, whose
-- 'IDM.Navigator.Web.Link.enterInstaller' waits between the two with the
-- session released.
--
-- Entering and renewing save the code of the hour into the settings item
-- @N2_CODE_ENTRY_EXPERT@, of type @actioncode@, as the settings page does.
-- Leaving acknowledges the notice the controller raises while the level is
-- open; the web interface has no other way out.
--
-- All three go only to a controller running the software the table describes,
-- which 'IDM.Navigator.Web.Session.writable' checks.
--
-- A 'Left' of any of them says that nothing was sent.
-- Once the request is tried, the result is a 'LevelSent', which says what came
-- of it, a failure included.
module IDM.Navigator.Web.Level
  ( InstallerCode (..),
    installerCode,
    codeRequest,
    Entry (..),
    Renewal (..),
    Leave (..),
    Unleavable (..),
    LevelSent (..),
    HourStep (..),
    enterOnce,
    enterAfterTheHour,
    renewOnce,
    renewAfterTheHour,
    leaveInstaller,
    leaveRequest,
    settleTime,
  )
where

import Data.Aeson (Value)
import Data.List (find)
import Data.Time (LocalTime (..), TimeOfDay (..), toGregorian)
import IDM.Navigator.Web
import IDM.Navigator.Web.Change (Change (..), InstallerCode (..), changeJSON, settleTime)
import IDM.Navigator.Web.Connection (Failure (..), andThen, exchange, paceOf)
import IDM.Navigator.Web.Hour (HourStep (..), hourMargin, untilTheHour)
import IDM.Navigator.Web.Session (Writable, writableSession)
import IDM.Navigator.Web.Session.Internal (Session (..), askNotifications, askStatus)

-- | What 'IDM.Navigator.Web.Link.enterInstaller' came to.
data Entry
  = -- | nothing was sent: the level is Installer already
    EntryAtInstaller
  | -- | a level neither customer nor installer. Nothing was sent: what the code
    -- does there is unknown.
    EntryDeclined OtherLevel
  | EntrySent LevelSent
  deriving (Show, Eq)

-- | What 'IDM.Navigator.Web.Link.renewInstaller' came to: the code sent
-- again at installer level, which never leaves the level.
data Renewal
  = -- | nothing was sent: the level fell back before the renewal
    RenewalAtCustomer
  | -- | a level neither customer nor installer. Nothing was sent: what the code
    -- does there is unknown.
    RenewalDeclined OtherLevel
  | RenewalSent LevelSent
  deriving (Show, Eq)

-- | What 'IDM.Navigator.Web.Level.leaveInstaller' came to.
data Leave
  = -- | nothing was sent: the level is Customer already
    LeaveAtCustomer
  | -- | nothing was sent
    LeaveDeclined Unleavable
  | LeaveSent LevelSent
  deriving (Show, Eq)

-- | Why a leave sent nothing at a level other than Customer.
data Unleavable
  = -- | a level neither customer nor installer: what acknowledging the
    -- notice does there is unknown
    UnleavableAt OtherLevel
  | -- | Installer without the notice that would close it
    NoNotice
  deriving (Show, Eq)

-- | A request to change the level that went out, or may have, with the
-- level by the controller's own account before and after.
data LevelSent = LevelSent
  { sentBefore :: UserLevel,
    -- | the level read after the request, or why it was not: a request
    -- that ended the session leaves it unread
    sentAfter :: Either Failure UserLevel,
    -- | what arrived before the level was asked for again, possibly
    -- nothing, or the failure that ended the session in the request
    sentResponses :: Either Failure [Value]
  }
  deriving (Show, Eq)

-- | The code of the installer level, from the controller's clock: the last
-- digit of the hour, the first digit of the hour, and the last digits of the
-- year, the month and the day. 2026-09-29 15:52 gives 51699. The web interface
-- sends it as a number, so a leading zero is lost: 10:16 on 2022-09-14 gives
-- 1294. The code changes on the hour.
installerCode :: LocalTime -> InstallerCode
installerCode t = InstallerCode $ foldl (\acc digit -> acc * 10 + digit) 0 [h `mod` 10, h `div` 10, fromInteger (y `mod` 10), m `mod` 10, d `mod` 10]
  where
    (y, m, d) = toGregorian (localDay t)
    h = todHour (localTimeOfDay t)

-- | Enter the installer level with the code of the controller's clock, from
-- customer level only; near the hour, within
-- 'IDM.Navigator.Web.Session.paceInterval' and twice
-- 'IDM.Navigator.Web.Session.pacePatience' of it, send nothing and say when
-- it turns.
--
-- The code arrives later than the clock was read, by at most the answer's
-- way back, the pause and the send.
enterOnce :: Writable -> IO (Either Failure (HourStep Entry))
enterOnce = codeOnce enterAt

-- | Renew the installer level: send the code of the controller's clock again,
-- from installer level only, near the hour as 'enterOnce'. The level is
-- never left, and the sixty minutes restart as after an entry.
renewOnce :: Writable -> IO (Either Failure (HourStep Renewal))
renewOnce = codeOnce renewAt

codeOnce :: (Session -> Status -> IO (Either Failure a)) -> Writable -> IO (Either Failure (HourStep a))
codeOnce at w = andThen (askStatus s) $ \st ->
  let left = untilTheHour (statusClock st)
   in if left > hourMargin (paceOf (sessionLink s)) then fmap StepDone <$> at s st else pure (Right (HourTurnsIn left))
  where
    s = writableSession w

-- | 'enterOnce' once the hour has turned after 'HourTurnsIn': with the
-- code of the status it reads, however close the hour.
enterAfterTheHour :: Writable -> IO (Either Failure Entry)
enterAfterTheHour = codeAfterTheHour enterAt

-- | 'renewOnce' once the hour has turned, as 'enterAfterTheHour'.
renewAfterTheHour :: Writable -> IO (Either Failure Renewal)
renewAfterTheHour = codeAfterTheHour renewAt

codeAfterTheHour :: (Session -> Status -> IO (Either Failure a)) -> Writable -> IO (Either Failure a)
codeAfterTheHour at w = andThen (askStatus s) (at s)
  where
    s = writableSession w

-- | Enter with the code of the status given, just read.
enterAt :: Session -> Status -> IO (Either Failure Entry)
enterAt s before =
  case statusUserLevel before of
    Installer -> pure (Right EntryAtInstaller)
    OtherLevel o -> pure (Right (EntryDeclined o))
    Customer -> fmap EntrySent <$> sendCode s before

-- | Renew with the code of the status given, just read.
renewAt :: Session -> Status -> IO (Either Failure Renewal)
renewAt s before =
  case statusUserLevel before of
    Customer -> pure (Right RenewalAtCustomer)
    OtherLevel o -> pure (Right (RenewalDeclined o))
    Installer -> fmap RenewalSent <$> sendCode s before

-- | Send the code of the status given, at the level it read.
sendCode :: Session -> Status -> IO (Either Failure LevelSent)
sendCode s before = change s (statusUserLevel before) (SaveCode (installerCode (statusClock before)))

-- | The request that saves the code, as the settings page sends it.
codeRequest :: InstallerCode -> Value
codeRequest = changeJSON . SaveCode

-- | Leave the installer level by acknowledging its notice, as the notices page
-- does, from installer level only. Only that notice: acknowledging all of
-- them would also acknowledge a fault.
leaveInstaller :: Writable -> IO (Either Failure Leave)
leaveInstaller w = andThen (askStatus s) $ \before ->
  case statusUserLevel before of
    Customer -> pure (Right LeaveAtCustomer)
    OtherLevel o -> pure (Right (LeaveDeclined (UnleavableAt o)))
    Installer -> andThen (askNotifications s) $ \standing ->
      case find ((== userLevelNotice) . notificationText) standing of
        Nothing -> pure (Right (LeaveDeclined NoNotice))
        Just notice -> fmap LeaveSent <$> change s Installer (acknowledging notice)
  where
    s = writableSession w

acknowledging :: Notification -> Change
acknowledging notice = AcknowledgeNotice (notificationCode notice) (notificationQuitType notice)

-- | The request that acknowledges the notice, as the notices page sends it.
leaveRequest :: Notification -> Value
leaveRequest = changeJSON . acknowledging

-- | Send a change whose answer is not known, and ask for the level after.
-- 'Left' only where the request did not go out.
change :: Session -> UserLevel -> Change -> IO (Either Failure LevelSent)
change s before c =
  exchange (sessionLink s) c >>= \case
    Left f@(Unsent _) -> pure (Left f)
    responses -> do
      -- after a request that ended the session, this fails unsent at once
      after <- fmap statusUserLevel <$> askStatus s
      pure (Right (LevelSent before after responses))
