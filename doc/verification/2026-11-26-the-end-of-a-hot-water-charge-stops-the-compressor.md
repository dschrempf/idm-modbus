# The end of a hot water charge stops the compressor, a change into one does not

2026-11-26, on 20.24-2608, from the graphs of the walk of 20:36. Six times
from 2026-11-20 to 2026-11-26 a hot water charge interrupted a heating
run, and each time the compressor ran on from heating into the charge.
Each charge ended with a stop, though the mode went back to heating in
the same second, and the compressor started again 10 min 19 s to
10 min 21 s later: the minimum standstill, 10 minutes (5419), and about
20 s more.

## What was recorded

The walk at Fachmann level at 20:36
(`captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`), which asks
every graph for the last eight days. Its state channels reach back to
2026-11-19 05:15. The channels read:

| Channel                       | What it gives                               |
| ----------------------------- | ------------------------------------------- |
| 80 `T15x_BETRIEBSART_SYSTEM`  | the mode: 1 heating, 4 hot water, 8 defrost |
| 10001 `N2_HEATING`            | heating                                     |
| 10003 `N2_HOTWATER`           | hot water                                   |
| 53 `T23x_COMPRESSOR`, M1      | the compressor                              |
| 60 `T23x_PRIORITY_VALVE`, M63 | the valve between heating and hot water     |

The times are the controller's clock, about 30 s ahead of the host's. M1
keeps at most one point per five minutes
([2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)).
Here each change into a charge came 48 minutes or more after M1's last
point, so a stop there would have been stamped at its time; each stop at
a charge's end came more than five minutes after M1's last point, and
each start 10 minutes after the stop, so both are stamped at their
times.

## The readings

The six charges that interrupted a heating run. Each began with 80 going
from 1 to 4, 10001 to 0, 10003 and M63 to 1, in one second, and ended with
80 going back to 1, 10001 to 1, 10003 and M63 to 0, in one second:

| Day        | Charge from | M1 at the start | Charge to | M1 stops | M1 starts | Standstill |
| ---------- | ----------- | --------------- | --------- | -------- | --------- | ---------- |
| 2026-11-20 | 13:00:00    | runs on         | 13:39:45  | 13:39:45 | 13:50:06  | 10:21      |
| 2026-11-22 | 12:59:59    | runs on         | 13:44:55  | 13:44:55 | 13:55:16  | 10:21      |
| 2026-11-23 | 12:59:59    | runs on         | 14:00:08  | 14:00:08 | 14:10:28  | 10:20      |
| 2026-11-24 | 12:59:58    | runs on         | 13:44:44  | 13:44:44 | 13:55:04  | 10:20      |
| 2026-11-25 | 13:00:00    | runs on         | 13:38:42  | 13:38:42 | 13:49:01  | 10:19      |
| 2026-11-26 | 12:59:59    | runs on         | 14:10:25  | 14:10:25 | 14:20:44  | 10:19      |

M1 had last changed, to 1, at 06:08:00, 10:45:56, 10:46:49, 11:08:30,
11:52:58 and 12:11:20 on those days, and has no point between then and
the charge's end. The charge of 2026-11-26 held a defrost from 13:12:01
to 13:18:01, and went on after it
([2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour](2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md)).
Through each standstill 80 read 1 and 10001 1: the machine was in heating
with the compressor stopped. 10000 `N2_STAGES` went to 0 and back to 1
within two seconds of M1.

On 2026-11-21 the one charge did not interrupt a run: it began at 13:15:04
with the heat pump at rest, a defrost interrupted it from 13:36:20, and it
ended at 14:06:56 with 80 going to 0, no heating requested, and the
compressor stopping in the same second.

## What it shows

- **A change from heating into hot water keeps the compressor running.**
  In six charges M1 has no point at the change, where a stop would have
  shown.
- **The end of a charge stops it**, though heating takes over in the same
  second: the compressor stops with the change of mode, and heating waits.
- **The start after it waits for the minimum standstill.** The compressor
  started 10 min 19 s to 10 min 21 s after the stop, six times within two
  seconds of each other, against the 10 minutes of 5419.

## Open

- **Why a charge's end stops the compressor** and a change into one does
  not, though both switch M63.
- **What the 20 s beyond the 10 minutes are**: a timer that counts from a
  later moment than the stop, or a step of the start that M1 does not
  show.

## Reproducing

    IDM_PIN=... cabal run idm-web -- HOST --enter-fachmann
    IDM_PIN=... tools/webprobe.py HOST > webapi.json
    IDM_PIN=... cabal run idm-web -- HOST --leave-fachmann

and the eight-day span, `fromSecs` 691200, of the graphs holding 80, 10001,
10003, 53 and 60 read from it, on days a hot water charge interrupts a
heating run.
