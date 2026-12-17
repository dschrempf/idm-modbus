{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE StandaloneDeriving #-}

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
-- turn is outside it ('enterInstaller'), and is handed to a callback
-- before it begins.
--
-- 'LinkOn', 'Link', 'newLink', 'closeLink', 'withLinkOn', 'withLink',
-- 'sessionRequests' and 'linkOpenings' share their names with those of
-- "IDM.Navigator.Link": import one of the two qualified where both are in
-- scope. The types of a reply are the same.
module IDM.Navigator.Web.Link
  ( -- * What a call came to
    LinkEventOn (..),
    LinkEvent,
    SkipReason (..),
    Exchange (..),
    SentAt (..),
    Reply (..),
    WebReply,

    -- * Requests
    Sessions (..),
    LinkRequests (..),
    HourWrite (..),
    WebWrite (..),
    Writes (..),
    sessionRequests,

    -- * The link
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

import Control.Exception (IOException, bracket, try)
import Data.Aeson (Value)
import Data.Time (NominalDiffTime, ZonedTime, getZonedTime)
import IDM.Navigator.Duration (delayFor, monotonicNow)
import IDM.Navigator.Link.Core
import IDM.Navigator.Web.Clock (ClockSetting, Force, setClockAfterTheHour, setClockOnce)
import IDM.Navigator.Web.Level (Entry, HourStep (..), Leave, Renewal, enterAfterTheHour, enterOnce, renewAfterTheHour, renewOnce)
import qualified IDM.Navigator.Web.Level as Level
import IDM.Navigator.Web.Query (Query (..))
import IDM.Navigator.Web.Session (Ending (..), Failure (..), Session, SessionView, Timed (..), answerOf, close, ended, sessionView, timedMessages, writable)
import qualified IDM.Navigator.Web.Session as Session
import IDM.Navigator.Web.Status (Status, status)

-- | What a web link did with its session: an opening fails as the session's
-- 'open' says, and a session ends as the session says.
type LinkEvent = LinkEventOn SessionView Failure Ending

-- | What a call through a web link came to, on sessions viewed as @v@.
type WebReply v a = Reply v Failure Ending a

-- | A write that waits for the hour to turn where it nears, by what it
-- comes to.
data HourWrite a where
  -- | 'enterInstaller'
  EnterLevel :: HourWrite Entry
  -- | 'renewInstaller'
  RenewLevel :: HourWrite Renewal
  -- | 'setClock'
  SetClock :: Force -> HourWrite ClockSetting

deriving instance Show (HourWrite a)

deriving instance Eq (HourWrite a)

-- | A write on a session, by what it comes to: a write that waits for the
-- hour in either of its steps, and the leave.
data WebWrite a where
  -- | the write without its wait for the hour, as 'Level.enterOnce'
  Once :: HourWrite a -> WebWrite (HourStep a)
  -- | the write once the hour has turned, as 'Level.enterAfterTheHour'
  AfterTheHour :: HourWrite a -> WebWrite a
  -- | 'Level.leaveInstaller'
  LeaveLevel :: WebWrite Leave

deriving instance Show (WebWrite a)

deriving instance Eq (WebWrite a)

-- | The writes on one session, which runs the software the table
-- describes: the level's and the clock's.
newtype Writes m = Writes {runWrite :: forall a. WebWrite a -> m (Either Failure a)}

-- | The requests a web link is made of, on sessions of type @s@, viewed as
-- @v@.
data LinkRequests m s v = LinkRequests
  { linkSessions :: Sessions m s v Failure Ending,
    -- | 'Session.askTimed'
    askOn :: s -> Query -> m (Either Failure (Timed ZonedTime)),
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    writesOn :: s -> Maybe (Writes m)
  }

-- | The requests of a link on the controller's web backend, a session made
-- by the action given. An opening that fails opens none, and says why; one
-- that throws an 'IOException' fails as a connection that did not come up,
-- 'Ended' 'Lost'.
sessionRequests :: IO (Either Failure Session) -> LinkRequests IO Session SessionView
sessionRequests opening =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession = either (Left . Ended . Lost . show) id <$> (try opening :: IO (Either IOException (Either Failure Session))),
            closeSession = close,
            viewOf = sessionView,
            endedOf = ended,
            idleFor = const (pure 0),
            idleLimit = const Nothing,
            pauseBetween = const 0,
            pacingClock = monotonicNow,
            pacingSleep = delayFor,
            wallClock = getZonedTime
          },
      askOn = Session.askTimed,
      writesOn = either (const Nothing) (Just . writesOf) . writable
    }

-- | The writes on a session that runs the software the table describes.
writesOf :: Session.Writable -> Writes IO
writesOf w = Writes $ \case
  Once EnterLevel -> enterOnce w
  Once RenewLevel -> renewOnce w
  Once (SetClock force) -> setClockOnce force w
  AfterTheHour EnterLevel -> enterAfterTheHour w
  AfterTheHour RenewLevel -> renewAfterTheHour w
  AfterTheHour (SetClock force) -> setClockAfterTheHour force w
  LeaveLevel -> Level.leaveInstaller w

