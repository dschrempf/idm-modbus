# Checks, tools and documents

## Checks

**C1 `test-main-mixes-every-layer`.** Reported. `test/Main.hs`, 2254 lines, of
which `checks` is lines 245 to 1240. It interleaves framing, web parsing, the
table, encoding, the write core, versions, rounds, capture lines, the schedule
and the hold's decisions. The hold's pure checks are there, its IO checks in
`test/Web.hs`. There are three fakes: the `State` controller in `Main.hs`,
`Fake` in `Link.hs`, `Fake`/`Controller` in `Web.hs`. Adding a check is easy;
finding where an invariant is checked, or which fake to reuse, is the cost.
Proposal: split by layer, as `Link.hs` and `Web.hs` already are: frame and
connection, register and table, schedule, drive, capture, cli. `Main.hs` keeps
`main`. Mechanical, 2 to 3 h. With O3 below.

**C2 `scan-and-widths-captures-unchecked`.** Reported. `Capture.hs:79-110`:
`scanCapture` and `widthsCapture` frame their JSON by hand
(`E.unsafeToEncoding`), and no check or fixture covers them. They are the one
input to the transcription the suite does not reach. The 2026-12-05 review named
them, and D6, the captures in a private sublibrary, checked only the fixtures
that existed. Proposal: render both for a handful of samples, among them an
exception, the redacted 500, a NaN and an unread software. Decode them with
aeson, and assert the keys `transcribe.py` reads (`modbus_entries`). 30 to 60
min.

**C3 `test-suite-not-threaded`.** Read. `idm-modbus.cabal`, `common test`: the
suite links the non-threaded RTS, the executables `-threaded -N`. The link, hold
and signal checks run under another RTS than the one shipped, where `timeout`
and signal delivery differ. Proposal: the executables' flags on the suite. One
line, and a few runs for flakiness.

**C4 `web-and-dump-arguments-unchecked`.** Reported. `app/web/Main.hs:72-108`
and `app/dump/Main.hs:51-81` parse their arguments in the executable;
`periodArg` and `warn` are near copies. The flag-order rule of `--watch`
regressed once (E7 of the earlier review, the smaller defects). `the NixOS configuration`
will call these executables. Proposal: `IDM.Navigator.Cli.Web` and `Cli.Dump` in
`cli`, pure, with checks beside `writeArguments`. 1 to 2 h.

**C5 `redaction-parity-unchecked`.** Reported. Haskell `redact` and Python
`redact` agree today, rule for rule, by the reviewer's trace. They diverged once
(`redaction-differs-between-haskell-and-python`), and nothing keeps them in
step. Proposal: one fixture in `tools/fixtures/` with its redacted form, checked
by the suite and by a Python test. Small.

## Tools

**C6 `python-web-version-parser-copied`.** Reported. `web_version` is the same
in `transcribe.py:450-454` and `webprobe.py:529-533`, and the reader of the
software TSV too. `transcribe.py` already imports `REDACTED` from `webprobe`.
Import it too. Trivial.

**C7 `renamed-registers-go-unnoticed-in-doc`.** Read. `transcribe.py` says
nothing when a row's name changes against `previous`. Proposal: print each
renamed row, so that the maintainer greps `doc/` for the old name. About 5
lines. The two found now are O1.

## Documents that drifted

**O1** `doc/registers.md:100` quotes 4122 as
`Aktuelle Leistungsaufnahme Wärmepumpe` and `:113` 4126 as
`thermische Leistung (Durchflusssensor)`. The table has said
`Elektrische Gesamtleistung Wärmepumpe` and
`thermische Leistung (basierend auf Durchflusssensor)` since the revision-12
transcription (7ae903a). Read.

**O2** CLAUDE.md:

- "`decode` and its inverse `encode`": `encode` is the inverse of `asWritten`,
  as its Haddock says; `decode` maps sentinels to `NoValue`, which has no
  encoding.
- The web stack is "joined to the first only by `Host` and by the parameter
  identifier". It also imports `Address` and `myIdmAddress` (`Web.hs:99-100`,
  for the GLTMON redaction), `Software` and `navigator10Software`
  (`Session.hs:57-58`), and `Link.Core`.
- "`Query`, which has a constructor for each read", and `doc/web-backend.md:18`.
  `Query` has none for the circuit, statistic, home, weather or energy-flow
  reads the probe sends. Say "each read the library needs"; decided 2026-12-07.

**O3** CLAUDE.md's test paragraph: "a new invariant is a new entry in `checks`",
and "everything is decoded from literal byte strings, but for the checks of a
connection, which run against a listener … that never answers". The checks live
in 15 groups across three modules. `webChecks` runs a fake backend that answers;
the signal checks raise signals on the test process; checks read `schedules/`
and `tools/fixtures/`. Rewrite it with C1.

**O4** Haddock:

- `Register.hs:64-66`: `DWord` "occurs in neither revision 10 nor revision 12 of
  the Navigator 2.0 list"; the table is from 812663 rev. 0, which has none
  either.
- `Register.hs:172`: `Range` is "documented bounds for a writable register".
  Read-only rows carry ranges, and `decode` depends on them: the -1 of a
  `FLOAT`, a negative `UCHAR`, a `WORD`'s sign. A transcription change that
  trusted this would turn 1005's "Aus" into `NoValue`.
- `Client/Internal.hs:29,52`: `Rounds` retires or replaces a session; the link
  does.
- `IDM.Modbus.TCP`'s header names `Failure` as clashing, not `Ending`.

**O5** Notes in `ai/doc`:

- `table-transcription`, line 28: `$$(registerOf …)` "repeats the script's
  refusals". It repeats the read-only and the write-only-EEPROM refusals
  (`Target/Splice.hs:38-45`), not the family member's or the name checks.
- `web-backend-and-captures`, lines 88-90: `decide` is in "the private
  sublibrary `fachmann`"; it is in the public `IDM.Navigator.Web.Fachmann`. The
  watch "reads the level with a `status` `overview` first in every round"; the
  hold reads it every `holdPeriodSeconds`, in a thread of its own.

**O6** The one table, decided 2026-12-07: the headers of `Client` and
`Web.Session` say that a session judges against the one table, the software in
`writable` and `sampleAgreement`, the labels in `sampleOf`, also for a
`Register` a consumer built.
