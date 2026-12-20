-- |
-- Module      :  IDM.Navigator.Web.Level
-- Description :  What opening, renewing and closing the installer level came to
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
-- steps: the first sends the code, or says that the hour turns too soon,
-- 'HourTurnsIn', and the second sends it once the hour has turned.
--
-- What a change of the level came to, and its requests as they are sent,
-- but no way to send one: a program changes the level through its link,
-- whose 'IDM.Navigator.Web.Link.enterInstaller' waits between the two
-- steps with the session released. The writes on a session are in the
-- private "IDM.Navigator.Web.Level.Internal".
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
    leaveRequest,
    settleTime,
  )
where

import Data.Aeson (Value)
import Data.Time (LocalTime (..), TimeOfDay (..), toGregorian)
import IDM.Navigator.Web
import IDM.Navigator.Web.Change (Change (..), InstallerCode (..), acknowledging, changeJSON, settleTime)
import IDM.Navigator.Web.Connection (Failure (..))
import IDM.Navigator.Web.Hour (HourStep (..))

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

-- | What 'IDM.Navigator.Web.Link.leaveInstaller' came to.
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

-- | The request that saves the code, as the settings page sends it.
codeRequest :: InstallerCode -> Value
codeRequest = changeJSON . SaveCode

-- | The request that acknowledges the notice, as the notices page sends it.
leaveRequest :: Notification -> Value
leaveRequest = changeJSON . acknowledging
