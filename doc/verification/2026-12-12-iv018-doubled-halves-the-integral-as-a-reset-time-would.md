# `IV018` doubled halves the integral, as a reset time would

2026-12-12, evening. The run of `IV017` at 1.0 of the evening before
again, the same schedule, with `IV017` `N2_MOD_POWER_CONTROL_P` at 1.0
once more and `IV018` `N2_MOD_POWER_CONTROL_I` doubled from 10 to 20 for
the run alone: 74 written every 10 s as the export of a simulated PV, the
PV less 4122, clamped to +0.15 to +0.35 kW around the +0.25 the
controller holds 74 at, with the PV stepped down from 2.0 to 1.0 kW, and
the last step held to the stop at `PV006`.

With `IV018` at 10 the speed moved 0.55 to 0.98 rps a minute for each
0.01 kW off the target at a bound of the clamp
([2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0](2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md)).
At 20 it moved 0.40 to 0.55, 0.50 to 0.59 times the rate of the same
bound after the same step: halved, as a reset time would have it, where a
gain would have doubled it. The loop still settled at every level of PV,
and took about twice as long to follow a step.

A 20101 stood from the start of the compressor to 4 min 40 s after it;
the run went on through it.

## What was set

The PV menu as read by the walk at installer level at 18:04
(`captures/navigator-10-webapi-20.24-2608-2026-12-12-1804.json`):
`PV006` 40 °C, `PV011` 0.1 min, `PV031` 6 K, `IV002` 80 %, `IV019` 0.
`IV017` and `IV018`, set at the display, read 5.0 and 10 at 18:27:07, 1.0
from 18:27:44 and 20 from 18:28:05, and 5.0 and 10 again from 20:20:35 and
20:20:45; the web watch read them every 10 s. Only 74, 88 and 4108 were
written over Modbus, 4108 only in the finals.

## What was recorded

