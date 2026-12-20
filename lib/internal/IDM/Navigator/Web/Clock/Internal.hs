{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  IDM.Navigator.Web.Clock.Internal
-- Description :  The write of the controller's clock on a session, which the package does not expose
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The write "IDM.Navigator.Web.Clock" describes, on a session that runs
-- the software the table describes, so that a consumer sets the clock only
-- through its link, "IDM.Navigator.Web.Link", which sends one request at a
-- time and sends this: 'setClockOnce' sets it, or says that the hour turns
-- too soon, and 'setClockAfterTheHour' sets it once the hour has turned.
--
-- The host's local time a read is stamped with and a write names, and the
-- wait for its whole second, are those of the 'Clocks' given: a link gives
-- its own.
module IDM.Navigator.Web.Clock.Internal
  ( setClockOnce,
    setClockAfterTheHour,
  )
where

import Data.Time (LocalTime (..), TimeOfDay (..), addLocalTime, diffLocalTime, zonedTimeToLocalTime)
import IDM.Navigator.Duration (Clocks (..))
import IDM.Navigator.Web
import IDM.Navigator.Web.Change (Change (..))
import IDM.Navigator.Web.Clock
import IDM.Navigator.Web.Connection (Failure (..), Timed (..), andThen, exchange, paceOf)
import IDM.Navigator.Web.Session (Writable, answerOf, writableSession)
import IDM.Navigator.Web.Session.Internal (Session (..), askTimedWith)

-- | Set the controller's clock to the host's local time, as 'Force' says;
-- where the hour turns too soon, 'hourWait', send nothing and say when it
-- turns.
setClockOnce :: Clocks IO -> Force -> Writable -> IO (Either Failure (HourStep ClockSetting))
setClockOnce clocks force w = andThen (readOffset clocks s) $ \r -> case decided force r of
  Just c -> pure (Right (StepDone c))
  Nothing -> case hourWait (clockMargin (paceOf (sessionLink s))) r of
    Just t -> pure (Right (HourTurnsIn t))
    Nothing -> fmap (StepDone . ClockWritten) <$> writeClock clocks s (offsetOf r)
  where
    s = writableSession w

-- | 'setClockOnce' once the hour has turned after 'HourTurnsIn': on the offset
-- it reads, however close the hour.
setClockAfterTheHour :: Clocks IO -> Force -> Writable -> IO (Either Failure ClockSetting)
setClockAfterTheHour clocks force w = andThen (readOffset clocks s) $ \r -> case decided force r of
  Just c -> pure (Right c)
  Nothing -> fmap ClockWritten <$> writeClock clocks s (offsetOf r)
  where
    s = writableSession w

-- | What comes of a read without a write, if that is what comes of it.
decided :: Force -> ClockRead -> Maybe ClockSetting
decided force r = case statusUserLevel (readStatus r) of
  OtherLevel o -> Just (ClockDeclined o)
  _ -> judged force (offsetOf r)

-- | Read the status, stamped by the clocks given.
readOffset :: Clocks IO -> Session -> IO (Either Failure ClockRead)
readOffset clocks s =
  andThen (askTimedWith (localNow clocks) s StatusOverview) $ \t ->
    pure ((\st -> ClockRead st (timedSent t) (timedAnswered t)) <$> answerOf status t)

localNow :: Clocks IO -> IO LocalTime
localNow clocks = zonedTimeToLocalTime <$> local clocks

-- | Wait for the host's next whole second, send it, and read the offset
-- after. The write lands about a quarter of a second behind whatever it is
-- sent ahead of the second it names, so it is sent at that second.
writeClock :: Clocks IO -> Session -> Offset -> IO (Either Failure ClockSent)
writeClock clocks s before = do
  now <- localNow clocks
  let target = nextSecond now
  sleep clocks (diffLocalTime target now)
  exchange (sessionLink s) (SaveDateTime target) >>= \case
    Left f@(Unsent _) -> pure (Left f)
    responses -> do
      -- after a request that ended the session, this fails unsent at once
      after <- fmap offsetOf <$> readOffset clocks s
      pure (Right (ClockSent before target responses after))

-- | The first whole second at or after the time given.
nextSecond :: LocalTime -> LocalTime
nextSecond t = addLocalTime (realToFrac (fromInteger (ceiling secs) - secs)) t
  where
    secs = todSec (localTimeOfDay t)
