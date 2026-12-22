# Changelog

## Unreleased

Nothing has been released yet; this is the package as it stands.

### Added

- `IDM.Modbus.TCP`, Modbus TCP framing for the read function codes 3 and 4
  and the write function codes 6 and 16. A write checks the device's echo,
  a mismatch being `UnexpectedEcho`. A read is a `ReadRequest`, an
  `Address` and a `Quantity`, the function code being its session's, and a
  `Quantity` is made by `quantity`, 1 to 125, so a request Modbus forbids
  cannot be built. A
  `Patience` bounds connecting and each request; `defaultPatience` is five
  seconds. Connecting tries each address the host resolves to in turn; the
  patience does not bound resolving a name, which a numeric address
  avoids. `parseResponse` reads a frame as the answer to its request, by
  its transaction id, unit id and function code: an answer from another
  unit is `UnexpectedUnit`, a refusal of another function code
  `UnexpectedFunctionCode`, and a read answered with another number of
  registers than its `Quantity` asks `UnexpectedCount`. A request that leaves the stream out of step or
  gone ends the connection, and every later request fails unsent: `Failure`
  says which, `Ended` or `Unsent`, and why, an `Ending` — `NoAnswer`,
  `UnexpectedTransaction`, `Malformed` for a frame whose protocol id is not
  0 or whose length field or byte count disagrees with its length,
  `ConnectionClosed`, `Lost`, `Abandoned` where an exception interrupted
  the request, or `Closed` where the connection was closed at this end
  before any request ended it. `readRegisters`
  returns a socket error as a `Failure` rather than throwing it. A
  `Failure` is `Ended`, `Unsent`, or a `BadAnswer`, an answer that leaves
  the connection in step: `DeviceException`, `ShortResponse` and the
  unexpected unit, function code, count and echo; `failureEnding` gives
  the `Ending` of the first two. Both are indexed by the `Direction` of
  the request, `Reading` or `Writing`, on the answer:
  `UnexpectedCount` is a read's only and `UnexpectedEcho` a write's only,
  so a caller matching on a read's failure, a `Sample`'s or the check
  before an EEPROM write, has no echo to handle, and on a write's no count.
  `exceptionCode` and `exceptionByte` turn an `ExceptionCode` into its
  number and back, so a record of a refusal round-trips.
  `addressOf` is the `Address` a number is, 0 to 65535.
  Connecting, the framing and the requests are in
  `IDM.Modbus.TCP.Internal`, private to the package; `IDM.Modbus.TCP`
  exports the vocabulary of a request and its failure and no
  `Connection`, so a consumer reads and writes only through a link, and
  writes only to a target.
- The register table, transcribed by `tools/transcribe.py` from the PDF of
  812663 revision 0, "Modbus TCP Navigator 10", to
  `data/navigator-10-registers.tsv` and `data/navigator-10-enums.tsv`, and
  parsed when the library is compiled, so a row that does not parse fails
  the build. It describes software 20.24-2614 and has 612 registers: 582
  from 812663 and 30 from the controller's register page `N2_GLTMON`,
  among them the minimum and maximum flow temperatures of circuits A, C and
  D at 1520 to 1540, the heat sink's 1068 to 1072, the software at 520 to
  526, and 4126 and 4128. Every address in it was read on the machine.
  `IDM.Navigator.Table` exports `navigator10`, `navigator10Enums`,
  `navigator10Software`, `byAddress`, `readable`, `presentOnReference`,
  the readable registers the reference machine answered for, `enumLabel`,
  `myIdmAddress`, `redacted`, the marker a capture of either channel
  holds in place of what names the machine, and `readableAt`, the register
  at an address where a read may ask it, or why not, `Unlisted` or
  `WriteOnlyRegister`.
- `tools/transcribe.py` reads the PDF with `pdftotext -layout` and
  `-bbox`, each cell by the column it is printed in and a remark by its
  smaller type, cropped to the type area. It shares an enumeration across
  registers that differ only in the letter or digit ending their name, or
  in a zone module's number, so `enumLabel` reaches every member. Where the
  manual and `N2_GLTMON` name the same address, the manual's row stands
  unless the width measured contradicts its datatype. It refuses a scan, a
  widths or a webapi capture read on other software than the table
  describes, or that stopped before its end, and generates `IDM.Navigator.Target`. Where it refuses an input, a target
  among them, it writes none of the three files. It prints each register
  whose name differs from the table it replaces. Without the PDF it carries
  the manual's rows and enumerations over from the two TSVs, so that a
  target, a measured code or a join can be added where the manual is not at
  hand: the register table keeps the range the manual prints, in
  `printedmin` and `printedmax`, beside the one measured, and the
  enumerations say by `source` whether the manual prints a code or it was
  measured, so that both runs apply the measured files to the same rows and
  write the same files.
- The hand-written inputs: `data/navigator-10-targets.tsv`, the registers a
  write may go to, each with the name and the datatype the table gives the
  register, which `tools/transcribe.py` refuses to generate a target on
  where the table names or types it otherwise, so that another row at the
  address, or a datatype corrected, is tried anew,
  and a note of what the machine showed, which becomes the constructor's
  Haddock; `data/navigator-10-gltmon-parameters.tsv`, the parameter
  identifiers of 1520 to 1540, joined by moving one setting at a time;
  `data/navigator-10-measured-enums.tsv`, the codes measured that the
  manual does not print, 1005's -1 "Aus" and 3 "Urlaub";
  `data/navigator-10-measured-ranges.tsv`, the ranges measured where the
  manual prints none, 4122's and 4124's from 0 with no maximum, so that
  their -1.0 decodes to `NoValue`, each with its evidence, which `tools/transcribe.py`
  refuses where it reaches beyond the range the manual prints or leaves out
  a labeled code; `data/navigator-10-software.tsv`, the software the table
  describes; and `data/navigator-10-settings.tsv`, the id and the name of each web setting
  the package names, which `tools/transcribe.py` refuses where a webapi
  capture's walk names the id otherwise or not at all.
