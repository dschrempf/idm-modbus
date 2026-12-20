{-# LANGUAGE OverloadedStrings #-}

-- |
-- Module      :  Texts
-- Description :  What idm-web prints for a person, apart from the capture's lines
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Texts
  ( noLock,
    heldByOthers,
    softwareLine,
    mismatch,
    unleavableText,
    offsetText,
    seconds,
    minutes,
    renderSetting,
    unansweredText,
    modeText,
    reasonText,
    undatedWarning,
    notRenewedText,
    notLeftText,
    skipText,
    unwritableText,
    notHeldText,
  )
where

import Data.Aeson (encode)
import qualified Data.ByteString.Lazy.Char8 as BL
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime)
import qualified IDM.Navigator.Capture.Walk as Walk
import IDM.Navigator.Capture.Web (declined, failureText, levelText, nothingSent, unreadAfter, unreadText)
import IDM.Navigator.Software (Mismatch, WebVersion (..), mismatchText)
import IDM.Navigator.Table (navigator10Software)
import IDM.Navigator.Web.Clock (Offset (..))
import IDM.Navigator.Web.Installer (NotHeld (..), NotLeft (..), NotRenewed (..))
import IDM.Navigator.Web.Level (Unleavable (..))
import IDM.Navigator.Web.Link (SkipReason (..))
import IDM.Navigator.Web.Operation (OperationMode (..), Reason (..), reasonKey)
import IDM.Navigator.Web.Query (SettingId (..))
import IDM.Navigator.Web.Session (SessionView, Unread, viewWritable)
import IDM.Navigator.Web.Setting (Choice (..), InfoRow (..), InfoValue (..), ParameterId (..), Setting (..), SettingValue (..))
import IDM.Navigator.Web.Status (UserLevel (..), userLevelNotice)
import Text.Printf (printf)

noLock :: String
noLock = "XDG_RUNTIME_DIR is not set: no place for the lock of the installer level"

heldByOthers :: String
heldByOthers = "another program on this host holds the installer level"

softwareLine :: Either Unread WebVersion -> String
softwareLine = either (("not read: " <>) . unreadText) (T.unpack . webVersionText)

mismatch :: Mismatch Unread WebVersion -> String
mismatch = T.unpack . mismatchText (T.pack . unreadText) webVersionText navigator10Software

unleavableText :: Unleavable -> String
unleavableText u = case u of
  UnleavableAt o -> "user level " <> levelText (OtherLevel o) <> ": only " <> levelText Installer <> " is left"
  NoNotice -> "user level " <> levelText Installer <> ", but no " <> T.unpack userLevelNotice <> " notice to acknowledge"

offsetText :: Offset -> String
offsetText o = printf "%+.2f to %+.2f s" (double (offsetLow o)) (double (offsetHigh o))
  where
    double = realToFrac :: NominalDiffTime -> Double

seconds :: NominalDiffTime -> String
seconds t = show (round t :: Int) <> " s"

minutes :: NominalDiffTime -> String
minutes t = show (round (t / 60) :: Int) <> " min"

renderSetting :: Setting -> String
renderSetting st = header <> body (settingValue st)
  where
    SettingId i = settingId st
    header = printf "%s %s%s\n" i (settingName st) (maybe "" (\(ParameterId p) -> " " <> T.unpack p) (settingParameter st))
    body v = case v of
      SettingFloat x -> printf "  %s\n" (show x)
      SettingInt n -> printf "  %d\n" n
      SettingBool b -> printf "  %s\n" (show b)
      SettingChoice (ChoiceIndex n) -> printf "  choice %d\n" n
      SettingChoice (ChoiceKey k) -> printf "  choice %s\n" k
      SettingInfo rows -> concatMap row rows
      -- the whole detail, so a type can be read before it has a parser
      SettingOther kind whole -> printf "  (type %s, not read)\n  %s\n" kind (T.unpack (TE.decodeUtf8 (BL.toStrict (encode whole))))
    row r = case r of
      InfoReading d l x u -> printf "  %-9s %-40s %10s %s\n" (maybe "" T.unpack d) l (infoText x) u
      InfoCells cs -> "  " <> T.unpack (T.intercalate " | " cs) <> "\n"
    infoText (InfoNumber x) = show x
    infoText (InfoText t) = T.unpack t

-- | Why a setting's @detail@ got no answer, as doc/web-backend.md, "The
-- protocol", says.
unansweredText :: SettingId -> String
unansweredText (SettingId i) =
  T.unpack i <> ": no answer in time; the controller answers no detail of a menu, nor of an id its settings tree lacks: --walk " <> T.unpack i <> " walks a menu"

modeText :: OperationMode -> String
modeText m = case m of
  OtherMode n -> "mode " <> show n
  _ -> show m

-- | The key, or the value of a bit that has none.
reasonText :: Reason -> String
reasonText r = case r of
  Unnamed b -> "bit " <> show b
  _ -> maybe (show r) T.unpack (reasonKey r)

-- | The warning where a capture's graphs cannot be read to the minute.
undatedWarning :: Walk.RestartDating -> Maybe String
undatedWarning d = case d of
  Walk.NoGraphHistory -> Nothing
  Walk.RestartDated -> Nothing
  Walk.LogRefused -> Just (warning "the controller refused N2_LOG_HISTORY, which it shows at installer level only")
  Walk.LogMissing -> Just (warning "no reply of N2_LOG_HISTORY")
  where
    warning why = "warning: the capture holds graphs but " <> why <> ", so it cannot date the controller's last restart; a graph is exact only back to it (doc/web-backend.md, \"Graphs\")"

notRenewedText :: NotRenewed SessionView -> String
notRenewedText n = case n of
  RenewalSkipped why -> skipText why
  RenewalUnread failure -> failureText failure

notLeftText :: NotLeft SessionView -> String
notLeftText n = case n of
  LeaveToOthers -> heldByOthers
  LeaveSkipped why -> skipText why
  Unleavable u -> unleavableText u
  LeaveFailed failure -> nothingSent failure
  LeaveUnreadAfter failure -> unreadAfter failure
  LeaveUnchanged level -> "user level " <> levelText level <> ", the level did not change"

skipText :: SkipReason SessionView -> String
skipText why = case why of
  NoSession -> "no session"
  NotWritableOn v -> unwritableText v

-- | Why a session may not write or change the user level: the program's
-- own refusal, not the controller's.
unwritableText :: SessionView -> String
unwritableText v =
  "this program changes the user level and writes only on the software its table describes: "
    <> either mismatch (const "the session runs other software than the table describes") (viewWritable v)

notHeldText :: NotHeld SessionView -> String
notHeldText n = case n of
  UnheldNotOpened failure -> "no session: " <> failureText failure
  UnheldNoSession -> "no session"
  UnheldUnread failure -> failureText failure
  UnheldUnwritable v -> either (("refused, nothing sent: " <>) . mismatch) (const "refused, nothing sent") (viewWritable v)
  UnheldAt o -> declined o
