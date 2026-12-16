# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

    nix develop                        # toolchain: cabal, HLS, ormolu, cabal-fmt, pdftotext
    cabal build
    cabal test                         # prints one line per check
    cabal test --test-options='unit eeprom'   # only the checks whose name contains one of the words
    cabal run idm-dump -- HOST         # read the registers a reference machine answered for
    cabal run idm-dump -- HOST --all   # sweep the whole parameter list
    cabal run idm-dump -- HOST 1090 1100   # read the named addresses once, as the same table
    cabal run idm-dump -- HOST --json > captures/navigator-10-scan-SOFTWARE-YYYY-MM-DD-HHMM.json
    cabal run idm-dump -- HOST --give-up-after 600 --pause-after-failure 5 --json   # how a capture that reads once goes on past a failure; idm-web's --walk and --graphs too
    cabal run idm-dump -- HOST --watch 10 1066 1012 > captures/navigator-10-watch-SOFTWARE-YYYY-MM-DD-HHMM.jsonl
    cabal run idm-dump -- HOST --widths 1534 1074 > captures/navigator-10-widths-SOFTWARE-YYYY-MM-DD-HHMM.json
    tools/transcribe.py manual/812663-rev0.pdf --scan SCAN [--webapi WEBAPI --widths WIDTHS]
    tools/transcribe.py                # without the manual: its rows carried over from the TSVs, as it prints them
    IDM_PIN=... tools/capture-dump HOST [SETTING...]   # a dump capture, named for you; build output stays out of it; an installer-level setting needs --enter-installer first
    IDM_PIN=... cabal run idm-web -- HOST --walk --installer > captures/navigator-10-webapi-SOFTWARE-YYYY-MM-DD-HHMM.json   # --installer optional, and for --graphs too
    IDM_PIN=... cabal run idm-web -- HOST --walk --installer 10256 10151 > captures/navigator-10-webapi-SOFTWARE-YYYY-MM-DD-HHMM.json   # only the settings below the menus given
    IDM_PIN=... cabal run idm-web -- HOST --graphs --installer 102 --span 7200 86400:0:79200 > captures/navigator-10-webgraph-SOFTWARE-YYYY-MM-DD-HHMM.json   # no id: every graph
    IDM_PIN=... cabal run idm-web -- HOST --status      # user level, clock, notices
    IDM_PIN=... cabal run idm-web -- HOST --show 4768   # a setting, read for a person; enters and leaves the installer level where it is refused
    IDM_PIN=... cabal run idm-web -- HOST --notices > captures/navigator-10-notices-SOFTWARE-YYYY-MM-DD-HHMM.jsonl   # the display's log of notices, as --show reads
    IDM_PIN=... cabal run idm-web -- HOST --watch 10 4768 5888 > captures/navigator-10-webwatch-SOFTWARE-YYYY-MM-DD-HHMM.jsonl
    IDM_PIN=... cabal run idm-web -- HOST --watch 10 --reason --installer 4768 5888 > captures/navigator-10-webwatch-SOFTWARE-YYYY-MM-DD-HHMM.jsonl   # holds the installer level
    IDM_PIN=... cabal run idm-web -- HOST --enter-installer   # and --leave-installer [--force], refused while a holder on the host holds the lock
    IDM_PIN=... cabal run idm-web -- HOST --set-clock        # --force whatever the offset
    cabal run idm-write -- HOST 74 3.0               # a target; --eeprom where it costs a cycle
    cabal run idm-drive -- HOST schedules/dry-run.toml > captures/navigator-10-drive-SOFTWARE-YYYY-MM-DD-HHMM.jsonl   # SIGTERM the pid of its begin line
    cabal run idm-drive -- --check schedules/dry-run.toml   # a schedule's phases, connecting to nothing
    cabal run idm-drive -- --control "$XDG_RUNTIME_DIR/idm-drive.sock" HOST SCHEDULE > captures/navigator-10-drive-SOFTWARE-YYYY-MM-DD-HHMM.jsonl   # a run that takes a change of phases
    cabal run idm-drive -- --steer "$XDG_RUNTIME_DIR/idm-drive.sock" 'surplus = 1.0, until = "stop"'   # replaces the current phase and the later ones
    cabal run idm-runtable -- DRIVE --web WEBWATCH   # a run lined up by time; --last for a status line; a watch and --writes for a run before idm-drive
    python3 tools/test_transcribe.py   # transcribe.py's readers of a scan, a widths and a webapi capture, on tools/fixtures/, and what it carries over without the manual
    ormolu -i $(git ls-files '*.hs' ':!lib/idm-modbus/IDM/Navigator/Target.hs')   # formatting; transcribe.py writes Target.hs
    cabal-fmt -i idm-modbus.cabal

