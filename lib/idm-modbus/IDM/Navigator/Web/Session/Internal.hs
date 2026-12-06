-- |
-- Module      :  IDM.Navigator.Web.Session.Internal
-- Description :  A web session and the websocket it holds
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The websocket of a session sends any JSON, so the package does not expose
-- it: "IDM.Navigator.Web.Session" keeps 'Session' abstract, and
-- "IDM.Navigator.Web.Level" reaches the websocket here for its two writes.
module IDM.Navigator.Web.Session.Internal
  ( Session (..),
    Unread (..),
  )
where

import Data.Text (Text)
import IDM.Navigator.Software (WebVersion)
import IDM.Navigator.Web (Setting)
import IDM.Navigator.Web.Connection (Failure)
import qualified IDM.Navigator.Web.Connection as C

-- | A connection, and the software the controller ran when it was made.
-- An update restarts the controller and ends the connection, so the version
-- holds for as long as the session can ask anything.
data Session = Session
  { -- | the websocket, which sends any JSON
    sessionLink :: C.Session,
    sessionSoftware :: Either Unread WebVersion
  }

-- | Why the version could not be read off @N2_SYSTEM_INFO@, the controller
-- having answered: a version read that ended the connection is no session
-- (see 'IDM.Navigator.Web.Session.open').
data Unread
  = -- | a failure that left the connection open: a refusal, or an answer the
    -- parsers of "IDM.Navigator.Web" do not read
    Failed Failure
  | -- | the page, without a row @Software Version@
    NoVersionRow Setting
  | -- | the row, in a spelling 'IDM.Navigator.Software.webVersion' does not
    -- read
    Unspelled Text
  deriving (Show, Eq)
