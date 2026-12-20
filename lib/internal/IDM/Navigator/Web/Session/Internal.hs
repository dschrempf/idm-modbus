-- |
-- Module      :  IDM.Navigator.Web.Session.Internal
-- Description :  A web session, the websocket it holds, and its reads
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What the package's own modules need of a session and a consumer must not
-- reach, so the package does not expose it.
--
-- The websocket of a session sends the writes of the hidden
-- "IDM.Navigator.Web.Change" too: "IDM.Navigator.Web.Session" keeps
-- 'Session' abstract, and "IDM.Navigator.Web.Level.Internal" and
-- "IDM.Navigator.Web.Clock.Internal" reach the websocket here for their
-- writes.
--
-- The reads on a session are here too, so that a consumer reads only
-- through its link, "IDM.Navigator.Web.Link", which sends one request at a
-- time: the link sends 'askTimed', as its requests on the controller in
-- "IDM.Navigator.Web.Link.Internal" say, and
-- "IDM.Navigator.Web.Level.Internal" and "IDM.Navigator.Web.Clock.Internal"
-- read on the session they write on.
module IDM.Navigator.Web.Session.Internal
  ( Session (..),
    Unread (..),
    askTimed,
    askTimedWith,
    askFor,
    askStatus,
    askNotifications,
    askSetting,
  )
where

import Data.Aeson (Value)
import Data.Text (Text)
import Data.Time (ZonedTime, getZonedTime)
import IDM.Navigator.Software (WebVersion)
import IDM.Navigator.Web
import IDM.Navigator.Web.Connection (Failure, Timed)
import qualified IDM.Navigator.Web.Connection as C

-- | A connection, and the software the controller ran when it was made.
-- An update restarts the controller and ends the connection, so the version
-- holds for as long as the session can ask anything.
data Session = Session
  { -- | the websocket, which sends a query or a change
    sessionLink :: C.Session,
    -- | the version, or why the controller's answer did not give it
    sessionSoftware :: Either Unread WebVersion
  }

-- | Why the version could not be read off @N2_SYSTEM_INFO@, the controller
-- having answered: a version read that ended the connection is no session
-- (see 'IDM.Navigator.Web.Session.open').
data Unread
  = -- | the controller's answer to the version read, which did not end the
    -- connection
    UnreadAnswer C.BadAnswer
  | -- | the page, without a row @Software Version@
    NoVersionRow Setting
  | -- | the row, in a spelling 'IDM.Navigator.Software.webVersion' does not
    -- read
    Unspelled Text
  deriving (Show, Eq)

-- | Send a query and return its reply, with every message that arrived
-- before it, redacted but otherwise verbatim, stamped with the local time
-- just before the query was sent and just after its reply arrived, before
-- the pause after it.
askTimed :: Session -> Query -> IO (Either Failure (Timed ZonedTime))
askTimed = askTimedWith getZonedTime

-- | 'askTimed', stamped by the clock given.
askTimedWith :: IO t -> Session -> Query -> IO (Either Failure (Timed t))
askTimedWith clock = C.askTimed clock . sessionLink

-- | Send a query and read its answer; a refusal is a 'C.BadAnswer'
-- 'C.Refused'.
askFor :: (Value -> Maybe a) -> Session -> Query -> IO (Either Failure a)
askFor parse = C.askFor parse . sessionLink

askStatus :: Session -> IO (Either Failure Status)
askStatus s = askFor status s StatusOverview

askNotifications :: Session -> IO (Either Failure [Notification])
askNotifications s = askFor notifications s NotificationOverview

askSetting :: Session -> SettingId -> IO (Either Failure Setting)
askSetting s = askFor setting s . SettingDetail