The test suite is a list of `(name, Outcome)` pairs, grouped by layer in the
modules of `test/`, and `test/Main.hs` runs every group. A new invariant is a
new entry in its layer's group: `Modbus` the framing and a connection,
`Register` the table, decoding, encoding and the targets, `Software` a version,
`WriteCore` a write's decision, `Link` a link, `Rounds` rounds and their
cadence, `Drive` the drive loop and a schedule's drive, `Runtable`
`idm-runtable`'s table and arguments, `Schedule` a schedule's
parser and step and the socket that steers it, `Capture` a line the
executables print, the walk, how a capture that reads once goes on past a
failure, and the fixtures of `tools/`, `Cli` the executables' arguments,
how a capture's end reads and exits, and their output, `WebProtocol` the
web protocol and a web session, `Web` a web link, a web round and the hold
in IO, `Hold` the hold's decisions, `Signals` the signal handlers. A check against a fake reuses
its layer's: `FakeController`'s controller in `State`, which rounds and drives
read through a link, `WriteCore`'s for a write, `Link`'s for a link from several
threads, `Web`'s web link and controller for a web link and the hold. `Support`
holds what several groups share. `test/Check.hs` builds an `Outcome`: `expect
actual expected` prints both values where they differ, `that` names a condition
with nothing worth printing, and `inCase` names the case a failure is of.

The suite needs no heat pump. It opens listeners on the loopback interface,
for Modbus and as fake web backends, each under a time limit, so that a defect
fails its checks (`timedOut`) rather than hanging the suite; it raises SIGHUP
and SIGTERM on its own process; and it reads `schedules/`,
`data/navigator-10-targets.tsv` and `tools/fixtures/`, and `captures/`
where it holds write logs, each with its watch, to check that a write log
and the same writes as a drive file's give one table.

Reaching a real machine needs Modbus TCP switched on in the controller (service
level, "Gebäudeleittechnik", "Modbus TCP" to "Ein"; the service code is the day
and month of the current date). Port 502, unit id 1: `navigatorPort` and
`navigatorUnit`.

## Architecture

The machine is a Navigator 10, and the table is transcribed from 812663,
its Modbus manual, for software 20.23. 812170, the Navigator 2.0's manual,
prints the same parameter list but for the zone modules' rooms 7 to 9;
`doc/sources.md` says how the two differ and why the controller is the
Navigator 10.

The register table is data, not code, and it flows one way:

    manual/812663-rev0.pdf → pdftotext -layout and -bbox → tools/transcribe.py
      → data/navigator-10-{registers,enums}.tsv → splice → IDM.Navigator.Table
      → lib/idm-modbus/IDM/Navigator/Target.hs (with data/navigator-10-targets.tsv)