- `IDM.Navigator.Register`, the manual's vocabulary as types. `Access` has
  `Supplied` for the 127 registers 812663 marks `RW/RO`: the energy
  management block at 74 to 88 and every zone module room value.
  `Persistence` has `UnknownPersistence` for a page row, and
  `eepromCycles` is the 300000 write cycles the manual rates the EEPROM
  at, which `idm-write` states; `Datatype`
  `OneRegister` for a width with no encoding stated, and `Register`
  `registerSource` and `registerScale`, `Magnitude` or `Enumeration`;
  `registerRead` is the `ReadRequest` of every register its datatype
  occupies.
  `unitSpellings` spells each `Unit` as the parameter list prints it, and
  `unitText` and `unitOfText` turn a unit into its spelling and back.
  `decode` returns a `Reading`: `NoValue` for the sentinel of an unfitted
  sensor, `NoValueOr` where the value the sentinel spells is one the
  register may hold, as -1.0 for a `FLOAT` no documented or measured
  range rules it out of, and `Measured`. A measured range states no
  maximum by `Infinity`. A `Value` is `Real`, `Count`, `Code` for an
  enumeration, `Flag` for a `BOOL`'s 0 or 1, `Undocumented` for any other
  of its numbers short of the sentinels, which `encode` refuses, or a
  `DriveSignal`: `NotDriven`, or
  `Driven` so many percent, `Driven 0` being a pump at its minimum speed. A
  `WORD` is two's complement where the parameter list documents a negative
  minimum or, for a read-only register, a negative default. A `UCHAR` reads
  a negative word inside its range as a value, so 1005 reads `Code (-1)`,
  "Aus". `encode` is the inverse of `asWritten` and refuses, as a
  `Refusal`, a value the register cannot hold, a `FLOAT` outside its range
  as single precision holds the value and the bounds. It writes `-0.0` as `0.0`,
  so that a clamp's `-0.0` matches a 0 an EEPROM register holds. `toWire` encodes to bytes in
  wire order without the checks of access and range, for a fixture of what
  a read-only register answers. `parseValue` reads a value
  from its text as the register's datatype spells it, as `idm-write` takes
  it; a whole number past `Int` does not read, rather than wrap into range.
  So does a whole number past `Int` among the executables' arguments, and
  a duration past `Int`'s microseconds waits the longest `threadDelay`
  can.
- 1104 to 1109 are pump control signals documented from -1, so 65535
  decodes as `NotDriven`. 1074 is M73's signal and decodes as a
  `DriveSignal`; 1104 does not follow M73 (`doc/registers.md`).
- `IDM.Navigator.Software`: a version as the table states it and as each
  channel reads it, and whether the two agree; `Mismatch` is `NotRead`,
  `OtherSoftware` or `Unconfirmable`. `writability` reads from either
  channel's `viewWritable` whether a session may write, a `Writability`,
  `CanWrite` or `CannotWrite`, as each channel's `viewWritability` does of
  a view. Each channel's `SessionView` is a
  `SessionViewOn`, its `viewSoftware` the software the session read, and
  its `Writable` a `Writable` of its session, which only `writableBy`
  makes.
- `IDM.Navigator.Client`: `navigatorPort` and `navigatorUnit`, 502 and 1,
  where the controller answers. A `Session` holds its connection and its
  `Poll`, reads the software at 522 to 526 when it opens, and its
  connection waits `pollInterval` after each request it sends before the
  request returns, or the exception that interrupted it goes on, and no
  exception cuts the wait short, so that what goes out next, on it or on a
  session opened after it, as the finals after a signal, goes a pause
  later; a program opens one only through its link,
  `IDM.Navigator.Link`, by `open`, or by `openAt` with the host alone and
  `defaultPatience`, `defaultPoll`, `navigatorPort` and `navigatorUnit`.
  `open` says why no
  session opened, an `OpenFailure`: `CouldNotConnect` with what connecting
  threw, or `VersionReadEnded` where the version read ended the
  connection, which a caller tries again as after a failed connect; a
  version the controller refuses, as 20.24-1574 does, or answers otherwise
  than as a register, leaves a session that reads but cannot write, its
  `sessionSoftware` saying why, an `Unread`, the `BadAnswer 'Reading` of
  the version read, so that it keeps a `ShortResponse`'s byte count.
  `pollIdleLimit` is how long it may stay idle and still be
  asked, below the 12.25 s after which the controller closes a connection.
  `writable` gives the `Writable` a write needs only on the software the
  table describes. `IDM.Navigator.Client` exports no read: a program reads through its link,
  and the read on a session is private to the package. `sampleOf` makes a
  `Sample` from what a read returned on a session of the `SessionView`
  given. A `Sample` holds an `Answer` or a
  `ReadFailure`: `ReadFailed`, the wire's `Failure` of a read, or
  `WidthDiffers`, bytes not as wide as the register, which a replay of a capture made
  before the table changed a width meets, and which it keeps. `Answer`,
  `ReadFailure` and `Sample` have `Show` and `Eq`. A `Sample` is decoded by the table
  whatever the software, and its `sampleAgreement`, the `viewAgreement` of
  its session, says whether the table describes that software, so that a
  reading on other software, where a register may have moved, is kept but
  marked.
  `ended` says why a session's connection ended, if it has: `Closed` where
  `close` ended it. A
  `SessionView`, from `sessionView`, is what a link, a round and a capture
  say of a session: the software it read, and by `viewWritable` whether a
  write may go out on it, by `viewWritability` as a `Writability`.
- `IDM.Navigator.Link`, one session shared by every part of a program, from
  any thread. `readAt`, `readRawAt` and `writeTo` each send under the
  link's lock, a read one register, or by `readRawAt` any `ReadRequest`,
  any address at any width, as a width probe asks, a write
  all its requests, so two threads never interleave on
  the socket. Before each request the link drops a session whose connection
  ended, retires one idle past its limit, and opens one where none is
  held; after it, it drops a session the request ended. The lock is held
  through the pause the session's connection waits after each request, so
  that the requests of every thread go out paced as one client's, and an
  opening's after the request that ended the last session. A call returns
  its `Reply`, a `LinkReply`: what it did with the session, as `LinkEvent`s,
  for the caller to report once the lock is released, and the request's
  `Exchange` or why it was skipped, a `SkipReason`: `NoSession`, or
  `NotWritableOn` with the view of a session a write may not go out on,
  whose `viewWritable` gives the `Mismatch`. `replyAfter` gives what the
  link did after the request, the `SessionDropped` of a connection it
  ended, `replyKept` the session it left standing, and `aroundReply`
  reports a reply's events around an action, so that what the action
  reports of the request comes between them. A `SessionNotOpened`
  carries the channel's failure to open, the `OpenFailure` of the Modbus
  session and of the web's, so that a refused PIN, which is
  permanent, is told from a connection that did not come up; an opening
  an exception interrupted is a `SessionOpeningThrew`. Each carries the `SessionView` of the
  session, never the session, so that nothing asks it but through the link.
  An `Exchange` says when its request went out, a `SentAt` on the local and
  the monotonic clock, after the wait for the lock and for an opening. `withLink` makes one of the controller,
  `newLink` and `withLinkOn` one of any session, with a `LinkRequests`: the `Sessions` of its
  channel, how they open, close, end and idle, and its reads and
  writes, a `ModbusRequests`, which a fake gives as functions of its own.
  The requests on the controller, which would read and write on a session
  without a link, are private to the package. A link opens its session when first asked, and takes none from
  its caller, which would ask on it beside the lock. `closeLink` closes
  its session and the link, which opens none after: a call answers
  `NoSession`, so that a thread that outlives `withLinkOn` leaves no
  session open. `dropSession` closes the session it holds and leaves the
  link open, which opens a new one when next asked, and `linkOpenings`
  counts the openings it began.
  What does not depend on the channel is a module of its own, which the
  web backend's link shares and the test suite reaches: the link, a
  `ChannelLink` of the channel's requests, and the functions that make
  and close it.
