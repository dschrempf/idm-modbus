# The quick setback's lock ends when the room falls to its Eco target

2026-12-11, on 20.24-2608, reading only, from the controller's history.
`HSx42` `N2_QUICK_REDUCTION` locked circuit A at the change to Eco on
2026-12-10 at 17:00, its room about 0.6 K above its Eco target `HKA05`,
18.5 °C. The lock held for seven hours and ended at 00:24, with the room
at about 18.5 °C, 4.6 hours before the next change of mode: A's set flow
rose from 0 to Eco's, about 23 °C, and its pump M31 ran until Normal
began. Locks whose room stayed above the target held until Normal, up to
13 hours. `HKx09` stood at 2.0 on both circuits.

## What was read

- **The graph "HK A und C"**, 103, over eight days, read at 17:13
  (`captures/navigator-10-webgraph-20.24-2608-2026-12-11-1713.json`):
  per circuit the room (B61, B63), the room target, the set flow and the
  pump (M31, M33). A temperature's point is the mean over the interval
  it closes, every 0.85 hours up to a day old; a pump's point is stamped
  at its change, unless that comes within five minutes of the last point
  ([web-backend.md](../web-backend.md#graphs)). M31's last point before
  00:24 was at 17:00:01, so 00:24 is the change's own time, by the
  controller's clock.
- **A dump at 22:05** on 2026-12-10
  (`captures/navigator-10-dump-20.24-2608-2026-12-10-2205.txt`): 1364,
  1378 and 1498 in single exact reads.
- **The earlier evenings**, in the eight-day graphs of the walks of
  2026-12-03 at 22:08 and 2026-12-10 at 18:52
  (`captures/navigator-10-webapi-20.24-2608-2026-12-03-2208.json`,
  `captures/navigator-10-webapi-20.24-2608-2026-12-10-1852.json`), with
  the dumps of 2026-11-30 at 17:04 and of 2026-12-03 at 21:56 and 22:38.

The night of 2026-12-10, circuit A, Eco target 18.5 throughout:

| Time              | Room, mean to here | Set flow, mean to here | M31 |
| ----------------- | ------------------ | ---------------------- | --- |
| 12-10 17:00:01    |                    |                        | 0   |
| 12-10 17:38:59    | 19.06              | 8.35                   |     |
| 12-10 21:56:56    | 18.94              | 0.00                   |     |
| 12-10 22:05, read | 18.85              | 0.00, 1498 "Heizen"    |     |
| 12-10 22:50:28    | 18.78              | 0.00                   |     |
| 12-10 23:41:29    | 18.65              | 0.00                   |     |
| 12-11 00:23:57    |                    |                        | 1   |
| 12-11 00:32:14    | 18.54              | 3.74                   |     |
| 12-11 01:23:03    | 18.44              | 22.95                  |     |
| 12-11 04:50:00    | 18.30              | 23.31                  |     |
| 12-11 05:06:56    |                    |                        | 0   |

All in °C. The room fell by about 0.11 K per interval of 51 minutes; the
mean of 18.54 is centered about 00:07, which puts the room at 00:24 at
about 18.51. A set flow of 23 °C from 00:24 on gives the mean of 3.74
over its interval. M31 then ran until the change to Normal at 05:00,
whose short stop is the point at 05:06:56.

## What it shows

- **The lock ends when the room falls to the Eco target.** No change of
  mode came at 00:24, and the lock had held seven hours, less than the
  ones below.
- **No time ends it within 13 hours**: a lock whose room stayed above
  the target held until Normal at 05:00.

  | Circuit | Locked from    | Room, first mean of the lock | Room, last mean before 05:00 | Eco target |
  | ------- | -------------- | ---------------------------- | ---------------------------- | ---------- |
  | C       | 11-29 16:00:02 | 18.69 at 18:00               | 18.20 at 03:28               | 18.0       |
  | C       | 12-03 16:00:01 | 18.62 at 16:56               | 18.23 at 02:06               | 18.0       |
  | A       | 12-03 22:33:33 | 20.07 at 22:58               | 19.93 at 02:06               | 18.0       |

  Room means, in °C. A entered its lock on 2026-12-03 at no change to
  Eco: at 21:56 1498 read "Aus" and 1378 10 °C, and after `HKA09` went
  from 4.0 to 2.0 it read "Heizen", a set flow of 0 and its pump off at
  22:38 (`captures/navigator-10-dump-20.24-2608-2026-12-03-2156.txt`,
  `captures/navigator-10-dump-20.24-2608-2026-12-03-2238.txt`).

- **Once it ends, the circuit heats at Eco's set flow**, as a circuit
  that was never locked.

## What looked like an earlier end

With `HKx09` at 4.0, A's pump ran again within five minutes of the change
to Eco on 2026-11-30, 12-01 and 12-02, and 58 minutes after it on
2026-12-03, each with the room above the target. Each time A had switched
to "Aus": its room target read 0 and its set flow 10 °C in the graph, and
on 2026-11-30 at 17:04 1498 read "Aus"
(`captures/navigator-10-dump-20.24-2608-2026-11-30-1704.txt`). Below
`AE025` the frost protection runs the pump of a circuit at "Aus"
([heat-pump.md](../heat-pump.md#frost-protection)). The point
at 17:05 is the five-minute stamp of a stop shorter than five minutes.
These are no ends of the lock, then, but a switch to "Aus" from it or in
its place; what switches a circuit to "Aus" with its room above the
target was not measured.

## What it does not settle

- **The threshold to a tenth of a kelvin.** The room is known as a mean
  over 51 minutes, so the end lies within about 0.05 K of the target; whether
  the controller ends it at the target or just below is not resolved.
- **C's end**, seen in no night: its room stayed above its target in every
  lock recorded.

## Reproducing

Read graph 103 over eight days, as `tools/webprobe.py` does, after a night
in which a locked circuit's room fell below its Eco target before Normal;
list the room, the set flow and the pump of the circuit. A watch of 1364
and 1378 every 10 s, with 4789 read every 30 s, times the end exactly.