`tools/transcribe.py` is the only thing that may write those two TSVs and
`IDM.Navigator.Target` — editing them by hand makes the next revision of the
manual impossible to apply cleanly. A defect in a register name, unit or
range is a defect in that script, not in the Haskell parser. The hand-written
inputs are `data/navigator-10-targets.tsv`, the registers a write may go
to, each with the register's name and datatype it was tried on and a `note` of what the
machine showed, which becomes its constructor's Haddock,
`data/navigator-10-gltmon-parameters.tsv`,
`data/navigator-10-measured-enums.tsv`, the codes measured beside the
manual's, `data/navigator-10-measured-ranges.tsv`, the ranges measured
where the manual prints none, each citing its measurement,
`data/navigator-10-software.tsv`, and
`data/navigator-10-settings.tsv`, the ids of the web settings
`IDM.Navigator.Web` names, which the script checks against a webapi
capture's walk. Listing a target goes with trying on the machine that a
write to it takes effect. Note `table-transcription`: what the
script reads, refuses and writes; read it before running or changing it, or
adding a target.

The table describes one software of the controller,
`data/navigator-10-software.tsv`. A write and a change of the user level go
ahead only on it, a read on any. Every session reads the software when it
opens and when it reconnects, and every capture records it;
`doc/software-versions.md` says where each channel reads it.

What the machine answered lives in `captures/`, which git ignores because the
repository is public; `captures/README.md` names the files, and a document in
`doc/` cites a capture by its path there. No capture holds what names the
machine: the myiDM identifier, `myIdmAddress`, and the strings a web page
prints for it are redacted. `manual/` holds every manufacturer's document
the repository cites, so that it needs no other copy, and is ignored by git
too, as is `community/`, clones of the projects the
"Community work" of `doc/sources.md` names. They are evidence to weigh,
not code to run, and a document cites one by its upstream name, not by
its path there.

The web backend is a second channel. `IDM.Navigator.Web` sends only its
reads, `overview`, `detail` and `traverse`: `save` and `execute` stay out of
it, but for the writes of `IDM.Navigator.Web.Level` and
`IDM.Navigator.Web.Clock`. Note `web-backend-and-captures`: what its captures
are evidence for, which `detail` requests the walk of `idm-web --walk` may
send at installer level, and how the user level behaves; read it before
changing the walk or the web modules, or reading a web capture as evidence.

The modules stack, each refusing to know the next one's business:

- `IDM.Modbus.TCP.Internal` — framing and sockets for the two read function
  codes and the two write ones, 6 and 16. Returns raw bytes in wire order and
  a `Failure` for anything else. A request that leaves the stream out of
  step — no answer in time, an answer to another request — ends the
  connection, and later requests fail unsent. `IDM.Modbus.TCP` is what a
  consumer may reach of it: the vocabulary of a request and its failure, no
  connection, so neither connecting nor reading nor writing.
- `IDM.Navigator.Register` — the manual's vocabulary as types, plus
  `asWritten`, a read's bytes as the wire carries them, its inverse
  `encode`, and `decode`, which adds the conventions the manual leaves out:
  a sentinel decodes to `NoValue`, which nothing encodes. Every distinction
  the manual draws in prose or a footnote is a constructor, so a caller
  cannot silently ignore it.
- `IDM.Navigator.Table` — parses the TSVs at compile time, so a row that does
  not parse fails the build; exposes `navigator10`, `readable`,
  `presentOnReference`, what the reference machine answered for,
  `enumLabel`, `navigator10Software`, the software the table describes, and
  `myIdmAddress`, the register no capture holds.
- `IDM.Navigator.Named` — the registers the package reads by name, the
  software's, the alarm codes, 1100 and 4122, each spliced from the table
  at compile time, as a target's register is, so that a table without one
  fails the build; and `NoticeCode`, what an alarm code holds.
- `IDM.Navigator.Software` — a version as the table states it and as each
  channel reads it, and whether the two agree, and so whether a session may
  write, a `Writability`, which the hold and a schedule's drive take of a
  session's view; the type is `IDM.Navigator.Writability`, in `internal`,
  so that the hold's decisions reach it, and the library re-exports it.
- `IDM.Navigator.Client` — sessions, pacing, and pairing a read with its enum
  label. A `Session` reads the software when it opens; `writable` gives the
  `Writable` that `write` needs only on the software the table describes, and
  every `Sample` says by `sampleAgreement` whether the table describes the
  software it was read on, which a read on any goes ahead on.
