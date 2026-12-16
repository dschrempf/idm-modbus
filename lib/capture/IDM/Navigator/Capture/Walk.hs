{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  IDM.Navigator.Capture.Walk
-- Description :  A walk of the web backend, and the webapi capture that records it
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The format of @captures\/navigator-10-webapi-*.json@ and
-- @captures\/navigator-10-webgraph-*.json@, and the walk that fills it: every
-- page of the web interface, the graphs, and the settings tree, each
-- request with the messages that answered it, redacted as
-- "IDM.Navigator.Web.Connection" redacts them as they arrive, and otherwise
-- verbatim. Nothing in the capture is interpreted, so that a correction to
-- the register table cannot leave a capture asserting something else.
--
-- The walk sends only a 'Query', so only the three reads. What the settings
-- tree shows depends on the user level; above the customer's it also holds
-- controls: the relay test, a reboot, resets. The web interface acts only on
-- a @save@ or @execute@, but of the controls only @N2_PING@ has been asked its
-- @detail@, so the walk asks the @detail@ only of an item whose type
-- 'valueItems' names, and never opens a menu 'closedMenus' names:
-- 'itemStep' decides, and a new type stays unasked until someone has seen
-- what its @detail@ does.
--
-- A graph is exact only back to the controller's last restart, which only
-- @N2_LOG_HISTORY@ dates, at installer level, so 'graphs' asks it too
-- ('restartDating').
--
-- A walk goes on past a failed request as "IDM.Navigator.Capture.Tenacity"
-- says: a request that got no reply is an entry that says why, and the
-- walk asks the next. What was walked is kept, however it ends.
module IDM.Navigator.Capture.Walk
  ( -- * The walk
    Entry (..),
    EntryReply (..),
    Walked,
    Ask,
    linkAsking,
    walk,
    graphs,
    walkSpans,

    -- * Decisions
    Item (..),
    items,
    ItemStep (..),
    itemStep,
    valueItems,
    closedMenus,
    heatingCircuits,
    graphIds,
    RestartDating (..),
    restartDating,

    -- * The capture
    webapiCapture,
    viewText,
    webTexts,
  )
where

import Control.Monad (forM_, void, when)
import Data.Aeson (Value (..), (.:), (.:?), (.=))
import qualified Data.Aeson.Encoding as E
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseMaybe, withObject)
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Lazy as BL
import Data.Foldable (toList)
import Data.List (intersperse, nub, sort)
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (ZonedTime)
import IDM.Navigator.Capture (stamp)
import IDM.Navigator.Capture.Tenacity (Captured (..), Incomplete (..), Texts (..), Try (..), Unsent (..), causeText, skipped)
import IDM.Navigator.Capture.Web (failureText, software, unreadText, webSoftware)
import IDM.Navigator.Software (webVersionText)
import IDM.Navigator.Web
import IDM.Navigator.Web.Link (Exchange (..), LinkEventOn (..), LinkOn, Reply (..), SentAt (..), askTimed)
import IDM.Navigator.Web.Session (Ending, Failure (..), SessionView (..), Timed (..))

-- | A request of the walk, with what came of it.
data Entry = Entry
  { entryQuery :: Query,
    -- | when the link sent it, after any wait for the lock and the pause
    -- since the last answer
    entryCaptured :: ZonedTime,
    entryReply :: EntryReply
  }

-- | What came of a request that went out.
data EntryReply
  = Responses
      { -- | when the reply arrived
        respondedAt :: ZonedTime,
        -- | every message that arrived until the reply, the reply last
        responseMessages :: [Value]
      }
  | -- | no reply: why
    NoResponse Failure

-- | What a walk kept, on sessions viewed as @v@.
type Walked v = Captured Query v Failure Failure Entry

-- | Ask a query once, and say what came of it.
type Ask v = Query -> IO (Try v Failure Failure Entry)

-- | Asking through a link: a query that went out is an 'Entry', replied or
-- not; one the link found no session for is 'NotSent', unless the
-- controller refused the PIN, which is 'Fatal'. What the link did with its
-- session is handed to the callback first.
linkAsking :: (LinkEventOn v Failure Ending -> IO ()) -> LinkOn s v -> Ask v
linkAsking report link q = do
  r <- askTimed link q
  mapM_ report (replyBefore r)
  pure $ case replyResult r of
    Left reason -> skipped refusesPin (replyBefore r) reason
    Right x ->
      let v = exchangeSession x
          entry = Entry q (sentLocal (exchangeSent x))
       in case exchangeResult x of
            Right t -> Replied v (entry (Responses (timedAnswered t) (timedMessages t)))
            Left failure@(Unsent _) -> NotSent (SessionHadEnded failure)
            Left failure -> NoReply v (entry (NoResponse failure)) failure
  where
    refusesPin f = case f of
      NotAuthorized _ -> True
      _ -> False

