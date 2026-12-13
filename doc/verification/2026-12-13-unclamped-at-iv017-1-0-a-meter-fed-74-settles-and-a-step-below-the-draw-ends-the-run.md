# Unclamped at `IV017` 1.0, a meter-fed 74 settles, and a step below the draw ends the run

2026-12-13, evening. The run of
[2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0](2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md)
again without its clamp: 74 written every 10 s as the export of a simulated
PV, the PV less 4122, as a meter would read it, with `IV017`
`N2_MOD_POWER_CONTROL_P` at 1.0 and the PV to step down from 2.0 to 1.0 kW.

At 2.0 kW the loop settled as it did clamped: the written value within
+0.21 to +0.30, the speed within 68 to 71 rps. The first step, to 1.5 kW,
made the export -0.25, and the controller ended the run within 9 s, 12
minutes after its start; the steps to 1.2 and 1.0 kW never ran. With
`PV011` at 0.1 min, a step of the PV larger than the 0.25 kW the
controller holds 74 at ends a run before the loop can follow it. In the
clamped run it was the clamp's lower bound, +0.15, that carried the loop
through each step.

## What was set

The PV menu as in the clamped run: `PV011` at 0.1 min, `PV031` 6 K, `IV002`
80 %, as set and not read this run. The web watch read `IV018` at 10 and
`IV019` at 0 throughout. `IV017`, set at the display, read 5.0 at
20:03:50, 1.0 from 20:04:07 and 5.0 again from 20:24:57. Only 74, 88 and
4108 were written over Modbus, 4108 only in the finals.

## What was recorded

`idm-drive` ran `schedules/pv-meter.toml`, reading 74, 88, 4108, 1008,
1066, 1070, 1090, 1091, 1100, 1074, 4122, 1004 and 1098 every 10 s from
20:04:11 to 20:18:33, 1131 reads and none failed, and 90 writes, each read
back and confirmed
(`captures/navigator-10-drive-20.24-2608-2026-12-13-2004.jsonl`). From
20:03:44 to 20:25:16 `idm-web --watch 10 --reason --installer` read the
system overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER`, 12763 `N2_GLTMON` and the
gains 10403, 10410 and 10417, `IV017` to `IV019`, 1161 requests and none
failed, at installer level from 20:03:48 to 20:25:16
(`captures/navigator-10-webwatch-20.24-2608-2026-12-13-2003.jsonl`). While
the compressor ran, every round read a draw that moved. Software
20.24-2608 on both channels throughout.

## Before

At 20:04:12, 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, 1098
`nicht gesperrt`, B38 25.8 °C, 88 0.0, 4108 -1.0 and 74 0.0. The last PV
stop was on 2026-12-12 at 20:19:02. The PV page's forecast read 0.7 kW.

## The run

0.0 to 88 once and 2.0 to 74 every 10 s until the compressor ran, then 74
as the export, unclamped. With `PV011` at 0.1 min the mean of 74 is the
last value written. The speed is 6245's, the draw 4122.

| Time     | PV  | Speed (rps) | Draw (kW)   | 74 written | What happened                                          |
| -------- | --- | ----------- | ----------- | ---------- | ------------------------------------------------------ |
| 20:04:14 |     | 0           | 0.00        | 2.0        | the first write                                        |
| 20:05:32 |     | 0           | 0.00        |            | 1090 to 1; `info` 33 `RD_REQ_PV` from 20:05:34         |
| 20:06:22 | 2.0 | 0           | 0.15        | +1.85      | 1100 `Ein`                                             |
| 20:07:23 |     | 50.4        | 1.09 – 1.22 | +0.78–0.91 | the start program's speed, held to 20:10:23            |
| 20:10:33 |     | 53.6 → 68.1 | 1.46 → 1.71 | +0.69→0.29 | rising, about 15 rps a minute                          |
| 20:11:43 |     | 67.8 – 68.8 | 1.72 – 1.78 | +0.22–0.28 | settled                                                |
| 20:14:33 |     | 67.9 → 56.5 | 1.74 → 1.31 | +0.53–0.69 | a fall in 30 s that nothing written called for         |
| 20:15:03 |     | 64.7 → 68.1 | 1.70 – 1.71 | +0.29–0.50 | back within 30 s, without overshooting                 |
| 20:15:23 |     | 68.1 – 70.9 | 1.70 – 1.79 | +0.21–0.30 | settled again                                          |
| 20:18:23 | 1.5 | 70.9        | 1.75        | -0.25      | the step                                               |
| 20:18:32 |     |             | 0.00        |            | 1090 to 0, 1100 `Aus`, 8.7 s after -0.25 was written   |
| 20:18:33 |     |             |             | -0.5       | the finals, 88 0.0, 4108 -1.0, 74 -0.5; `info` cleared |

B38 rose from 25.8 °C at the start to 30.1 at the end of the start program
and 31.9 at the stop, 8 K below `PV006`. 1004 read 0 and 1098
`nicht gesperrt` throughout. `idm-drive` ended on the stop and exited with status 0.

## What it shows

- **At 2.0 kW the loop settles without the clamp.** Once settled, the
  written value stayed within +0.21 to +0.30, the speed within 3 rps, as
  the clamped run's +0.23 to +0.30 and 2 to 5 rps at 2.0 kW: at a steady PV
  the clamp did no damping that `IV017` at 1.0 does not do alone.
- **A step of the PV below the draw ends the run at once.** The step to 1.5
  kW, 0.25 below the draw of 1.75, wrote -0.25, and the run ended within
  one round, past the minimum runtime and 8 K below `PV006`. The loop takes
  1 to 1.5 minutes to follow such a step
  ([2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0](2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md));
  with `PV011` at 0.1 min, the mean turns negative long before that. The
  clamped run's steps of 0.2 to 0.5 kW all held because the clamp wrote
  +0.15 meanwhile.
- **The fall that nothing written calls for came a third time**: 11.4 rps
  in 30 s, 8 min 11 s after the start, as the two before came about 9
  minutes after theirs. The written value rose to +0.69 as the draw fell,
  and the speed was back within 30 s.

## What the run does not settle

- Whether an unclamped meter-fed 74 follows a step that keeps the export
  above 0, or survives one below it with a longer `PV011`: the steps of
  this schedule are all larger than the margin.
- The speed's rate past the start program: an error of about +0.58 raised
  it about 15 rps a minute, 0.26 per 0.01 kW, where an error of ±0.10 at
  the same `IV017` moved it 0.55 to 0.98 per 0.01 kW; after the fall it
  came back at about 30 rps a minute. Neither fits an integral with a
  fixed gain.
- What made the fall at 20:14:33.

## Reproducing

With the PV menu as above, `PV011` at 0.1 min and `IV017` at 1.0:

    IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 12763 10403 10410 10417 > webwatch.jsonl
    idm-drive HOST schedules/pv-meter.toml > drive.jsonl
    tools/runtable.py drive.jsonl --web webwatch.jsonl

`IV017` can be set at the display only at installer level, which the web
watch holds; set it back before ending the watch.