- `IDM.Navigator.Target` — generated: `Target (c :: Cost)`, a constructor per
  target, and `targetRegister`, total.
- `IDM.Navigator.Write` — `write`, whose `Outcome c` carries the cost. An
  EEPROM write reads first and sends nothing when the value is held already;
  a volatile one always sends. Both read back. The decision is `writeWith`
  in `IDM.Navigator.Write.Core`, over any register and any monad, so the
  test suite runs it against a fake controller in `State`. It lives with
  the framing and `IDM.Navigator.Register` in `lib/core/`, the private
  sublibrary `core`, which the library re-exports but for that module,
  `IDM.Modbus.TCP.Internal` and `IDM.Navigator.Duration`, whose types a
  module that takes them re-exports: a consumer reaches a register only through a
  target, and a connection not at all: a session's stays in the hidden
  `IDM.Navigator.Client.Internal`, for `IDM.Navigator.Write`.
- `IDM.Navigator.Link` — one session per program, shared by its parts from
  any thread: each read and each write, whole, goes under the link's lock,
  which drops an ended session, retires an idle one, opens one where none
  is held, and paces requests by the time of the last answer, whoever
  asked. It takes reads and writes, never an action on the session. What
  it did with the session comes back with the call's result, for the
  caller to report once the lock is released, and names the session by a
  `SessionView`, its software, never the session itself. It is parametric in its
  session, `LinkOn s v` over a `LinkRequests`, so the test suite runs it
  on a fake from several threads. `newLink` takes no session: a link
  opens its own. What does not depend on the channel, the lock and what it
  does with the session, is `IDM.Navigator.Link.Core`, generic in the
  session, its view, why it fails to open and why it ends, for the web
  backend's link to share. It runs any action on the session, and its
  `holding` hands a link a session the caller keeps, which is why it lives
  in `lib/internal/`, the private sublibrary `internal`, which the library
  depends on and does not re-export, and the test suite reaches.
- `IDM.Navigator.Rounds` — reading what each part of a program needs, round
  after round: the union of the `Need`s due once per `Period`, a need due
  `Every` so many rounds, through a link, and each part handed the reads it
  named. Every round reads the alarm codes 1950 to 1958 first, besides the
  needs, and carries its `Outage`: `InOutage` where one read 20101, the
  display's notice that it has lost the central unit, while it answers with
  the values of the moment it did; `OutageUnknown` where one was not read;
  `NoOutage` otherwise. The mark lags an outage's start by a round or two.
  A need is handed the mark, and the alarm codes' reads only where it names
  them. A read that finds no session,
  or loses it, ends the round, and the next round's first read has the
  link open a new one. A read is stamped with the time the link sent it,
  so a wait for another part's request is not in it. Nothing prints: a
  read, and what the link did with
  its session, an opening, a loss and a retirement, are each a
  `RoundEvent`, `ReadDone` or `LinkDid`, handed to a callback. What does
  not depend on the channel, the needs, which are due in a round, and the
  loop that starts one every period on an injected clock and sleep, is the
  hidden `IDM.Navigator.Rounds.Core`, which the web backend's rounds and
  `IDM.Navigator.Drive` run too.
- `IDM.Navigator.Drive` — the loop every driver shares: after each round it
  writes through the link the `Command`s its step answers with, to a
  `Target 'Free` only and only where the link's session runs the table's
  software, and on every exit the final values, which nothing thrown once
  they began stops; `release` writes them alone, for a program's own exit.
  The step, handed its reads and what its last commands came to, is where
  a strategy goes, so the module holds none, and it installs no signal
  handler. After a round marked `InOutage`, or `OutageUnknown` on a session
  that stands, it calls no step and sends nothing, an `Unstepped` event,
  and hands the next step it calls what the commands before came to; an
  `OutageUnknown` round that found no session or lost it is stepped and
  its commands skipped, as before.