-- | The payload of an entry's reply, as the walk reads it: 'Nothing' where
-- none came, or a setting was 'Inaccessible'.
payloadOf :: Entry -> Maybe Value
payloadOf (Entry q _ reply) = case reply of
  NoResponse _ -> Nothing
  Responses _ ms -> case reverse (mapMaybe (replyTo q) ms) of
    Answered a : _ -> Just a
    _ -> Nothing

-- | The spans the walk asks of every graph, as the web interface's own tabs
-- ask them: the last 30 hours at the resolution the controller chooses, and
-- the last eight days, the furthest the interface looks, in steps of 15 s.
walkSpans :: [Span]
walkSpans = [Span (positiveSecondsOf @108000) (nonNegativeSecondsOf @0) Nothing, Span (positiveSecondsOf @691200) (nonNegativeSecondsOf @15) Nothing]

-- | The whole walk: the software's page first, the pages, the graphs over
-- 'walkSpans', and the settings tree depth-first from its root, asked
-- through the function given, which returns the entry of a reply. The
-- callback warns.
walk :: (String -> IO ()) -> (Query -> IO (Maybe Entry)) -> IO ()
walk warn asking = do
  -- the page the software is read off, which the session read already,
  -- so that the capture holds it
  void (ask (SettingDetail n2SystemInfo))
  pages warn ask
  graphs walkSpans [] asking
  settings ask settingsRoot
  where
    ask = payloadAsking asking

-- | Asking for the payload of a reply.
payloadAsking :: (Query -> IO (Maybe Entry)) -> Query -> IO (Maybe Value)
payloadAsking asking q = (>>= payloadOf) <$> asking q

-- | The pages of the web interface, in the order a reader would walk them,
-- each circuit the system page lists asked its page right after it.
pages :: (String -> IO ()) -> (Query -> IO (Maybe Value)) -> IO ()
pages warn ask = do
  mapM_ ask [StatusOverview, HomeOverview, HomeDetail]
  system <- ask SystemOverview
  let letters = maybe [] heatingCircuits system
  when (null letters) (warn "the system overview lists no heating circuit")
  forM_ letters $ \l -> case circuitOfLetter l of
    Just c -> void (ask (HeatingCircuitDetail c))
    Nothing -> warn ("the system overview lists a heating circuit " <> T.unpack l <> ", not one of A to G: not asked")
  mapM_
    ask
    ( [FreshwaterDetail, PerformanceDetail, EnergyFlowOverview, StatisticOverview]
        -- the heat quantities, the runtimes, the energy management
        <> map (StatisticDetail . StatisticType) [6, 0, 3]
        <> [NotificationOverview, WeatherDetail]
    )

-- | The graphs' overview and every channel that could be plotted, then each
-- graph given, or each the overview lists where none is, over each span,
-- and last the log, which dates a restart up to the end of the graphs'
-- reads. A walk at installer level asks the log again in the settings tree.
graphs :: [Span] -> [GraphId] -> (Query -> IO (Maybe Entry)) -> IO ()
graphs spans chosen asking = do
  overview <- ask GraphOverview
  -- the channels, whether or not a graph holds them
  void (ask GraphTraverse)
  let ids = if null chosen then maybe [] graphIds overview else chosen
  sequence_ [ask (GraphDetail g s) | g <- ids, s <- spans]
  void (ask (SettingDetail n2LogHistory))
  where
    ask = payloadAsking asking

-- | Depth-first over the settings tree from the setting given.
settings :: (Query -> IO (Maybe Value)) -> SettingId -> IO ()
settings ask i = do
  menu <- ask (SettingOverview i)
  forM_ (maybe [] items menu) $ \item -> case itemStep item of
    OpenMenu j -> settings ask j
    ReadValue j -> void (ask (SettingDetail j))
    LeaveUnasked -> pure ()

-- | An item of a menu of the settings tree, as its @overview@ lists it.
data Item = Item
  { itemId :: SettingId,
    itemType :: Text,
    -- | the translation key
    itemName :: Maybe Text
  }
  deriving (Show, Eq)

-- | The items of a @setting@ @overview@'s payload; one without an id or a
-- type is left out.
items :: Value -> [Item]
items = fromMaybe [] . parseMaybe (withObject "setting" (\o -> mapMaybe (parseMaybe item) <$> o .: "items"))
  where
    item = withObject "item" $ \o -> Item <$> (SettingId <$> o .: "id") <*> o .: "type" <*> o .:? "name"

-- | What the walk does with an item.
data ItemStep
  = -- | asks its @overview@, and walks its items
    OpenMenu SettingId
  | -- | asks its @detail@
    ReadValue SettingId
  | -- | asks nothing of it
    LeaveUnasked
  deriving (Show, Eq)

-- | A menu, @sub@, is opened unless 'closedMenus' names it; an item that
-- holds a value, by 'valueItems', is read; anything else is left unasked.
itemStep :: Item -> ItemStep
itemStep (Item i kind name)
  | kind == "sub" = if maybe False (`elem` closedMenus) name then LeaveUnasked else OpenMenu i
  | kind `elem` valueItems = ReadValue i
  | otherwise = LeaveUnasked

