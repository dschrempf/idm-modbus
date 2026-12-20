{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeApplications #-}

-- |
-- Module      :  IDM.Navigator.Runtable
-- Description :  A run's captures lined up by time: what was written, what the controller read, what it did
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- One row per round of an @idm-dump --watch@: every address the watch runReads,
-- the mean of 74 over the window the controller averages it over (@PV011@,
-- 2 minutes by default), and, given a webwatch of 6245 and 10263, the
-- compressor's speed and motor power and the PV page's forecast. A webwatch
-- with @--reason@ adds the heat pump's @operationMode@ and the bits of its
-- @info@, joined by @+@, whose names per mode "IDM.Navigator.Web" states. A
-- webwatch with level lines, from @idm-web --watch --installer@, adds the
-- user level each round was read at, @-@ after an entry that failed with an
-- error, and from a read of the level that failed until the next one
-- answered; in a round not known to be at installer level, 6245 has no answer,
-- and its speed and power are @-@ rather than the last ones read. A request
-- of the webwatch that failed shows @error@ for what it asks, as a failed
-- read does, until the next answer. A request's cells are its @reply@'s, as
-- its line records it, never those of a message that arrived before it.
--
-- The run is a watch or the drive file of @idm-drive@, which holds the same
-- read lines and an event line wherever the drive did something. A drive
-- file's writes of 74 are its @write@ events that went out, and the export
-- of a @pv@ phase, the PV less 4122, goes in an @export@ column beside the
-- @written@ value, which the bounds may have clamped; both are in the row of
-- the round whose 4122 they were computed from. A round the drive did not
-- step for its mark, an @unstepped@ line, reads @paused@ in @written@.
-- Where the run reads every alarm code, an @outage@ column after them gives
-- each round's mark, as 'outageFrom' states it from the round's reads of
-- them. A read that failed shows its status, @exception@ where the
-- controller refused the address and @error@ where the read went wrong, rather than the last value read. The mean is of
-- what 74 held: from each read of 74 that answered, and from each write, of a
-- drive file or of a @drivepv.py@ log ('LoggedWrite'), at the time it went
-- out, until the next read; a write that did not stick at the value its
-- read-back found. Where the run does not read 74, it is the mean of the
-- writes alone. It is @-@ over a window that holds a write that failed after
-- it went out, until the next read or write, since that write may have taken
-- effect.
--
-- It reproduces the table of @doc\/verification\/2026-11-06-pv-surplus-loop.md@
-- to within one round of the watch.
module IDM.Navigator.Runtable
  ( -- * The table
    Options (..),
    Rows (..),
    defaultMean,
    Run (..),
    Refusal (..),
    refusalText,
    runtable,
    heldAfter,

    -- * Reading the captures
    jsonLines,
    LoggedWrite (..),
    parseWriteLog,
  )
where

import qualified Data.Aeson as A
import Data.Aeson.Types (Parser, parseEither)
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.Char (isSpace)
import Data.Foldable (toList)
import Data.List (isPrefixOf, minimumBy, nub, sortOn, tails)
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Ord (comparing)
import Data.Scientific (base10Exponent, coefficient, toRealFloat)
import Data.Sequence (Seq)
import qualified Data.Sequence as Seq
import qualified Data.Text as T
import Data.Time
import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Capture (LineRead (..), Raw (..), Status (..), WatchLine (..))
import IDM.Navigator.Capture.Fields (statusName)
import IDM.Navigator.Capture.Web (LevelLine (..), LineReply (..), RequestLine (..), WebLine (..), levelText)
import IDM.Navigator.Duration (PositiveSeconds, positiveSecondsOf, toDuration)
import IDM.Navigator.Named (NoticeCode (..))
import IDM.Navigator.Register (Register (..), Value (..), asWritten)
import IDM.Navigator.Rounds (alarmCodes, outageFrom)
import IDM.Navigator.Schedule.Log (Delivery (..), DriveLine (..), Entry (..), WriteOutcome (..), outageText)
import IDM.Navigator.Schedule.Step (Computation (..))
import qualified IDM.Navigator.Table as Table
import IDM.Navigator.Target (Target (..), targetRegister)
import IDM.Navigator.Web.Operation (Operation (..), operation, operationModeNumber, reasonBit)
import IDM.Navigator.Web.Query (Query (..), Response (..), SettingId (..), replyTo)
import IDM.Navigator.Web.Setting (InfoRow (..), InfoValue (..), Setting (..), SettingValue (..), setting)
import IDM.Navigator.Web.Status (UserLevel (..))
import Text.Read (readMaybe)

-- | What the table is asked for.
data Options = Options
  { -- | the window of 74's mean
    optionMean :: PositiveSeconds,
    -- | the rows from the first time the run reaches this time of day
    optionFrom :: Maybe TimeOfDay,
    -- | the rows to the first time the run reaches this time of day after
    -- 'optionFrom', so that a run may pass midnight
    optionTo :: Maybe TimeOfDay,
    optionRows :: Rows
  }
  deriving (Show, Eq)

-- | Which of the rows the table prints.
data Rows
  = AllRows
  | -- | the newest only, as a status line while a run goes on
    LastRow
  deriving (Show, Eq)

-- | @PV011@'s default, 2 minutes.
defaultMean :: PositiveSeconds
defaultMean = positiveSecondsOf @120

-- | A run's captures.
data Run = Run
  { -- | a watch, or a drive file
    runLines :: [DriveLine],
    -- | a webwatch
    runWeb :: [WebLine],
    -- | the writes of a @drivepv.py@ log
    runWrites :: Maybe [LoggedWrite]
  }
  deriving (Show)

-- | Why there is no table.
data Refusal
  = -- | a drive file holds its own writes
    WritesBesideDrive
  deriving (Show, Eq)

refusalText :: Refusal -> String
refusalText r = case r of
  WritesBesideDrive -> "--writes is for a drivepv.py log; a drive file holds its own writes"

-- | A write of 74 a @drivepv.py@ log records, by the time of day it was
-- written and the value.
data LoggedWrite = LoggedWrite TimeOfDay Double
  deriving (Show, Eq)

-- | The writes of 74 of a @drivepv.py@ log: the lines
-- @HH:MM:SS 74 … wrote VALUE;@.
parseWriteLog :: String -> [LoggedWrite]
parseWriteLog = mapMaybe written . lines
  where
    written l = do
      let (clock, rest) = splitAt 8 l
      t <- parseTimeM False defaultTimeLocale "%H:%M:%S" clock
      _ <- if all twoDigits [take 2 clock, take 2 (drop 3 clock), drop 6 clock] then Just () else Nothing
      after <- stripped " 74 " rest
      v <- lastJust [valueOf (drop 6 s) | s <- tails after, "wrote " `isPrefixOf` s]
      pure (LoggedWrite t v)
    twoDigits = (== 2) . length
    stripped p s = if p `isPrefixOf` s then Just (drop (length p) s) else Nothing
    -- the run of non-space characters up to the last semicolon in it
    valueOf s =
      let token = takeWhile (not . isSpace) s
          before = reverse (drop 1 (dropWhile (/= ';') (reverse token)))
       in if ';' `elem` token && not (null before) then readMaybe before else Nothing
    lastJust = foldl (\acc x -> maybe acc Just x) Nothing

-- | Each line of a capture as the parser given runReads it. A blank line, and
-- a last line that is not JSON, as one still being written, are left out.
jsonLines :: (A.Value -> Parser a) -> BL.ByteString -> Either String [a]
jsonLines parse bytes = sequence (concat (zipWith line [1 :: Int ..] ls))
  where
    ls = BL.lines bytes
    count = length ls
    line n l
      | BL.all isSpace l = []
      | otherwise = case A.eitherDecode l of
          Left why
            | n == count -> []
            | otherwise -> [Left ("line " <> show n <> ": " <> why)]
          Right v -> [either (Left . (("line " <> show n <> ": ") <>)) Right (parseEither parse v)]

-- | A cell of the table.
data Cell
  = -- | @-@
    Unknown
  | -- | to two decimals
    Number Double
  | Text String
  deriving (Show, Eq)

-- | A column of the webwatch.
data WebField = Level | Rps | Motor | Forecast | Mode | Info
  deriving (Show, Eq, Ord)

webFieldName :: WebField -> String
webFieldName f = case f of
  Level -> "level"
  Rps -> "rps"
  Motor -> "motor"
  Forecast -> "forecast"
  Mode -> "mode"
  Info -> "info"

-- | A read of the run.
data RunRead = RunRead
  { readTime :: ZonedTime,
    readAddress :: Address,
    readCell :: Cell,
    -- | what 74 held, where the read says
    readHeld :: Maybe (Maybe Double),
    -- | the count it answered, as an alarm code answers its notice
    readCount :: Maybe Int
  }

-- | A step of what 74 held: unknown where a write failed after it went out.
data Step = Step UTCTime (Maybe Double)

-- | A row before it is printed: its time, its runReads, its mean, its export
-- and written value, and its webwatch columns.
data Row = Row ZonedTime [Cell] Cell [Cell] [Cell]

-- | The table, its header first; no rows at all where the run read nothing.
runtable :: Options -> Run -> Either Refusal [[String]]
runtable opts run
  | isJust (runWrites run) && not (null events) = Left WritesBesideDrive
  | null runReads = Right []
  | otherwise = Right (header : map printed selected)
  where
    events = [(t, e) | DriveEvent t e <- runLines run]
    runReads = [readOf w | DriveRead w <- runLines run]
    addresses = nub (map readAddress runReads)
    pace = last addresses
    writes = case (runWrites run, runReads) of
      (Just logged, first : _) ->
        let ZonedTime start zone = readTime first
         in zipWith (\at (LoggedWrite _ v) -> Step (instant (ZonedTime at zone)) (Just v)) (datedFrom start [t | LoggedWrite t _ <- logged]) logged
      _ -> mapMaybe driveWrite events
    steps = Seq.fromList (sortOn (\(Step t _) -> t) (writes <> [Step (instant (readTime r)) v | r <- runReads, readAddress r == registerAddress (targetRegister PvSurplus), Just v <- [readHeld r]]))
    exports = [(instant t, [Number (computationExport c), Number (computationWritten c)]) | (t, ExportLine c) <- events]
    paused = [(instant t, [Unknown, Text "paused"]) | (t, UnsteppedLine _) <- events]
    web = concatMap webCells (runWeb run)
    present f = any (\(_, g, _) -> g == f) web
    fields =
      [Level | present Level]
        <> [f | not (null web), f <- [Rps, Motor, Forecast]]
        <> [f | f <- [Mode, Info], present f]
    drive = not (null exports && null paused)
    alarms = map registerAddress alarmCodes
    -- the mark's column, after the last of the alarm codes, where the run
    -- reads every one
    markAt
      | all (`elem` addresses) alarms = Just (1 + maximum [i | (i, a) <- zip [0 ..] addresses, a `elem` alarms])
      | otherwise = Nothing
    withMark :: a -> [a] -> [a]
    withMark mark cs = maybe cs (\i -> let (before, after) = splitAt i cs in before <> [mark] <> after) markAt
    header =
      ["time"]
        <> withMark "outage" [show a | Address a <- addresses]
        <> ["mean74"]
        <> (if drive then ["export", "written"] else [])
        <> map webFieldName fields
    rows = Seq.fromList (paced M.empty M.empty web runReads)
    paced _ _ _ [] = []
    paced current webCurrent pending (r : rest)
      | readAddress r /= pace = paced current' webCurrent pending rest
      | otherwise =
          Row (readTime r) (withMark (Text (outageText mark)) [maybe Unknown readCell (M.lookup a current') | a <- addresses]) (maybe Unknown Number (meanAt steps (optionMean opts) (instant (readTime r)))) [] [M.findWithDefault Unknown f webCurrent' | f <- fields]
            : paced current' webCurrent' later rest
      where
        current' = M.insert (readAddress r) r current
        mark = outageFrom (\reg -> NoticeCode <$> (readCount =<< M.lookup (registerAddress reg) current'))
        (due, later) = span (\(t, _, _) -> t <= instant (readTime r)) pending
        webCurrent' = foldl taken webCurrent due
        taken m (_, f, c)
          | f == Level && c /= Text (levelText Installer) = M.delete Rps (M.delete Motor (M.insert f c m))
          | otherwise = M.insert f c m
    rowTimes = fmap (\(Row t _ _ _ _) -> instant t) rows
    exported = M.fromList [(i, cs) | (t, cs) <- exports <> paused, let i = bisectRight rowTimes t - 1, i >= 0]
    withExports = Seq.mapWithIndex (\i (Row t cs m _ ws) -> Row (truncated t) cs m (if drive then M.findWithDefault [Unknown, Unknown] i exported else []) ws) rows
    allRows = toList withExports
    clockOf (Row t _ _ _ _) = zonedTimeToLocalTime t
    inRange = case allRows of
      [] -> []
      first : _ ->
        let since = nextAt (clockOf first) <$> optionFrom opts
            until' = nextAt (fromMaybe (clockOf first) since) <$> optionTo opts
         in maybe id (\u -> takeWhile ((<= u) . clockOf)) until' (maybe id (\s -> dropWhile ((< s) . clockOf)) since allRows)
    selected = case optionRows opts of
      AllRows -> inRange
      LastRow -> drop (length inRange - 1) inRange
    printed (Row t cs m ex ws) = formatTime defaultTimeLocale "%H:%M:%S" t : map cellText (cs <> [m] <> ex <> ws)

instant :: ZonedTime -> UTCTime
instant = zonedTimeToUTC

-- | The time to the second, as the table prints a row's.
truncated :: ZonedTime -> ZonedTime
truncated (ZonedTime (LocalTime d (TimeOfDay h m s)) z) = ZonedTime (LocalTime d (TimeOfDay h m (fromIntegral (floor s :: Integer)))) z

-- | The first time at or after the time given that the clock shows the time
-- of day given, so that a run may pass midnight. A row is compared by what
-- its clock showed, in its own offset, so that a change of daylight saving
-- time moves no bound.
nextAt :: LocalTime -> TimeOfDay -> LocalTime
nextAt t tod
  | at >= t = at
  | otherwise = LocalTime (addDays 1 (localDay t)) tod
  where
    at = LocalTime (localDay t) tod

-- | A log's times of day, in order, as times: the first the one nearest
-- the time given, within half a day, and each later one the next the clock
-- shows after the one before, so that a log may pass midnight.
datedFrom :: LocalTime -> [TimeOfDay] -> [LocalTime]
datedFrom _ [] = []
datedFrom near (t : ts) = scanl nextAt first ts
  where
    first = minimumBy (comparing (abs . (`diffLocalTime` near))) [LocalTime (addDays d (localDay near)) t | d <- [-1, 0, 1]]

-- | The read of a watch line, and what 74 held where it says.
readOf :: WatchLine -> RunRead
readOf w = case watchReading w of
  Listed reg result -> RunRead (watchTime w) (registerAddress reg) (cellOf result) (heldOf result) (countOf result)
    where
      cellOf r = case r of
        StatusOk (Raw bytes) -> case asWritten reg bytes of
          Just (Real x)
            | isNaN x || isInfinite x -> Unknown
            | otherwise -> Number x
          Just v -> Text (whole v)
          Nothing -> Unknown
        StatusOk RawRedacted -> Text (T.unpack Table.redacted)
        _ -> failed r
      heldOf r = case r of
        StatusOk (Raw bytes)
          | registerAddress reg == registerAddress (targetRegister PvSurplus) -> Just (real =<< asWritten reg bytes)
        _ -> Nothing
      countOf r = case r of
        StatusOk (Raw bytes) | Just (Count n) <- asWritten reg bytes -> Just n
        _ -> Nothing
  Unlisted a result -> RunRead (watchTime w) a (either failed (written . snd) (okOf result)) Nothing Nothing
  where
    okOf r = case r of
      StatusOk x -> Right x
      _ -> Left r
    failed = Text . statusName
    real v = case v of
      Real x | not (isNaN x || isInfinite x) -> Just x
      _ -> Nothing
    -- as Python reads a JSON number: a fraction or an exponent below zero a float
    written v = case v of
      A.Number n
        | base10Exponent n < 0 -> Number (toRealFloat n)
        | otherwise -> Text (show (coefficient n * 10 ^ base10Exponent n))
      A.Bool b -> Text (show b)
      A.Null -> Unknown
      _ -> Text (BL.unpack (A.encode v))
    whole v = case v of
      Count n -> show n
      Code n -> show n
      Flag b -> show b
      Undocumented n -> show n
      _ -> show v

driveWrite :: (ZonedTime, Entry) -> Maybe Step
driveWrite (t, e) = Step (instant t) <$> heldAfter e

-- | What 74 held after a drive's event, where it was a write of 74 that
-- went out: the value sent where the controller acknowledged it, the value
-- read back where it did not stick, and unknown, 'Nothing', where the write
-- failed after it went out, so that it may have taken effect. A refused
-- write and one that was not sent are no step.
heldAfter :: Entry -> Maybe (Maybe Double)
heldAfter e = case e of
  WriteLine PvSurplus v o -> held v o
  _ -> Nothing
  where
    held v o = case o of
      WriteConfirmed -> Just (real v)
      WriteUnconfirmed -> Just (real v)
      WriteReadBackFailed _ -> Just (real v)
      WriteDidNotStick bytes -> Just (real =<< asWritten (targetRegister PvSurplus) bytes)
      WriteRefused _ -> Nothing
      WriteFailed _ WentOut -> Just Nothing
      WriteFailed _ NothingSent -> Nothing
    real v = case v of
      Real x | not (isNaN x || isInfinite x) -> Just x
      _ -> Nothing

-- | The webwatch's columns a line sets, at its time.
webCells :: WebLine -> [(UTCTime, WebField, Cell)]
webCells l = case l of
  WebLevel ll -> [(instant (levelCaptured ll), Level, maybe Unknown (Text . levelText) (levelUser ll))]
  WebRequest r -> [(instant (requestCaptured r), f, c) | (f, c) <- answered (requestQuery r) (requestResult r)]
  where
    answered q result = case result of
      Left _ -> [(f, Text "error") | f <- asked q]
      Right r -> case (q, replyTo q (lineReply r)) of
        (SystemOverview, Just (Answered a)) -> maybe [] pump (operation a)
        (SettingDetail i, Just (Answered a)) -> rowsOf i [infoRows | Just (Setting _ _ _ (SettingInfo infoRows)) <- [setting a]]
        _ -> []
    asked q = case q of
      SystemOverview -> [Mode, Info]
      SettingOverview i -> settingFields i
      SettingDetail i -> settingFields i
      _ -> []
    settingFields (SettingId i) = fromMaybe [] (lookup i [("6245", [Rps, Motor]), ("10263", [Forecast])])
    pump o =
      [ (Mode, Text (show (operationModeNumber (operationMode o)))),
        (Info, Text (bits [b | r <- operationReasons o, Just b <- [reasonBit (operationMode o) r]]))
      ]
    bits [] = "0"
    bits bs = T.unpack (T.intercalate "+" (map (T.pack . show) bs))
    rowsOf (SettingId i) found = case (i, found) of
      ("6245", rs : _) -> [(f, Text v) | (label, f) <- [("motor speed", Rps), ("motor power", Motor)], Just v <- [labelled label rs]]
      ("10263", rs : _) -> [(Forecast, Text v) | Just v <- [labelled "mom./prog. Leistung Heizen" rs]]
      _ -> []
    labelled label rs = case [v | r <- rs, Just v <- [cellAfter label r]] of
      v : _ -> Just v
      [] -> Nothing
    cellAfter label r = case r of
      InfoCells cs -> case dropWhile (/= label) cs of
        _ : v : _ -> Just (T.unpack v)
        _ -> Nothing
      InfoReading _ name v _
        | name == label -> Just (infoText v)
        | otherwise -> Nothing
    infoText v = case v of
      InfoNumber x -> show x
      InfoText t -> T.unpack t

-- | The mean over (t - window, t] of what 74 held, a step function. It is
-- unknown where the window begins before the first step or holds a stretch
-- whose value is unknown.
meanAt :: Seq Step -> PositiveSeconds -> UTCTime -> Maybe Double
meanAt steps seconds t
  | i < 0 = Nothing
  | otherwise = go 0 start (valueAt i) (following <> [Step t Nothing])
  where
    window = toDuration seconds
    start = addUTCTime (negate window) t
    i = bisectRight (fmap (\(Step s _) -> s) steps) start - 1
    valueAt j = let Step _ v = Seq.index steps j in v
    following = takeWhile (\(Step s _) -> s <= t) (toList (Seq.drop (i + 1) steps))
    go :: Double -> UTCTime -> Maybe Double -> [Step] -> Maybe Double
    go total _ _ [] = Just (total / realToFrac window)
    go total at value (Step s v : rest)
      | s > at = case value of
          Nothing -> Nothing
          Just x -> go (total + x * realToFrac (diffUTCTime s at)) s v rest
      | otherwise = go total s v rest

-- | Where in the sorted times a time goes, after any equal to it.
bisectRight :: (Ord a) => Seq a -> a -> Int
bisectRight xs x = go 0 (Seq.length xs)
  where
    go lo hi
      | lo < hi =
          let mid = (lo + hi) `div` 2
           in if x < Seq.index xs mid then go lo mid else go (mid + 1) hi
      | otherwise = lo

cellText :: Cell -> String
cellText c = case c of
  Unknown -> "-"
  Number x -> fixed2 x
  Text t -> t

-- | A number to two decimals, rounded half to even on its exact value.
fixed2 :: Double -> String
fixed2 x
  | isNaN x = "nan"
  | isInfinite x = if x > 0 then "inf" else "-inf"
  | otherwise = sign <> show whole <> "." <> (if frac < 10 then "0" else "") <> show frac
  where
    n = round (toRational (abs x) * 100) :: Integer
    (whole, frac) = n `divMod` 100
    sign = if x < 0 || isNegativeZero x then "-" else ""
