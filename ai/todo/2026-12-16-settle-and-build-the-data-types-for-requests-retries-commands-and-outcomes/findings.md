# Where requests, retries, commands and outcomes are not data types

The review of 2026-12-16, of `lib/` and `app/` at 0426774. Each finding
names the places, the type it would take, and a recommendation. Line
references are left out, since they drift; the names are what to search.

## Requests

### R1. The web writes are raw JSON outside `IDM.Navigator.Web`

`Level.sendCode`, `Level.leaveInstaller` and `Clock.clockRequest` each
build their request with `object ["controller" .= …, "command" .= "save",
…]`, and `IDM.Navigator.Web.Connection` sends any `Value`, with the reply
recognized by a `Value -> Bool` the caller passes (`exchange`) or by none
(`drain`). Beside it, `installerCode` is a bare `Int`, and `remindMeLater`
is `notificationQuitType notice == 2`.

Type: a hidden module holding `data Change = SaveCode InstallerCode |
AcknowledgeNotice NotificationCode | SaveDateTime LocalTime`, rendered by
one `changeJSON` from a private `Save` command, as `queryJSON` renders a
`Query` from its private `Command`, and saying how its reply is recognized
(`settingSave` for the clock, collected for a while for the other two).
`Connection` then takes `Request = Ask Query | Make Change` and no longer
sends any JSON. `newtype InstallerCode`, and a `QuitType` with a
constructor for the 2 that means "remind me later". On the way,
`Clock.readOffset` restates `Session.askTimedOn` with another clock;
`askTimedOn` could take the clock instead.

Recommended: yes; it is what the todo asked first.

### R2. A query's controller and command are stated three times

`queryJSON` spells each `Query`'s controller and command, `answerKey`
restates the rule its Haddock gives (the last dotted segment, plus the
command capitalized unless it is `overview`) once per constructor, and
`Capture.Web.parseQuery` is the inverse table, guarded at run time by a
round trip through `queryJSON`. A new `Query` touches all three.

Type: `data Controller` for the dotted names, and one
`queryShape :: Query -> (Controller, Command, data)`. `answerKey` follows
from the rule, and `parseQuery` dispatches on `(Controller, Command)`.
`Command` is private to `IDM.Navigator.Web`, so `parseQuery` would move
there, beside the renderer it inverts.

Recommended: yes, with R1, which adds a renderer beside it.

### R3. A link's requests are records of functions

The Modbus `LinkRequests` holds `readSample`, `readRaw` and `writerOn`,
`Write.Core.Requests` holds `requestRead` and `requestWrite`, the web
`Writes` holds seven functions in pairs (`writeEntryOnce` and
`writeEntryAfterTheHour`, and so on), and `HoldRequests` holds four that
call the link. Each request is a field, and a fake is a record of
functions, so a test cannot log what was asked as data.

Type: a GADT per channel, read by one interpreter.

- Web: `data HourWrite a where Enter :: HourWrite Entry; Renew :: HourWrite
  Renewal; SetClock :: Force -> HourWrite ClockSetting`, and `data WebWrite
  a where Once :: HourWrite a -> WebWrite (HourStep a); AfterTheHour ::
  HourWrite a -> WebWrite a; LeaveLevel :: WebWrite Leave`. `hourCall`
  takes one `HourWrite a` rather than two selectors.
- Modbus: `data Request a where ReadSample :: Register -> Request Sample;
  ReadRaw :: Read -> Request (Either (Failure 'Reading) ByteString);
  WriteTarget :: Target c -> Value -> Request (Outcome c)`.

Recommended: the web half, which removes the pairs. The Modbus half only
if you want the requests logged as data in the tests; it changes every fake.

### R4. A Modbus read is three positional arguments

`readRegisters conn fc addr q`, `Client.readAddress s a q`, `readRaw` and
`requestRead` take an address and a quantity apart, where a write is a
`Write` record. `Capture.WidthRequest` and `WidthRead` restate the pair.

Type: `data Read = Read {readAddress :: Address, readQuantity :: Quantity}`
in `IDM.Modbus.TCP.Internal`, the function code staying the session's;
`WidthRequest` becomes it.

Recommended: yes, small.

### R5. Registers named by bare address

`Client.readSoftware` reads 522, 524 and 526, `Rounds.alarmCodes` is
`[r | Right r <- map Table.readableAt [1950, 1952 .. 1958]]`,
`Schedule.Drive.observedRegisters` drops a missing 1100 or 4122 with
`mapMaybe`, `compressorSent` and `observation` look up `Address 1100` and
4122, and `Runtable` looks up `Address 74` where `targetRegister
PvSurplus` names it. `centralUnitLost` is a bare `Int`, 20101. A test
pins `alarmCodes` and `observedRegisters`, so a table that lost one fails
the suite, but only there.

Type: named registers spliced at compile time, as `Target.hs` does with
`$$(registerOf (Address 74))`, so that a table without them fails the
build and a lookup compares with the named register. `newtype NoticeCode`
for 20101 and the alarm codes' values; that is not
`alarm-codes-1950-to-1958-as-a-type` (dropped), which joined every code to
its notice name.

Recommended: yes.

## Retries and giving up

The link's pacing (`Poll`, `Pace`), the finals' `Reopening`, the hold's
`Tries` and `maxTries`, and `Tenacity` with its `Verdict` are types
already, and every delay is a named `NominalDiffTime`. Three gaps:

### T1. A capture's failures are strings

`Tenacity.Try` carries `String` in `NoReply`, `NotSent` and `Fatal`, and
`Cause` in `NeverSent`, `Fatally` and `GaveUp`. `Walk.linkAsking` turns
the web `Failure` into text with `failureText` before `capture` sees it,
and `Walk.EntryReply.NoResponse` holds a `String`.

