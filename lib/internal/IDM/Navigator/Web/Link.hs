-- |
-- Module      :  IDM.Navigator.Web.Link
-- Description :  One web session shared by every part of a program, one request at a time
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What "IDM.Navigator.Link" is for Modbus, for the web backend: a link
-- holds one web session and is the only way to it, from any thread. It
-- sends a 'Query', one of the writes of the user level, or the write of
-- the clock, and nothing else.
--
-- A web session needs the lock as much as a Modbus one: a request takes
-- whatever arrived before it was sent off the session's one inbox, so that
-- two requests at once would take each other's answers. The session paces
-- itself, inside each request; nothing says that the backend closes a
-- session left idle, so the link retires none.
--
-- A write holds the lock for all its requests, so that nothing comes
-- between the read of the level or the clock and the change it decides.
-- The wait of an entry, a renewal or a write of the clock for the hour to
-- turn is outside it ('enterInstaller'), is handed to a callback before
-- it begins, and sleeps by the link's 'Clocks'.
--
-- 'LinkEvent', 'LinkRequests', 'LinkOn', 'Link', 'withLink' and
-- 'sessionRequests' share their names with those of "IDM.Navigator.Link":
-- import one of the two qualified where both are in scope. The types of a
-- reply are the same, and so are 'newLink', 'closeLink', 'dropSession',
-- 'withLinkOn' and 'linkOpenings'.
module IDM.Navigator.Web.Link
  ( -- * What a call came to
    LinkEventOn (..),
    LinkEvent,
    SkipReason (..),
    Exchange (..),
    SentAt (..),
    Reply (..),
    replyAfter,
    replyKept,
    aroundReply,
    WebReply,

    -- * Requests
    Sessions (..),
    Clocks (..),
    systemClocks,
    Instant (..),
    diffInstant,
    addInstant,
    LinkRequestsOn (..),
    LinkRequests,
    WebRequests (..),
    HourWrite (..),
    Writes (..),
    sessionRequests,

    -- * The link
    ChannelLink,
    LinkOn,
    Link,
    newLink,
    closeLink,
    dropSession,
    withLinkOn,
    withLink,
    linkOpenings,

    -- * Reading
    ask,
    askTimed,
    askFor,
    askStatus,

    -- * The level
    enterInstaller,
    renewInstaller,
    leaveInstaller,

    -- * The clock
    setClock,
  )
where

import Data.Aeson (Value)
import Data.Time (NominalDiffTime, ZonedTime)
import IDM.Navigator.Duration (Clocks (..), Instant (..), addInstant, diffInstant, systemClocks)
import IDM.Navigator.Link.Core
import IDM.Navigator.Web.Clock (ClockSetting, Force)
import IDM.Navigator.Web.Clock.Internal (setClockAfterTheHour, setClockOnce)
import IDM.Navigator.Web.Level (Entry, HourStep (..), Leave, Renewal)
import IDM.Navigator.Web.Level.Internal (enterAfterTheHour, enterOnce, renewAfterTheHour, renewOnce)
import qualified IDM.Navigator.Web.Level.Internal as Level.Internal
import IDM.Navigator.Web.Query (Query (..))
import IDM.Navigator.Web.Session (Ending (..), Failure, OpenFailure (..), Session, SessionView, Timed (..), answerOf, close, ended, sessionView, timedMessages, writable)
import qualified IDM.Navigator.Web.Session as Session
import qualified IDM.Navigator.Web.Session.Internal as Session.Internal
import IDM.Navigator.Web.Status (Status, status)

-- | What a web link did with its session: an opening fails as the session's
-- 'open' says, and a session ends as the session says.
type LinkEvent = LinkEventOn SessionView OpenFailure Ending

