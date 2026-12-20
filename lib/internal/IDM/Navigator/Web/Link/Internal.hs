-- |
-- Module      :  IDM.Navigator.Web.Link.Internal
-- Description :  A web link's requests, and those on the controller, which the package does not expose
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What "IDM.Navigator.Link.Internal" is for Modbus, for the web backend:
-- a web link's requests on one session, a 'LinkRequests', which
-- "IDM.Navigator.Web.Link" re-exports so that a consumer can make a link
-- of requests of its own, a fake's; and 'sessionRequests', those on the
-- controller's web backend. Its 'openSession' opens a session and its
-- requests read and write on it, so a consumer that reached it would read
-- and write without a link: the package does not expose it, and a program
-- makes a link on the controller with 'IDM.Navigator.Web.Link.withLink'.
--
-- 'LinkRequests' and 'sessionRequests' share their names with those of
-- "IDM.Navigator.Link.Internal": import one of the two qualified where both
-- are in scope.
module IDM.Navigator.Web.Link.Internal
  ( LinkRequests,
    WebRequests (..),
    HourWrite (..),
    Writes (..),
    sessionRequests,
  )
where

import Data.Time (ZonedTime)
import IDM.Navigator.Duration (Clocks (..), systemClocks)
import IDM.Navigator.Link.Core (LinkRequestsOn (..), Sessions (..), openingCaught)
import IDM.Navigator.Web.Clock (ClockSetting, Force)
import IDM.Navigator.Web.Clock.Internal (setClockAfterTheHour, setClockOnce)
import IDM.Navigator.Web.Level (Entry, HourStep (..), Leave, Renewal)
import IDM.Navigator.Web.Level.Internal (enterAfterTheHour, enterOnce, renewAfterTheHour, renewOnce)
import qualified IDM.Navigator.Web.Level.Internal as Level.Internal
import IDM.Navigator.Web.Query (Query (..))
import IDM.Navigator.Web.Session (Ending (..), Failure, OpenFailure (..), Session, SessionView, Timed (..), close, ended, sessionView, writable)
import qualified IDM.Navigator.Web.Session as Session
import qualified IDM.Navigator.Web.Session.Internal as Session.Internal

-- | A write that waits for the hour to turn where it nears, in its two
-- steps, by what it comes to.
data HourWrite m a = HourWrite
  { -- | the write without its wait for the hour, as
    -- 'Level.Internal.enterOnce'
    writeOnce :: m (Either Failure (HourStep a)),
    -- | the write once the hour has turned, as
    -- 'Level.Internal.enterAfterTheHour'
    writeAfterTheHour :: m (Either Failure a)
  }

-- | The writes on one session, which runs the software the table
-- describes: the level's and the clock's.
data Writes m = Writes
  { -- | 'IDM.Navigator.Web.Link.enterInstaller'
    enterWrite :: HourWrite m Entry,
    -- | 'IDM.Navigator.Web.Link.renewInstaller'
    renewWrite :: HourWrite m Renewal,
    -- | 'IDM.Navigator.Web.Link.setClock'
    clockWrite :: Force -> HourWrite m ClockSetting,
    -- | 'IDM.Navigator.Web.Link.leaveInstaller'
    leaveWrite :: m (Either Failure Leave)
  }

-- | A web link's requests on one session, of type @s@.
data WebRequests m s = WebRequests
  { -- | 'Session.Internal.askTimed'
    askOn :: s -> Query -> m (Either Failure (Timed ZonedTime)),
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    writesOn :: s -> Maybe (Writes m)
  }

-- | The requests a web link is made of, on sessions of type @s@, viewed as
-- @v@.
type LinkRequests m s v = LinkRequestsOn WebRequests m s v OpenFailure Ending

-- | The requests of a link on the controller's web backend, a session made
-- by the action given, on the host's clocks. An opening that fails opens
-- none, and says why; one that throws an 'Control.Exception.IOException'
-- fails as a connection that did not come up, 'OpeningEnded' 'Lost'.
sessionRequests :: IO (Either OpenFailure Session) -> LinkRequests IO Session SessionView
sessionRequests opening =
  LinkRequests
    { linkSessions =
        openingCaught
          (OpeningEnded . Lost . show)
          Sessions
            { openSession = opening,
              closeSession = close,
              viewOf = sessionView,
              endedOf = ended,
              idlePast = const (pure Nothing),
              sessionClocks = clocks
            },
      linkRequests =
        WebRequests
          { askOn = Session.Internal.askTimed,
            writesOn = either (const Nothing) (Just . writesOf clocks) . writable
          }
    }
  where
    clocks = systemClocks

-- | The writes on a session that runs the software the table describes,
-- the clock's on the clocks given.
writesOf :: Clocks IO -> Session.Writable -> Writes IO
writesOf clocks w =
  Writes
    { enterWrite = HourWrite (enterOnce w) (enterAfterTheHour w),
      renewWrite = HourWrite (renewOnce w) (renewAfterTheHour w),
      clockWrite = \force -> HourWrite (setClockOnce clocks force w) (setClockAfterTheHour clocks force w),
      leaveWrite = Level.Internal.leaveInstaller w
    }
