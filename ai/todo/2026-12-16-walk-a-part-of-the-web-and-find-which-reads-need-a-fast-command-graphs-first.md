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