`idm-drive` ran `schedules/pv-clamp-0-25.toml`, reading 74, 88, 4108,
1008, 1066, 1070, 1090, 1091, 1100, 1074, 4122, 1004 and 1098 every 10 s
from 18:28:11 to 20:19:03, 8658 reads and none failed, and 669 writes,
each read back and confirmed
(`captures/navigator-10-drive-20.24-2608-2026-12-12-1828.jsonl`). From
18:27:01 to 20:20:59 `idm-web --watch 10 --reason --installer` read the
system overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER`, 12763 `N2_GLTMON` and the
gains 10403, 10410 and 10417, `IV017` to `IV019`, 6156 requests and none
failed, at installer level throughout: entered at 18:27:05, renewed at
19:22:06 and 20:17:06, left at 20:20:59
(`captures/navigator-10-webwatch-20.24-2608-2026-12-12-1827.jsonl`). The
three captures of the 20101 watch ran beside them. Software 20.24-2608 on
both channels throughout.

## Before

At 18:28:13, 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, 1098
`nicht gesperrt`, B38 29.9 °C, 88 0.0, 4108 -1.0 and 74 -0.5. The last PV
stop was the finals of the run of the evening before, at 20:22:00. The PV
page's forecast read 0.8 kW.

## The run

0.0 to 88 once and 2.0 to 74 every 10 s until the compressor ran, then 74
as the export, clamped. With `PV011` at 0.1 min the mean of 74 is the last
value written. The speed is 6245's, the draw 4122.

| Time     | PV  | Speed (rps) | Draw (kW)   | 74 written | What happened                                                     |
| -------- | --- | ----------- | ----------- | ---------- | ----------------------------------------------------------------- |
| 18:28:13 |     | 0           | 0.00        | 2.0        | the first write                                                   |
| 18:29:33 |     | 0           | 0.00        |            | 1090 to 1; `info` 33 `RD_REQ_PV`                                  |
| 18:30:23 | 2.0 |             | 0.18        | +0.35      | 1100 `Ein`; the clamp's upper bound                               |
| 18:30:23 |     |             | 0.18        | +0.35      | every read as it was, to 18:34:53: the 20101                      |
| 18:35:03 |     | 79.4 → 71.3 | 2.20 → 1.78 | +0.15      | the reads move again; the lower bound for 20 s                    |
| 18:35:23 |     | 67.2 – 71.3 | 1.68 – 1.84 | +0.16–0.32 | settled                                                           |
| 18:39:13 |     | 67.8 → 55.7 | 1.72 → 1.33 | +0.35      | a fall in 20 s that nothing written called for; the upper bound   |
| 18:41:53 |     | 65.1 – 66.3 | 1.66 – 1.67 | +0.33–0.34 | back                                                              |
| 18:42:23 | 1.5 | 66.6 → 55.6 | 1.68 → 1.40 | +0.15      | the lower bound for 150 s                                         |
| 18:45:13 |     | 51.4 – 54.3 | 1.24 – 1.30 | +0.20–0.26 | settled                                                           |
| 18:48:23 | 1.2 | 51.6 → 42.8 | 1.29 → 1.05 | +0.15      | the lower bound for 100 s                                         |
| 18:50:13 |     | 37.1 – 42.3 | 0.92 – 1.22 | +0.15–0.28 | settled, the speed drifting down; the bound twice, at one draw    |
| 18:54:23 | 1.0 | 37.7 → 33.0 | 0.98 → 0.86 | +0.15      | the lower bound for 60 s                                          |
| 18:55:33 |     | 32.6 → 24.6 | 0.83 → 0.72 | +0.17–0.28 | down to the floor by 19:05                                        |
| 19:05:00 |     | 23.9 – 25.6 | 0.72 – 0.79 | +0.21–0.28 | at the floor                                                      |
| 20:19:02 |     |             |             | -0.5       | the stop, B38 at 40.00 °C; the finals, 88 0.0, 4108 -1.0, 74 -0.5 |
| 20:19:03 |     |             | 0.00        |            | 1090 to 0, 1100 `Aus`, `info` cleared                             |

B38 rose from 30.9 °C at the start to 31.5 when the reads moved again,
35.7 when the speed reached the floor and 40.00 at the stop. 1004 read 0
and 1098 `nicht gesperrt` throughout. `idm-drive` ended with `stop`, its
schedule's end.

The rate of the speed at a bound, where the error, the written value less
0.25, held at ±0.10, from a round after the bound began, as in the run
before:

| From     | To       | PV  | Error | Rate (rps a minute) | Per 0.01 kW | At `IV018` 10 | Ratio |
| -------- | -------- | --- | ----- | ------------------- | ----------- | ------------- | ----- |
| 18:39:33 | 18:41:53 | 2.0 | +0.10 | +4.0                | 0.40        | 0.78          | 0.51  |
| 18:42:33 | 18:45:03 | 1.5 | -0.10 | -4.8                | 0.48        | 0.85          | 0.56  |
| 18:48:33 | 18:50:13 | 1.2 | -0.10 | -5.5                | 0.55        | 0.94          | 0.59  |
| 18:54:33 | 18:55:33 | 1.0 | -0.10 | -4.9                | 0.49        | 0.98          | 0.50  |

The rise at +0.10 is the one after a fall, as at 19:59:27 the evening
before; the rise after the start program, 0.55 then, has no counterpart
here, since the 20101 hid the start program.

## What it shows

- **`IV018` is a reset time.** Doubled from 10 to 20, everything else as
  the evening before, it slowed the speed's rate at a bound to 0.50 to
  0.59 times, at each of the four levels of PV. A gain would have
  doubled the rate.
- **The integral's rate goes as `IV017` over `IV018`, for `IV018`.** A PI
  controller of the form `IV017` · (e + ∫e / `IV018`) gives that. `IV017`
  from 5.0 to 1.0 slowed the rate 6 to 13 times rather than 5, but that
  comparison is between runs a month apart, on 2026-11-11 and 2026-12-11;
  this one is between consecutive evenings on one schedule.
- **No step of the speed answered a step at 74**, the proportional term
  that form has: at 18:42:23 the written value fell by 0.19 and the speed
  read 66.6, 67.2, 66.8, then fell at the rate above.
- **At `IV018` 20 the loop still settles**, at 2.0, 1.5, 1.2 and 1.0 kW,
  the written value within +0.16 to +0.32 but for two rounds at one draw
  read 0.2 kW high. It took twice as long to follow a step: 150, 100 and
  60 s at the bound against 80, 50 and 30.
- **The run went on through a 20101.** The compressor started at
  18:30:23 and the reads froze from that round, both channels, to 18:34:53;
  when they moved again it ran at 79.4 rps. A stop inside it would have
  held the next start off for 30 minutes at least. What it did in the
  meantime, and whether the 28 writes of +0.35 reached the central unit,
  the reads do not tell.
- **The fall at 18:39:13 is the second.** The speed fell 12 rps in 20 s
  with the written value at +0.28, as it fell at 19:59:17 the evening
  before; both came about 9 minutes after the compressor started, 8 min
  50 s here and 9 min 11 s there.

## What the run does not settle

- The units of `IV017` and `IV018`, and why `IV017` slowed the rate more
  than in proportion.
- Why no proportional step shows.
- What made the fall about 9 minutes after the start.
- What the compressor did during the 20101, and whether a write reaches
  the central unit during one.

## Reproducing

With the PV menu as above, `IV017` at 1.0 and `IV018` at 20:

    IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 12763 10403 10410 10417 > webwatch.jsonl
    idm-drive HOST schedules/pv-clamp-0-25.toml > drive.jsonl
    tools/runtable.py drive.jsonl --web webwatch.jsonl

The drive ends at the stop. Set `IV017` and `IV018` back and end the web
watch after it.
