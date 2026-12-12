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
