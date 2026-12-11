# `IV017` at 1.0 settles the meter-fed 74 that swings at 5.0

2026-12-11, evening. The clamp run of the same evening again, the same
schedule, with `IV017` `N2_MOD_POWER_CONTROL_P` lowered from 5.0 to 1.0:
74 written every 10 s as the export of a simulated PV, the PV less 4122,
clamped to +0.15 to +0.35 kW around the +0.25 the controller holds 74 at,
with the PV stepped down from 2.0 to 1.0 kW.

At 5.0 the loop swung between the clamp's bounds at 2.0, 1.5 and 1.2 kW of
PV
([2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it](2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md)).
At 1.0 it settled at each of them and at 1.0 kW, the written value within
+0.16 to +0.30, never at a bound once settled. It followed a step down of
the PV in 1 to 1.5 minutes, 74 at the lower bound meanwhile. The integral
slowed with `IV017`, by 6 to 13 times where `IV017` fell 5 times.

## What was set

The PV menu as in the clamp run, `PV011` at 0.1 min, `PV031` 6 K, `IV002`
80 %, `IV018` 10 and `IV019` 0. `IV017`, set at the display, read 5.0 at
19:46:54, 1.0 from 19:47:41 and 5.0 again from 20:38:22; the web watch read
it every 10 s. Only 74, 88 and 4108 were written over Modbus, 4108 only in
the finals.

## What was recorded