- Every duration the package takes or gives is a `NominalDiffTime`, from
  `time`, so that a pause of 150 ms is `0.15` wherever it goes:
  `Patience`, `Poll`, the web's `Pace`,
  `Reopening`, a link's `Sessions`, the idle time of a `SessionRetired`,
  `HourTurnsIn`, `settleTime` and the hold's timings. An instant on the
  monotonic clock, a `SentAt`'s and those of the clocks a test injects, is
  an `Instant`, a time since an unspecified origin with no `Num`, so that
  it is never taken for a duration: `diffInstant` gives the duration
  between two, and `addInstant` the instant a duration later. A requests
  record holds its clocks as one `Clocks`, the
  monotonic clock, the sleep and the local time: a link's `Sessions`,
  which a web link's wait for the hour sleeps by too, either channel's `RoundRequests`, `DriveRequests` and `HoldRequests`,
  each of whose modules re-exports it with `systemClocks`, the host's,
  and `Instant`. A
  channel whose sessions do not go idle, as the web's, gives
  `Nothing` for `idlePast`. The executables' arguments stay whole seconds,
  and a capture writes its numbers as before.
- Writing. A write goes to a `Target (c :: Cost)`, `'Free` or
  `'EepromCycle`, with a constructor per row of
  `data/navigator-10-targets.tsv`: `PvSurplus` at 74, `PvTarget` at 88 and
  `HeatPumpPowerLimit` at 4108, all `'Free`. A program writes through its
  link, `writeTo`, which returns an `Outcome c` of `IDM.Navigator.Write`;
  that module exports no write, and the write on a session, which takes a
  `Writable`, is private to the package. An
  EEPROM write reads first and sends nothing when the value is held
  already; a volatile one always sends; both read back. The decision is
  `writeWith` in `IDM.Navigator.Write.Core`, over any register and any
  monad, which the test suite runs against a fake controller. What each
  target did on the machine is in `Readme.md` and in its constructor's
  Haddock.
  `targetAt` in `IDM.Navigator.Write` is the target at an address, and
  `freeTarget` a target where a write to it costs nothing.
- `IDM.Navigator.Named`, the registers the package reads by name, each
  taken from the table when the library is compiled, so that a table
  without one, or where a read may not ask it, fails the build:
  `softwareMajor`, `softwareMinor` and `softwarePatch`, 522 to 526;
  `alarmCodes`, 1950 to 1958; `compressor1Status`, 1100; and
  `heatPumpElectricPower`, 4122. A notice an alarm code holds is a
  `NoticeCode`; `centralUnitLost` is 20101.
- `IDM.Navigator.Rounds`: a part of a program names its `Need`, and
  `rounds` reads the union of the needs due once per `Period` through the
  link given, each register once, and hands each need a `Round` of the
  reads it named. A `Period`, the time from the start of one round to the
  next, is a whole number of seconds, made by `period` from a
  `PositiveSeconds`, which the module re-exports with `positiveSeconds`
  and `positiveSecondsOf`, so that none of 0 or less is built. A
  need of `need` is due in every round, one of `needEvery e` in every
  n-th, the first included, `e` an `Every`, `every @n` for a literal,
  which does not compile for 0, and `everyRounds n` otherwise, which
  refuses one below 1; so `every @6` at a period of 10 s reads every 60 s;
  `dueAt` says which are due in a round. Every round reads
  `alarmCodes`, 1950 to 1958, first, besides the needs, and its mark,
  `roundMark`, an `Outage`, says what they say of its values: `InOutage` where one
  read 20101, the display's notice that it has lost the central unit,
  while it serves the values of the moment it did with status `ok`;
  `OutageUnknown` where none read 20101 and one was not read, as after a
  lost session or a refusal; `NoOutage` where all read and none 20101;
  `outageFrom` states that rule over any reads of the alarm codes, each a
  `NoticeCode`. The
  mark lags an outage's start by a round or two at a period of 10 s, in
  the one outage read. A need is handed the mark, and the alarm codes'
  reads only where it names them. A read is stamped with the time the link sent it, and one
  it did not send with the time it was asked, its `askedTime`, a `SentAt`;
  its `askedSent` holds the session's view and the `Sample` together, or
  `Nothing` where nothing was sent; `askedAt` finds the read of an
  address, and `roundSample` what came back. A round, its reads, its
  events, its requests and its needs are those of the web backend's
  rounds, `RoundOver`, `AskedOver`, `RoundEventOver`, `RoundRequestsOver`
  and `NeedOver` of `IDM.Navigator.Rounds.Core`, over the channel's key,
  the read's `askedKey`, a `Register` here, and the round's mark; each
  channel names them as `RoundOn`, `AskedOn`, `RoundEventOn`,
  `RoundRequests` and `NeedOn`, all with `Show` and `Eq` but the requests
  and the needs. A read that finds no session, or loses it, ends the
  round, and the next round's first read opens a new one. The library
  prints nothing: each read is a `ReadDone`, and each opening, failed
  opening, loss and retirement the `LinkDid` of the link's event, a
  `RoundEvent` handed to a callback. `roundsWith` and `readRound` read
  through any `RoundRequests`, whose clocks and sleep the test suite fakes,
  and `NeedOn`, `restrict` and `handOver` serve a need on any session.
  `neededRound` reads one round of the needs beside registers of the
  caller's, as a drive does.