- `IDM.Navigator.Signals` — what a program that writes calls once, so that
  the first SIGINT, SIGTERM or SIGHUP interrupts the thread whose exit
  writes the finals, as an `Interruption`, and all three are ignored from
  then on. Nothing in the package installs it of its own accord.

The web backend has a stack of its own beside it. It takes from the first
`Host` and `Port` and the socket's opening, the parameter identifier, the
table's software, `myIdmAddress`, which its redaction reads, the setting ids
`IDM.Navigator.Table.Parse` splices from `data/navigator-10-settings.tsv`,
`IDM.Navigator.Duration`, and the cores of the link and the rounds:

- `IDM.Navigator.Web` — the protocol's vocabulary: `Query`, which has a
  constructor for each read the library needs and none for `save` or
  `execute`, rendered through a private type of the three read commands, its
  controller, command and data stated once for `queryJSON`, `parseQuery`
  and `answerKey`, and parsers that hand back an answer they do not
  recognize rather than read it as empty. The envelope every request
  travels in, the controllers by their dotted names and the rule of an
  answer's key, is the hidden `IDM.Navigator.Web.Envelope`.
- `IDM.Navigator.Web.Change` — hidden: the writes as data, a `Change`
  each, the code of the installer level saved, a notice acknowledged and
  the clock saved, rendered by `changeJSON` from a private command whose
  one constructor is `save`, and how the reply to each is told.
- `IDM.Navigator.Web.Connection` — the websocket; sends a `Request`, a
  `Query` asked or a `Change` made, and nothing else, and tells its reply
  by what the request is. The package does not expose it, since a change
  writes.
- `IDM.Navigator.Web.Session` — sends a `Query` and nothing else. Reads the
  software when it opens, and gives the `Writable` the writes of the
  level and of the clock need.
- `IDM.Navigator.Web.Level` — the writes: entering the installer level,
  with a code spelled from the controller's clock, from customer level only,
  renewing it with the same code from installer level only, which never
  leaves the level, and leaving it. The
  level is the controller's, not the connection's, and the controller ends
  it too, sixty minutes from the last entry or renewal; anyone else, at the display or
  remotely, may change it sooner (`doc/web-backend.md`).
- `IDM.Navigator.Web.Clock` — the other write: setting the controller's
  clock to the host's local time, at customer or installer level, only where a
  status read bounds the offset past a threshold and within a bound, unless
  forced, and never where it could move the controller's hour while a code
  spelled from it may be on its way. When to set it is the consumer's choice.
  What the level's writes and this one share of waiting for the hour is the
  hidden `IDM.Navigator.Web.Hour`.
- `IDM.Navigator.Web.Link` — one web session per program, shared from any
  thread, on the core of `IDM.Navigator.Link`: a request takes what arrived
  before it off the session's one inbox, so the session needs the lock as
  much as a Modbus one. It sends a `Query`, and the writes of the level
  and of the clock where the session runs the table's software, each a
  `WebWrite` that one interpreter, `Writes`, runs; an entry,
  a renewal or a write of the clock waits for the hour to turn with the
  lock released.
- `IDM.Navigator.Web.Rounds` — asking what each part of a program needs,
  round after round, through a web link, as `IDM.Navigator.Rounds` reads
  registers, on the same core and with the same names; nothing prints,
  each query and what the link did is an event handed to a callback. A
  round stops at a query that found no session, as a Modbus round does, but
  goes on after a loss.
