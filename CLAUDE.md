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

`test/Main.hs`'s header says how the suite is grouped by layer, which fake a
new check reuses, and what the suite touches outside its process; it needs
no heat pump.

## Architecture

The machine is a Navigator 10, and the table is transcribed from 812663,
its Modbus manual, for software 20.23; `doc/sources.md` says how 812170,
the Navigator 2.0's manual, differs and why the controller is the
Navigator 10.

The register table is data, not code, and it flows one way:

    manual/812663-rev0.pdf → pdftotext -layout and -bbox → tools/transcribe.py
      → data/navigator-10-{registers,enums}.tsv → splice → IDM.Navigator.Table
      → lib/idm-modbus/IDM/Navigator/Target.hs (with data/navigator-10-targets.tsv)

`tools/transcribe.py` is the only thing that may write those two TSVs and
`IDM.Navigator.Target`: editing them by hand makes the next revision of the
manual impossible to apply cleanly, and a defect in a register name, unit or
range is a defect in that script, not in the Haskell parser. The other
`data/navigator-10-*.tsv` are written by hand: `targets` (the registers a
write may go to, each with the name and datatype it was tried on and a
`note` of what the machine showed, its constructor's Haddock; listing a
target goes with trying on the machine that a write to it takes effect),
`gltmon-parameters`, `measured-enums` and `measured-ranges` (each citing its
measurement), `software`, and `settings` (the web setting ids, which the
script checks against a webapi capture's walk). Note `table-transcription`:
read it before running or changing the script, or adding a target.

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
too, as is `community/`, clones of the projects the "Community work" of
`doc/sources.md` names. They are evidence to weigh, not code to run, and a
document cites one by its upstream name, not by its path there.

The web backend is a second channel. `IDM.Navigator.Web` sends only its
reads, `overview`, `detail` and `traverse`; `save` and `execute` go out
only as the writes of `IDM.Navigator.Web.Level` and
`IDM.Navigator.Web.Clock`. Note `web-backend-and-captures`: read it before
changing the walk or the web modules, or reading a web capture as evidence.

### Modules

A module's Haddock header is the source for what it does and what it
refuses to know; read it before changing the module.
`rg -m1 Description lib app` gives a line per module, and the comments of
`idm-modbus.cabal` say what each sublibrary is for and why it is private. The modules stack,
each refusing to know the next one's business; hidden ones (`other-modules`)
in parentheses:

- `core`, private, re-exported but for `IDM.Modbus.TCP.Internal`,
  `IDM.Navigator.Write.Core` and `IDM.Navigator.Duration`:
  `IDM.Modbus.TCP.Internal`, `IDM.Modbus.TCP`, `IDM.Navigator.Register`,
  `IDM.Navigator.Write.Core`, `IDM.Navigator.Duration`.
- `internal`, private, the test suite reaches it: `IDM.Navigator.Link.Core`,
  `IDM.Navigator.Writability`, `IDM.Navigator.Web.Types`,
  `IDM.Navigator.Web.Installer.Core`.
- The library, Modbus, all under `IDM.Navigator`: `Table`
  (`Table.Parse`), `Named`, `Software`, `Client` (`Client.Internal`),
  `Target` (generated; `Target.Splice`), `Write`, `Link`, `Rounds`
  (`Rounds.Core`), `Drive`, `Signals`.
- The library, web, all under `IDM.Navigator.Web`: `Web`, which
  re-exports `Query`, `Status`, `Operation`, `Setting` and `Redact`
  (`Envelope`),
  (`Change`), (`Connection`), `Session` (`Session.Internal`), `Level`,
  `Clock` (`Hour`), `Link`, `Rounds`, `Installer`, `Lock`.
- Private, evidence and tools rather than interface: `capture`
  (`IDM.Navigator.Capture`, `.Fields`, `.Tenacity`, `.Walk`, `.Web`), `schedule`
  (`IDM.Navigator.Schedule`, `.Parse`, `.Step`, `.Drive`, `.Control`,
  `.Log`), `runtable`, `cli`.
- `app/`: an executable each, `idm-dump`, `idm-drive`, `idm-runtable`,
  `idm-web`, `idm-write`.

What holds across them:

- A consumer reaches a register only through a `Target`, and a connection
  not at all. Every read and write of a program goes through its one link
  per channel, from any thread; nothing in the library prints: what a
  link, a round, a drive or a hold did is an event handed to a callback.
- A failure is decided once: a session classifies it and never retries, a
  link opens a new session after one ended and never sends a request
  again, and the program's loop alone decides what follows, a capture as
  `IDM.Navigator.Capture.Tenacity` says. Failures are the channel's types,
  and become text only where a capture's line or a person reads them.
- What the executables print as a capture is evidence, not interface:
  `capture` writes every line, a line kind one record its writer takes and
  its parser returns. The redaction stays in `IDM.Navigator.Web`: the
  connection redacts every message as it arrives, so no session holds what
  names the machine.
- Writing some registers wears out an EEPROM (a register's `Persistence`),
  so the cost is in the type of every target and every outcome rather than
  in an extra argument, and `idm-write` refuses an EEPROM target without
  `--eeprom`. A confirmed write says the register stored the value, not
  that the controller acts on it; checking that is the consumer's concern.
- Every duration is a `NominalDiffTime` (see Conventions).

The package is an interface to the controller and stays one: it reads, it
sets the user level, and it writes. Deciding what the heat pump should
do — from a PV surplus, a meter, a tariff, the household's appliances — belongs
to its consumers, and no such strategy goes in here, not even as an example. A
write of the surplus register 74, of its target 88, or of the power limit 4108
is interface; computing any of them is not.
A schedule, written before a run to see how the controller responds or to
run it, is not a strategy: `idm-drive` runs one from `schedules/`, and
`idm-runtable` lines up what it wrote with what the controller did.
`idm-drive` computes 74 from 4122, the PV a phase states less the heat
pump's draw, and holds no strategy all the same: the schedule states what
it computes and when. A person may change a running schedule's phases
through the socket of `--control`, and the run's capture records each
change; a change is phases as a file states them, so it computes nothing a
file could not, and the finals stay the file's. `IDM.Navigator.Drive`, the
loop it runs on, holds no strategy.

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