- The private sublibrary `capture`, which a consumer does not reach: every
  line of a capture the executables print, written with aeson, and read
  back. A line kind is one record, which its writer takes and its parser
  returns: a watch's `WatchLine`, written by `watchLine` and read by
  `parseWatchLine`, its read `Listed` where the table lists the register
  and `Unlisted` with the line's own value where it no longer does, as for
  4112 on 20.24-1574; a webwatch's `RequestLine` and `LevelLine`, a
  `WebLine` either, by `webLine` and `parseWebLine`, which reads the level
  spelled `Kunde (0)` and `Fachmann (2)` before 2026-12-11 as the
  `UserLevel`, a request's `LineReply`, `lineReplyOf` a `Timed`, as its
  `reply` and what arrived before it, `earlier`, and a request of a line
  before 2026-12-20, whose `responses` hold every message, its reply last; a drive file's `DriveLine`, a read or an `Entry`, a
  constructor per event, by `driveLine` and `parseDriveLine` in
  `IDM.Navigator.Schedule.Log`; a notices capture's `NoticeLine` and its
  `LevelLine`, a `NoticesLine` either, by `noticesLine` and
  `parseNoticesLine`. A form the writers no longer write, a line
  without `software` or a `begin` without `control`, is a constructor too.
  `IDM.Navigator.Capture` holds the lines of a watch, of a
  scan and of a widths probe, the fields the drive log shares with them,
  `endingText` and `openFailureText`, which say a malformed frame's
  length and not its bytes, since they could hold the myiDM identifier,
  as does `idm-dump`'s line of a failed read, and what a read through a link came
  to as a capture goes on past it, `sampleTry` and `widthTry`;
  `IDM.Navigator.Capture.Tenacity` how a capture that reads once goes on
  past a failed request: one that went out and got no reply is recorded,
  counted, and never sent again, since its reply may still come and be
  taken for the next one's, one that did not go out is asked again, and
  after either it pauses `pauseAfterFailure`, ten seconds by default; it
  gives up once nothing has replied for `giveUpAfter`, five minutes, and
  stops at once where its first request does not go out, `NeverSent`, so
  that a host down from the start is not waited for, on a refused PIN, a
  session on other software than its first, and a signal, keeping what it
  captured; `IDM.Navigator.Capture.Web` the
  lines of a webwatch,
  and `failureText`, a web failure in words, which a webwatch's `error`
  records, `openFailureText`, why a session did not open, and
  `unreadText`, why a version was not read, which its
  `software` records, where the lines before 2026-12-07 record Haskell's
  `show`.
  Every line is JSON: a NaN or an infinity is `null`, and a string is
  escaped, a character beyond ASCII written as UTF-8 where the lines
  before 2026-12-07 escape it as `\u`. The test suite checks that every
  line of the watch, drive, webwatch and notices fixtures of
  `tools/fixtures/` reads and its record writes it back, the notices as
  `noticeLog` reads them from the answer in `notification.json`, and a
  scan and a widths capture
  there as the capture of the reads they were written from;
  `tools/test_transcribe.py` hands those two to `tools/transcribe.py`.
- `IDM.Navigator.Drive`, the loop every driver shares. `drive` reads round
  after round what its needs due and its step name, hands the step its reads
  and what the last round's commands came to, each a `Written`, and writes
  the `Command`s it answers with, each to a `Target 'Free`, through the
  same link, unless the round's read found no session or lost it, and only
  where its software is the table's. A command it cannot send is `Skipped`.
  After a round marked `InOutage`, or `OutageUnknown` on a session that
  stands, as where an alarm code was refused, it calls no step and sends
  nothing, which it reports as `Unstepped` with the mark, and hands the
  next step it calls what the commands of the last one came to; a round
  that found no session or lost it is stepped and its commands skipped,
  whatever its mark. On every
  exit, the step's own end or an exception, a signal's included, it writes
  the final values, once a command of its own may have reached the
  controller, `Sent`, `Failed` other than `Unsent`, or interrupted: a drive
  that wrote nothing leaves what another writer did. It writes them in
  their order, letting the link open a session for
  them where none is, as often and as far apart as the drive's `Reopening`
  says, `defaultReopening` three times, 10 s apart, and the same pause after
  a session they lost; nothing thrown once they began stops them. It ends
  with a `Finish`. `release` writes the finals alone, for a program that
  writes without `drive` and calls them on its way out, and says what each
  came to and the first exception thrown in them, a `Released`; on a
  closed link it skips them at once, as `NoSession`. It prints
  nothing and installs no signal handler: each event is a `DriveEvent`,
  handed to a callback, which the rounds and the finals wait for, so a
  program queues a print that may block. `driveWith` drives through any
  link, with a `DriveRequests`, so that a program can share the link with
  other parts, which it stops before the drive exits.
- `IDM.Navigator.Signals`, the signal policy of a program that writes, for
  it to install: `interruptOnSignals` makes the first of SIGINT, SIGTERM and
  SIGHUP run an action, for `firstLimit`, a second, at most, and throw an
  `Interruption`, an asynchronous exception, to the thread given, and
  ignores all three from then on, so
  that the finals or the leave of the level go out under the ordinary mask.
  `ignoreSignals` ignores them for an exit that no signal began, and
  `interruptionExitCode` is the status a shell gives a process the signal
  ended, and `signalName` its name. `interruptible` runs an action under
  `interruptOnSignals` in the calling thread, with no action of its own on
  the signal, and exits with `interruptionExitCode` where a signal
  interrupted it. The package builds on a POSIX system only.