- `IDM.Navigator.Web.Installer` — holding the installer level while a program
  reads: `withInstaller` enters it, renews it, which never leaves it, 55
  minutes from each entry or renewal and at once where it finds it open,
  enters again where it fell back, and reads on at customer level after
  three tries that did not take, through the web link, its first round
  before the action begins, so that the action begins at installer level,
  and the later ones in a thread of its own, and leaves it on every exit where it is the last
  holder on the host, no sooner than `tryGap` after its last code, since a
  leave seconds after an entry takes the notice and leaves the level
  standing. `readAtInstaller` reads once instead, for `idm-web --show`
  and `--notices`: at whatever level it finds, and what was refused once
  more after an entry, which it leaves as a hold does; a level it finds it
  neither renews nor leaves. Its decisions have no IO and are
  `IDM.Navigator.Web.Installer.Core`, in the
  private sublibrary `internal` too, with the web backend's types they
  need, `IDM.Navigator.Web.Types`, which the library re-exports from the
  modules where they belong. The hold runs on any `HoldRequests`, so that
  the test suite runs it on a fake.
- `IDM.Navigator.Web.Lock` — the lock the holders of the installer level on
  a host share, since a leave ends the level for every session: a file per
  controller in `$XDG_RUNTIME_DIR`, held shared by each holder and taken
  exclusive, without waiting, by the one that leaves. Its two requests are
  a `HoldLock`, which the test suite fakes.

What the executables print as a capture is evidence, not interface: the
private sublibrary `capture` writes every line of it with aeson, in the
field order and spacing `tools/` reads, and the test suite checks every
line of `tools/fixtures/` against it. A line kind is one record, which its
writer takes and its parser returns, so that a reader of a capture is a
parser beside its writer rather than a second statement of the format;
an older form a capture holds is a constructor. `IDM.Navigator.Capture` holds the
lines of a watch, a scan and a widths probe, and the fields the drive log,
`IDM.Navigator.Schedule.Log`, shares with them; `IDM.Navigator.Capture.Web`
a webwatch's line of a request and of a change of level, and a notices
capture's line of a notice;
`IDM.Navigator.Capture.Walk` the walk of `idm-web --walk` and `--graphs`,
which asks only through a web link, its decision of which items of the
settings tree to ask, also below the menus a walk of a part is given, and
the webapi capture it prints;
`IDM.Navigator.Capture.Tenacity` how a capture that reads once, a walk, a
scan or a widths probe, goes on past a failed request, and when it gives
up. A failure is decided once: a session classifies it and never retries,
a link opens a new session after one ended and never sends a request
again, and the program's loop alone decides what follows, a capture as
that module says, its failures the channel's types, which become text
only where a capture's line or a person reads them. The redaction
stays in `IDM.Navigator.Web`: the connection redacts every message as it
arrives, so no session holds what names the machine.

