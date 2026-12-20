# At `IV017` 2.0 a clamped 74 holds 1.0 and 2.0 kW as a mean and swings every 45 s

2026-12-20, evening. The first run of the todo
`the-cop-against-the-draw-in-pv-runs-at-stepped-clamped-surplus` in
`ai/`: a PV store charge whose draw was stepped between 1.0 and 2.0 kW,
to read the coefficient of performance at a draw set rather than chosen
by the controller. It began with 4108 at 1.0 and 74 at a constant 3.0,
the plan of then, and was steered 5 min 21 s past the start to 74 as the
export of a simulated PV, clamped to +0.15 to +0.35, with 4108 at -1.0.
The first run on 20.24-2614 that wrote 74 or 4108.

With `IV017` at 2.0 the clamp brought the draw to each level within 78 to
108 s and held it there as a mean, 1.00 and 2.00 to 2.01 kW over each
step's last 10 minutes, but did not settle: the draw swung about every
45 s, between 0.72 and 1.26 kW at 1.0 and between 1.66 and 2.28 kW at 2.0,
and 74 met a bound in 27 to 37 of each step's 60 writes. The heat, read at
the heat sink, swung far less, so a single read's coefficient ran from 3.0
to 5.5 at 1.0 kW; over a step's last 10 minutes it was 3.83 at 1.0 kW and
3.26 and 3.03 at 2.0 kW. The coefficient settled 4 minutes after a step.

## What was set

`PV001` 10326 at Yes, `PV002` 10312 at No, `PV006` 10333 at 40 °C, `PV031`
13300 at 6 K, `IV017` 10403 at 2.0 and `IV002` 6259 at 80 %, read at
21:50 and by the web watch throughout
(`captures/navigator-10-show-20.24-2614-2026-12-20-2150.txt`). Only 74, 88
and 4108 were written. The heating circuits drew nothing from the store
during the run: their pumps stood still from before the start.

## What was recorded