- `IDM.Navigator.Web` and `IDM.Navigator.Web.Session`, the web backend, the
  websocket on port 61220, `webPort`, which `open` takes
  as the Modbus session takes 502, and which tries each address the host
  resolves to in turn, as a Modbus connection does. `IDM.Navigator.Web`
  re-exports `IDM.Navigator.Web.Query`, `.Status`, `.Operation`,
  `.Setting` and `.Redact`, each of which may be imported on its own.
  `Query` has a constructor for each read
  the library needs, the walk's pages among them, a heating circuit's by
  its `Circuit` (`circuitLetter`, `circuitOfLetter`) and a statistic's by
  its `StatisticType`, all `overview`, `detail` or `traverse`, and none for
  `save` or `execute`; `queryJSON` renders a query's request, `parseQuery`
  reads one back, as a webwatch's line holds it, and `answerKey` is the key
  its answer arrives under. A graph's `Span` reaches back `fromSecs`, a
  `PositiveSeconds`, in steps of `stepSecs`, a `NonNegativeSeconds`, 0 for
  the resolution the controller chooses, and, where its `spanToSeconds`
  gives one, ends `toSecs` back from now, a `NonNegativeSeconds` too. Both
  are whole seconds built checked, by `positiveSeconds` and
  `nonNegativeSeconds`, or by `positiveSecondsOf @n` and
  `nonNegativeSecondsOf @n` for a literal, the first of which does not
  compile for 0; `wholeSeconds` reads them and `toDuration` makes them a
  `NominalDiffTime`. `parseQuery` refuses a span outside them.
  Settings arrive with the manufacturer's parameter identifier, a
  `ParameterId` from `IDM.Navigator.Register`, which `registerParameter`
  holds too, so that a setting joins the register table on it; and info
  pages parse to rows of designator, label, value and unit. `replyTo` reads
  a message as the `Response` to a query: `Answered`, or `Inaccessible`
  for a setting the user level does not reach, and the session goes on.
  A heating circuit's page is the reply by the `id` it names and a
  statistic's by its `type`.
  A graph's answer names its graph by the id its own list gives the name,
  and is taken on its span alone where the list leaves the name out, as
  for graph 2 at customer level. `notifications` reads the notices
  standing, each a `Notification` with its `QuitType`, `RemindMeLater` for
  the type 2 the web interface acknowledges with `remindMeLater` set.
  `noticeLog` reads the display's log of notices, its last 100, newest
  first, a `LoggedNotice` each, with its `NoticeCode`, its keys, its `info`,
  which on 999 and 20999 names the code they close, and its time, which
  `noticeTimeText` writes and `parseNoticeTime` reads; an answer without
  the log, as at customer level, is `LogWithheld`, not an empty log.
  `status` reads the controller's user level, a
  `UserLevel`, `Customer`, `Installer` or an `OtherLevel`, which only
  `userLevel` builds and `otherLevelNumber` reads, and `userLevelNumber`
  gives the number the controller sends for a level. `operation` reads the `system` overview's `heatpump` to an `Operation`:
  its `OperationMode` and the bits of `info`, each a `Reason`, and
  `Unnamed` for a bit the mode does not name; `reasonBits` and `reasonKey`
  transcribe the web interface's tables, and `operationModeNumber` and
  `reasonBit` give back the number of a mode and the bit of a reason. The settings the package knows by
  name are exported by it, after the manufacturer's identifier:
  `n2SystemInfo`, `n2Sensors`, `n2EvrOverview`, `n2ModulationOverview`,
  `n2PvPower`, `n2Gltmon`, `n2ServiceInfo`, `n2CodeEntryExpert` and
  `n2SetDateTime`, their
  ids taken from `data/navigator-10-settings.tsv` when the library is
  compiled, which `tools/transcribe.py --webapi` checks against the
  capture's walk of the settings tree. `redact` strips the value of the
  code that opens the controller and of the mainboard's serial number, in
  their details and in the menus that list them, the serial's entry in
  its chooselist's `types` included, so that `setting` still reads the
  detail; the myiDM identifier and the MAC address, in either case and in
  keys as well as values; and the session identifier at any depth, as the
  test suite checks on `tools/fixtures/redaction.json`. A session reads the
  software from `N2_SYSTEM_INFO` when it opens, and gives the `Writable`
  the writes of the level and of the clock need. A version read that ends the
  connection, or finds it ended, as one with no answer in time, fails the
  opening, so a session without a `Writable` is one whose controller
  answered, its `Unread` saying why the version was not read:
  `UnreadAnswer` with the read's `BadAnswer`, `NoVersionRow` or
  `Unspelled`. `open` says why no session opened, an `OpenFailure`:
  `NotAuthorized` for a refused PIN, or `OpeningEnded` where the
  connection did not come up or the version read ended it; one that found
  it ended reads as its ending, without the "not sent" a query's failure
  says. A request
  that fails out of step, or that an exception interrupts, ends the
  session, and every later request fails unsent. Each request waits the
  session's `paceInterval` before it returns, or the exception that
  interrupted it goes on, and no exception cuts the wait short. `Failure`
  has the Modbus channel's shape: `Ended` where the request went out, or
  may have, and ended the session, `Unsent` where it did not go out, or a
  `BadAnswer`,
  `Unrecognized` or `Refused`, so that a query's failure holds no refused
  PIN; `ended`, `Ended` and `Unsent` say why, an
  `Ending`: `NoAnswer`, `NotJson` with the length of the message, which is
  not kept since only JSON is redacted, `SendCut`, `Abandoned`, `Lost`
  with what the websocket or the socket said, a close frame's reason
  among it, redacted as a message is, or `Closed` where the session
  was closed at this end before any request ended it. An opening whose
  handshake the controller answers with other than 101, or not at all, as
  in a restart, fails `OpeningEnded` `Lost` with the status it answered, but not
  the request, whose path holds the PIN, so that a web link opens a
  session again for its next request. A refused PIN's
  greeting is redacted too. `close` waits at most the patience for its
  close frame to go out, and closes the socket whatever interrupts it.
  `SessionView`, from `sessionView`, is what a web link, a round and a
  capture say of a session: the software it read, and by `viewWritable`
  whether the level may be changed on it, by `viewWritability` as a
  `Writability`. `IDM.Navigator.Web.Session` exports no read: a program asks through its link, and
  the reads on a session are private to the package. A query's reply is a
  `Timed`: the first message `replyTo` reads as its reply, the `Response`
  it reads, and what arrived before it, stamped with the local time the
  query was sent and its reply came; a message that arrives after the
  reply is the next query's. `answerOf` reads the answer off a `Timed`,
  and `timedMessages` gives its every message, the reply last, as a
  webapi capture keeps them.
- `IDM.Navigator.Web.Link`, one web session shared by every part of a
  program, from any thread, on the core of `IDM.Navigator.Link` and with
  the same `Reply`, `Exchange` and `LinkEventOn`, and the same `newLink`,
  `closeLink`, `dropSession`, `withLinkOn` and `linkOpenings`: a web request takes what
  arrived before it off the session's one inbox, so two at once would take
  each other's answers. `askFor` and `askStatus` send a `Query` and read
  its answer, and `askTimed` returns its reply as a `Timed`;
  `enterInstaller`, `renewInstaller` and `leaveInstaller` change the level,
  and `setClock` sets the controller's clock, where the session runs the
  table's software, and skip with `NotWritableOn` otherwise; a
  `LinkRequests`'s `WebRequests` gives them as `Writes`, a record of
  `enterWrite`, `renewWrite` and `clockWrite`, each an `HourWrite` of its
  two steps, `writeOnce` and `writeAfterTheHour`, and `leaveWrite`, which a
  fake gives as functions of its own. A write holds the lock for all
  its requests, but an entry, a renewal or a write of the clock near the
  hour hands the time left to the callback it takes and waits for the
  hour to turn with the lock released, by the sleep of the link's
  `Clocks`. `withLink` makes one of
  the controller, `newLink` and `withLinkOn` one of any session, with a
  `LinkRequests`, and as on Modbus the requests on the controller are
  private to the package; a link opens its session itself,
  `closeLink` closes it for good, and `dropSession` closes the session it
  holds and leaves the link open, as the hold does for a second try of its
  leave.
- `IDM.Navigator.Web.Rounds`, what `IDM.Navigator.Rounds` is for Modbus,
  for the web backend: `rounds` asks the union of the queries of the
  `Need`s due once per `Period` through a web link, and hands each need the
  answers it named, each a `Timed`, as `askTimed` returns it; `needEvery` and `Every` as for Modbus, on the same
  round, needs and loop of rounds, and with the names of its events: a
  query is the `askedKey` of its read, and a web round's `roundMark` is
  `()`.
  Each query is a `ReadDone`, stamped with the time the link sent it, and
  what the link did with its session a `LinkDid`, handed to a callback; a
  round prints nothing. A query that found no session, or lost it, leaves
  the queries after it unasked, each in the round, as a Modbus round does;
  a round goes on after one refused or not recognized. `readRound` and
  `roundsWith` run on any `RoundRequests`, for the test suite.
