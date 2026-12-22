# On 2614 4108 holds a level for 15 minutes and sets the draw to 2.5 kW at 2.75

2026-12-21, late evening. Pre-run 1b of the todo
`set-the-draw-through-4108-above-1-0-kw-and-74-below-4108-outside-a-pv-run-next` in
`ai/`: a PV store charge with 74 at a constant 3.0 throughout, as in the
evening's first pre-run
([2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run](2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md)),
and 4108 at levels of 15 minutes, to learn whether a level holds that
long, whether the draw goes on above 2.0, and what a limit written before
the start does to the start program.

Each level held for its whole length, the draw within 0.10 kW from top
to bottom once settled, 0.18 at 2.75 with its first minutes: 1.21 kW at
1.25 for the 6 minutes past the start program, 2.04 at 2.25 for 15
minutes, and 2.49 at 2.75 for 12 minutes, until the store reached
`PV006` and the run ended. A raise under the running compressor brought
the draw within 5 % of its level in 28 s to 2.25 and in 18 s to 2.75.
From 2.0 up the draw read 0.90 of the limit at every level, on this run
and the first. 1.25, written before the start, did not hold the start
program, which drew up to 1.47 kW at its own 50.4 rps for 8 minutes.

## What was set

`PV001` 10326 at Yes, `PV002` 10312 at No, `PV006` 10333 at 40 °C,
`PV031` 13300 at 6 K, `IV017` 10403 at 1.0 and `IV002` 6259 at 80 %, read
at 22:48 (`captures/navigator-10-show-20.24-2614-2026-12-21-2248.txt`)
and by the web watch throughout. Only 74, 88 and 4108 were written.

## What was recorded

