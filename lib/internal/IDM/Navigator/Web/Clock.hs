-- |
-- Module      :  IDM.Navigator.Web.Clock
-- Description :  Setting the controller's clock to the host's: what decides it and what it came to
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The controller's clock runs its own course and gains about half a second
-- a day; nothing on the controller sets it (@doc/web-backend.md@). A write
-- sets it to the host's local time, with the @setting@\/@save@ of
-- @N2_SETDATETIME@ the web interface sends: the local time with a literal
-- @Z@, which the controller takes as local time. Such a write takes at
-- customer level, lands about a quarter of a second behind, and leaves no
-- notice, no line in the log, and the end of an installer level where it was
-- (@doc/verification/2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone.md@).
--
-- When to set it is the caller's choice. A write reads the offset first
-- and writes only where it is past 'clockThreshold' and within
-- 'clockBound', so that a host whose own clock is off does not set the
-- controller's wrong, unless 'Forced'. It goes only to a controller running
-- the software the table describes, which
-- 'IDM.Navigator.Web.Session.writable' checks, and at customer or installer
-- level only.
--
-- The code of the installer level is spelled from the controller's clock,
-- so a write that moves it across the hour would make the code that
-- another program just spelled the previous hour's: the write waits where
-- the hour turns too soon on either clock, as an entry or a renewal does
-- ('hourWait'), by a margin that adds the write's own time to theirs
-- ('clockMargin'). So it comes in two steps, as an entry does.
--
-- What a write of the clock came to, and its decisions and its request,
-- but no way to send it: a program sets the clock through its link, whose
-- 'IDM.Navigator.Web.Link.setClock' waits between the two steps with the
-- session released, and stamps a read and names a write by the host's local
-- time of its 'IDM.Navigator.Web.Link.Clocks'. The write on a session is in
-- the private "IDM.Navigator.Web.Clock.Internal".
--
-- A 'Left' says that nothing was sent. Once the write is tried, the result
-- is a 'ClockSent', which says what came of it, a failure included.
module IDM.Navigator.Web.Clock
  ( -- * The offset
    Offset (..),
    ClockRead (..),
    offsetOf,

    -- * Setting the clock
    clockThreshold,
    clockBound,
    Force (..),
    ClockSetting (..),
    ClockSent (..),
    HourStep (..),

    -- * Its decisions and its request
    judged,
    clockMargin,
    hourWait,
    clockRequest,
    clockText,
  )
where

import Data.Aeson (Value)
import Data.Time (LocalTime (..), NominalDiffTime, TimeOfDay (..), diffLocalTime)
import IDM.Navigator.Web
import IDM.Navigator.Web.Change (Change (..), changeJSON, clockText)
import IDM.Navigator.Web.Connection (Failure (..), Pace (..))
import IDM.Navigator.Web.Hour (HourStep (..), hourMargin, untilTheHour)

-- | The controller's clock less the host's local time, as a status read
-- bounds it.
data Offset = Offset
  { offsetLow :: NominalDiffTime,
    offsetHigh :: NominalDiffTime
  }
  deriving (Show, Eq)

-- | A status read, stamped with the host's local time.
data ClockRead = ClockRead
  { readStatus :: Status,
    -- | just before the request was sent
    readSent :: LocalTime,
    -- | just after the answer arrived
    readAnswered :: LocalTime
  }
  deriving (Show, Eq)

-- | The offset a status read bounds. The status counts whole seconds, so
-- while the read was on its way the controller's clock stood at its second
-- or less than a second after it.
offsetOf :: ClockRead -> Offset
offsetOf r = Offset (diffLocalTime c (readAnswered r)) (diffLocalTime c (readSent r) + 1)
  where
    c = statusClock (readStatus r)

-- | An offset the clock is left at: a read bounds it to about a second,
-- the write sets it to about a quarter of a second, and the clock gains
-- this in about ten days.
clockThreshold :: NominalDiffTime
clockThreshold = 5

-- | An offset past which the host's clock is as likely to be wrong as the
-- controller's, as an hour of daylight saving time is: hacs-idm-hpweb
-- leaves one past 35 minutes alone too.
clockBound :: NominalDiffTime
clockBound = 35 * 60

-- | Whether the offset decides the write.
data Force
  = -- | write only where the offset is surely past 'clockThreshold' and
    -- within 'clockBound'
    Judged
  | -- | write whatever the offset
    Forced
  deriving (Show, Eq)

-- | What a write of the clock came to.
data ClockSetting
  = -- | possibly within 'clockThreshold'; nothing was sent
    ClockWithin Offset
  | -- | possibly past 'clockBound'; nothing was sent
    ClockBeyond Offset
  | -- | a level neither customer nor installer. Nothing was sent: what the
    -- write does there is unknown.
    ClockDeclined OtherLevel
  | ClockWritten ClockSent
  deriving (Show, Eq)

-- | A write of the clock that went out, or may have.
data ClockSent = ClockSent
  { -- | the offset read before the write
    clockBefore :: Offset,
    -- | the host's local time the write named, a whole second, sent at
    -- that second
    clockTarget :: LocalTime,
    -- | the answer, or the failure that ended the session in the request
    clockResponses :: Either Failure [Value],
    -- | the offset read after the write, or why it was not: a request that
    -- ended the session leaves it unread
    clockAfter :: Either Failure Offset
  }
  deriving (Show, Eq)

-- | What comes of an offset without a write, if that is what comes of it.
judged :: Force -> Offset -> Maybe ClockSetting
judged Forced _ = Nothing
judged Judged o
  | offsetHigh o > clockBound || offsetLow o < negate clockBound = Just (ClockBeyond o)
  | offsetLow o > clockThreshold || offsetHigh o < negate clockThreshold = Nothing
  | otherwise = Just (ClockWithin o)

-- | How close to the hour a status read is too close for the write of the
-- clock it decides: the write lands up to the pause after the answer, a
-- second's wait for the host's next whole second and 'pacePatience' after
-- it, and a code another program spelled just before it may arrive
-- 'hourMargin' after that.
clockMargin :: Pace -> NominalDiffTime
clockMargin p = paceInterval p + 1 + pacePatience p + hourMargin p

-- | How long to wait for the hour before a write the read decides, given
-- the margin, 'clockMargin', if it must wait. Within 'clockBound' the write waits where the two clocks
-- stand in different hours or either is within the margin of the next,
-- until the one behind has turned it. Past the bound, where only
-- 'Forced' writes, the write moves the controller's hour anyway, and it
-- waits only where either clock is within the margin of the next hour.
hourWait :: NominalDiffTime -> ClockRead -> Maybe NominalDiffTime
hourWait margin r
  | abs (diffLocalTime ctrl host) >= clockBound = case filter (<= margin) [untilTheHour ctrl, untilTheHour host] of
      [] -> Nothing
      ts -> Just (maximum ts)
  | hourOf ctrl /= hourOf host || untilTheHour ahead <= margin = Just (untilTheHour behind)
  | otherwise = Nothing
  where
    ctrl = statusClock (readStatus r)
    host = readAnswered r
    behind = min ctrl host
    ahead = max ctrl host
    hourOf t = (localDay t, todHour (localTimeOfDay t))

-- | The request that sets the clock to the local time given, answered
-- under @settingSave@.
clockRequest :: LocalTime -> Value
clockRequest = changeJSON . SaveDateTime
