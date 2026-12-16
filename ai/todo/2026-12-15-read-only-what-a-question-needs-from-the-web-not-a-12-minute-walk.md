# Read only what a question needs from the web, not a 12-minute walk

A todo since 2026-12-15, asked by Dominik: walks at installer level
(Fachmann) must get faster and more specific.

## What a walk costs

`tools/webprobe.py` sends every request and then listens until
`REQUEST_INTERVAL_SECONDS`, 2 s, after it sent it, so each request that is
answered costs 2 s however fast the controller answers ("well under a
second", says the constant's comment). The cost is the number of requests:

| Walk                                    | Level     | Requests | Time  |
| --------------------------------------- | --------- | -------- | ----- |
| `navigator-10-webapi-…-2026-12-12-1804` | installer | 353      | 11:45 |
| `navigator-10-webapi-…-2026-12-15-0816` | customer  | 127      | 4:12  |
| `navigator-10-webapi-…-2026-12-15-0820` | installer | 356      | 11:59 |

At installer level 274 of the 353 are `setting` `detail`, 547 s, and 41
`setting` `overview`, 82 s: the settings tree is nine tenths of the walk.
The pages take 17 requests, the graphs 22.

## What the walks were for

None of the recent ones needed the settings tree:

- **The outage count**: the `history` of `notification` `overview`, the
  display's last 100 notices, which only the installer level returns
  (at customer level the answer holds `current` alone). One request.
  `find-what-drops-the-link-between-display-and-central-unit` asks for it
  weekly, and `the house archive` asks whether a 20101 came during a capture,
  which is this one request too.
- **The controller's last restart**: `N2_LOG_HISTORY`, one `setting`
  `detail`, installer level only, which dates the graphs.
- **The operating state over a week**: the graphs, 22 requests
  (`doc/verification/2026-12-14-20101-comes-in-every-operating-state-at-its-share-of-the-time.md`).
- **A few settings**: `PV005` and the like, which `idm-web --show` reads
  already, by id.

The whole tree stays the right tool for what it was built for, the
register table's `observed` column.

## Steps

As agreed with Dominik on 2026-12-16: first the lock of
`share-the-installer-level-between-programs-since-any-leave-drops-it-for-all`,
which every holder of the level below goes through; then the notices,
which the weekly outage count waits on; then the walk in Haskell, which
`tools/webprobe.py` duplicates the library for, and the parts of a walk
as its arguments. What talks to the machine is then Haskell, and Python
reads only files: `transcribe.py` and `runtable.py` stay, and a capture's
format is all the two share.

1. **The notices and the installer level's settings in `idm-web`, the
   level implicit.**
   - `IDM.Navigator.Web.notifications` reads `current` and drops
     `history`; read `history` too, an entry per notice: `code`, a
     number there where `current` gives a string, `textEnum`,
     `textEnum2` where given, `info` where given (on 999 and 20999 it
     names the code they close) and `dateTime`, the controller's local
     time. An answer without `history` says that the level did not reach
     it, not that the log is empty: the customer-level walks hold
     `current` alone.
   - A one-shot beside `withInstaller`, holding the shared lock from its
     first read to its exit: it reads at whatever level it finds, so that
     under an installer level someone else holds it never touches the
     level, and reads what was refused (`Inaccessible` for a setting, no
     `history`) once more after one entry, then leaves where its own
     entry may stand and it is the last holder, on every exit, with the
     signals ignored. The entry with its tries and the leave on exit are
     `withInstaller`'s, drawn out of `IDM.Navigator.Web.Installer` for
     both, not copied. A hold is the wrong tool for a read of seconds:
     it renews the sixty minutes, and needs a thread.
   - `idm-web`: `--show` runs on it, with no flag, for a setting or a
     list; a new mode prints the history, a line per notice, oldest last
     as the answer orders them, each written with aeson by the private
     sublibrary `capture`: `captured`, `software`, then the notice's
     fields; a change of level is a webwatch's level line. The capture is
     `navigator-10-notices-SOFTWARE-YYYY-MM-DD-HHMM.jsonl`, named in
     `captures/README.md`; the test suite checks its line against a
     fixture in `tools/fixtures/` made from the answer in
     `navigator-10-webapi-20.24-2608-2026-12-15-0820`, redacted as the
     captures are. `--watch --installer` keeps its flag and its hold: a
     watch's rounds would otherwise enter and leave every round.
   - On the machine: a leave seconds after an entry has not been tried
     (an entry seconds after a leave answered success and did not take,
     2026-11-10); the leave reads the level after it, so the first run
     tells. Time a run at customer level and one under an installer level
     already open, the latter beside an `idm-web --watch --installer`,
     whose reads at installer level must go on unrefused and whose level
     the one-shot must not leave, as the holds of
     `doc/verification/2026-12-16-holds-on-one-host-share-the-installer-level-and-only-the-last-leaves-it.md`
     did beside each other: the machine run the lock's todo left to it.
   - Done when the outage count since a date takes under a minute,
     entering and leaving included.
2. **The walk in `idm-web`**: `idm-web HOST --walk [--installer]`, and
   `tools/webprobe.py` and `tools/test_webprobe.py` go. The probe
   duplicates the library's websocket and pacing, the matching of an
   answer to its request (`answers` against `replyTo` and `naming`), the
   read of the software from `N2_SYSTEM_INFO`, the redaction, which has
   drifted already
   (`redaction-of-two-redacting-keys-differs-between-haskell-and-python`),
   and the fence of the three reads.
   - `Query` gains the walk's reads, each an `overview` or a `detail`:
     `home` both, `system.freshwater`, `system.heatpump.performance`,
     `energyflow`, `statistic` overview and detail by type,
     `system.heatingcircuit` by `hcId`, `weather`, and `graph` detail
     over the walk's two spans. `naming` takes the circuit's and the
     statistic's answers, which name themselves, as the probe's
     `answers` does.
   - The walk as the probe's: the software first, warning on other
     software; the pages, a circuit's page after the system overview
     that lists it; the graphs; the settings depth-first, `detail` only
     of `VALUE_ITEMS` and never into `CLOSED_MENUS`, a pure decision
     on the item's type and name that the suite checks, so that a new
     type stays unasked;
     the warning where graphs come without `N2_LOG_HISTORY`; SIGINT and
     SIGTERM keep what was walked, with `incomplete`; a refused greeting
     is redacted. `--installer` holds the level as `--watch --installer`
     does, through the lock, which ends the hand-run
     `--enter-installer`, walk, `--leave-installer`.
   - The capture keeps the webapi format, which `transcribe.py` reads:
     `software`, `entries` of `request`, `captured` and `responses`, then
     `incomplete`, written by the private sublibrary `capture` and checked
     against a fixture; the indentation may differ. Beside `captured`, an
     `answered` stamp per entry, which readers ignore, says how fast the
     controller answers.
   - The pace is `defaultPace`'s, 0.5 s after the answer, where the probe
     listens until 2 s after the request. The captures settle that
     nothing is lost: in the 36 webapi captures that parse (2026-12-16),
     each of the 6,992 entries holds exactly one message, none came
     unasked (no entry without a request), and no stderr warns
     `no answer in time`. A message after the 2 s would have been filed
     under the next request as a second one, so listening past the
     answer has caught nothing, ever.
   - What `tools/test_webprobe.py` checks moves into the suite, the
     redaction of `tools/fixtures/` there already: the refused greeting,
     and a walk SIGTERM stops is written. The matching gets the cases
     `webprobe-answers-has-no-python-test` asks for.
   - On the machine: a full walk at installer level against
     `…-2026-12-15-0820`: the same requests answered, none without an
     answer in time, nothing filed under the wrong request; its time in
     `doc/verification/`. `CLAUDE.md`'s commands,
     `captures/README.md`, `ai/doc/web-backend-and-captures.md` ("What
     `tools/webprobe.py` may send"), `doc/web-backend.md`,
     `doc/software-versions.md`, `Readme.md` and `Changelog.md` name the
     walk's new command; a measurement in `doc/verification/` stays as
     it was taken.
3. **A walk of a part**: `--walk` takes what to walk, `pages`, `graphs`,
   or the settings below an id, all of it the default, and the capture
   names the parts it holds, so that a missing request is not read as a
   missing answer; a capture without the field holds them all.
   `transcribe.py` refuses a setting id its walk of the settings lacks,
   so it refuses a capture without the whole settings tree. Decide after
   step 2 whether a full walk, at its new length, leaves this worth
   building.

Record the timings of each step in `doc/verification/`, and change the
weekly walk in `find-what-drops-the-link-between-display-and-central-unit`
to the command of step 1 once it exists.
