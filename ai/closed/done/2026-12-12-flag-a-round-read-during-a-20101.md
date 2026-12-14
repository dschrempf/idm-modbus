# Flag a round read during a 20101

A todo since 2026-12-12, step 2 of `detect-a-20101-outage-in-the-library`.
While the display has lost the central unit, notice 20101, both channels
answer every request with what they answered before it, status `ok`, for
270 to 280 s
(`doc/verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md`).
A `Sample` then claims a reading it is not: `idm-drive`'s step computes 74
from a frozen 4122, a PV loop in idm-manager would too, and idm-manager
needs to tell an outage before it trusts a round.

## What says so

From the outage of 2026-12-12 18:30
(`doc/verification/2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice.md`):

- **Modbus**: 1952, "Alarm Code 2", read 20101 from 20 s after the
  start to the end, 1950 holding the 20005 of an installer level. So
  any of 1950 to 1958 reading 20101 names it, whichever slot is free.
  It lags: the floats froze from the round at 18:30:23, 1952 from the
  one at 18:30:42, so the first one or two rounds at 10 s go unflagged.
- **Web**: the status's current notices list 20101 `N2_ZENOTCONN`, and
  its clock stands at the outage's start.

## The design, to raise with Dominik before building

1. Where it lives: `IDM.Navigator.Rounds` reading 1950 to 1958 in every
   round besides the needs, or a `Need` a part names; and the web
   rounds by the status, or not at all.
2. What a round in an outage is: a failure, every sample a `NoValue`,
   or a mark beside its samples, the values kept.
3. What `IDM.Navigator.Drive` does then: write nothing, or the finals.
4. The lag at the start: accept it, or add the replay check, every
   float of a round repeating the round before raw for raw, which no
   stretch outside an outage held longer than 90 s.

## Open

Whether every outage lands in 1950 to 1958: one outage cannot tell. A
Modbus watch of 1950 to 1958 alone, without the web captures, would add
outages at little cost.

## Outcome, 2026-12-14

Built as Dominik decided the design on 2026-12-14:

1. **Where**: `IDM.Navigator.Rounds` reads `alarmCodes`, 1950 to 1958 from
   the table, first in every Modbus round, besides the needs; a need is
   handed their reads only where it names them. The web rounds are
   unchanged.
2. **What a round in an outage is**: a mark beside its samples, the
   values kept: `roundOutage :: Outage`, `NoOutage` where every alarm code
   answered and none 20101, `InOutage` where one answered 20101, and
   `OutageUnknown` where none did and one was not read (not sent, as
   after a lost session, or failed). The alarm codes go first so that a
   round read as an outage ends is marked with fresh values rather than
   unmarked with frozen ones.
3. **Drive**: after a round marked `InOutage`, or `OutageUnknown` on a
   session that stands, `IDM.Navigator.Drive` calls no step, sends
   nothing, reports the new `Unstepped Outage` event, and hands the next
   step it calls what the last commands came to. A round that found no
   session or lost it is stepped and its commands skipped as before,
   whatever its mark. The finals are unchanged. `idm-drive` prints an
   `unstepped` line with the field `outage`, `outage` or `unknown`.
4. **Lag**: the first one or two rounds of an outage go unflagged; the
   Haddock of `Outage` and `doc/controller.md` say so. No replay check.

`idm-dump --watch` prints the alarm codes' reads in every round and no
line of the mark: `tools/runtable.py` takes any line with an `event`
field for a drive file's, so a watch with one would lose its `mean74`
and refuse `--writes`.

Commits: `feat(rounds): read the alarm codes 1950 to 1958 in every round,
and mark a round read during a 20101`; `feat(drive): step and write
nothing after a round read during a 20101`.

The question above stays open, in `doc/controller.md`'s open questions
too: the mark rests on every outage landing in 1950 to 1958.
