{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Link
-- Description :  One web session shared by every part of a program, one request at a time
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What "IDM.Navigator.Link" is for Modbus, for the web backend: a link
-- holds one web session and is the only way to it, from any thread. It
-- sends a 'Query', or one of the two writes of the user level, and nothing
-- else.
--
-- A web session needs the lock as much as a Modbus one: a request takes
-- whatever arrived before it was sent off the session's one inbox, so that
-- two requests at once would take each other's answers. The session paces
-- itself, inside each request; nothing says that the backend closes a
-- session left idle, so the link retires none.
--
-- A level write holds the lock for all its requests, so that nothing comes
-- between the read of the level and the change it decides. The wait of an
-- entry for the hour to turn is outside it ('enterFachmann').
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
    LevelWrites (..),
    sessionRequests,

    -- * The link
    LinkState,
    holding,
    LinkOn,
    Link,
    newLink,
    closeLink,
    withLinkOn,
    withLink,
    linkOpenings,

    -- * Reading
    ask,
    askFor,
    askStatus,

    -- * The level
    enterFachmann,
    leaveFachmann,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, bracket, try)
import Data.Aeson (Value)
import qualified Data.Text as T
import Data.Time (getZonedTime)
import GHC.Clock (getMonotonicTime)
import IDM.Navigator.Link.Core
import IDM.Navigator.Web (Query (..), Status, status)
import IDM.Navigator.Web.Level (Entry, EntryStep (..), Exit, enterAfterTheHour, enterOnce)
import qualified IDM.Navigator.Web.Level as Level
import IDM.Navigator.Web.Session (Ending, Failure, Session, SessionView, answerOf, close, ended, sessionView, writable)
import qualified IDM.Navigator.Web.Session as Session

-- | Why a web session ended, as the session says.
type LinkEvent = LinkEventOn SessionView Ending

-- | What a call through a web link came to, on sessions viewed as @v@.
type WebReply v a = Reply v Ending a

-- | The two writes of the level on one session, which runs the software the
-- table describes.
data LevelWrites m = LevelWrites
  { -- | 'Level.enterOnce'
    writeEntryOnce :: m (Either Failure EntryStep),
    -- | 'Level.enterAfterTheHour'
    writeEntryAfterTheHour :: m (Either Failure Entry),
    -- | 'Level.leaveFachmann'
    writeLeave :: m (Either Failure Exit)
  }

-- | The requests a web link is made of, on sessions of type @s@, viewed as
-- @v@.
data LinkRequests m s v = LinkRequests
  { linkSessions :: Sessions m s v Ending,
    -- | 'Session.ask'
    askOn :: s -> Query -> m (Either Failure [Value]),
    -- | 'Nothing' on a session that runs other software than the table
    -- describes
    levelWritesOn :: s -> Maybe (LevelWrites m)
  }

-- | The requests of a link on the controller's web backend, a session made
-- by the action given. An opening that fails, or throws an 'IOException',
-- opens none, and says why.
sessionRequests :: IO (Either Failure Session) -> LinkRequests IO Session SessionView
sessionRequests opening =
  LinkRequests
    { linkSessions =
        Sessions
          { openSession =
              (try opening :: IO (Either IOException (Either Failure Session))) >>= \case
                Left e -> pure (Left (T.pack (show e)))
                Right (Left e) -> pure (Left (T.pack (show e)))
                Right (Right s) -> pure (Right s),
            closeSession = close,
            viewOf = sessionView,
            endedOf = ended,
            idleFor = const (pure 0),
            idleLimit = const (1 / 0),
            pauseBetween = const 0,
            pacingClock = getMonotonicTime,
            pacingSleep = threadDelay . ceiling . (* 1e6),
            wallClock = getZonedTime
          },
      askOn = Session.ask,
      levelWritesOn = either (const Nothing) (Just . writes) . writable
    }
  where
    writes w = LevelWrites (enterOnce w) (enterAfterTheHour w) (Level.leaveFachmann w)

