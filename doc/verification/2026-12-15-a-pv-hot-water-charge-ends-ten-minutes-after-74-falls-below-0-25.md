# A PV hot water charge ends ten minutes after 74 falls below +0.25

2026-12-15, evening. The second PV run with `PV002` `N2_DHW_HEATING` at
Yes, to tell what ended the first after 14 min 30 s
([2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005](2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005.md)):
74 held at a constant 3.0, unclamped, so that nothing on the PV side
moved during the charge, then lowered by hand to +0.15.

At 3.0 the charge ran 73 minutes and nothing ended it: no time limit, and
no crossing of the hot water switch-off, 1034 at 45 °C, by either of the
tank's sensors. Its speed was not fixed: from a condensation temperature
of 59 °C the controller throttled it, as it throttles its own hot water
charges, to 39.9 rps. 74 lowered to +0.15, positive and below the +0.25
the PV loop holds a store charge at, ended the charge 10 min 10 s to 10
min 19 s later. The first run had stood below +0.25 for the same time,
10 min 9 s to 10 min 19 s, when it ended.

## What was set

Nothing at the display. The web watch read, throughout, `PV001` 10326 and
`PV002` 10312 at Yes, `PV005` 10319 at 60 °C, `PV030` 13299 at 4 K, and
`IV017` to `IV019` at 2, 10 and 0, as on 2026-12-14. `PV011` at 0.1 min,
`WP010` 5412, the minimum runtime, at 10 min, and `IV002` at 80 % as read
in the walk of the morning
(`captures/navigator-10-webapi-20.24-2608-2026-12-15-0820.json`), and not
read this run. 1032, the hot water target, read 46 °C, 1033, the
switch-on, 38 °C and 1034, the switch-off, 45 °C. Only 74, 88 and 4108
were written.

## What was recorded

