{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  IDM.Navigator.Web.Change
-- Description :  The writes the web backend is sent, as data
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Every write this library sends, each a 'Change': the code of the
-- installer level, which "IDM.Navigator.Web.Level.Internal" saves to enter
-- or renew the level, the acknowledgement of a notice, by which it leaves
-- it, and the controller's clock, which "IDM.Navigator.Web.Clock.Internal"
-- saves. 'changeJSON' spells every one with the command @save@, and no
-- other. The package does not expose it: a write goes out only through
-- those two modules, which check the level, the clock and the software
-- first.
module IDM.Navigator.Web.Change
  ( InstallerCode (..),
    Change (..),
    acknowledging,
    changeJSON,
    changeAwaited,
    settleTime,
    clockText,
  )
where

import Data.Aeson (Value (..), (.=))
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Pair)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (LocalTime, NominalDiffTime, defaultTimeLocale, formatTime)
import IDM.Navigator.Web.Envelope (Awaited (..), Controller (..), answerKeyOf, request)
import IDM.Navigator.Web.Query (SettingId (..), n2CodeEntryExpert, n2SetDateTime)
import IDM.Navigator.Web.Status (Notification (..), NotificationCode (..), QuitType (..))

-- | The code of the installer level, which
-- 'IDM.Navigator.Web.Level.installerCode' spells.
newtype InstallerCode = InstallerCode Int
  deriving (Show, Eq)

-- | A write to the controller.
data Change
  = -- | save the code into @N2_CODE_ENTRY_EXPERT@, as the settings page does
    SaveCode InstallerCode
  | -- | acknowledge a notice, by its code, as the notices page does
    AcknowledgeNotice NotificationCode QuitType
  | -- | save the local time given into @N2_SETDATETIME@, as the date picker
    -- does
    SaveDateTime LocalTime
  deriving (Show, Eq)

-- | The acknowledgement of the notice given.
acknowledging :: Notification -> Change
acknowledging notice = AcknowledgeNotice (notificationCode notice) (notificationQuitType notice)

-- | The one command a 'Change' names.
save :: Text
save = "save"

-- | A change as its request spells it: the controller and the data.
data Saved = Saved
  { savedController :: Controller,
    savedData :: [Pair]
  }

saved :: Change -> Saved
saved c = case c of
  SaveCode (InstallerCode n) -> Saved SettingController ["settingId" .= codeEntry, "value" .= n]
  AcknowledgeNotice (NotificationCode code) q ->
    Saved NotificationController ["code" .= code, "remindMeLater" .= (q == RemindMeLater)]
  SaveDateTime t -> Saved SettingController ["settingId" .= dateTime, "value" .= clockText t]
  where
    SettingId codeEntry = n2CodeEntryExpert
    SettingId dateTime = n2SetDateTime

-- | The request of a change, the only way this module builds one.
changeJSON :: Change -> Value
changeJSON c = request (savedController (saved c)) save (savedData (saved c))

-- | How the reply to a change is told: a save of the clock is answered
-- under its key, @settingSave@; what a code or an acknowledgement is
-- answered with is not known, so whatever arrives in 'settleTime' is kept.
changeAwaited :: Change -> Awaited
changeAwaited c = case c of
  SaveCode _ -> Collecting settleTime
  AcknowledgeNotice _ _ -> Collecting settleTime
  SaveDateTime _ -> Until answered
  where
    answered v = case v of
      Object o -> KM.member (answerKeyOf (savedController (saved c)) save) o
      _ -> False

-- | How long to listen after a change of the level before asking for the
-- level. The web interface asks for the notifications a second after
-- acknowledging one.
settleTime :: NominalDiffTime
settleTime = 1

-- | A local time as the web interface's date picker sends it: to the
-- millisecond, which it leaves at zero, and a literal @Z@ that does not
-- mean UTC.
clockText :: LocalTime -> Text
clockText = T.pack . formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%S.000Z"
