-- |
-- Module      :  IDM.Navigator.Web.Session.Internal
-- Description :  A web session and the websocket it holds
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The websocket of a session sends the writes of the hidden
-- "IDM.Navigator.Web.Change" too, so the package does not expose it:
-- "IDM.Navigator.Web.Session" keeps 'Session' abstract, and
-- "IDM.Navigator.Web.Level" and "IDM.Navigator.Web.Clock" reach the
-- websocket here for their writes.
module IDM.Navigator.Web.Session.Internal
  ( Session (..),
    Unread (..),
  )
where

import Data.Aeson (Value)
import Data.Text (Text)
import IDM.Navigator.Software (WebVersion)
import qualified IDM.Navigator.Web.Connection as C
import IDM.Navigator.Web.Query (SettingId)
import IDM.Navigator.Web.Setting (Setting)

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
  = -- | the user level does not reach the page:
    -- 'IDM.Navigator.Web.Session.Refused'
    UnreadRefused SettingId
  | -- | an answer the parsers of "IDM.Navigator.Web" do not read:
    -- 'IDM.Navigator.Web.Session.Unrecognized'
    UnreadUnrecognized Value
  | -- | the page, without a row @Software Version@
    NoVersionRow Setting
  | -- | the row, in a spelling 'IDM.Navigator.Software.webVersion' does not
    -- read
    Unspelled Text
  deriving (Show, Eq)
