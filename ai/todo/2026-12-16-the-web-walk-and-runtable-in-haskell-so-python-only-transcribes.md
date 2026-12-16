# The web walk and `runtable.py` in Haskell, so that Python only transcribes

A todo since 2026-12-16, asked by Dominik, to be done first: what
`tools/webprobe.py` and `tools/runtable.py` do moves into executables of
the package, and the two scripts and their tests go. What talks to the
machine, and what reads what the executables write, is then Haskell.

Its first step was step 2 of
`read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`,
taken out of it on 2026-12-16 and put before that todo's notices, which
it does not depend on: `--walk --installer` holds the level through
`withInstaller`, not through the notices' one-shot read. That todo's
walk of a part waits on this todo's first step.

## Why

- `tools/webprobe.py` duplicates the library: the websocket and its
  pacing, the matching of an answer to its request (`answers` against
  `replyTo` and `naming`), the read of the software from
  `N2_SYSTEM_INFO`, the fence of the three reads, `MYIDM_ADDRESS`, a copy
  of `myIdmAddress`, and the redaction, which has drifted already
  (`redaction-of-two-redacting-keys-differs-between-haskell-and-python`).
- `tools/runtable.py` reads the lines that the private sublibraries
  `capture` and `schedule` write, so a watch's, a drive file's and a
  webwatch's format is stated twice, once by the writer and once by the
  reader. Its `wire_float` is a second statement of the low-word-first
  `FLOAT`. In Haskell, the reader sits beside the writer.
- `tools/transcribe.py` stays: 1,088 lines of parsing the PDF's layout,
  run on a new revision of the manual only. Its readers of a scan, a
  widths and a webapi capture stay a second statement of those formats,
  which `tools/fixtures/`, `tools/test_transcribe.py` and `test/Capture.hs`
  keep in step.

## 1. The walk in `idm-web`

`idm-web HOST --walk [--installer]`, and `tools/webprobe.py` and
`tools/test_webprobe.py` go.

- `Query` gains the walk's reads, each an `overview` or a `detail`:
  `home` both, `system.freshwater`, `system.heatpump.performance`,
  `energyflow`, `statistic` overview and detail by type,
  `system.heatingcircuit` by `hcId`, `weather`, and `graph` detail over
  the walk's two spans. `naming` takes the circuit's and the statistic's
  answers, which name themselves, as the probe's `answers` does.
- The walk as the probe's: the software first, warning on other
  software; the pages, a circuit's page after the system overview that
  lists it; the graphs; the settings depth-first, `detail` only of
  `VALUE_ITEMS` and never into `CLOSED_MENUS`, a pure decision on the
  item's type and name that the suite checks, so that a new type stays
  unasked; the warning where graphs come without `N2_LOG_HISTORY`; SIGINT
  and SIGTERM keep what was walked, with `incomplete`; a refused greeting
  is redacted. `--installer` holds the level as `--watch --installer`
  does, through the lock, which ends the hand-run `--enter-installer`,
  walk, `--leave-installer`.
- The graphs over spans of one's choosing. The seven webgraph captures
  (2026-11-09 to 2026-12-11), cited by ten documents in
  `doc/verification/`, were made by hand through the probe's `Session`,
  `graph` `detail` over spans the walk does not ask, two requests of the
  first with `toSecs`. With the probe gone, that needs a command, settled
  with Dominik on 2026-12-16:
  `idm-web HOST --graphs [ID...] --span FROM[:STEP[:TO]]...`, every graph
  where no id is given, the span in seconds as the controller takes it,
  writing the webapi format to `navigator-10-webgraph-…`; the walk's
  graph part is the same with its two spans. `Span` gains `toSecs`, which
  closes `graph-detail-with-tosecs-not-modelled-by-query`. Not chosen:
  the graphs as a part of `--walk`, which would build now the walk of a
  part that its todo decides on after this one; and no command, since
  whether 30 h at `stepSecs` 0 resolves as finely as 4 h is unmeasured,
  and a window in the past would be lost.
- The capture keeps the webapi format, which `transcribe.py` reads:
  `software`, `entries` of `request`, `captured` and `responses`, then
  `incomplete`, written by the private sublibrary `capture` and checked
  against a fixture; the indentation may differ. Beside `captured`, an
  `answered` stamp per entry, which readers ignore, says how fast the
  controller answers.