- `IDM.Navigator.Web.Level`, the writes of the web backend, sent as the
  web interface sends them: the entry, with the code spelled from the
  controller's clock, from customer level only and never so close to the hour
  that it could arrive in the next one; the renewal, the same code from
  installer level only, which never leaves the level and restarts the
  controller's sixty minutes; and
  the leave, which acknowledges the notice `N2_USERLEVELACTIVE`, from
  installer level only. The module exports no write: the link's
  `enterInstaller`, `renewInstaller` and `leaveInstaller` send them, and the
  writes on a session are private to the package. An entry and a renewal
  come in two steps: the first sends nothing where the hour turns too soon,
  `HourTurnsIn` of an `HourStep`, and the second sends once the hour has
  turned. At a level neither customer nor installer each
  sends nothing, `EntryDeclined` and `RenewalDeclined` with the
  `OtherLevel`, and `LeaveDeclined` with an `Unleavable`, `UnleavableAt`,
  which a leave at installer level without the notice is too, `NoNotice`;
  where the level is not the one it goes from, each sends nothing either,
  `EntryAtInstaller`, `RenewalAtCustomer` and `LeaveAtCustomer`.
  `installerCode` spells the code from the controller's clock, an
  `InstallerCode`, and `codeRequest` and `leaveRequest` are the requests
  of the code and of the leave as they are sent. A `Left` says that nothing was sent; once the request is
  tried, the result is a `LevelSent`, whose `sentAfter` is the level read
  after it or why it was not, and whose `sentResponses` are what arrived or
  the failure that ended the session. `settleTime` is how long each listens
  before it reads the level again. The controller ends the level sixty minutes
  after the last entry or renewal.
- `IDM.Navigator.Web.Clock`, setting the controller's clock to the host's
  local time, with the `setting`/`save` of `N2_SETDATETIME` the web
  interface sends, the local time with a literal `Z`, sent at the whole
  second it names. A write takes a `Force`: `Judged` writes only where
  a status read bounds the offset, the controller's clock less the host's,
  surely past `clockThreshold`, 5 s, and within `clockBound`, 35 min, and
  otherwise sends nothing, `ClockWithin` or `ClockBeyond` with the
  `Offset`; `Forced` writes whatever the offset. At a level neither customer
  nor installer level it sends nothing, `ClockDeclined`. It does not write where
  either clock is within `clockMargin` of the hour, the margin an entry or a
  renewal keeps widened by the time the write takes to land, or where
  the two stand in different hours, since the code of the installer level
  is spelled from the controller's clock: it waits for the hour instead,
  `hourWait`, in two steps, as for an entry or a renewal. The module
  exports no write: the link's `setClock` sends it, and the write on a
  session is private to the package. A `Left` says that nothing was sent; once the
  write is tried, the result is a `ClockSent`, with the offset before, the
  time sent, the answer, and the offset read after or why it was not.
  A status read is a `ClockRead`, which `offsetOf` bounds. The host's
  local time a read is stamped with and a write names, and the sleep to
  its whole second, are those of the web link's `Clocks`.
- `IDM.Navigator.Web.Installer`, holding the installer level while a program
  reads. `withInstaller LOCK LINK REPORT ACTION` takes the host's lock of
  the installer level shared, waiting while another holder leaves the level
  (`WaitingForLeave`), reads the level, takes the hold's first round, so
  that the action begins at installer level, and runs the action while a
  thread of its own holds the level through the web link: it enters it, renews it,
  `renewInstaller`, which never leaves it, 55 minutes from each entry or
  renewal and at once where it finds the level open without an entry or a
  renewal of its own that took, whoever entered it, enters again where it
  fell back, and reads on at customer level after three tries in a row that
  did not take. It reads the level every `holdPeriod`, 30 s, and when a
  renewal or a try comes due; where a round could not act on one, without a
  session or without a `Writable`, the next decides again a period later. A
  hold that throws interrupts the action. On every exit it ends the hold's
  thread first, then lets the shared lock go and tries it exclusive without
  waiting: where another holder on the host holds it, it sends nothing and
  says so, `ExitNotLeft LeaveToOthers`; otherwise it leaves the level, holding
  the lock until it is done, on a new session where the link's fails,
  `tryGap` after its last code at the earliest, one cut short in flight
  included, since a leave seconds after
  an entry takes the notice and leaves the level standing (`LeaveWaits`), and
  after an entry or a renewal it did not see take, reads customer level again
  a second later before it gives up the leave. On a session that gives no
  `Writable` it sends nothing and says so once, and renews the level once a
  session gives one again. Where it cannot begin, at another level, on other
  software, or without a session, it runs nothing, and `NotHeld` says why,
  `UnheldAt` with the `OtherLevel` at another level, `UnheldNotOpened` with the
  link's failure where no session opened. A leave on exit that left nothing
  says why, a `NotLeft`: `LeaveSkipped` without a session on the table's
  software, as `RenewalSkipped` for a renewal, and `Unleavable` where the
  leave declined. What it does is a `HoldEvent` handed
  to a callback, a `LevelChanged`, with the view of the session the change
  went out on, for each line of a webwatch, and a try that did not take says
  why, an `Untaken`; a read of the level that failed is a `LevelUnread`
  with the failure, each time, and the first read answered after one a
  `LevelReadAgain`; what the link did with its session for the hold is a
  `LinkDid`, as in a round; a renewal that sent nothing is a `RenewalNotSent`,
  which says why, and the next round decides again. Its timings are exported:
  `renewAfter`, `renewalMargin`, `tryGap` and `maxTries`. Its decisions have
  no IO and are in a private sublibrary, which the test suite reaches, and
  `withInstallerOn` runs it on any `HoldRequests`, the lock's two requests a
  `HoldLock` among them and the `Writability` of a session by its view, for
  the test suite. `readAtInstaller LOCK LINK REPORT BEFOREEXIT READ` reads
  once, a read of seconds rather than a hold: under the lock held shared, it
  reads at whatever level the controller is at, and where the read says what
  the level refused, `SomeRefused`, enters the level as a hold does, in the
  calling thread, reads that once more, and on exit runs `BEFOREEXIT` and
  leaves the level as a hold does, where its own code went out and no other
  holder holds the lock. An installer level it finds it reads at, and
  neither renews nor leaves. `readAtInstallerOn` runs it on any
  `HoldRequests`.
- `IDM.Navigator.Web.Lock`, the lock the holders of the installer level on a
  host share, since a leave ends the level for every session: one file per
  controller, `installerLock HOST`, in `$XDG_RUNTIME_DIR/idm-modbus/`,
  `Nothing` where that is not set, locked with `flock` through `filelock`
  and never removed. `fileLock` gives its `HoldLock`, and `asLastHolder`
  runs an action holding it exclusive where no holder holds it.
- `idm-dump`: `HOST` reads the registers the reference machine answered
  for, `--all` the whole parameter list, `HOST ADDRESS...` the given
  addresses once, in the same table, `--json` writes a scan capture,
  `--widths ADDRESS...` measures how many registers wide a value is, and
  `--watch SECONDS ADDRESS...` reads a few registers round after round, a
  line per read, each round after the alarm codes 1950 to 1958, whose
  lines say whether the display had lost the central unit. A read that takes in the myiDM identifier, 500 or 501,
  shows `<redacted>` for its bytes and its number. `NoValueOr` prints as
  `-- or -1.00`. The summary of the table counts a read that got
  no answer apart by why: absent, the `IllegalDataAddress` of hardware not
  fitted; refused, another exception; or failed, no answer or one that
  does not read as the register. The table, `--json` and `--widths` are
  captures that read once, through a link, and go on past a failed read
  as `idm-web --walk` does, with the same flags and exit status: a read
  that ends the connection is recorded, its loss named on stderr as
  `--watch` names it, and the next goes out on a new one, and SIGINT,
  SIGTERM and SIGHUP print what was read. A scan and a widths capture
  end with `incomplete`, null where they got to their end. Where a
  session reads other software than the first, `incomplete` names a
  version not read by its answer, as `DeviceException IllegalDataAddress`,
  where it was `UnreadRefused IllegalDataAddress`, and a request not sent
  since the session had ended as `not sent, the session had ended: …`, as
  a walk's `incomplete` does, where it was
  `not sent, the connection had ended: …`; no capture holds either. The
  table shows such a read as `(not sent, the session had ended: …)` too,
  where it was `(not sent: …)`.