-- | A web session, shared by whatever asks through it, on sessions of type
-- @s@, viewed as @v@.
data LinkOn s v = Link
  { linkCore :: LinkCore s v Ending,
    linkAsk :: s -> Query -> IO (Either Failure [Value]),
    linkLevelWrites :: s -> Maybe (LevelWrites IO)
  }

type Link = LinkOn Session SessionView

-- | A link in the state given; 'holding' 'Nothing' for one that opens its
-- session when first asked.
newLink :: LinkRequests IO s v -> LinkState s Ending -> IO (LinkOn s v)
newLink rq st = (\c -> Link c (askOn rq) (levelWritesOn rq)) <$> newLinkCore (linkSessions rq) st

-- | Close the session the link holds, once the call in progress, if any, has
-- returned. The link opens a new one when next asked.
closeLink :: LinkOn s v -> IO ()
closeLink = closeLinkCore . linkCore

-- | A link for the action given, closed when it returns or throws.
withLinkOn :: LinkRequests IO s v -> (LinkOn s v -> IO a) -> IO a
withLinkOn rq = bracket (newLink rq (holding Nothing)) closeLink

-- | 'withLinkOn' the controller, a session made by the action given.
withLink :: IO (Either Failure Session) -> (Link -> IO a) -> IO a
withLink = withLinkOn . sessionRequests

-- | How many openings the link has begun, an opening that threw among them.
linkOpenings :: LinkOn s v -> IO Int
linkOpenings = coreOpenings . linkCore

-- | Send a query through the link, and return every message that arrived
-- until its reply, as 'Session.ask' does.
ask :: LinkOn s v -> Query -> IO (WebReply v (Either Failure [Value]))
ask link q = callIO (linkCore link) (\s -> Right (linkAsk link s q))

-- | Send a query through the link and read its answer; a refusal is a
-- 'Session.Refused'.
askFor :: (Value -> Maybe a) -> LinkOn s v -> Query -> IO (WebReply v (Either Failure a))
askFor parse link q = within (>>= answerOf parse q) <$> ask link q

-- | The reply, with the result of its request read on.
within :: (a -> b) -> WebReply v a -> WebReply v b
within f r = r {replyResult = (\x -> x {exchangeResult = f (exchangeResult x)}) <$> replyResult r}

askStatus :: LinkOn s v -> IO (WebReply v (Either Failure Status))
askStatus link = askFor status link StatusOverview

-- | 'Level.enterFachmann' through the link, where the session runs the
-- software the table describes. Near the hour it waits for the hour to turn
-- with the lock released, and enters in a second call; what the link did
-- with its session in either comes back, in order.
enterFachmann :: LinkOn s v -> IO (WebReply v (Either Failure Entry))
enterFachmann link = do
  first <- levelCall link writeEntryOnce
  case replyResult first of
    Left why -> pure first {replyResult = Left why}
    Right x -> case exchangeResult x of
      Left e -> pure first {replyResult = Right x {exchangeResult = Left e}}
      Right (EntryDone e) -> pure first {replyResult = Right x {exchangeResult = Right e}}
      Right (HourTurnsIn t) -> do
        threadDelay (ceiling (t * 1e6))
        second <- levelCall link writeEntryAfterTheHour
        pure second {replyBefore = replyBefore first <> replyBefore second}

-- | 'Level.leaveFachmann' through the link, where the session runs the
-- software the table describes.
leaveFachmann :: LinkOn s v -> IO (WebReply v (Either Failure Exit))
leaveFachmann link = levelCall link writeLeave

levelCall :: LinkOn s v -> (LevelWrites IO -> IO a) -> IO (WebReply v a)
levelCall link which =
  callIO (linkCore link) (\s -> maybe (Left SoftwareDiffers) (Right . which) (linkLevelWrites link s))
