# A run capped at 1.0 ends again with the store at 37.9 °C, and 1.0 kW gives a coefficient of 4.0 against 3.1 to 3.3 at 2.0

2026-12-22, evening. Run 1 of the todo
`the-cop-against-the-draw-in-pv-runs-at-stepped-levels` in `ai/`,
repeated through 4108: a PV store charge with 74 at a constant 3.0 and the
draw stepped between 1.0 and 2.0 kW, 15 minutes each, for the coefficient
of performance at either. Its first try set the draw by a clamped 74
([2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s](2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md)).

Four levels held for their 15 minutes. The coefficient was 4.02 and 3.99
at 1.0 kW, and 3.28 and 3.09 at 2.0 kW. The fifth level, 1.0, ended after
2 min 19 s: the controller withdrew the request with B38, the store, at
37.9 °C, 2.1 K short of `PV006`. The run capped at 1.0 on 2026-11-09 ended
at the same 37.9 °C
([2026-11-09-power-limit-held-at-1-0](2026-11-09-power-limit-held-at-1-0.md)).
The controller's forecast of the draw rises with the store's temperature
and reaches about 0.90 kW there, so the likely rule is that a limit ends a
run once the forecast comes within about 0.1 kW of it.

## What was set

`PV001` 10326 at Yes, `PV002` 10312 at No, `PV006` 10333 at 40 °C,
`PV031` 13300 at 6 K, `IV017` 10403 at 1.0, `IV018` 10410 at 10, `IV019`
10417 at 0 and `IV002` 6259 at 80 %, read by the web watch throughout, and
all but `IV018` and `IV019` at 16:56
(`captures/navigator-10-show-20.24-2614-2026-12-22-1655.txt`). Only 74, 88
and 4108 were written.

## What was recorded