- `idm-write HOST ADDRESS VALUE`, which writes a target through a link, reads the value
  as the register's scale says, writes an EEPROM target only with
  `--eeprom`, and refuses on other software with both versions. Where it
  opened no session, it says why as `idm-dump` and a drive file's
  `unopened` line do. Its
  arguments are read by `IDM.Navigator.Cli.Write`, which the test suite
  checks.
- `idm-web`: `--status` prints the user level, the controller's clock, the
  notices, and the heat pump's mode and request reasons;
  `--show SETTING...` reads settings for a person, and `--notices` the
  display's log of notices, a line per notice, to
  `captures/navigator-10-notices-*.jsonl`, each with `readAtInstaller`: at
  whatever level the controller is at, and what it refused once more at
  installer level, entering and leaving it, with SIGINT, SIGTERM and SIGHUP
  ignored from the first of them on, which from customer level takes about
  37 s, 30 of them the wait before the leave; a change of level is a line,
  on stderr for `--show`, a webwatch's level line among the notices for
  `--notices`; a setting still refused is named on stderr, and so is one
  whose `detail` got no answer in time, as a menu's and an unknown id's
  get, with the `--walk` that reads a menu, and the exit status is 1; `--enter-installer` and `--leave-installer`
  change the level, on the table's software only: on other software a
  level line `not-writable` gives in its `error`, and stderr repeats, that
  the program itself refuses, with the software the controller runs and
  the one the table describes, and every program's warning on opening a
  session says what it then refuses, naming a web version not read in
  words, as a webwatch's `software` does, where it was Haskell's `show`;
  `--leave-installer`
  refuses where a holder on the host holds the lock of the installer level,
  unless `--force`; `--set-clock [--force]`
  sets the controller's clock with the web link's `setClock`, prints the
  offset before and after, and fails where the clock is still off after
  the write; `--enter-installer` and `--set-clock` say on stderr how long
  they wait where the hour turns too soon; `--status`,
  `--enter-installer`, `--leave-installer` and `--set-clock` go through a
  web link, as every other mode does;
  `--watch SECONDS [--reason] [--installer] SETTING...` follows settings
  round after round, the two flags in either order, each once and before
  the settings. `--reason` asks the
  `system` overview first in every round. `--installer` holds the level for
  the watch with `withInstaller`, on the watch's web link: it reads the level
  every 30 s, whatever the period, enters it before the first round,
  renews it 55 minutes from each
  entry or renewal by sending the code again at installer level, which never
  leaves the level, and at once where it finds it open, enters again where it
  fell back, reads on at customer level after three tries in a row that did
  not take, and leaves it on every exit, SIGINT, SIGTERM and
  SIGHUP included, where no other holder on the host holds the lock of the
  installer level, which needs `$XDG_RUNTIME_DIR`. After an entry or a
  renewal it did not see take, it reads customer level again a second later before it gives
  up the leave. Each change of level is a line of the webwatch. The watch asks
  through a web link and `IDM.Navigator.Web.Rounds`, stamps a line with
  the time the link sent its request, and records the reply, `reply`, apart
  from what arrived before it, `earlier`, so that `idm-runtable` reads the
  reply as the connection read it. A `SETTING` is a whole number, 0 or
  more. `--walk [--installer]` walks the web backend to a webapi capture,
  sending only reads: the page of the software, the pages, a heating
  circuit's after the system overview that lists it, every graph over the
  last 30 hours and the last eight days, and the settings tree
  depth-first, asking the `detail` only of the item types that hold a
  value and opening no menu that acts on the machine. It goes on past a
  failed request as `IDM.Navigator.Capture.Tenacity` says, recording one
  that got no reply with its `error` and no `answered`, and stops where a
  new session runs other software than its first; however it ends, also
  on SIGINT, SIGTERM or SIGHUP, it is printed, its `incomplete` naming the
  request in flight and why where it stopped. It exits 0 where it got to
  its end, counting on stderr the requests that got no reply, 1 where it
  stopped, and with the signal's status on one. `--give-up-after SECONDS`
  and `--pause-after-failure SECONDS`, right after `HOST`, change how it
  goes on. `--walk [--installer] SETTING...` walks only the settings below
  the menus given, after the status: it finds each breadth-first from the
  root, asking only the `overview` of a menu the whole walk opens, so that
  it opens nothing the whole walk does not, and warns of an id that is not
  such a menu or is not listed at the level. The capture names the menus
  in `below`, and `tools/transcribe.py` refuses it, since the table needs
  the whole tree. `IDM.Navigator.Capture.Walk.walk` and `webapiCapture`
  take the menus, none for the whole walk.
  `--graphs [--installer] [GRAPH...] --span FROM[:STEP[:TO]]...` captures the same
  way the graphs given, or every graph, over the spans given, in seconds
  back from now. Both ask, after the graphs, the log `N2_LOG_HISTORY`,
  which dates the controller's last restart, before which a graph is not
  exact, and which the controller shows at installer level only; where it
  was refused or got no reply, a warning says that the capture cannot date
  that restart. With `--installer` both hold the level as a watch does,
  and print its changes on stderr. The capture stands an entry to a line,
  each with `answered` beside `captured`. Both are written by the private
  sublibrary `capture`, the walk in `IDM.Navigator.Capture.Walk`.