-- | What a call through a web link came to, on sessions viewed as @v@.
type WebReply v a = Reply v OpenFailure Ending a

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
  { -- | 'enterInstaller'
    enterWrite :: HourWrite m Entry,
    -- | 'renewInstaller'
    renewWrite :: HourWrite m Renewal,
    -- | 'setClock'
    clockWrite :: Force -> HourWrite m ClockSetting,
    -- | 'leaveInstaller'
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
-- none, and says why; one that throws an 'IOException' fails as a
-- connection that did not come up, 'OpeningEnded' 'Lost'.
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

-- | A web session, shared by whatever asks through it, on sessions of type
-- @s@, viewed as @v@.
type LinkOn s v = ChannelLink WebRequests s v OpenFailure Ending

type Link = LinkOn Session SessionView

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO (Either OpenFailure Session) -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | Send a query through the link, and return every message that arrived
-- until its reply, the reply last, redacted but otherwise verbatim: what a
-- capture keeps, 'timedMessages'.
ask :: LinkOn s v -> Query -> IO (WebReply v (Either Failure [Value]))
ask link q = within (fmap timedMessages) <$> askTimed link q

-- | 'ask', stamped as 'Session.Internal.askTimed' stamps it.
askTimed :: LinkOn s v -> Query -> IO (WebReply v (Either Failure (Timed ZonedTime)))
askTimed link q = callIO link (\rq s -> Just (askOn rq s q))

-- | Send a query through the link and read its answer; a refusal is a
-- 'Session.BadAnswer' 'Session.Refused'.
askFor :: (Value -> Maybe a) -> LinkOn s v -> Query -> IO (WebReply v (Either Failure a))
askFor parse link q = within (>>= answerOf parse) <$> askTimed link q

-- | The reply, with the result of its request read on.
within :: (a -> b) -> WebReply v a -> WebReply v b
within f r = r {replyResult = (\x -> x {exchangeResult = f (exchangeResult x)}) <$> replyResult r}

askStatus :: LinkOn s v -> IO (WebReply v (Either Failure Status))
askStatus link = askFor status link StatusOverview

-- | Enter the installer level through the link with the code of the
-- controller's clock, from customer level only, where the session runs the
-- software the table describes. Near the hour, within
-- 'IDM.Navigator.Web.Hour.hourMargin' of it, it hands the time left to the
-- callback, waits for the hour to turn with the lock released, and enters
-- in a second call, 'Level.Internal.enterAfterTheHour'; what the link did
-- with its session in either comes back, in order.
enterInstaller :: (NominalDiffTime -> IO ()) -> LinkOn s v -> IO (WebReply v (Either Failure Entry))
enterInstaller waits link = hourCall waits link enterWrite

-- | Renew the installer level through the link: send the code of the
-- controller's clock again, from installer level only. The level is never
-- left, and the sixty minutes restart as after an entry. Near the hour it
-- waits as 'enterInstaller' does.
renewInstaller :: (NominalDiffTime -> IO ()) -> LinkOn s v -> IO (WebReply v (Either Failure Renewal))
renewInstaller waits link = hourCall waits link renewWrite

-- | Set the controller's clock to the host's local time through the link,
-- as 'Force' says, where the session runs the software the table
-- describes. Where the hour turns too soon, 'IDM.Navigator.Web.Clock.hourWait',
-- it waits as 'enterInstaller' does.
setClock :: Force -> (NominalDiffTime -> IO ()) -> LinkOn s v -> IO (WebReply v (Either Failure ClockSetting))
setClock force waits link = hourCall waits link (`clockWrite` force)

-- | The write's first step, and where the hour turns too soon, the time
-- left handed to the callback, a wait with the lock released, on the
-- link's 'Clocks', and its second step.
hourCall :: (NominalDiffTime -> IO ()) -> LinkOn s v -> (Writes IO -> HourWrite IO a) -> IO (WebReply v (Either Failure a))
hourCall waits link h = do
  first <- writeCall link (writeOnce . h)
  case replyResult first of
    Left why -> pure first {replyResult = Left why}
    Right x -> case exchangeResult x of
      Left e -> pure first {replyResult = Right x {exchangeResult = Left e}}
      Right (StepDone e) -> pure first {replyResult = Right x {exchangeResult = Right e}}
      Right (HourTurnsIn t) -> do
        waits t
        sleep (linkClocks link) t
        second <- writeCall link (writeAfterTheHour . h)
        -- the first call's loss of its session, which its result no longer
        -- carries
        pure second {replyBefore = replyBefore first <> replyAfter first <> replyBefore second}

-- | Leave the installer level through the link, from installer level only,
-- where the session runs the software the table describes, as
-- 'Level.Internal.leaveInstaller' does.
leaveInstaller :: LinkOn s v -> IO (WebReply v (Either Failure Leave))
leaveInstaller link = writeCall link leaveWrite

writeCall :: LinkOn s v -> (Writes IO -> IO (Either Failure a)) -> IO (WebReply v (Either Failure a))
writeCall link w = callIO link (\rq -> fmap w . writesOn rq)