-- | The types of the items that hold a value. Every other type is a control,
-- a button, the relay test, a recovery, or unknown: at installer level the
-- tree carries @action@, @execute@, @relaytest@, @treeview@, @vparam@ and
-- @frwaparam@ items.
valueItems :: [Text]
valueItems = ["iparam", "hparam", "info"]

-- | The menus whose purpose is to act on the machine, not to show it.
closedMenus :: [Text]
closedMenus = ["N2_RELAY_TEST", "N2_RESET_DATA"]

-- | The letters of the heating circuits a @system@ @overview@'s payload
-- lists, in its order.
heatingCircuits :: Value -> [Text]
heatingCircuits = fromMaybe [] . parseMaybe (withObject "system" (\o -> mapMaybe (parseMaybe letter) . fromMaybe [] <$> o .:? "heatingcircuit"))
  where
    letter = withObject "heatingcircuit" (.: "id")

-- | The ids of every graph a @graph@ @overview@'s payload lists, under
-- @graphs@ at any depth, in order.
graphIds :: Value -> [GraphId]
graphIds = map GraphId . sort . nub . concatMap ids . under "graphs"
  where
    ids (Array a) = mapMaybe (parseMaybe (withObject "graph" (.: "id"))) (toList a)
    ids _ = []
    under k v = case v of
      Object o -> maybe [] pure (KM.lookup k o) <> concatMap (under k) (KM.elems o)
      Array a -> concatMap (under k) (toList a)
      _ -> []

-- | Whether a capture's graphs can be read to the minute: a graph's history
-- before the controller's last restart is laid out anew, and only the log,
-- 'n2LogHistory', dates that restart.
data RestartDating
  = -- | no graph's history, so nothing to date
    NoGraphHistory
  | -- | the log answered
    RestartDated
  | -- | the user level does not reach the log: at customer level
    LogRefused
  | -- | the log was not asked, or got no reply
    LogMissing
  deriving (Show, Eq)

-- | What the entries hold of a graph's history and of the log.
restartDating :: [Entry] -> RestartDating
restartDating es
  | not (any plotted messages) = NoGraphHistory
  | any answered logReplies = RestartDated
  | any (not . answered) logReplies = LogRefused
  | otherwise = LogMissing
  where
    messages = concat [ms | Entry _ _ (Responses _ ms) <- es]
    plotted = fromMaybe False . parseMaybe (withObject "message" (\o -> o .: "graphDetail" >>= withObject "graphDetail" (\g -> not . null <$> channels g)))
    channels g = g .: "channels" :: Parser [Value]
    logQuery = SettingDetail n2LogHistory
    logReplies = mapMaybe (replyTo logQuery) (concat [ms | Entry q _ (Responses _ ms) <- es, q == logQuery])
    answered r = case r of
      Answered _ -> True
      Inaccessible _ -> False

-- | The capture: @software@, the version the walk's session read, null where
-- no request went out; @entries@, one per line, each its @request@,
-- @captured@ and @responses@, and @answered@ where a reply came, @error@
-- where none did; and @incomplete@, null where the walk got to its end, else
-- the @request@ in flight, null between two, and the @error@.
webapiCapture :: Walked SessionView -> BL.ByteString
webapiCapture w =
  BB.toLazyByteString $
    "{\"software\":"
      <> E.fromEncoding (maybe E.null_ (software . webSoftware . viewSoftware) (capturedSession w))
      <> ",\"entries\":["
      <> mconcat (intersperse "," (map (("\n" <>) . E.fromEncoding . entry) (capturedRecords w)))
      <> (if null (capturedRecords w) then "" else "\n")
      <> "],\"incomplete\":"
      <> E.fromEncoding (maybe E.null_ incomplete (capturedIncomplete w))
      <> "}\n"
  where
    entry e =
      E.pairs $
        "request" .= queryJSON (entryQuery e)
          <> E.pair "captured" (stamp (entryCaptured e))
          <> case entryReply e of
            Responses at ms -> E.pair "answered" (stamp at) <> "responses" .= ms
            NoResponse why -> "error" .= failureText why <> "responses" .= ([] :: [Value])
    incomplete i =
      E.pairs $
        "request" .= fmap queryJSON (incompleteRequest i)
          <> "error" .= causeText webTexts (incompleteCause i)

-- | The software a session read, as a person reads it.
viewText :: SessionView -> String
viewText = either unreadText (T.unpack . webVersionText) . viewSoftware

-- | How a walk's views and failures read: a failure, also one that was not
-- sent, as 'failureText' says it.
webTexts :: Texts SessionView Failure Failure
webTexts =
  Texts
    { textView = viewText,
      textOpening = failureText,
      textEndedBefore = failureText,
      textNoReply = failureText
    }
