# At its minimum of 10 °C, a circuit's Eco gives no set flow

2026-11-28, on 20.24-2608, from graphs of 2026-11-24 and 2026-11-28 and
watches of 2026-11-26 and 2026-11-28. With its Eco room target, `HKD05`,
at 10 °C, the minimum of its range, circuit D read a set flow of 0 °C in
its Eco hours and its pump M34 stood, though 1501 read "Heizen" and the
average outdoor temperature, 0.55 to 0.9 °C where read, was below D's
heating limit. At 10.5 °C the
same Eco gave a set flow of 13.91 °C, and the pump ran through the night.
The heating curve, extrapolated, puts 10 °C at about 13.3 °C, above D's
minimum flow, `HSD05` 12 °C, so the curve does not explain the 0: the
cutoff is at 10 °C, or between 10 and 10.5 °C.

## What was set

| Setting                       | Value                                                             |
| ----------------------------- | ----------------------------------------------------------------- |
| `HKD01` `N2_HC_D_MODE`, 1396  | `N2_TIMETABLE`, 1, where read                                     |
| `HKD06` `N2_HC_D_PROGRAM`     | Normal 04:00 to 06:00 and 17:00 to 19:00 daily                    |
| `HKD04` room target Normal    | 15 °C                                                             |
| `HKD05` room target Eco, 1421 | 10 °C, range 10 to 25 °C; 10.5 °C on 2026-11-28 from before 22:46 |
| `HKD08` `N2_HC_HEATING_LIMIT` | 6 °C                                                              |
| `HKD10` `N2_HC_HEATING_SLOPE` | 0.3                                                               |
| `HSD04` `N2_HC_MAX_FLOW_TEMP` | 35 °C                                                             |
| `HSD05` `N2_HC_MIN_FLOW_TEMP` | 12 °C                                                             |

As the walk of 2026-11-26 at 20:36 read them
(`captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`), with its
range for `HKD05`; 1421 as the watch of 2026-11-28 at 22:46 read it. On
2026-11-24 `HKD06` had a second Normal window from 21:00, and `HSD04`
read 20 °C and `HKD05` 10 °C at 22:39
([2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum](2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum.md)).

## What was recorded