`idm-drive --control` ran the todo's draft of then, 74 at 3.0 and 4108
stepped, as `schedules/pv-cop-steps-1-0-2-0.toml`, which now holds the
clamped phases; three changes of phases came through its socket
(`captures/navigator-10-drive-20.24-2614-2026-12-20-2151.jsonl`, which
holds the schedule's text and each change). It read 74, 88, 4108,
4122, 4126, 1068, 1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100,
1756, 1004, 1098 and the alarm codes 1950 to 1958 every 10 s from
21:51:51 to 22:51:34, 8257 reads and none failed, and wrote 74 and 4108
359 times each and 88 twice, each read back and confirmed. From 21:51
to 22:52 `idm-web --watch 10 --reason --installer` read the system
overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER` and the settings above,
4015 requests and none failed, at installer level from 21:51:46 to
22:52:39, renewed at 22:46:46
(`captures/navigator-10-webwatch-20.24-2614-2026-12-20-2151.jsonl`). 1950
read 20005 `N2_USERLEVELACTIVE` throughout and 1952 to 1958 read 0; no
round was marked in an outage. 1090 read heating or nothing, never a
defrost. Software 20.24-2614 on both channels.

## Before

At 21:50, 1100 read 0, 4122 0.0 and the charge pump's flow B2 0.0 l/min;
B38, the store, 24.7 °C, 15 K below `PV006`; B32 outdoors 10.2 °C and B37,
the air entering the evaporator, 9.1 °C.

## The run

The first write, 74 at 3.0 with 4108 at 1.0, went out at 21:51:55. 1090
read heating from 21:53:03, 68 s later, and 1100 the compressor from
21:53:53; 4122 read a draw from 21:54:01.

**4108 at 1.0 in the start program.** The speed rose to 50.4 rps by
21:55:18 and held it; the draw rose with it to 1.05 kW and then, at the
same speed, to 1.18 to 1.32 kW from 21:56:51, with nothing written but 74
at 3.0 and 4108 at 1.0. 4108 went to -1.0 at 21:59:14, 5 min 21 s past the
start, and 74 to the clamp's +0.15 in the same round: the speed read
52.0 rps 4 s later and 63.5 at 21:59:48, the draw 1.70 and 1.81 kW at
21:59:31 and :41. Whether the start program had held 50.4 to then, or 4108
held it there once the program had ended, the run does not tell: the
program has held 50.4 rps for 4 to 9 minutes before
([pv-control.md](../pv-control.md#what-sets-the-speed)).

**The steps**, `pv` 0.25 above the level, by the phases as steered:

| Level | `pv` | From     | To       | Draw within 10 % of the level |
| ----- | ---- | -------- | -------- | ----------------------------- |
| 1.0   | 1.25 | 21:59:14 | 22:04:04 | 22:01:41, after 147 s         |
| 2.0   | 2.25 | 22:04:04 | 22:19:04 | 22:05:51, after 108 s         |
| 1.0   | 1.25 | 22:19:04 | 22:34:04 | 22:20:31, after 88 s          |
| 2.0   | 2.25 | 22:34:04 | 22:49:04 | 22:35:21, after 78 s          |
| 1.0   | 1.25 | 22:49:04 | 22:51:34 | not reached                   |

A first change at 22:02:11 shortened the steps to 10 minutes, a second
at 22:03:59 lengthened them to 15, after the first level's 10 minutes
past the start had run. The run was ended by SIGTERM at 22:51:34, with B38
at 39.85 °C, 0.15 K short of `PV006`; the finals, 88 at 0.0, 4108 at -1.0
and 74 at -0.5, were written by 22:51:35, and the overview read the heat
pump inactive at 22:51:56.

## The clamp at `IV017` 2.0

Over each step's last 10 minutes, 60 reads each:

| Level | Draw, mean (kW) | Range (kW) | s.d. | Mean crossings | 74 at a bound | Speed (rps) |
| ----- | --------------- | ---------- | ---- | -------------- | ------------- | ----------- |
| 2.0   | 2.00            | 1.67–2.28  | 6 %  | 27             | 27 of 59      | 66.8–80.2   |
| 1.0   | 1.00            | 0.72–1.26  | 13 % | 27             | 30 of 59      | 30.5–44.3   |
| 2.0   | 2.01            | 1.66–2.27  | 8 %  | 28             | 37 of 60      | 62.2–75.2   |

27 crossings of the mean in 600 s are a swing of about 44 s from peak to
peak, the same at both levels; on 2026-12-11 at `IV017` 5.0 the clamp
met both bounds every 50 to 80 s, the draw swinging 0.4 to 0.5 kW. The
swing did not die down within a step. Only the first 1.0 kW level, from
22:01:41 to 22:02:51, held the draw at 0.97 to 1.03 kW and 74 at +0.22 to
+0.28, for 70 s, before it swung too, 0.87 to 1.08 kW to the step.

## The coefficient at the levels

Over each step's last 10 minutes, the coefficient as the mean heat, 4126,
over the mean draw, 4122; the air is the overview's `source` `in`, B37,
the flow and return 1070 and 1068, B125 and B124, and B78v and B86v the
evaporating and condensing temperatures of 4768; `eta` as in
[2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md):

| Level | From     | Draw (kW) | Heat (kW), s.d. | Coefficient | Air (°C) | Return, flow (°C) | B78v, B86v (°C) | `eta` |
| ----- | -------- | --------- | --------------- | ----------- | -------- | ----------------- | --------------- | ----- |
| 2.0   | 22:09:04 | 2.00      | 6.52, 1.7 %     | 3.26        | 7.8      | 30.7, 33.6        | -3.9, 43.4      | 0.275 |
| 1.0   | 22:24:04 | 1.00      | 3.83, 3.8 %     | 3.83        | 8.1      | 34.4, 36.5        | 0.9, 41.2       | 0.352 |
| 2.0   | 22:39:04 | 2.01      | 6.09, 2.3 %     | 3.03        | 7.9      | 37.7, 40.4        | -2.5, 49.0      | 0.314 |

The heat swung less than the draw at every level, 1.7 to 3.8 % against 6
to 13 %, so a single read's ratio follows the draw's swing: 2.92 to 3.83
at 2.0 kW and 3.00 to 5.49 at 1.0 kW, the high values at the draw's low
points. Outdoors, 1000 read 9.0 to 9.5 °C.

The two steps at 2.0 kW differ by 0.23 in the coefficient as the flow
rose 6.8 K, the store charging; `eta` rose from 0.275 to 0.314 between
them, so it did not take the flow out here. At 1.0 kW, from 4 minutes
after the step on, the coefficient in 2-minute bins read 3.95, 3.94, 3.75,
3.87, 3.83 and 3.76.

**After a step**, in 2-minute bins, the heat followed the draw: the draw
reached its level within 2 minutes, the coefficient settled from 4
minutes on. From 1.0 to 2.0 at 22:04:04 it read 3.31, 2.83, then 3.22 to
3.31; at 22:34:04, 2.79, 2.80, then 2.97 to 3.11. From 2.0 to 1.0 at
22:19:04 it read 4.23 and 4.51, then 3.75 to 3.95: low after a rise, high
after a fall, as before, and settled 4 minutes after the step, sooner than the 5 to 10 the captures gave, whose changes
of the draw were the controller's.

## What it does not settle

- **Whether the swing costs efficiency.** The coefficient here is the mean
  heat over the mean draw, which a swing does not bias as long as the heat
  is measured over it. Whether the compressor converts a swinging draw as
  well as a steady one, a run at `IV017` 1.0, where the clamp settles,
  would show.
- **Why `eta` is lower than in the captures.** 0.28 to 0.31 at 2.0 kW and
  0.35 at 1.0 kW, against 0.37 at 1.8 to 1.98 kW and 0.39 at 0.91 to 0.97
  in the earlier windows, which had the air at 1.9 to 5.4 °C, not 8. The
  air, the swing or the store's charge may each be the cause.
- **Each level from above and from below.** Both 2.0 kW steps were
  reached from below and the 1.0 kW step from above; the two at 2.0 kW
  differ by their flow.
- **4108 in the start program.** One run, with 4108 written before the
  start and dropped, not lowered.

## Reproducing

    tools/cop.py --settling captures/navigator-10-drive-20.24-2614-2026-12-20-2151.jsonl \
      captures/navigator-10-webwatch-20.24-2614-2026-12-20-2151.jsonl

prints the 2-minute bins after the start. `tools/cop.py` without
`--settling` passes no window: its test, every read of the draw within 7 %
of the window's mean, fails on the swing. The steps' figures are the
means over the reads between the phase lines the drive capture holds.