- `idm-drive [--control SOCKET] HOST SCHEDULE` runs a schedule of
  `schedules/` on `IDM.Navigator.Drive`: the schedule's watch and 1100,
  4122, 74 and 4108 read every round, its writes of 74, 88 and 4108, 74
  computed from 4122 where a phase states its PV, and the finals to 88,
  4108 and 74 on every exit after a write, SIGINT, SIGTERM and SIGHUP
  included. It gives way to a run already going: where the first round
  that read 1100, 74 and 4108 shows the compressor on, 74 above 0 or 4108
  other than -1.0, it writes nothing, finals included, names the signs on
  stderr and in the `end` line, whose `why` is `gave-way`, and exits 1; a
  round before it writes nothing either. A phase's 88 goes once, and
  its 74 every round or every `every`; a write the controller did not
  acknowledge, failed, refused or skipped, goes again in the next round
  that steps, a 74 with the 4108 before it. After a round read while the
  display had lost the central unit, by the alarm codes 1950 to 1958 every
  round reads first, it steps nothing and writes nothing. It prints one
  JSONL stream, the reads as `idm-dump --watch` prints them and a line per
  event, `begin` with the pid, the control socket and the schedule's text
  first, an `unstepped` line with the `outage` mark, `outage` or `unknown`,
  after a round it did not step for it, and `end` with why last. On
  other software than the table describes it writes nothing and steps no
  phase; each session it opens on one draws a warning on stderr that names
  both, as `idm-dump` and `idm-web` do, and it reads on until a signal
  stops it.
  `idm-drive --check SCHEDULE` prints the schedule's phases and connects to
  nothing. With `--control`, a running drive takes a change of phases on a
  Unix socket at `SOCKET`, mode 0600, which must not exist yet and is
  removed on exit: `idm-drive --steer SOCKET PHASE...`, each `PHASE` the
  keys of a phase as one argument (`'surplus = 1.0, until = "stop"'`),
  replaces the current phase and every later one from the next round that
  steps, unless another change or the drive's end comes first, as the reply
  says, by the rules of a schedule file, and leaves the finals as the file
  states them. A change whose phases would all end in the round that begins
  them, `until = "start"` after the start or an `after-start` that has
  passed, is refused, since that round would end the run with the finals.
  It prints the reply and exits 1 on a refusal; the stream
  records each change in a `steer` line, its text and outcome, before the
  `phase` lines it begins. A value of 74 lies within -1 to 4 kW,
  one of 88 within -1 to 1 kW, and one of 4108 is -1.0, no limit, or lies
  within 1 to 4 kW, since a limit below 1.0 ends the run, in a file's
  phases and finals and in a change alike, and the parser refuses one outside; an export a phase
  computes is bounded by 74's range too. Its lines and its warnings go out
  on a thread of their own, so that a stdout or stderr no one reads holds
  back neither the rounds nor the finals; once the finals are written it
  waits 10 s at most for the lines left, and exits without them. Its
  arguments are read by `IDM.Navigator.Cli.Drive`, which the test suite
  checks, since scripts call it.
- The five executables write UTF-8 to stdout and stderr whatever the
  locale, so a German name or unit does not end them under `LC_ALL=C`, as
  in a systemd unit without `LANG`.
- The five executables print their usage on stderr, where arguments they
  do not take send them, so a capture redirected from stdout holds none of
  it, and exit 2, as they do where an argument does not read, after saying
  why; a failure of the run exits 1, as `idm-dump`, `idm-drive`, `idm-web`
  and `idm-write` did for a usage error too. A flag the usage does not
  name is a usage error wherever it stands, also where a value goes.
  Given `--help` or `-h` anywhere in their arguments, they print it on
  stdout and exit 0, where `idm-dump` and `idm-web` took `--help` for the
  host before. Each usage is in its `IDM.Navigator.Cli.*` module, beside
  the parser of the arguments and the flags that parser takes, and the
  test suite checks that the usage names those flags and no other, and
  that the parser takes each.
- Every capture records the software its session read, and a capture's
  name carries it. `captures/README.md` names each kind, among them the
  text of `idm-dump HOST` with `idm-web HOST --status` and `--show`, as
  `navigator-10-dump-*.txt`.
- `idm-runtable RUN [--web WEBWATCH] [--writes LOG] [--mean SECONDS]
[--from HH:MM:SS] [--to HH:MM:SS] [--last]`, which lines up a watch or a
  drive capture with a web watch by time, a tab-separated row per round, with the mean of 74 the controller weighs, and the
  columns `mode`, `info`, `level`, `export` and `written` where its inputs
  hold them; `level` is `-` after an entry that failed with an error, and
  from a read of the level that failed until the next one answered, and
  a read that failed shows its status, `exception` or `error`, as a
  request of the web watch that failed shows `error`, rather than the
  last value. `--from`
  and `--to` take a time of day, which a run past midnight reaches on the
  next day.
  The mean is of what 74 held: its reads where the run reads it, and
  between them the writes at the time each went out, a write that did not
  stick at the value read back; it is `-` over a window that holds a write
  that failed after it went out, until the next read or write.
  `--writes` reads the write logs of the runs before
  `idm-drive`. It reads each capture through the parsers of `capture` and
  `schedule`, so that a line's format is stated once, and a drive's write
  that did not stick through `asWritten`; the table is
  `IDM.Navigator.Runtable` in the private sublibrary `runtable`, and its
  arguments `IDM.Navigator.Cli.Runtable`, which the test suite checks on
  `tools/fixtures/`, and on `captures/` where it holds write logs. It
  replaces `tools/runtable.py` and prints the same table, but for the level
  of a line before 2026-12-11, which it spells `Installer (2)` and
  `Customer (0)`; for `--from` and `--to` over a change of daylight
  saving time, which compare a row by what its clock showed rather than in
  the offset of the run's first row, an hour off after the change; and for
  two columns. Where a run reads every alarm code, 1950 to 1958, an
  `outage` column after them gives each round's mark as `outageFrom`
  states it, `none`, `outage` or `unknown`, in a watch and a drive file
  alike, and a round the drive did not step for its mark reads `paused` in
  `written`, rather than `-` as a round whose step wrote nothing.
- `tools/capture-dump`, which builds first and then writes a dump capture
  under its name, so what nix and cabal print stays out of it. A part that
  fails, a setting the user level does not reach among them, is recorded
  in the capture and does not stop the others; the capture is kept, the
  failures are named on stderr, and the script exits 1; after a refused
  setting, it says on stderr that `idm-web HOST --enter-installer` reaches
  the installer level. Where no web part
  printed the software, the capture is named for software `unknown`, and
  the script exits 1 as well.
- `tools/cop.py`, which reads any mix of captures and prints the
  coefficient of performance, the heat over the compressor's draw, of
  every steady 10-minute window: the draw, the heat, the air entering the
  evaporator, the heat sink's flow, the share of the Carnot coefficient,
  and whether the draw came there from below or above. `--settling`
  prints the 2-minute bins after each start and each defrost's end.
- `doc/`, the topic documents listed in `doc/README.md`, and
  `doc/verification/`, the measurements, one per file, that every claim
  about the machine cites.
- `tools/check-leaks.py`, the leak check, which refuses what must not reach
  this public repository: through gitleaks and `.gitleaks.toml`, secrets, a
  path into a home directory, an IP or MAC address outside loopback and the
  documentation ranges, an email address but the maintainer's, and a name
  in a private domain; the terms a clone lists in
  `.git/info/private-terms`, which no allowlist lets through; in what a
  commit adds and its message, the words of `tools/leaks-words.toml`; a
  tracked file an ignore rule covers; and an author or committer email
  but the maintainer's. The development shell installs it as the
  `pre-commit` and `commit-msg` hooks, and the suite `leaks` runs it over
  every commit and message; `tools/test_check_leaks.py` tests its rules.