- **2026-11-24**: graph 104 `HK D` in the eight-day span of the walk of
  2026-11-26 at 20:36, channels 66 `T21x_PUMPHEATINGCIRCUIT_D`, M34, 102
  `T25xDES_TEMP_HCD`, the set flow, and 109 `T25xDES_ROOM_HCD`, the room
  target. A line channel's point there is the mean over about 1.6 hours
  ([web-backend.md](../web-backend.md#graphs)).
- **The night of 2026-11-26**: 1501 and the `system` overview every 60 s,
  21:10 to 06:13
  (`captures/navigator-10-watch-20.24-2608-2026-11-26-2110.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-11-26-2110.jsonl`), as
  [2026-11-27-a-circuits-demand-is-no-request](2026-11-27-a-circuits-demand-is-no-request.md)
  reads them.
- **2026-11-28**: graph 104, six hours back, at 21:14
  (`captures/navigator-10-webgraph-20.24-2608-2026-11-28-2114.json`), a
  line channel's point the mean over about 50 minutes before 20:46 and 5
  after; 1384, 1396 and 1002 every 10 s from 21:13 to 21:43
  (`captures/navigator-10-watch-20.24-2608-2026-11-28-2113.jsonl`); and
  1384, 1396, 1421, 1501, 1002 and 1090 every 30 s from 22:46 to 22:58
  (`captures/navigator-10-watch-20.24-2608-2026-11-28-2246.jsonl`).
- **The night of 2026-11-28**: graph 104 in the eight-day span of the
  walk of 2026-12-03 at 22:08
  (`captures/navigator-10-webapi-20.24-2608-2026-12-03-2208.json`). The
  restart of 21:27 laid the history before it out anew, so its times
  until then are about 20 s later than those of the graph of 21:14
  ([2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late](2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md)).

A graph's times are the controller's clock, the watches' the host's.

## The readings

**At 10 °C.** On 2026-11-24 every point of graph 104 from 07:40 to 20:33,
the means of D's Eco hours from 06:04, read a room target of exactly 10 and a set
flow of exactly 0, as did those of the night before, to 02:50; M34 stood
from 06:00:01 to 21:33:59. The outdoor means that day were -3.4 to
4.2 °C, and 1002 read 0.66 °C at 21:29. Through the night of 2026-11-26,
at 0.1 to 0.6 °C at B32, D's set flow read 0.0 and its pump was off in
every round of its Eco hours, with 1501 at 1, "Heizen"; in its Normal
window the set flow read 19.6 and the pump ran.

On 2026-11-28 graph 104 read a room target of 10 and a set flow of 0 in
the points of 15:15, 16:05 and 16:57, and in those of 20:46 and 20:51;
M34 stood until 17:00:00, from 06:00 by the walk of 2026-12-03, and from
20:25:01 to 20:55:17. The means of 18:38 to 19:29, 12.08 and 8.17, are
those of 15 °C and 19.7 °C until 19:00 and of 10 °C and 0 after, and M34
stood from 19:00:00 to 19:46:25.
From 19:46 to 20:25, and from 20:55 on, D was at 15 °C, its Normal
target, outside its Normal window; those stretches are not Eco.

**At 15 °C, Normal.** 1384 read 19.69 to 19.70 °C from 21:13 to 21:27,
with 1396 at 2 and 1002 at 0.55 to 0.56 °C.

**At 10.5 °C.** From 22:46:05 to 22:58:04, with 1421 at 10.5, 1396 at 1,
in D's Eco hours, and 1002 at 0.56 to 0.57 °C:

| Register | Value                    |
| -------- | ------------------------ |
| 1384     | 13.91 to 13.92 °C        |
| 1501     | 1, "Heizen"              |
| 1090     | 0, the heat pump at rest |

In the walk of 2026-12-03, M34 ran from 22:37:08 that night to 06:29:04,
and graph 104's point of 03:54:03, the mean since 00:45:37, read a room
target of exactly 10.5 and a set flow of 14.10 °C.

## What it shows

- **At `HKx05`'s minimum, 10 °C, Eco gives no set flow.** The set flow
  read 0 and the pump stood through every Eco stretch read on three days,
  at average outdoor temperatures of 0.55 to 0.9 °C where read, below
  `HKD08`'s 6 °C, with 1501 at "Heizen" where read.
- **Above it Eco gives the curve's set flow, and the pump runs.** At
  10.5 °C the set flow read 13.91 °C, and the pump ran through the night.
- **The 0 is not the curve's.** From 19.69 °C at 15 °C and 13.91 °C at
  10.5 °C, at the same 1002, the curve rises 1.28 K per kelvin of room
  target, which puts 10 °C at about 13.3 °C, above `HSD05`'s 12 °C. So the
  cutoff is at 10 °C or between 10 and 10.5 °C. That the minimum of
  `HKx05`'s range acts as "off" is the likely reading, not tested.

## Open

- **Where the cutoff lies** between 10 and 10.5 °C, and whether it is the
  minimum of the range or the set flow falling below `HSx05`.
- **Whether a circuit's frost protection** acts in such an Eco; `HSD40`
  was `N2_NO`.

## Reproducing

    idm-dump HOST --watch 30 1002 1090 1384 1396 1421 1501 > watch.jsonl

in a circuit's Eco hours, with its `HKx05` at 10 °C and then above it,
the average outdoor temperature below its `HKx08`; then the walk at
Fachmann level and graph 104, or the graph holding the circuit's pump,
set flow and room target, read from it:

    IDM_PIN=... cabal run idm-web -- HOST --enter-fachmann
    IDM_PIN=... tools/webprobe.py HOST > webapi.json
    IDM_PIN=... cabal run idm-web -- HOST --leave-fachmann
