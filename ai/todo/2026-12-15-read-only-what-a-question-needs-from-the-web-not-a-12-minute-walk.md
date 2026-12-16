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

Those times were the probe's. Since 2026-12-16
`idm-web --walk --installer` sends a request 0.5 s after the answer before it, and the same
356 requests take 3:07, 3:23 with the entry and the leave; the controller
answers in a median 10 to 13 ms
(`doc/verification/2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second.md`).
The settings tree is still nine tenths of the requests, so about 2:40 of
it. The title's 12 minutes are the probe's.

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
which the weekly outage count waits on; then the parts of a walk as its
arguments. The walk in Haskell, this todo's step 2 until 2026-12-16, is
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`, which
went before the notices and closed on 2026-12-16: they need nothing of
it, and it nothing of them.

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
2. **A walk of a part**: `--walk` takes what to walk, `pages`, `graphs`,
   or the settings below an id, all of it the default (`graphs` over
   spans of one's choosing is that todo's `--graphs`), and the capture
   names the parts it holds, so that a missing request is not read as a
   missing answer; a capture without the field holds them all.
   `transcribe.py` refuses a setting id its walk of the settings lacks,
   so it refuses a capture without the whole settings tree. Decide after
   the walk of
   `the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`
   whether a full walk, at its new length, leaves this worth building:
   it is about three minutes now, the pages and the graphs about 20 s
   of it.

Record the timings of each step in `doc/verification/`, and change the
weekly walk in `find-what-drops-the-link-between-display-and-central-unit`
to the command of step 1 once it exists.