`idm-drive` ran `schedules/pv-clamp-0-25.toml`, reading 74, 88, 4108, 1008,
1066, 1070, 1090, 1091, 1100, 1074, 4122, 1004 and 1098 every 10 s from
19:47:55 to 20:22:01, 2665 reads and none failed, and 209 writes, each read
back and confirmed
(`captures/navigator-10-drive-20.24-2608-2026-12-11-1947.jsonl`). From
19:46:52 to 20:39:46 `idm-web --watch 10 --reason --fachmann` read the system
overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER`, 12763 `N2_GLTMON` and the
gains 10403, 10410 and 10417, `IV017` to `IV019`, 2862 requests and none
failed, at Fachmann level throughout
(`captures/navigator-10-webwatch-20.24-2608-2026-12-11-1946.jsonl`). The
three captures of the 20101 watch ran beside them, as in the clamp run;
every round of the drive read a draw that moved. Software 20.24-2608 on
both channels throughout.

## Before

At 19:47:58, 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, 1098
`nicht gesperrt`, B38 25.7 °C, 88 0.0, 4108 -1.0 and 74 -0.5. The last PV
stop was the clamp run's, at 18:23:50. The PV page's forecast read 0.7 kW.

## The run

0.0 to 88 once and 2.0 to 74 every 10 s until the compressor ran, then 74
as the export, clamped. With `PV011` at 0.1 min the mean of 74 is the last
value written. The speed is 6245's, the draw 4122.

| Time     | PV  | Speed (rps) | Draw (kW)   | 74 written | What happened                                        |
| -------- | --- | ----------- | ----------- | ---------- | ---------------------------------------------------- |
| 19:47:58 |     | 0           | 0.00        | 2.0        | the first write                                      |
| 19:49:16 |     | 0           | 0.00        |            | 1090 to 1; `info` 33 `RD_REQ_PV` from 19:49:19       |
| 19:50:06 | 2.0 | 0           | 0.19        | +0.35      | 1100 `Ein`; the clamp's upper bound                  |
| 19:51:17 |     | 50.4        | 1.15 – 1.30 | +0.35      | the start program's speed, held to 19:54:07          |
| 19:54:17 |     | 50.5 → 63.4 | 1.32 → 1.68 | +0.35      | rising about 5.5 rps a minute                        |
| 19:57:07 |     | 64.5 – 66.6 | 1.70 – 1.77 | +0.23–0.30 | settled                                              |
| 19:59:17 |     | 66.5 → 54.6 | 1.71 → 1.38 | +0.29      | a fall in 20 s that nothing written called for       |
| 20:01:07 |     | 66.2 – 68.1 | 1.72 – 1.77 | +0.23–0.28 | settled again                                        |
| 20:02:07 | 1.5 | 66.8 → 55.5 | 1.72 → 1.34 | +0.15      | the lower bound for 80 s                             |
| 20:04:17 |     | 48.7 – 51.2 | 1.22 – 1.31 | +0.19–0.28 | settled                                              |
| 20:08:07 | 1.2 | 48.9 → 41.1 | 1.25 → 1.04 | +0.15      | the lower bound for 50 s                             |
| 20:09:17 |     | 34.3 – 39.4 | 0.90 – 1.04 | +0.16–0.30 | settled, the speed drifting down as the store warmed |
| 20:14:07 | 1.0 | 36.0 → 29.0 | 1.00 → 0.79 | +0.15      | the lower bound for 30 s                             |
| 20:16:17 |     | 24.7 – 25.8 | 0.73 – 0.77 | +0.23–0.27 | settled, just above the floor                        |
| 20:22:00 |     |             |             | -0.5       | SIGTERM; the finals, 88 0.0, 4108 -1.0, 74 -0.5      |
| 20:22:08 |     |             |             |            | `info` cleared; the compressor stood by 20:22:28     |

B38 rose from 25.9 °C at the start to 34.3 at the end of the start program
and 37.5 at the end. The fall at 19:59:17 came with no change at 74, nor
in the refrigerant circuit's values on 5888; what made it is not known.
1004 read 0 and 1098 `nicht gesperrt` throughout. `idm-drive` exited with
status 143.

The rate of the speed at a bound, where the error, the written value less
0.25, held at ±0.10:

| From     | To       | Error | Rate (rps a minute) | Per 0.01 kW |
| -------- | -------- | ----- | ------------------- | ----------- |
| 19:54:17 | 19:56:37 | +0.10 | +5.5                | 0.55        |
| 19:59:27 | 20:00:07 | +0.10 | +7.8                | 0.78        |
| 20:02:17 | 20:03:37 | -0.10 | -8.5                | 0.85        |
| 20:08:17 | 20:09:07 | -0.10 | -9.4                | 0.94        |
| 20:14:27 | 20:14:57 | -0.10 | -9.8                | 0.98        |

## What it shows

- **`IV017` at 1.0 settles a meter-fed 74 that swings at 5.0.** Same
  schedule, same clamp, same evening: at 5.0 the written value met both
  bounds every 50 to 80 s at 2.0, 1.5 and 1.2 kW; at 1.0 it stayed between
  them once settled, at all four levels of PV. Within a level, the speed
  moved by 2 to 5 rps, against 15 to 20 at 5.0.
- **The price is time.** A step of the PV of 0.2 to 0.5 kW took 1 to 1.5
  minutes to follow, the written value at its lower bound meanwhile, where
  the export fell below the target.
- **`IV017` scales the integral, more than in proportion.** At 5.0 the speed
  moved 5.8 to 7.5 rps a minute for each 0.01 kW off the target
  ([2026-11-11-the-pv-control-holds-74-at-0-25](2026-11-11-the-pv-control-holds-74-at-0-25.md));
  at 1.0, 0.55 to 0.98, 6 to 13 times less. A PI controller whose `IV018`
  is a gain of its own would have kept that rate; one whose `IV018` is a
  reset time would have slowed it 5 times. Neither form fits alone.
- **No step of the speed answered a step at 74.** At 20:02:07 the written
  value fell by 0.11, and the speed began to fall at the rate above, with
  no jump larger than its round-to-round spread.

## What the run does not settle

- The form of `IV017` and `IV018`, and their units: a run with `IV018`
  changed alone would tell.
- What made the fall at 19:59:17.
- Whether the slower start of the rise after the start program, 0.55 per
  0.01 kW against 0.78 later, is the start program's or the speed's.

## Reproducing

With the PV menu as above, `PV011` at 0.1 min and `IV017` at 1.0:

    IDM_PIN=... idm-web HOST --watch 10 --reason --fachmann 4768 5888 6245 10263 12763 10403 10410 10417 > webwatch.jsonl
    idm-drive HOST schedules/pv-clamp-0-25.toml > drive.jsonl
    tools/runtable.py drive.jsonl --web webwatch.jsonl

End the drive with SIGTERM to write the finals before `PV006`, set
`IV017` back, and end the web watch after it.