`idm-drive --control` ran `schedules/pv-cop-limits-1-0-2-0.toml`,
unsteered (`captures/navigator-10-drive-20.24-2614-2026-12-22-1657.jsonl`,
which holds the schedule's text). It read 74, 88, 4108, 4122, 4126, 1068,
1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004, 1098 and
the alarm codes 1950 to 1958 every 10 s from 16:57:18 to 18:01:50, 8924
reads and none failed, and wrote 74 and 4108 388 times each and 88 twice,
each read back and confirmed. `idm-web --watch 10 --reason --installer`
read the system overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER` and the settings above, 5068
requests and none failed, at installer level from 16:57:16 to 18:02:15
(`captures/navigator-10-webwatch-20.24-2614-2026-12-22-1657.jsonl`). 1950
read 20005 `N2_USERLEVELACTIVE` throughout and 1952 to 1958 read 0. 1090
read heating from the request to the stop, never a defrost. Software
20.24-2614 on both channels.

## The run

Before, 1100 read 0, 74 -0.5 and 4108 -1.0; B38 read 24.6 °C. 74 at 3.0 and
4108 at 1.0 went out at 16:57:22. 1090 read heating from 16:58:30, the
compressor ran from 16:59:30. The start program held 50.4 rps for just
under 10 minutes, to 17:09:28, the draw at 1.13 to 1.31 kW, past the
limit, as before. Then, the draw settled, the figures from a minute past
each write, or past the start program, to the level's end:

| 4108 | From     | Draw within 5 % of its level | Draw, mean (range) (kW) | Speed, last 3 min (rps) | B38 (°C)  |
| ---- | -------- | ---------------------------- | ----------------------- | ----------------------- | --------- |
| 1.0  | 16:59:31 | (the start program)          | 1.00 (0.94–1.06)        | 42.0–43.2               | 24.6–28.1 |
| 2.22 | 17:14:31 | after 48 s                   | 2.01 (1.96–2.07)        | 74.4–75.6               | 28.1–31.7 |
| 1.0  | 17:29:31 | after 48 s                   | 1.00 (0.93–1.07)        | 38.3–39.6               | 31.8–34.3 |
| 2.22 | 17:44:31 | after 38 s                   | 1.99 (1.94–2.03)        | 69.6                    | 34.3–37.5 |
| 1.0  | 17:59:31 | after 38 s                   | (2 min 19 s)            |                         | 37.6–37.9 |

2.22 set 2.0 kW, on both forms the pre-runs left open, the line
`draw ≈ 1.0 + 0.8 × (4108 − 1.0)` and 0.90 of the limit, which lie within
0.03 kW of each other here. At the same draw the speed was lower with the
store warmer.

## The coefficient at the levels

As in the first try, the coefficient as the mean heat, 4126, over the mean
draw, 4122; the air is B37, the return and the flow 1068 and 1070, B124 and
B125, and B78v and B86v the evaporating and condensing temperatures of
4768; `eta` as in
[2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md).
Over each level's last 10 minutes, and at the first over the 4 minutes
from 11 past the start:

| Level | From     | Draw (kW), s.d. | Heat (kW), s.d. | Coefficient | Air (°C) | Return, flow (°C) | B78v, B86v (°C) | `eta` |
| ----- | -------- | --------------- | --------------- | ----------- | -------- | ----------------- | --------------- | ----- |
| 1.0   | 17:10:30 | 1.00, 2.7 %     | 4.04, 2.4 %     | 4.02        | 5.6      | 27.3, 29.5        | -1.9, 35.1      | 0.318 |
| 2.0   | 17:19:31 | 2.01, 1.1 %     | 6.59, 1.2 %     | 3.28        | 5.4      | 29.8, 32.7        | -4.1, 42.8      | 0.293 |
| 1.0   | 17:34:31 | 1.00, 2.5 %     | 3.97, 1.4 %     | 3.99        | 5.7      | 32.8, 35.1        | 0.1, 40.1       | 0.380 |
| 2.0   | 17:49:31 | 1.99, 0.9 %     | 6.15, 1.2 %     | 3.09        | 5.3      | 35.7, 38.4        | -3.2, 47.3      | 0.329 |

Outdoors, 1000 read 7.0 to 7.2 °C throughout.

- **1.0 kW beats 2.0 on both sides of a step.** The third level gave 3.99
  between 3.28 before it and 3.09 after it, at a flow between theirs, so
  the store's warming does not explain the difference.
- **Against the first try**, whose 74 swung the draw every 45 s: 3.99
  against 3.83 at 1.0 kW, 3.28 against 3.26 and 3.09 against 3.03 at 2.0,
  with the flow 1 to 2 K lower and the air 2.4 to 2.6 K colder here.
- **`eta` rose with the flow again**, 0.293 to 0.329 at 2.0 kW, as in the
  first try, 0.275 to 0.314. It does not take the flow out in these runs.
- **The first level is not settled.** It lies 11 to 15 minutes past the
  start, where the coefficient was found to read low.

**After a step**, in 1-minute means, the heat came within 5 % of its level
in the third minute after a rise, 4.4, 5.5, 6.3 and 6.5 kW, and in the
fifth after the fall, 6.1, 5.1, 4.3, 4.15 and 4.06 kW.

## What ended it

The overview's request reason read 33, `RD_REQ_PV`, to the round before
18:01:46 and none from then on; 1100 read 0 at 18:01:50, with 74 at 3.0,
4108 at 1.0 and the draw last read at 1.00 kW. B38 read 37.93 °C. The
finals, 88 at 0.0, 4108 at -1.0 and 74 at -0.5, were written by 18:01:52.

The two runs at a limit of 1.0 that reached this temperature both ended at
it:

|                            | 2026-11-09, 20.24-2608 | 2026-12-22, 20.24-2614 |
| -------------------------- | ---------------------- | ---------------------- |
| B38 at the stop            | 37.9 °C                | 37.9 °C                |
| Since the start            | 30 min 50 s            | 62 min 20 s            |
| 4108 at 1.0 until the stop | from before the start  | for 2 min 19 s         |
| `PV006`                    | 40 °C                  | 40 °C                  |
| A circuit's pump           | none ran               | A's, to 17:59:56       |

So it is not a time, neither since the start nor at the limit, and not a
circuit's pump. The fourth level, at 2.22, ran on to 37.5 °C, and the run
of 2026-12-21 at 2.75 to `PV006`
([2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75](2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md)).

**The forecast follows the store.** 10263 prints the draw it forecasts for
heating to 0.1 kW, as `mom./prog. Leistung Heizen`. Over the web watches
that read it beside the overview's store temperature, from 2026-11-09 to
2026-12-22, on both softwares, it changed between 0.7 and 0.8 with the
store at 28.7 to 29.9 °C and between 0.8 and 0.9 at 34.8 to 35.3 °C, rising
and falling, whether the compressor ran at 0.7 or at 2.0 kW. A printed
change is the forecast passing 0.75 or 0.85, so it rises about 0.1 kW in
5.7 K, and a straight line on puts it at 0.90 kW near 38 °C.

**So a limit ends a run, likely, once the forecast comes within about 0.1
kW of it.** The other stops by 4108 agree: 0.9 on 2026-12-21, the store at
33.5 °C and so the forecast near 0.82; 0.9 on 2026-11-09 at noon, at 36.1
°C and near 0.87, where 1.0 had held a moment before; and 0.8 on 2026-11-07,
at 30.1 °C and near 0.76. A margin in proportion, the forecast at 0.90
of the limit, fits them as well. That is an inference from five stops, not
a test.

## What it settles

- A limit of 1.0 holds a PV run only up to a store of about 37.9 °C, on
  2608 and 2614 alike.
- With the draw set, 1.0 kW gives a higher coefficient than 2.0 kW, by 22
  to 29 % at the air and the flow of this run.

## What it does not settle

- **The rule of the stop.** If it is the forecast, 1.05 holds to about 40.6
  °C and 1.1 to about 43, and 0.9 holds below about 32 °C, where 0.9 and
  0.8 have only been tried with the store too warm for them.
- **What else the forecast follows**: the outdoor air, or the heating's
  target, over a wider range than these captures have.
- **Whether the swing of the first try cost efficiency**: at 1.0 kW this
  run read 4 % higher, at other temperatures.
- **Whether the direction of a step matters**: 1.0 was reached from above
  and from the start only, and 2.0 from below only.

## Reproducing

    idm-web HOST --show 10326 10312 10333 13300 10403 6259 4768 > show.txt
    idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 \
      10326 10312 10333 13300 10403 10410 10417 6259 > webwatch.jsonl &
    idm-drive --control SOCKET HOST schedules/pv-cop-limits-1-0-2-0.toml > drive.jsonl

with `IDM_PIN` set for both `idm-web`, the store near 24 °C, and the web
watch ended with SIGTERM after the drive's `end`. `tools/cop.py` over the
two captures prints the windows its own rule finds, which starts one at
17:45, in the heat's lag after the step; the figures here are over the
spans the tables give.
