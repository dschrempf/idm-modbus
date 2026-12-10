{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Level
-- Description :  Opening, renewing and closing the Fachmann level
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The only writes this library sends: the two the web interface itself
-- sends to change the user level, and the entry sent again at Fachmann to
-- renew it. They change no setting of the machine, but they do change what
-- the controller shows, on its display as well as here, and the level is
-- the controller's, not the connection's: it holds until it is closed again
-- or the controller ends it, sixty minutes from the last entry, however
-- often it was read meanwhile
-- (@doc/verification/2026-11-09-heating-run-as-on-1574.md@). An entry sent
-- at Fachmann restarts the sixty minutes
-- (@doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md@):
-- 'enterFachmann' sends the code from Kunde only, 'renewFachmann' from
-- Fachmann only.
--
-- Entering and renewing save the code of the hour into the settings item
-- @N2_CODE_ENTRY_EXPERT@, of type @actioncode@, as the settings page does.
-- Leaving acknowledges the notice the controller raises while the level is
-- open; the web interface has no other way out.
--
-- All three go only to a controller running the software the table describes,
-- which 'IDM.Navigator.Web.Session.writable' checks.
--
-- A 'Left' of any of them says that nothing was sent.
-- Once the request is tried, the result is a 'LevelSent', which says what came
-- of it, a failure included.
module IDM.Navigator.Web.Level
  ( fachmannCode,
    Entry (..),
    Renewal (..),
    Exit (..),
    LevelSent (..),
    enterFachmann,
    renewFachmann,
    EntryStep (..),
    enterOnce,
    enterAfterTheHour,
    renewOnce,
    renewAfterTheHour,
    leaveFachmann,
    settleTime,
  )
where

import Data.Aeson (Value, object, (.=))
import Data.List (find)
import Data.Text (Text)
import Data.Time (LocalTime (..), NominalDiffTime, TimeOfDay (..), toGregorian)
import IDM.Navigator.Duration (delayFor)
import IDM.Navigator.Web
import IDM.Navigator.Web.Connection (Failure (..), Pace (..), andThen, drain, paceOf)
import IDM.Navigator.Web.Session (Writable, askNotifications, askStatus, writableSession)
import IDM.Navigator.Web.Session.Internal (Session (..))
import IDM.Navigator.Web.Types (Entry (..), Exit (..), LevelSent (..), Renewal (..))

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

-- | Enter the Fachmann level with the code of the controller's clock, from
-- Kunde only. Near the hour it waits for the hour to turn first, at most
-- 'paceInterval' and twice 'pacePatience'.
enterFachmann :: Writable -> IO (Either Failure Entry)
enterFachmann w = waitingForTheHour (enterOnce w) (enterAfterTheHour w)

-- | Send the code of the controller's clock again at Fachmann, from
-- Fachmann only, which restarts the sixty minutes as an entry from Kunde
-- does. Near the hour it waits as 'enterFachmann' does.
renewFachmann :: Writable -> IO (Either Failure Renewal)
renewFachmann w = waitingForTheHour (renewOnce w) (renewAfterTheHour w)

waitingForTheHour :: IO (Either Failure (EntryStep a)) -> IO (Either Failure a) -> IO (Either Failure a)
waitingForTheHour once afterTheHour = andThen once $ \case
  HourTurnsIn t -> delayFor t >> afterTheHour
  EntryDone e -> pure (Right e)

-- | What 'enterOnce' or 'renewOnce' came to.
data EntryStep a
  = -- | the hour turns in the time given, too soon for a code spelled from
    -- the status just read: it could arrive after the hour, when it is the
    -- previous hour's. Nothing was sent; 'enterAfterTheHour' or
    -- 'renewAfterTheHour' sends it once the hour has turned.
    HourTurnsIn NominalDiffTime
  | EntryDone a
  deriving (Show, Eq)

-- | 'enterFachmann' without its wait for the hour, so that a caller that
-- shares the session waits without holding it.
--
-- The code arrives later than the clock was read, by at most the answer's
-- way back, the pause and the send.
enterOnce :: Writable -> IO (Either Failure (EntryStep Entry))
enterOnce = codeOnce enterAt

-- | 'renewFachmann' without its wait for the hour, as 'enterOnce'.
renewOnce :: Writable -> IO (Either Failure (EntryStep Renewal))
renewOnce = codeOnce renewAt

codeOnce :: (Session -> Status -> IO (Either Failure a)) -> Writable -> IO (Either Failure (EntryStep a))
codeOnce at w = andThen (askStatus s) $ \st ->
  let left = untilTheHour (statusClock st)
   in if left > margin then fmap EntryDone <$> at s st else pure (Right (HourTurnsIn left))
  where
    s = writableSession w
    Pace {paceInterval = interval, pacePatience = patience} = paceOf (sessionLink s)
    margin = interval + 2 * patience

-- | 'enterFachmann' once the hour has turned after 'HourTurnsIn': with the
-- code of the status it reads, however close the hour.
enterAfterTheHour :: Writable -> IO (Either Failure Entry)
enterAfterTheHour = codeAfterTheHour enterAt

-- | 'renewFachmann' once the hour has turned, as 'enterAfterTheHour'.
renewAfterTheHour :: Writable -> IO (Either Failure Renewal)
renewAfterTheHour = codeAfterTheHour renewAt

codeAfterTheHour :: (Session -> Status -> IO (Either Failure a)) -> Writable -> IO (Either Failure a)
codeAfterTheHour at w = andThen (askStatus s) (at s)
  where
    s = writableSession w

-- | Enter with the code of the status given, just read.
enterAt :: Session -> Status -> IO (Either Failure Entry)
enterAt s before =
  case statusUserLevel before of
    Fachmann -> pure (Right AlreadyFachmann)
    OtherLevel o -> pure (Right (EntryDeclined o))
    Kunde -> fmap EntrySent <$> sendCode s before

-- | Renew with the code of the status given, just read.
renewAt :: Session -> Status -> IO (Either Failure Renewal)
renewAt s before =
  case statusUserLevel before of
    Kunde -> pure (Right RenewalAtKunde)
    OtherLevel o -> pure (Right (RenewalDeclined o))
    Fachmann -> fmap RenewalSent <$> sendCode s before

-- | Send the code of the status given, at the level it read.
sendCode :: Session -> Status -> IO (Either Failure LevelSent)
sendCode s before =
  change
    s
    (statusUserLevel before)
    ( object
        [ "controller" .= ("setting" :: Text),
          "command" .= ("save" :: Text),
          "data" .= object ["settingId" .= codeEntry, "value" .= fachmannCode (statusClock before)]
        ]
    )
  where
    SettingId codeEntry = n2CodeEntryExpert

-- | The time until the clock reaches the next full hour.
untilTheHour :: LocalTime -> NominalDiffTime
untilTheHour t = 3600 - realToFrac (fromIntegral (todMin tod * 60) + todSec tod)
  where
    tod = localTimeOfDay t

-- | Leave the Fachmann level by acknowledging its notice, as the notices page
-- does, from Fachmann only. Only that notice: acknowledging all of them would
-- also acknowledge a fault.
leaveFachmann :: Writable -> IO (Either Failure Exit)
leaveFachmann w = andThen (askStatus s) $ \before ->
  case statusUserLevel before of
    Kunde -> pure (Right AlreadyKunde)
    OtherLevel o -> pure (Right (ExitDeclined o))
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
change :: Session -> UserLevel -> Value -> IO (Either Failure LevelSent)
change s before request =
  drain (sessionLink s) request settleTime >>= \case
    Left f@(Unsent _) -> pure (Left f)
    responses -> do
      -- after a request that ended the session, this fails unsent at once
      after <- fmap statusUserLevel <$> askStatus s
      pure (Right (LevelSent before after responses))

-- | How long to listen after a change before asking for the level. The web
-- interface asks for the notifications a second after acknowledging one.
settleTime :: NominalDiffTime
settleTime = 1
