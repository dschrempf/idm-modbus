{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Level.Internal
-- Description :  The writes of the user level on a session, which the package does not expose
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The writes "IDM.Navigator.Web.Level" describes, on a session that runs
-- the software the table describes, so that a consumer changes the level
-- only through its link, "IDM.Navigator.Web.Link", which sends one request
-- at a time and sends these.
--
-- An entry and a renewal come in two steps: 'enterOnce' sends the code, or
-- says that the hour turns too soon, and 'enterAfterTheHour' sends it once
-- the hour has turned; 'renewOnce' and 'renewAfterTheHour' alike.
module IDM.Navigator.Web.Level.Internal
  ( enterOnce,
    enterAfterTheHour,
    renewOnce,
    renewAfterTheHour,
    leaveInstaller,
  )
where

import Data.List (find)
import IDM.Navigator.Web
import IDM.Navigator.Web.Change (Change (..), acknowledging)
import IDM.Navigator.Web.Connection (Failure (..), andThen, exchange, paceOf)
import IDM.Navigator.Web.Hour (hourMargin, untilTheHour)
import IDM.Navigator.Web.Level
import IDM.Navigator.Web.Session (Writable, writableSession)
import IDM.Navigator.Web.Session.Internal (Session (..), askNotifications, askStatus)

-- | Enter the installer level with the code of the controller's clock, from
-- customer level only; near the hour, within
-- 'IDM.Navigator.Web.Session.paceInterval' and twice
-- 'IDM.Navigator.Web.Session.pacePatience' of it, send nothing and say when
-- it turns.
--
-- The code arrives later than the clock was read, by at most the answer's
-- way back, the pause and the send.
enterOnce :: Writable -> IO (Either Failure (HourStep Entry))
enterOnce = codeOnce enterAt

-- | Renew the installer level: send the code of the controller's clock again,
-- from installer level only, near the hour as 'enterOnce'. The level is
-- never left, and the sixty minutes restart as after an entry.
renewOnce :: Writable -> IO (Either Failure (HourStep Renewal))
renewOnce = codeOnce renewAt

codeOnce :: (Session -> Status -> IO (Either Failure a)) -> Writable -> IO (Either Failure (HourStep a))
codeOnce at w = andThen (askStatus s) $ \st ->
  let left = untilTheHour (statusClock st)
   in if left > hourMargin (paceOf (sessionLink s)) then fmap StepDone <$> at s st else pure (Right (HourTurnsIn left))
  where
    s = writableSession w

-- | 'enterOnce' once the hour has turned after 'HourTurnsIn': with the
-- code of the status it reads, however close the hour.
enterAfterTheHour :: Writable -> IO (Either Failure Entry)
enterAfterTheHour = codeAfterTheHour enterAt

-- | 'renewOnce' once the hour has turned, as 'enterAfterTheHour'.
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
    Installer -> pure (Right EntryAtInstaller)
    OtherLevel o -> pure (Right (EntryDeclined o))
    Customer -> fmap EntrySent <$> sendCode s before

-- | Renew with the code of the status given, just read.
renewAt :: Session -> Status -> IO (Either Failure Renewal)
renewAt s before =
  case statusUserLevel before of
    Customer -> pure (Right RenewalAtCustomer)
    OtherLevel o -> pure (Right (RenewalDeclined o))
    Installer -> fmap RenewalSent <$> sendCode s before

-- | Send the code of the status given, at the level it read.
sendCode :: Session -> Status -> IO (Either Failure LevelSent)
sendCode s before = change s (statusUserLevel before) (SaveCode (installerCode (statusClock before)))

-- | Leave the installer level by acknowledging its notice, as the notices page
-- does, from installer level only. Only that notice: acknowledging all of
-- them would also acknowledge a fault.
leaveInstaller :: Writable -> IO (Either Failure Leave)
leaveInstaller w = andThen (askStatus s) $ \before ->
  case statusUserLevel before of
    Customer -> pure (Right LeaveAtCustomer)
    OtherLevel o -> pure (Right (LeaveDeclined (UnleavableAt o)))
    Installer -> andThen (askNotifications s) $ \standing ->
      case find ((== userLevelNotice) . notificationText) standing of
        Nothing -> pure (Right (LeaveDeclined NoNotice))
        Just notice -> fmap LeaveSent <$> change s Installer (acknowledging notice)
  where
    s = writableSession w

-- | Send a change whose answer is not known, and ask for the level after.
-- 'Left' only where the request did not go out.
change :: Session -> UserLevel -> Change -> IO (Either Failure LevelSent)
change s before c =
  exchange (sessionLink s) c >>= \case
    Left f@(Unsent _) -> pure (Left f)
    responses -> do
      -- after a request that ended the session, this fails unsent at once
      after <- fmap statusUserLevel <$> askStatus s
      pure (Right (LevelSent before after responses))
