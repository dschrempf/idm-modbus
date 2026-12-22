# On 2614 4108 sets the draw from 1.0 to 2.0 kW, short of the limit above 1.0, and 0.9 ends the run

2026-12-21, evening. The pre-run of the todo
`test-4108-on-2614-set-it-once-per-schedule-and-clamp-74-at-0-1-to-0-4`
in `ai/`: a PV store charge with 74 at a constant 3.0 throughout, so that
the controller pushed against the limit, and 4108 stepped under the
running compressor, to learn whether 4108 can set the draw on 20.24-2614
rather than only cap it. Every earlier measurement of 4108 was made on
20.24-2608.

The top, 2.79 kW, came down to 1.0 kW within a minute of 4108 going to
1.0, without a stop: a sudden drop to 1.0 does not end a run. Raised to
2.0 under the running compressor, the draw followed within 37 s; lowered
to 1.5 and to 1.0, it followed within 27 s. Each level held for its 5
minutes, within 0.15 kW from top to bottom, but short of the limit
above 1.0: 1.00 and 1.02 kW at 1.0, 1.39 at 1.5, 1.80 at 2.0. 0.9 ended
the run within 10 s, as it did on 2608.

## What was set

`PV001` 10326 at Yes, `PV002` 10312 at No, `PV006` 10333 at 40 °C,
`PV031` 13300 at 6 K, `IV017` 10403 at 1.0 and `IV002` 6259 at 80 %, read
at 17:53 (`captures/navigator-10-show-20.24-2614-2026-12-21-1753.txt`)
and by the web watch throughout. Only 74, 88 and 4108 were written.

## What was recorded

