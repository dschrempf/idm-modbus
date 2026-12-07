{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Level
-- Description :  Opening and closing the Fachmann level
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The only writes this library sends, and the two the web interface itself
-- sends to change the user level. They change no setting of the machine, but
-- they do change what the controller shows, on its display as well as here,
-- and the level is the controller's, not the connection's: it holds until it
-- is closed again or the controller ends it, sixty minutes from the entry,
-- however often it was read meanwhile
-- (@doc/verification/2026-11-09-heating-run-as-on-1574.md@).
--
-- Entering saves the code of the hour into the settings item
-- @N2_CODE_ENTRY_EXPERT@, of type @actioncode@, as the settings page does.
-- Leaving acknowledges the notice the controller raises while the level is
-- open; the web interface has no other way out.
--
-- Both go only to a controller running the software the table describes,
-- which 'IDM.Navigator.Web.Session.writable' checks.
--
-- A 'Left' of either says that nothing was sent.
-- Once the request is tried, the result is a 'Sent', which says what came
-- of it, a failure included.
module IDM.Navigator.Web.Level
  ( fachmannCode,
    Entry (..),
    Exit (..),
    Sent (..),
    enterFachmann,
    EntryStep (..),
    enterOnce,
    enterAfterTheHour,
    leaveFachmann,
    settleMicroseconds,
  )
where

import Control.Concurrent (threadDelay)
import Data.Aeson (Value, object, (.=))
import Data.List (find)
import Data.Text (Text)
import Data.Time (LocalTime (..), TimeOfDay (..), toGregorian)
import IDM.Navigator.Web
import IDM.Navigator.Web.Connection (Failure (..), Pace (..), andThen, drain, paceOf)
import IDM.Navigator.Web.Session (Writable, askNotifications, askStatus, writableSession)
import IDM.Navigator.Web.Session.Internal (Session (..))

-- | The code of the Fachmann level, from the controller's clock: the last
-- digit of the hour, the first digit of the hour, and the last digits of the
-- year, the month and the day. 2026-09-29 15:52 gives 51699. The web interface
-- sends it as a number, so a leading zero is lost: 10:16 on 2022-09-14 gives
-- 1294. The code changes on the hour.
fachmannCode :: LocalTime -> Int
fachmannCode t = foldl (\acc digit -> acc * 10 + digit) 0 [h `mod` 10, h `div` 10, fromInteger (y `mod` 10), m `mod` 10, d `mod` 10]
  where
    (y, m, d) = toGregorian (localDay t)
    h = todHour (localTimeOfDay t)

-- | What 'enterFachmann' came to.
data Entry
  = -- | nothing was sent
    AlreadyFachmann
  | -- | a level neither Kunde nor Fachmann. Nothing was sent: what the code
    -- does there is unknown.
    EntryDeclined Int
  | EntrySent Sent
  deriving (Show, Eq)

-- | What 'leaveFachmann' came to.
data Exit
  = -- | nothing was sent
    AlreadyCustomer
  | -- | a level neither Kunde nor Fachmann. Nothing was sent: what
    -- acknowledging the notice does there is unknown.
    ExitDeclined Int
  | -- | Fachmann without the notice that would close it. Nothing was sent.
    NoNotice
  | ExitSent Sent
  deriving (Show, Eq)

-- | A request to change the level that went out, or may have, with the
-- level by the controller's own account before and after.
data Sent = Sent
  { sentBefore :: UserLevel,
    -- | the level read after the request, or why it was not: a request
    -- that ended the session leaves it unread
    sentAfter :: Either Failure UserLevel,
    -- | what arrived before the level was asked for again, possibly
    -- nothing, or the failure that ended the session in the request
    sentResponses :: Either Failure [Value]
  }
  deriving (Show, Eq)

-- | Enter the Fachmann level with the code of the controller's clock, from
-- Kunde only. Near the hour it waits for the hour to turn first, at most
-- 'paceIntervalMicroseconds' and twice 'pacePatienceMicroseconds'.
enterFachmann :: Writable -> IO (Either Failure Entry)
enterFachmann w = andThen (enterOnce w) $ \case
  HourTurnsIn t -> threadDelay (ceiling (t * 1e6)) >> enterAfterTheHour w
  EntryDone e -> pure (Right e)

-- | What 'enterOnce' came to.
data EntryStep
  = -- | the hour turns in the seconds given, too soon for a code spelled from
    -- the status just read: it could arrive after the hour, when it is the
    -- previous hour's. Nothing was sent; 'enterAfterTheHour' sends it once
    -- the hour has turned.
    HourTurnsIn Double
  | EntryDone Entry
  deriving (Show, Eq)

-- | 'enterFachmann' without its wait for the hour, so that a caller that
-- shares the session waits without holding it.
--
-- The code arrives later than the clock was read, by at most the answer's
-- way back, the pause and the send.
enterOnce :: Writable -> IO (Either Failure EntryStep)
enterOnce w = andThen (askStatus s) $ \st ->
  let left = untilTheHour (statusClock st)
   in if left > margin then fmap EntryDone <$> enterAt s st else pure (Right (HourTurnsIn left))
  where
    s = writableSession w
    Pace {paceIntervalMicroseconds = interval, pacePatienceMicroseconds = patience} = paceOf (sessionLink s)
    margin = fromIntegral (interval + 2 * patience) / 1e6

-- | 'enterFachmann' once the hour has turned after 'HourTurnsIn': with the
-- code of the status it reads, however close the hour.
enterAfterTheHour :: Writable -> IO (Either Failure Entry)
enterAfterTheHour w = andThen (askStatus s) (enterAt s)
  where
    s = writableSession w

-- | Enter with the code of the status given, just read.
enterAt :: Session -> Status -> IO (Either Failure Entry)
enterAt s before =
  case statusUserLevel before of
    Fachmann -> pure (Right AlreadyFachmann)
    OtherLevel n -> pure (Right (EntryDeclined n))
    Customer ->
      fmap EntrySent
        <$> change
          s
          Customer
          ( object
              [ "controller" .= ("setting" :: Text),
                "command" .= ("save" :: Text),
                "data" .= object ["settingId" .= codeEntry, "value" .= fachmannCode (statusClock before)]
              ]
          )
  where
    SettingId codeEntry = n2CodeEntryExpert

-- | Seconds until the clock reaches the next full hour.
untilTheHour :: LocalTime -> Double
untilTheHour t = 3600 - realToFrac (fromIntegral (todMin tod * 60) + todSec tod)
  where
    tod = localTimeOfDay t

-- | Leave the Fachmann level by acknowledging its notice, as the notices page
-- does, from Fachmann only. Only that notice: acknowledging all of them would
-- also acknowledge a fault.
leaveFachmann :: Writable -> IO (Either Failure Exit)
leaveFachmann w = andThen (askStatus s) $ \before ->
  case statusUserLevel before of
    Customer -> pure (Right AlreadyCustomer)
    OtherLevel n -> pure (Right (ExitDeclined n))
    Fachmann -> andThen (askNotifications s) $ \standing ->
      case find ((== userLevelNotice) . notificationText) standing of
        Nothing -> pure (Right NoNotice)
        Just notice ->
          fmap ExitSent
            <$> change
              s
              Fachmann
              ( object
                  [ "controller" .= ("notification" :: Text),
                    "command" .= ("save" :: Text),
                    "data"
                      .= object
                        [ "code" .= code (notificationCode notice),
                          "remindMeLater" .= (notificationQuitType notice == 2)
                        ]
                  ]
              )
  where
    s = writableSession w
    code (NotificationCode c) = c

-- | Send a request whose answer is not known, and ask for the level after.
-- 'Left' only where the request did not go out.
change :: Session -> UserLevel -> Value -> IO (Either Failure Sent)
change s before request =
  drain (sessionLink s) request settleMicroseconds >>= \case
    Left f@(Unsent _) -> pure (Left f)
    responses -> do
      -- after a request that ended the session, this fails unsent at once
      after <- fmap statusUserLevel <$> askStatus s
      pure (Right (Sent before after responses))

-- | How long to listen after a change before asking for the level. The web
-- interface asks for the notifications a second after acknowledging one.
settleMicroseconds :: Int
settleMicroseconds = 1000000
