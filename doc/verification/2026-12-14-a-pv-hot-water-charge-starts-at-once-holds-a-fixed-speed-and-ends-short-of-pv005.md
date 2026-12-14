# A PV hot water charge starts at once, holds a fixed speed and ends short of `PV005`

2026-12-14, evening. The first PV run with `PV002` `N2_DHW_HEATING` at
Yes: 74 written as the export of a simulated PV of 2.25 kW, clamped to
+0.15 to +0.35 kW, as the clamped runs on the heating store were, with
`PV005`, the tank's maximum for a PV charge, raised to 60 °C.

A surplus above the PV page's forecast for hot water started the
compressor in hot water: the request read heating for 50 s, and the
compressor came on in hot water, with no store charge before it. The
charge held the start program's 50.4 rps for four minutes, then rose to
72.1 rps within 30 s and held it to its end, while 74 stood at +0.15, below the +0.25 the controller holds
a store charge at: the PV loop did not move the speed. The charge drew 2.2
to 2.5 kW, against a forecast of 1.9. It ended after 14 min 30 s, with
the tank's lower sensor at 43.7 °C and its upper at 48.6, far below
`PV005`, the charge's flow still rising, 74 positive and no alarm; the PV
request stood on in heating after it. What ended it is open.

## What was set

At the display, before the run: `PV002` to Yes, `PV005` to 60 °C, and
`IV017` `N2_MOD_POWER_CONTROL_P` from 5.0 to 2.0, at installer level,
which the web watch held. The web watch read `PV001` and `PV002` at Yes,
`IV017` at 2, `IV018` at 10 and `IV019` at 0 throughout; `PV005` it could
not read, as no walk has its setting id. `PV011` at 0.1 min, `PV031` 6 K
and `IV002` 80 % as set and not read this run. 1032, the hot water
target, read 46 °C. Only 74, 88 and 4108 were written over Modbus.
`IV017` at 2.0 is kept.

## What was recorded