`idm-drive --control` ran `schedules/pv-limit-steps-2614.toml`, unsteered
(`captures/navigator-10-drive-20.24-2614-2026-12-21-1754.jsonl`, which
holds the schedule's text). It read 74, 88, 4108, 4122, 4126, 1068,
1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004, 1098
and the alarm codes 1950 to 1958 every 10 s from 17:54:27 to 18:26:50,
4485 reads and none failed, and wrote 74 and 4108 195 times each and 88
twice, each read back and confirmed. From 17:54 to 18:27
`idm-web --watch 10 --reason --installer` read the system overview, 4768
`N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245 `N2_MODULATION_OVERVIEW`,
10263 `N2_PV_POWER` and the settings above, 2156 requests and none
failed, at installer level from 17:54:26 to 18:27:05
(`captures/navigator-10-webwatch-20.24-2614-2026-12-21-1754.jsonl`). 1950
read 20005 `N2_USERLEVELACTIVE` throughout and 1952 to 1958 read 0. 1090
read heating from the request to the stop, never a defrost. Software
20.24-2614 on both channels.

## Before

At 17:54, 1100 read 0, 4122 0.0 and the charge pump's flow B2 0.0 l/min;
B38, the store, 23.3 °C, 16.7 K below `PV006`; 1000 outdoors 6.9 °C and
B37, the air entering the evaporator, 5.9 °C.

## The run

74 at 3.0 and 4108 at -1.0 went out at 17:54:31. 1090 read heating from
17:55:49, 78 s later, the overview the request as 33, `RD_REQ_PV`, and
1100 the compressor from 17:56:39. The start program held 50.4 rps,
1.14 to 1.60 kW, until about 18:00:30; the speed then ran to `IV002`'s
cap, 96.0 rps from 18:01:18, at 2.72 to 2.97 kW. Each step, the speed
from 6245, a read every 10 s:

| 4108 | From     | Draw within 5 % of its level | Draw, last 3 min (kW) | Range (kW) | Speed, last 3 min (rps) |
| ---- | -------- | ---------------------------- | --------------------- | ---------- | ----------------------- |
| -1.0 | 17:56:40 | (the start program, the top) | 2.79                  | 2.72–2.97  | 96.0                    |
| 1.0  | 18:06:40 | after 57 s                   | 1.00                  | 0.94–1.05  | 40.8–42.0               |
| 2.0  | 18:11:40 | after 37 s                   | 1.80                  | 1.77–1.83  | 68.4–69.7               |
| 1.5  | 18:16:40 | after 27 s                   | 1.39                  | 1.35–1.43  | 54.0–55.2               |
| 1.0  | 18:21:40 | after 27 s                   | 1.02                  | 0.99–1.14  | 38.1–39.6               |
| 0.9  | 18:26:40 | (the stop)                   |                       |            |                         |

**The drop.** From 2.75 kW the draw read 2.57, 2.32, 1.92, 1.71, 1.38
and 1.00 kW at 10 s intervals, the speed 91.4, 60.5 and 40.8 rps at 30
s intervals: a ramp of about a minute, with no stop and no undershoot
below 0.94.

**The raise.** From 0.98 kW the draw read 1.29, 1.42 and 1.80 kW, the
speed 71.9 rps 38 s after the write. It did not go on to 2.0: the speed
eased to 68.4 to 69.7 rps over the 5 minutes, the draw held 1.77 to
1.83.

**Short of the limit.** The draw fell short of 4108 by about 0.0 at 1.0,
0.11 at 1.5 and 0.20 at 2.0, so all four levels lie on
`draw ≈ 1.0 + 0.8 × (4108 − 1.0)`; the speed rose about 28.5 rps per kW
of limit, 1.0 to 1.5 and 1.5 to 2.0 alike. The inverter's own power on
6245 read 1.0, 1.4 and 1.8 kW, as 4122 did, so the shortfall is the
controller's, not a difference between the two readings. Neither the air
nor the lift moved with it: B37 read 4.8 to 5.2 °C, B78v -6.4 to -1.1 °C
and B86v 37.3 to 43.2 °C, not in the order of the levels.

**The stop.** 4108 at 0.9 went out at 18:26:41, with the draw at 1.02 kW;
1100 read 0 at 18:26:47 and 4122 0.0. The finals, 88 at 0.0, 4108 at
-1.0 and 74 at -0.5, were written by 18:26:51, and the overview read the
heat pump inactive at 18:26:56. B38 read 33.5 °C, 6.5 K short of
`PV006`; 1000 6.1 °C.

## What it settles

On 20.24-2614, 4108 sets the draw of a PV run from 1.0 to 2.0 kW: lowered,
by a drop from the top too, it caps the draw within a minute without
ending the run; raised, the draw follows within 40 s under a running
compressor; and each level holds, steady, for its 5 minutes. Below 1.0 it
ends the run, as on 2608, within 10 s: the line still lies between 0.9
and 1.0. Neither 4108's drop from the top nor its rise had been measured
before.

The coefficient over each level's last 3 minutes, 4126 over 4122, read
2.50 at the top, 4.27 and 3.83 at 1.0, 3.33 at 2.0 and 3.69 at 1.5;
those minutes include the heat's lag after a step, 5 to 10 minutes, so
they are not the settled figures the cop todo wants.

## What it does not settle

- **Why the draw falls short above 1.0**, and whether the factor 0.8 is
  `IV002`'s 80 %, a margin, or a characteristic of speed against power at
  another lift. One run, one `IV002`.
- **Above 2.0**: whether the line goes on to the top, so whether 2.5 sets
  2.2.
- **A level held longer than 5 minutes**, and whether a level holds
  through a defrost.
- **4108 in the start program**: written at -1.0 here, so the start
  program's 50.4 rps was its own.

## Reproducing

    idm-web HOST --show 10326 10312 10333 13300 10403 6259 4768 > show.txt
    idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 \
      10326 10312 10333 13300 10403 6259 > webwatch.jsonl &
    idm-drive --control SOCKET HOST schedules/pv-limit-steps-2614.toml > drive.jsonl

    idm-write HOST 4108 0.9

with `IDM_PIN` set for both `idm-web`, and the web watch ended with
SIGTERM after the drive's `end`. The last, 5 minutes into the drive's
last phase, stands in for the run's own last phase at 0.9: a schedule
takes no limit below 1.0 since, and its file ends at 1.0 to the stop. The
drive writes 1.0 again in its next round, up to 10 s after. The figures are the means over the reads
between the phase lines the drive capture holds.