`idm-drive` ran `schedules/pv-hot-water-constant-3-0.toml` with
`--control`, reading 74, 88, 4108, 1008, 1012, 1014, 1032, 1033, 1034,
1066, 1070, 1090, 1091, 1100, 1074, 4122, 1004 and 1098, and the alarm
codes 1950 to 1958, every 10 s from 20:55:14 to 22:21:17, 11891 reads and
none failed, and 533 writes, each read back and confirmed
(`captures/navigator-10-drive-20.24-2608-2026-12-15-2055.jsonl`). From
20:55:02 to 22:21:38 `idm-web --watch 10 --reason --installer` read the
system overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER`, 10312, 10326, 10319, 13299
and the gains 10403, 10410 and 10417, 6240 requests and none failed, at
installer level from 20:55:06 to 22:21:44, renewed at 21:50:07
(`captures/navigator-10-webwatch-20.24-2608-2026-12-15-2055.jsonl`). 1950
read 20005 `N2_USERLEVELACTIVE` throughout, the installer level's notice,
and 1952 to 1958 read 0; no round was marked in an outage. Software
20.24-2608 on both channels.

## Before

At 20:54, 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, 1098
`nicht gesperrt`, 88 0.0, 4108 -1.0 and 74 -0.5; B38 23.2 °C, B41, the
tank's lower sensor, 43.4 °C, B48, its upper, 48.0 °C, and B32 outdoors
7.2 °C. The last PV stop was on 2026-12-14 at 17:49:11. The PV page's
forecasts read 0.7 kW for heating and 1.9 kW for hot water,
`mom./prog. Leistung Vorrang`, and held them throughout.

## The run

3.0 to 74 every 10 s from 20:55:18, to the start and past it; from
22:10:57 +0.15, steered in through the socket of `--control`, until the
stop. The speed is 6245's, the draw 4122, the flow B45 at 1066, the
condensation temperature 5888's.

| Time     | Speed (rps) | Draw (kW) | 74   | B45 (°C) | B41 (°C) | B48 (°C) | What happened                                                  |
| -------- | ----------- | --------- | ---- | -------- | -------- | -------- | -------------------------------------------------------------- |
| 20:55:18 | 0           | 0.00      | 3.0  | 20.8     | 43.4     | 48.0     | the first write; the page's surplus 3.0 from 20:55:24          |
| 20:56:27 | 0           | 0.00      | 3.0  |          |          |          | 1090 to 1 heating; `info` 33 `RD_REQ_PV` from 20:56:33         |
| 20:57:07 | 0           | 0.00      | 3.0  | 22.9     | 43.4     | 48.0     | 1090 to 4 hot water, the request 40 s old                      |
| 20:57:26 | 0.0         | 0.32      | 3.0  | 23.1     | 43.4     | 48.0     | 1100 `Ein`; `idm-drive` passes to the second phase             |
| 20:58:27 | 50.4        | 1.08      | 3.0  | 33.2     | 43.3     | 48.0     | the start program, to 21:01:17                                 |
| 21:01:47 | 68.7        | 2.13      | 3.0  | 35.8     | 42.7     | 47.9     | up from 21:01:27, within 20 s                                  |
| 21:09:27 | 68.4        | 2.26      | 3.0  | 51.0     | 41.7     | 47.9     | B41 at its lowest, the charge's flow mixing the tank           |
| 21:17:27 | 68.3        | 2.38      | 3.0  | 53.9     | 42.7     | 48.1     | the speed begins to fall; condensation at 59.0 °C              |
| 21:27:07 | 55.8        | 1.97      | 3.0  | 56.4     | 45.0     | 49.0     | B41 crosses 1034's 45 °C upward; nothing happens               |
| 21:55:07 | 39.9        | 1.50      | 3.0  | 60.3     | 50.3     | 53.2     | at 39.9 to 40.0 from here to the stop; condensation 62.4 °C    |
| 22:10:57 | 39.9        | 1.67      | 0.15 | 61.0     | 52.3     | 55.2     | +0.15 written, confirmed; the page's surplus 0.2 from 22:11:05 |
| 22:21:07 | 40.0        | 1.53      | 0.15 | 62.0     | 53.6     | 56.3     | the last round of the charge; condensation 65.8 °C at 22:21:04 |
| 22:21:16 |             |           |      | 62.0     | 53.6     | 56.4     | 1100 `Aus`, 1090 to 1 heating; `info` 33 stands                |
| 22:21:18 |             |           | -0.5 |          |          |          | `idm-drive` ends on the stop and writes its finals             |
| 22:21:32 |             |           |      |          |          |          | the overview's heat pump inactive, 14 s after the finals' -0.5 |

The overview's heat output read 5.2 to 5.3 kW at 68.4 rps, its
coefficient 2.3 to 2.4, and 3.2 to 3.3 kW at 39.9 rps, its coefficient
2.0 to 2.3; the air entering the evaporator read 7.3 to 7.7 °C. At 39.9
rps the draw moved between 1.36 and 1.74 kW, a mean of 1.52, often from
one round to the next, and the inverter's own figure in 6245 with it.
From 21:40 to the stop the superheat at 5888 cycled from 2.4 to 10.2 K and
back every 3.3 minutes, the expansion valve following it between 41 and
54 %, before the change of 74 and after it alike. B38 stayed at 23.4 to
23.9 °C.

## What it shows

- **74 below +0.25 for ten minutes ends a PV hot water charge.** +0.15
  ended this one 10 min 10 s to 10 min 19 s after it was written, the
  stop falling between the rounds of 22:21:07 and 22:21:16; on
  2026-12-14 +0.24 and then +0.15, from 17:38:52, ended the first 10 min 9
  s to 10 min 19 s after. `PV011` at 0.1 min adds about 6 s before the
  mean follows a write. At 3.0, 74 never below +0.25, a charge ran 73
  minutes without a stop. The ten minutes count from the fall of 74, not
  from the start: today 74 fell 63 minutes after `WP010`, the minimum
  runtime, had run out, on 2026-12-14 six minutes before it did, and both
  stops came ten minutes after the fall. With `WP010` at 10 the two cannot
  be told apart in length. This fits 812184's `PV002` text, a charge ending once the PV
  power falls below the requested, past the minimum runtime, if the
  requested power is the draw and the margin of 0.25 kW: neither stop came
  with 74 negative. The page's surplus read 0.2 in both, and the forecast
  for hot water, 1.9, lay below the controller's surplus, 74 plus the
  draw, on 2026-12-14 and above it today, so the forecast is not what was
  weighed.
- **A store charge does not end so.** +0.1 to +0.3 held a store charge
  for 77 minutes, +0.1 at its floor for 45 of them
  ([2026-11-11-the-pv-control-holds-74-at-0-25](2026-11-11-the-pv-control-holds-74-at-0-25.md)).
  Both charges stood at their floor speed when 74 fell, the store's at 24
  rps and this one at 39.9, so it is the mode that differs, not whether
  the speed has room to fall.
- **The hot water switch-off does not bound a PV charge.** B48 stood above
  1034's 45 °C from the start, and B41 crossed it upward at 21:27:07; the
  charge ran on for 54 minutes.
- **The controller, not the PV loop, sets the charge's speed.** Past the
  start program it went to 68.4 to 68.8 rps, at 74 of 3.0, where on
  2026-12-14 it went to 72.1 at +0.15: a larger surplus did not give a
  higher speed. From 21:17:27, with the condensation temperature at 59.0
  °C, it fell as the flow rose, to 39.9 rps by 21:55, and held there: the
  throttling and the floor of the controller's own hot water charges,
  which throttle from about 60 °C and hold 39.9 rps
  ([2026-10-01-charge](2026-10-01-charge.md)). +0.15 did not move the
  speed either.
- **A surplus above the forecast for hot water starts a hot water charge
  at once**, again: the request went from heating to hot water 40 s after
  it came, before the compressor started, with no store charge first.

## What the run does not settle

- **Where between +0.25 and 3.0 the line lies**: +0.24 and +0.15 ended a
  charge, 3.0 did not. That it is the +0.25 of the store charges' loop is
  an inference.
- **Whether a return above the line inside the ten minutes resets the
  count**, and whether a negative 74 ends a hot water charge sooner, as it
  ends a store charge within a round.
- **Whether the ten minutes are `WP010`'s or a time of their own.**
- **Whether the tank reaches `PV005`.** At the stop B41 read 53.6 °C, 6.4
  K short of 60, and rose 0.12 K a minute at 39.9 rps; at that rate 60 °C
  was about 50 minutes off, the condensation temperature at 65.8 °C and
  rising, against the 69.4 °C at which a charge of the controller's own
  stopped on 2026-10-01. So whether a PV charge serves as a legionella
  charge is open.
- **Whether a store charge follows.** The PV request stood in heating
  after the stop, as on 2026-12-14, and the finals' -0.5 ended it.
- **What moves the draw between rounds** at a fixed speed, and whether
  the superheat's cycle is the expansion valve's ordinary hunting at a low
  speed and a high condensation temperature.

## Reproducing

With `PV001` and `PV002` at Yes and `PV005` above the tank:

    IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 10312 10326 10319 13299 10403 10410 10417 > webwatch.jsonl
    idm-drive --control SOCKET HOST schedules/pv-hot-water-constant-3-0.toml > drive.jsonl
    idm-drive --steer SOCKET 'surplus = 0.15, until = "stop"'   # once the speed has settled
    tools/runtable.py drive.jsonl --web webwatch.jsonl