`idm-drive` ran `schedules/pv-hot-water-to-pv005.toml`, reading 74, 88,
4108, 1008, 1012, 1014, 1032, 1066, 1070, 1090, 1091, 1100, 1074, 4122,
1004 and 1098, and the alarm codes 1950 to 1958, every 10 s from 17:32:29
to 17:49:12, 2121 reads and none failed, and 117 writes, each read back
and confirmed
(`captures/navigator-10-drive-20.24-2608-2026-12-14-1732.jsonl`). From
17:31:01 to 18:16:38 `idm-web --watch 10 --reason --installer` read the
system overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER`, 10312 `PV002`, 10326
`PV001` and the gains 10403, 10410 and 10417, 2739 requests and none
failed, at installer level from 17:31:05 to 18:16:38
(`captures/navigator-10-webwatch-20.24-2608-2026-12-14-1731.jsonl`).
1950 read 20005 `N2_USERLEVELACTIVE` throughout, the installer level's
notice, and 1952 to 1958 read 0. Software 20.24-2608 on both channels.

## Before

At 17:32:31, 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, 1098
`nicht gesperrt`, 88 0.0, 4108 -1.0 and 74 -0.5; B38 30.3 °C, B41, the
tank's lower sensor, 45.4 °C and B48, its upper, 48.7 °C. The last PV
stop was on 2026-12-13 at 20:18:32. The PV page's forecasts read 0.8 kW
for heating and 1.9 kW for hot water, `mom./prog. Leistung Vorrang`.

## The run

2.25 to 74 every 10 s until the compressor ran, then 74 as the export of
2.25 kW, clamped to +0.15 to +0.35. The speed is 6245's, the draw 4122,
the flow B45 at 1066.

| Time     | Speed (rps) | Draw (kW) | 74 written | B45 (°C)    | What happened                                                 |
| -------- | ----------- | --------- | ---------- | ----------- | ------------------------------------------------------------- |
| 17:32:52 | 0           | 0.00      | 2.25       | 29.0        | the first write; the page's surplus 2.3 from 17:33:04         |
| 17:33:51 | 0           | 0.00      | 2.25       |             | 1090 to 1 heating; `info` 33 `RD_REQ_PV`                      |
| 17:34:41 | 0           | 0.00      |            | 30.4        | 1090 to 4 hot water and 1100 `Ein` in the same round          |
| 17:35:00 | 50.4        | 0.8 – 1.6 | +0.35      | 30.3 → 45.3 | the start program, to 17:38:33; the clamp's upper bound       |
| 17:39:02 | 72.1        | 2.24      | +0.15      | 46.1        | up from 17:38:43; the export below 0, the clamp's lower bound |
| 17:44:02 | 72.1        | 2.32      | +0.15      | 51.6        | the speed unchanged since 17:39                               |
| 17:49:01 | 72.1        | 2.42      | +0.15      | 53.9        | the last round of the charge; B45 rising 0.4 K a minute       |
| 17:49:11 |             | 0.00      |            | 54.0        | 1100 `Aus`, 1090 to 1 heating; `info` 33 stands               |
| 17:49:13 |             |           | -0.5       |             | `idm-drive` ends on the stop and writes its finals            |
| 17:51:11 |             |           |            |             | 1090 `Standby`, `info` cleared                                |

The overview's heat output read 4.2 to 6.3 kW at 72.1 rps, its
coefficient 1.8 to 2.7, falling as the flow rose. The page's surplus
read 0.2 from 17:39 to the stop. B41 fell from 45.4 to 43.6 °C by 17:44 and stood there, as the
charge's flow mixed the tank; B48 stayed at 48.6. B38 stayed at 30.3 to
30.9 °C. The air entering the evaporator read 3.5 °C before the start.

## What it shows

- **A surplus above the forecast for hot water starts a hot water
  charge, not a store charge.** With `PV001` and `PV002` both at Yes and
  2.25 written against forecasts of 0.8 and 1.9 kW, the request began in
  heating and the compressor started in hot water 50 s later, as 812184
  §2.3 says: a start in heating that goes over to hot water once the
  surplus exceeds the forecast for it. The surplus did so from the start.
- **The PV loop does not set a hot water charge's speed.** Past the start
  program the speed went to 72.1 rps, 60 % at 1.2 rps per percent, and
  held it for 10 min 8 s to the end, unmoved by 74 at +0.15, where in
  a store charge an error of 0.1 kW moves the speed several rps a minute
  ([pv-control.md](../pv-control.md#what-sets-the-speed)). The draw rose
  with the flow at the fixed speed, 2.24 to 2.53 kW, above the page's forecast of 1.9.
- **Nothing on the PV side ended the charge.** 74 was positive throughout,
  so the surplus the controller computes, 74 plus its draw, stood at
  about 2.6 kW, above both the draw and the forecast; and the PV request
  stood on after the stop, in heating, until the finals' -0.5. The tank
  was 16 K below `PV005` at its lower sensor and 11 K at its upper, and
  the flow at 54 °C, where the controller's own charges take the tank's
  top to 59 to 60 °C ([heat-pump.md](../heat-pump.md#hot-water)).

## What the run does not settle

- **What ended the charge.** 14 min 30 s after the compressor's start,
  15 min 20 s after the request, 10 min 28 s after the speed began to
  rise; the web
  interface's translations name a hot water `CONF_DHW_MAX_LOAD_TIME`,
  "Maximum loading time", which no walk has shown.
- **Whether the regular hot water settings bound a PV charge**: 1033,
  the switch-on temperature, read 38 °C, 1034, the switch-off, 45 °C, and
  1032, the target, 46 °C. Neither sensor crossed 45 °C during the
  charge upward: B41 fell below it at about 17:38 and stayed there, and
  B48 stood above it throughout. So the charge did not end on a sensor reaching the
  switch-off, which leaves the settings' part in it open.
- **Which of 812184's two stop rules holds**: nothing lowered the
  surplus below the draw.
- **Whether a store charge follows** the hot water charge: the PV request
  stood in heating, and the finals ended it before the minimum standstill
  was over.
- **What `IV017` at 2.0 does to a store charge**: the speed never
  modulated.
- **Whether the tank reaches `PV005`**, so whether a PV charge serves as a
  legionella charge.

## Reproducing

With `PV001` and `PV002` at Yes and `PV005` above the tank:

    IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 10312 10326 10403 10410 10417 > webwatch.jsonl
    idm-drive --control SOCKET HOST schedules/pv-hot-water-to-pv005.toml > drive.jsonl
    tools/runtable.py drive.jsonl --web webwatch.jsonl