-- | A web session, shared by whatever asks through it, on sessions of type
-- @s@, viewed as @v@.
data LinkOn s v = Link
  { linkCore :: LinkCore s v Failure Ending,
    linkAsk :: s -> Query -> IO (Either Failure (Timed ZonedTime)),
    linkWrites :: s -> Maybe (Writes IO)
  }

type Link = LinkOn Session SessionView

-- | A link that opens its session when first asked.
newLink :: LinkRequests IO s v -> IO (LinkOn s v)
newLink rq = (\c -> Link c (askOn rq) (writesOn rq)) <$> newLinkCore (linkSessions rq) (holding Nothing)

-- | Close the session the link holds, once the call in progress, if any, has
-- returned, and the link: it opens no session after, and a call answers
-- 'NoSession'.
closeLink :: LinkOn s v -> IO ()
closeLink = closeLinkCore . linkCore

-- | Close the session the link holds, once the call in progress, if any, has
-- returned. The link opens a new one when next asked, unless it is closed.
dropSession :: LinkOn s v -> IO ()
dropSession = dropSessionCore . linkCore

-- | A link for the action given, closed when it returns or throws.
withLinkOn :: LinkRequests IO s v -> (LinkOn s v -> IO a) -> IO a
withLinkOn rq = bracket (newLink rq) closeLink

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO (Either Failure Session) -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | How many openings the link has begun, an opening that threw among them.
linkOpenings :: LinkOn s v -> IO Int
linkOpenings = coreOpenings . linkCore

-- | Send a query through the link, and return every message that arrived
-- until its reply, as 'Session.ask' does.
ask :: LinkOn s v -> Query -> IO (WebReply v (Either Failure [Value]))
ask link q = within (fmap timedMessages) <$> askTimed link q

-- | 'ask', stamped as 'Session.askTimed' stamps it.
askTimed :: LinkOn s v -> Query -> IO (WebReply v (Either Failure (Timed ZonedTime)))
askTimed link q = callIO (linkCore link) (\s -> Just (linkAsk link s q))

-- | Send a query through the link and read its answer; a refusal is a
-- 'Session.Refused'.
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
-- 'IDM.Navigator.Web.Session.paceInterval' and twice
-- 'IDM.Navigator.Web.Session.pacePatience' of it, it hands the time left to
-- the callback, waits for the hour to turn with the lock released, and enters
-- in a second call, 'Level.enterAfterTheHour'; what the link did with its
-- session in either comes back, in order.
enterInstaller :: (NominalDiffTime -> IO ()) -> LinkOn s v -> IO (WebReply v (Either Failure Entry))
enterInstaller waits link = hourCall waits link EnterLevel

-- | Renew the installer level through the link: send the code of the
-- controller's clock again, from installer level only. The level is never
-- left, and the sixty minutes restart as after an entry. Near the hour it
-- waits as 'enterInstaller' does.
renewInstaller :: (NominalDiffTime -> IO ()) -> LinkOn s v -> IO (WebReply v (Either Failure Renewal))
renewInstaller waits link = hourCall waits link RenewLevel

-- | Set the controller's clock to the host's local time through the link,
-- as 'Force' says, where the session runs the software the table
-- describes. Where the hour turns too soon, 'IDM.Navigator.Web.Clock.hourWait',
-- it waits as 'enterInstaller' does.
setClock :: Force -> (NominalDiffTime -> IO ()) -> LinkOn s v -> IO (WebReply v (Either Failure ClockSetting))
setClock force waits link = hourCall waits link (SetClock force)

-- | The write's first step, and where the hour turns too soon, the time
-- left handed to the callback, a wait with the lock released, and its
-- second step.
hourCall :: (NominalDiffTime -> IO ()) -> LinkOn s v -> HourWrite a -> IO (WebReply v (Either Failure a))
hourCall waits link h = do
  first <- writeCall link (Once h)
  case replyResult first of
    Left why -> pure first {replyResult = Left why}
    Right x -> case exchangeResult x of
      Left e -> pure first {replyResult = Right x {exchangeResult = Left e}}
      Right (StepDone e) -> pure first {replyResult = Right x {exchangeResult = Right e}}
      Right (HourTurnsIn t) -> do
        waits t
        delayFor t
        second <- writeCall link (AfterTheHour h)
        -- the first call's loss of its session, which its result no longer
        -- carries
        let lost = maybe [] (pure . SessionDropped) (exchangeEnded x)
        pure second {replyBefore = replyBefore first <> lost <> replyBefore second}

-- | Leave the installer level through the link, as 'Level.leaveInstaller'
-- does, where the session runs the software the table describes.
leaveInstaller :: LinkOn s v -> IO (WebReply v (Either Failure Leave))
leaveInstaller link = writeCall link LeaveLevel

writeCall :: LinkOn s v -> WebWrite a -> IO (WebReply v (Either Failure a))
writeCall link w = callIO (linkCore link) (fmap (`runWrite` w) . linkWrites link)