Writing some registers wears out an EEPROM (a register's `Persistence`), so
the cost is in the type of every target and every outcome rather than in an
extra argument, and `idm-write` refuses an EEPROM target without `--eeprom`:
the private sublibrary `cli` decides that, so that the test suite reaches it,
and reads the arguments of every executable, which services and scripts
call, so that a change to them fails a check; its
`IDM.Navigator.Cli.Output` prints on a thread of its own, so that a
stdout no one reads holds back no write.
A confirmed write says the register stored the value, not that the controller
acts on it; checking that is the consumer's concern.

The package is an interface to the controller and stays one: it reads, it
sets the user level, and it writes. Deciding what the heat pump should
do — from a PV surplus, a meter, a tariff, the household's appliances — belongs
to its consumers, and no such strategy goes in here, not even as an example. A
write of the surplus register 74, of its target 88, or of the power limit 4108
is interface; computing any of them is not.
A schedule, written before a run to see how the controller responds or to
run it, is not a strategy: `idm-drive` runs one from `schedules/`, and
`idm-runtable` lines up what it wrote with what the controller did,
through the parsers of `capture` and `schedule`; its table is the private
sublibrary `runtable`.
`idm-drive` ships with the package and computes 74 from 4122, the PV a
phase states less the heat pump's draw, and holds no strategy all the
same: the schedule states what it computes and when. A person may change
a running schedule's phases where something unforeseen happens, through
the socket of `--control`, and the run's capture records each change; a
change is phases as a file states them, so it computes nothing a file
could not, and the finals stay the file's. The schedule, its parser, its
step, the drive that steps it, in which rounds and on what it reads of
them, and the socket that steers it are the private sublibrary
`schedule`, which a consumer does not reach, and the loop they run on,
`IDM.Navigator.Drive`, holds no strategy. `app/drive` keeps the arguments,
the signals, the printing and the link.

## Things the wire does that surprise people

- A 32-bit float arrives **low word first**, against the usual Modbus habit.
- An unfitted sensor answers with a sentinel (`-1.0` for a `FLOAT`,
  `-1` for a `UCHAR`, `65535` for a `WORD`), not an
  exception; `decode` returns `NoValue` so a -1 never enters a temperature
  series. A `FLOAT` whose documented or measured range does not rule -1
  out — most document none — decodes it to `NoValueOr`, since -1 °C is a
  temperature; the caller decides. A `WORD` is two's complement where the parameter list documents a
  negative minimum for it, or a negative default for a read-only one, and
  there 65535 is a value rather than a sentinel: the pump control signals at
  1074 and 1104 to 1109 read it as "not being driven".
- A `UCHAR` arrives as a whole register, `ffff` and not `00ff`, and the
  controller reads it as a signed word: it prints the `fffe` of 1714 and 1715
  as -2. At 1005 `ffff` is no sentinel but the operating mode "Aus", a code
  the manual does not print; its range, widened to -1, says so.
- The Navigator stalls when polled hard, hence `pollInterval`.
- It closes a connection left idle for 12.25 s, hence
  `pollIdleLimit`.

`doc/` holds topic documents, each the current knowledge on its topic and
its open questions; `doc/README.md` lists them. `doc/verification/DATE-SLUG.md`
holds the measurements, one per file, its finding in its title; a topic
document cites one for every claim about the machine. A new measurement goes
into `doc/verification/`, and what it changes into the topic documents, so
that they never read as a log. `doc/software-versions.md` dates the
controller's software, so it says which software a measurement was made on.

## Conventions

- Documents go straight into `doc/`, not into the AI directory's `doc/`. They
  are part of the project's argument for why the table can be trusted, so they
  are written and reviewed like source. Plans, TODOs and scratch notes still go
  to the AI directory.
- A document states what the controller and the model do. The installation
  they were measured on stays out of the repository: its layout and its
  settings but for what a finding needs, and its defects, repairs and
  history.
- A change a user or consumer can see — a target, a module's exports, an
  executable's arguments or output, a tool — goes into `Changelog.md` under
  "Unreleased", and into `Readme.md` where the README states what it changes:
  its status lists the targets and what the machine showed for each, as
  does each target's `note` in `data/navigator-10-targets.tsv`. A
  measurement that changes what a target does updates all three.
- Haddock header on every module: name, description, copyright, license.
- Every duration is a `NominalDiffTime`, and so is an instant on the
  monotonic clock, since an unspecified origin. `IDM.Navigator.Duration`,
  in `core`, is the one place that converts to the microseconds
  `threadDelay` and `timeout` take, and reads that clock. A duration a
  person, a file or the web backend states in whole seconds is held as
  its `PositiveSeconds` or `NonNegativeSeconds`, built checked, and made a
  `NominalDiffTime` by `toDuration` where it is used.
- German register names and the manufacturer's identifiers (`FLOAT`, `FW030`,
  `B32`) are quoted verbatim; prose is US English. So are identifiers, flags
  and what the executables print, even where the controller's term is
  German: the user level is `Customer` and `Installer`, not "Kunde" and
  "Fachmann". A German term is quoted once where its English one is
  defined, so that a reader can match it to the display.
- Commits follow Conventional Commits, whatever the older history shows:
  `type(scope): summary`, the summary in the imperative and lower case, the
  scope optional and free. Types: `feat`, `fix`, `docs`, `test`, `refactor`,
  `build`, `chore`; a change only to the AI directory is `chore(ai)`. A merge
  keeps git's default message.