`idm-drive --control` ran `schedules/pv-limit-levels-2614.toml`,
unsteered (`captures/navigator-10-drive-20.24-2614-2026-12-21-2251.jsonl`,
which holds the schedule's text). It read 74, 88, 4108, 4122, 4126,
1068, 1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004,
1098 and the alarm codes 1950 to 1958 every 10 s from 22:51:57 to
23:37:10, 6256 reads and none failed, and wrote 74 and 4108 272 times
each and 88 twice, each read back and confirmed. From 22:51 to 23:37
`idm-web --watch 10 --reason --installer` read the system overview, 4768
`N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245 `N2_MODULATION_OVERVIEW`,
10263 `N2_PV_POWER` and the settings above, 3051 requests and none
failed, at installer level from 22:51:14 to 23:37:30
(`captures/navigator-10-webwatch-20.24-2614-2026-12-21-2251.jsonl`). 1950
read 20005 `N2_USERLEVELACTIVE` throughout and 1952 to 1958 read 0. 1090
read heating from the request to the stop, never a defrost. Software
20.24-2614 on both channels.

## Before

At 22:52, 1100 read 0, 4122 0.0 and the charge pump's flow B2 0.0 l/min;
B38, the store, 24.3 °C, 15.7 K below `PV006`; 1000 outdoors 6.4 °C and
B37, the air entering the evaporator, 5.3 °C. 4108 read -1.0 and 74
-0.5, the finals of the first pre-run.

## The run

74 at 3.0 and 4108 at 1.25 went out at 22:52:02. The overview read the
request as 33, `RD_REQ_PV`, from 22:53:14, 72 s later, and 1090 heating
from 22:53:20; 1100 read the compressor from 22:54:10. Each level, the
speed from 6245, a read every 10 s, and the line of the first pre-run,
`draw ≈ 1.0 + 0.8 × (4108 − 1.0)`:

| 4108 | From     | Draw within 5 % of its level | Draw, settled (kW) | Range (kW) | Draw, last 3 min (kW) | Speed, last 3 min (rps) | Line (kW) |
| ---- | -------- | ---------------------------- | ------------------ | ---------- | --------------------- | ----------------------- | --------- |
| 1.25 | 22:54:11 | (the start program, below)   | 1.21               | 1.17–1.27  | 1.21                  | 46.9–48.0               | 1.20      |
| 2.25 | 23:09:11 | after 28 s                   | 2.04               | 1.99–2.09  | 2.03                  | 70.8–72.0               | 2.00      |
| 2.75 | 23:24:11 | after 18 s                   | 2.49               | 2.43–2.61  | 2.47                  | 79.2–80.4               | 2.40      |

"Settled" is the mean from the end of the start program, at 1.25, and
from a minute past the write, at 2.25 and 2.75, to the level's end.

**The start program.** The speed reached 50.4 rps at 22:55:06 and held
it until 23:03:16, 9 min 6 s past the compressor's start, the draw
1.13 to 1.47 kW, 1.30 on average, past the limit. The first pre-run's
start program, at -1.0, held the same 50.4 rps, and so did the run of
2026-12-20 at 1.0
([2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s](2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md)):
the start program's speed is its own, whatever 4108 reads. When it ended
the speed fell to 46.9 and 48.0 rps and the draw to 1.17 to 1.27 kW.

**The raises.** From 1.21 kW the draw read 1.54 and 2.02 kW 17 s and 47
s after 4108 went to 2.25, the speed 75.6 rps, easing to 70.8 over the
15 minutes. From 2.00 kW it read 2.39 and 2.46 kW 17 s and 47 s after
4108 went to 2.75, peaked at 2.61 in the first 4 minutes and held 2.43
to 2.53 from 5 minutes on, the speed 83.9 rps easing to 79.2. Neither
level overshot the limit. 79 to 84 rps is below the 96.0 rps that
`IV002` let the first pre-run reach, at 2.79 kW: 2.75 is a level, not
the top.

**The line above 2.0.** At 2.25 the draw stood 0.03 kW above the line,
at 2.75 0.07 to 0.09 above it. From 2.0 up, the draw read 0.90 of the
limit at every level, 1.80, 2.03 and 2.47; at 1.25 and 1.5 it read 0.97
and 0.93 of it, at 1.0 the limit itself. The inverter's own power on
6245 read 1.21, 2.01 and 2.49 kW over the last 3 minutes, as 4122 did.
The lift rose through the run as the store warmed, B86v 40.8 to 47.6 °C
at 2.25 and 46.8 to 51.8 at 2.75, the air steady, B37 4.7 to 5.6 °C.

**The stop.** B38 rose from 24.3 °C to 31.1 within 78 s of the start, as
the charge pump's flow reached the sensor, then about 0.2 K a minute at
1.25 and 2.25 and 0.3 at 2.75. It read 40.02 °C at 23:37:09; 1100 read 0
at 23:37:10, with the draw at 2.47 kW and 4108 at 2.75. The finals, 88
at 0.0, 4108 at -1.0 and 74 at -0.5, were written by 23:37:12, and the
overview read the heat pump inactive at 23:37:24. 1000 read 6.2 °C. The
last phase, 1.25 lowered to from 2.75, never ran.

## What it settles

On 20.24-2614, 4108 holds a level of the draw for 15 minutes under a
running compressor, without a stop and within 0.10 kW once settled, and
sets the draw above 2.0: 2.03 kW at 2.25 and 2.47 at 2.75, below the
top. A raise brings the draw to its level within 30 s. Written before
the start, 1.25 neither holds off the request nor caps the start
program, which draws past it at its own speed for about 9 minutes, as at
1.0.

The coefficient over each level's last 3 minutes, 4126 over 4122, read
3.59 at 1.25, 3.03 at 2.25 and 2.67 at 2.75. The heat settled within 3
minutes of each raise, 4126 6.0 kW 2 min 47 s after the write of 2.25 and
6.7 within 2 min 17 s of 2.75: the last 3 minutes of a 15-minute level
are settled, where those of the first pre-run's 5-minute levels were
not. The lift rose with the store throughout, so the figures compare
levels at different lifts.

## What it does not settle

- **Why the draw falls short above 1.0**, and its form: the line of the
  first pre-run puts 2.75 0.07 kW low, 0.90 of the limit fits from 2.0
  up but not at 1.25 or 1.5. Six levels on two runs, one `IV002`.
- **A limit lowered to from 2.75**, and a level held low from the start
  for longer than the 30 minutes the run of 2026-11-09 at 1.0 lasted: the
  store ended the run first.
- **A level through a defrost**: neither pre-run had one.

## Reproducing

    idm-web HOST --show 10326 10312 10333 13300 10403 6259 4768 > show.txt
    idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 \
      10326 10312 10333 13300 10403 6259 > webwatch.jsonl &
    idm-drive --control SOCKET HOST schedules/pv-limit-levels-2614.toml > drive.jsonl

with `IDM_PIN` set for both `idm-web`, the store near 24 °C, and the web
watch ended with SIGTERM after the drive's `end`. The figures are over
the reads between the phase lines the drive capture holds.