- The pace is `defaultPace`'s, 0.5 s after the answer, where the probe
  listens until 2 s after the request. The captures settle that nothing
  is lost: in the 36 webapi captures that parse (2026-12-16), each of the
  6,992 entries holds exactly one message, none came unasked (no entry
  without a request), and no stderr warns `no answer in time`. A message
  after the 2 s would have been filed under the next request as a second
  one, so listening past the answer has caught nothing, ever.
- What `tools/test_webprobe.py` checks moves into the suite, the
  redaction of `tools/fixtures/` there already: the refused greeting, and
  a walk SIGTERM stops is written. The matching gets the cases
  `webprobe-answers-has-no-python-test` asks for, and that idea and the
  redaction's close with this step.
- On the machine: a full walk at installer level against
  `navigator-10-webapi-20.24-2608-2026-12-15-0820`: the same requests
  answered, none without an answer in time, nothing filed under the wrong
  request; its time in `doc/verification/`. A webgraph capture over the
  spans of `…-webgraph-20.24-2608-2026-11-09-1836`, `toSecs` included,
  answered as that one was.
- What names the probe, to change: `CLAUDE.md`'s commands (the probe and
  its test), `captures/README.md` (the webapi and the webgraph lines),
  `ai/doc/web-backend-and-captures.md` ("What `tools/webprobe.py` may
  send"), `doc/web-backend.md`, `doc/software-versions.md`, `Readme.md`
  (the tools' list and table), `Changelog.md`, the Haddock of
  `myIdmAddress` (`IDM.Navigator.Table`) and of the redaction
  (`IDM.Navigator.Web`), and `test/Capture.hs`'s comment and check name
  that keep the two redactions in step, and the ideas that give the
  probe's command, `what-a-power-cycle-does-to-74-and-the-controller` and
  `what-ended-the-run-capped-at-1-0-before-pv006`. A measurement in
  `doc/verification/` stays as it was taken.

## 2. `runtable.py` as `idm-runtable`

`idm-runtable`, with the arguments and the output of the script, and
`tools/runtable.py` and `tools/test_runtable.py` go. Independent of step
1; after it, since the walk is what the weekly outage count waits on.

- Each line is read in the module that writes it: a watch's read line in
  `IDM.Navigator.Capture`, a webwatch's request and level line in
  `IDM.Navigator.Capture.Web`, a drive file's events in
  `IDM.Navigator.Schedule.Log`, as types, so that a drive file and a watch
  are told apart by the parse rather than by an `event` field. The suite
  checks that every line of `tools/fixtures/` reads and writes back to
  itself. The readers take the older forms the captures hold: the level
  spelled `Fachmann (2)` before 2026-12-11, and whatever else the
  comparison below finds. The `drivepv.py` write log of `--writes` is
  text, read where the table is.
- A drive's `write` event that did not stick is read through
  `decode`, not a second statement of the low word first.
- The table, pure, in a module the suite reaches: it needs `capture` and
  `schedule`, so a private sublibrary `runtable` beside them, and
  `app/runtable` keeps the arguments and the printing.
- What `tools/test_runtable.py` checks becomes a group of the suite on
  `tools/fixtures/`; its check on `captures/`, a write log and the same
  run recast as a drive file giving one table, runs where `captures/`
  holds write logs, as now, and `CLAUDE.md`'s paragraph on what the suite
  reads says so.
- Before the script goes: for every run in `captures/`, the watch or
  drive file with the webwatch and the write log beside it, the
  executable's table equals the script's byte for byte, the defects of
  `runtable-writes-dates-a-run-past-midnight-on-its-first-day` included.
  Those, and `runtable-shows-no-outage-mark-and-no-unstepped-round`,
  are fixed after, each with its check, and stay ideas until then.
- What names the script, to change: `CLAUDE.md`'s commands (the script,
  its test, and `idm-drive`'s paragraph), `Readme.md` (the tools' list and
  table), `Changelog.md`, the Haddock of `IDM.Navigator.Schedule.Log`,
  and `test/Capture.hs`'s comments and check name. A measurement in
  `doc/verification/` stays as it was taken.

Done when `tools/` holds `transcribe.py`, its test, `capture-dump` and
the fixtures only.