Type: `Try e v r` and `Cause e v`, `e` the channel's failure, turned into
text only where a capture or a person reads it, by a function, as
`causeText` already takes one for the view.

Recommended: yes.

### T2. Durations in whole seconds as `Int`, and positivity by convention

`Web.Span`'s three fields and `Runtable.optionMean` and `defaultMean` are
`Int` seconds, against "every duration is a `NominalDiffTime`".
`Schedule.Seconds` exports its constructor, so a non-positive one can be
built outside `parseSchedule`, and `Every` documents that "a number below
1 counts as 1", which `test/Rounds.hs` relies on with `Every 0`.

Type: one positive whole-seconds type with a smart constructor, converted
to a `NominalDiffTime` where it is used, for `Span`, `optionMean`,
`Schedule.Seconds`, `periodArg` and the tenacity flags; `Every` with a
smart constructor too.

Recommended: yes.

### T3. A monotonic instant is a `NominalDiffTime`

`CLAUDE.md` says so on purpose, so this goes against a written convention.
Signatures such as `Installer.Core.nextDue :: NominalDiffTime ->
NominalDiffTime -> Holding NominalDiffTime -> NominalDiffTime`,
`everyPeriod`'s clock and `Link.Core.Answer` mix instants and durations,
and `Schedule.Step` has a `newtype Instant` of its own already.

Type: an `Instant` in `IDM.Navigator.Duration`, with the difference of two
a `NominalDiffTime`.

Recommended: your call; it touches every clock a test fakes.

## Commands

A schedule's phases, a drive's `Command`, `idm-dump`'s and `idm-web`'s
`Mode` and the steering socket's outcome, `Steered`, are types already.
The socket's message and reply are text by protocol, and `steered` in
`app/drive` parses the message at the boundary. Three gaps:

### C1. `idm-drive` and `idm-write` read their arguments in `Main`

Both match `getArgs` by pattern in `app/`, so no check covers them, unlike
`idm-dump`, `idm-web` and `idm-runtable`, whose arguments `cli` reads.
`idm-drive` is called by scripts too, which SIGTERM the pid its `begin`
line names.

Type: `Cli.Drive.Mode = Check FilePath | Steer FilePath (NonEmpty Text) |
Run (Maybe FilePath) Host FilePath`, and `Cli.Write.writeArguments ::
[String] -> Either Unparsed (Host, Plan)` around the `plan` there is.

Recommended: yes.

### C2. A schedule's rules that the types allow it to break

`Schedule`'s Haddock lists four: `AtStop` ends the last phase only, an
export's `boundMin` is at most its `boundMax`, `phaseEvery` is at least
the round, and every `Seconds` is positive. Its kW values are bare
`Double`s, each in its register's `Range` by convention.

Type: `End` without `AtStop` for every phase but the last, whose end is
`LastEnd = Ends End | AtStop`, so `schedulePhases` is the phases before
the last and the last; `Bounds` built checked; positive `Seconds` as in
T2. The kW values belong with `target-values-typed-per-register`.

Recommended: the `End` split and `Bounds`; the kW with that idea.

### C3. String dispatch in `Cli.Runtable`, a convention in `Cli.Web`

`runtableArguments` lists its flags as strings, and `flagged` falls to
`--to` on `_`. `Cli.Web.Watch Period [Query] Hold` holds the reason as a
`SystemOverview` that must come first, and an empty list the parser
refuses.

Type: `data Flag = Web | Writes | Mean | From | To`, with its spelling, and
a total `case`; `Watch Period Reason [SettingId] Hold`, the reason a type
of its own.

Recommended: the `Flag`; the `Watch` change is marginal.

## Outcomes

The Modbus `Failure` indexed by direction, `Outcome c`, the web `Entry`,
`Renewal`, `Leave` and `ClockSetting`, the hold's `Decision` and
`Attempt`, `Finish` and the capture line types keep a failure, a refusal
and a stop apart already. Two gaps:

### O1. "This session may write" is a `Bool`

`isRight . viewWritable` is passed as `v -> Bool` to `holdRequestsOn`
(`holdWritable`), `scheduleDrive` and `Schedule.Log.driveEntry`, and
`SessionLine (Status ModbusVersion) Bool` records it, while
`Installer.Core` has `Writability = CanWrite | CannotWrite`. Smaller cases
are `Step.currentTargetSent :: Bool`, `idm-write`'s `report` returning
`(String, Bool)`, and `periodFits :: NominalDiffTime -> Bool`.

Type: `Writability` moved where both channels reach it, and `v ->
Writability`; a two-constructor type for each smaller case.

Recommended: yes.

### O2. A read's skip can say "not writable"

`Link.Core.SkipReason` has `NotWritableOn` for every request, but only a
write meets it: `Walk.linkAsking` matches it as `Fatal "the link refused a
read"`, `Rounds` as any `Left`. The link core marks it by a request that
is `Nothing` on the session (`s -> Maybe (m a)`).

Type: `SkipReason` indexed by the request's kind, a read's holding
`NoSession` only, and a request that names its gate rather than a `Maybe`.
It is the same kind of impossible case as
`web-query-failure-could-exclude-notauthorized`.

Recommended: yes, folded into that idea.

## Ideas this review extends

- `target-values-typed-per-register`: `Drive.Command`, `Cli.Write.Plan`,
  `Link.Writer` and the schedule's kW values (C2) would all take its `Target
  c a`.
- `web-query-failure-could-exclude-notauthorized`: O2.

## Aside

`Schedule.Step.Compressor = Ein | Aus` are German identifiers, against
`CLAUDE.md`'s "so are identifiers … even where the controller's term is
German".
