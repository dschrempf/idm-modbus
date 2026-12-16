# Walk a part of the web, and find which reads need a fast command, graphs first

A todo since 2026-12-16, asked by Dominik: step 2 of
`read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`, which
closed with its step 1, the notices, done. A whole walk at installer level
takes about three minutes, 356 requests, the settings tree nine tenths of
them; the pages and the graphs are about 20 s of it
(`doc/verification/2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second.md`).

## What serves each question now

| Question                        | Read                              | Command                                   |
| ------------------------------- | --------------------------------- | ----------------------------------------- |
| outages, the display's notices  | `notification` `overview` history | `idm-web --notices`, level implicit, 37 s |
| a few settings                  | `setting` `detail` by id          | `idm-web --show`, level implicit          |
| the controller's last restart   | 4831 `N2_LOG_HISTORY`             | `idm-web --show 4831`, or with the graphs |
| the operating state over days   | the graphs, 22 requests           | `idm-web --graphs [--installer]`          |
| the register table's `observed` | the whole settings tree           | `idm-web --walk --installer`              |

The graphs are asked often, and are the one read above that still needs
`--installer` spelled out and runs a hold, `withInstaller`, for a read of
seconds: the hold renews the sixty minutes and needs a thread, which
`readAtInstaller` was built to spare `--show` and `--notices`.

## Steps

1. **Which reads are asked, and how often.** Go through the captures of
   the last weeks (`captures/README.md` names them by kind), the open
   todos and `the house archive` for what each walk and `--graphs` was run
   for, and list the questions a dedicated command would answer faster
   than a walk. The graphs are the first candidate; the pages
   (`system`, a heating circuit's, the statistics) another.
2. **The graphs on the one-shot, the level implicit**, if 1 bears it out:
   `--graphs` on `readAtInstaller` rather than a hold. Not a plain swap: a
   graph read at customer level is not refused but answers only the
   channels of that level, 106 none and 107 only 53
   (`doc/verification/2026-11-10-a-graph-answers-the-channels-of-the-current-level.md`),
   so what counts as "refused" for a graph needs deciding, against
   `traverse`'s list of channels or by always entering for the graphs of
   installer level. `N2_LOG_HISTORY` is refused outright at customer
   level and fits `SomeRefused` as it is. Raise the choice with Dominik.
3. **A walk of a part**: `--walk` takes what to walk, `pages`, `graphs`,
   or the settings below an id, all of it the default (`graphs` over
   spans of one's choosing is `--graphs`), and the capture names the
   parts it holds, so that a missing request is not read as a missing
   answer; a capture without the field holds them all. `transcribe.py`
   refuses a setting id its walk of the settings lacks, so it refuses a
   capture without the whole settings tree. Scope it by what 1 finds.

Record the timings of each command built in `doc/verification/`, and
point the todos that run a walk or `--graphs` at the faster command.

## Outcome

Done 2026-12-16.

1. **Which reads are asked.** By where each capture since 2026-11-24 is
   cited, in `doc/`, the closed notes and the house's notes: the graphs,
   in seven walks and four `--graphs` captures, five with the log; the
   display's log of notices in six walks, which `--notices` serves since;
   one menu of settings, the PV, the hot water or a circuit's, in eight
   walks; the pages in none but a reviewer's check of their format.
2. **The graphs on the one-shot: dropped**, by Dominik's decision. The
   level stays explicit: which graphs need the installer level is known
   to whoever asks them, so `--installer` says it. The one argument for
   an implicit level, that only the log at installer level dates a
   restart, is the caller's to weigh, and the warning without it stays.
   With the level explicit, `--graphs --installer` on the hold already
   enters before the first read and leaves `tryGap` after the entry, so
   the one-shot would spare only a thread; `--graphs` is unchanged.
3. **A walk of a part**, scoped by 1 to the settings: `idm-web --walk
   [--installer] SETTING...` walks below each menu given, after the
   status, finding each breadth-first from the root by `itemStep`, so
   that it opens nothing the whole walk does not, and warns of an id that
   is a value, a control, a closed menu or not listed. The capture names
   the menus in `below`; `transcribe.py` refuses it. `pages` and `graphs`
   as parts were left out: no question needed the pages, and the graphs
   over spans of one's choosing are `--graphs`.

Timings in
`doc/verification/2026-12-16-a-walk-of-two-menus-takes-15-s-and-asks-what-the-whole-walk-asks-below-them.md`:
the PV and hot water menus at installer level in 15.4 s of requests, 38 s
as a command with the entry and the leave, against the whole walk's three
minutes. No open todo ran a walk for what a part now serves.
