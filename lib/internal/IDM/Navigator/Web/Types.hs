-- |
-- Module      :  IDM.Navigator.Web.Types
-- Description :  The types of the web backend that the hold's decisions need
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Defined below the modules that connect and send, so that the decisions of
-- the hold of the installer level, "IDM.Navigator.Web.Installer.Core", need
-- no connection. Each is exported where it belongs: 'SettingId', 'UserLevel'
-- and 'OtherLevel', its constructor hidden, by "IDM.Navigator.Web", 'Failure' and 'Ending' by
-- "IDM.Navigator.Web.Session", and 'Entry', 'Renewal', 'Leave', 'Unleavable' and 'LevelSent' by
-- "IDM.Navigator.Web.Level".
module IDM.Navigator.Web.Types
  ( SettingId (..),
    UserLevel (..),
    OtherLevel (..),
    otherLevelNumber,
    Failure (..),
    Ending (..),
    Entry (..),
    Renewal (..),
    Leave (..),
    Unleavable (..),
    LevelSent (..),
  )
where

import Data.Aeson (Value)
import Data.Text (Text)

-- | A node of the settings tree. The protocol sends it as a string of digits,
-- and the root as @-1@.
newtype SettingId = SettingId Text
  deriving (Show, Eq, Ord)

-- | Who the controller takes the web interface to be. The house document on
-- the codes names three levels; the captures have seen 0 and 2 only.
data UserLevel
  = -- | the customer level, "Kundenebene"; no code
    Customer
  | -- | the installer level, "Fachmannebene"; the code of the hour,
    -- 'IDM.Navigator.Web.Level.installerCode'
    Installer
  | OtherLevel OtherLevel
  deriving (Show, Eq)

-- | A level neither 'Customer' nor 'Installer', which only
-- 'IDM.Navigator.Web.userLevel' builds.
newtype OtherLevel = MkOtherLevel Int
  deriving (Show, Eq)

-- | The number the controller sends for the level.
otherLevelNumber :: OtherLevel -> Int
otherLevelNumber (MkOtherLevel n) = n

-- | Why a request did not produce its answer, in the shape of the Modbus
-- channel's 'IDM.Modbus.TCP.Failure': whether the request went out, and,
-- where the session ended, why.
data Failure
  = -- | the controller refused the PIN; its greeting, if it sent one,
    -- redacted
    NotAuthorized (Maybe Value)
  | -- | the request went out, or may have, and ended the session; every
    -- later request fails 'Unsent' with the same reason. Also the opening's
    -- failure where the connection did not come up.
    Ended Ending
  | -- | not sent: the session had ended, or ended before the request went
    -- out, on a message that arrived before it
    Unsent Ending
  | -- | an answer the parsers of "IDM.Navigator.Web" do not read
    Unrecognized Value
  | -- | the user level does not reach the setting; see
    -- 'IDM.Navigator.Web.Inaccessible'
    Refused SettingId
  deriving (Show, Eq)

-- | Why a session ended. Each leaves it out of step, or gone: an answer
-- still on its way would be taken for the answer to the next request.
data Ending
  = -- | no answer in time, which may still come
    NoAnswer
  | -- | a message that is not JSON, of so many bytes; the answer may still
    -- be on its way. It is not kept, since only JSON is redacted.
    NotJson Int
  | -- | a send was cut short, leaving half a frame on the wire
    SendCut
  | -- | an exception interrupted a request, as a signal's or a timeout's;
    -- the exception goes on to the caller, so no 'Failure' carries this, but
    -- every later request fails 'Unsent' with it
    Abandoned
  | -- | the connection, as the websocket library or the socket says,
    -- redacted as a message is
    Lost String
  | -- | 'IDM.Navigator.Web.Session.close' closed it, where no request had
    -- ended it; nothing was sent after
    Closed
  deriving (Show, Eq)

-- | What 'IDM.Navigator.Web.Level.enterInstaller' came to.
data Entry
  = -- | nothing was sent: the level is Installer already
    EntryAtInstaller
  | -- | a level neither customer nor installer. Nothing was sent: what the code
    -- does there is unknown.
    EntryDeclined OtherLevel
  | EntrySent LevelSent
  deriving (Show, Eq)

-- | What 'IDM.Navigator.Web.Level.renewInstaller' came to: the code sent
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
