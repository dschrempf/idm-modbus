# A clamp around +0.25 bounds the swing of a meter-fed 74 but does not damp it

2026-12-11, evening. One charge of the heating store on 74, the clamp run
of `pv-control-of-74-and-88`: 74 written every 10 s as the export of a
simulated PV, the PV less 4122, clamped to +0.15 to +0.35 kW around the
+0.25 the controller holds 74 at
([2026-11-11-the-pv-control-holds-74-at-0-25](2026-11-11-the-pv-control-holds-74-at-0-25.md)),
with the PV stepped down from 2.0 to 1.0 kW.

Past the start program the speed settled at 2.0 kW of PV for three and a
half minutes, then swung, and kept swinging at 2.0, 1.5 and 1.2 kW, about
50 to 80 s from peak to peak. The clamp bounds the swing, about 15 to 20
rps and 0.4 to 0.5 kW from trough to peak, against about 60 rps without
one on 2026-11-10, but it does not damp it: the written value met both
bounds in every swing, and the swing grew at 2.0 kW. Only at 1.0 kW did
the run settle, at the floor, 24 to 30 rps and 0.70 to 0.86 kW, and held
there for 25 minutes, until it was ended.

## What was set

The PV menu as on 2026-11-11, `PV011` at 0.1 min since 2026-11-10; no
request read it in this run. `PV031` at 6 K and `IV002` at 80 % since
2026-12-10
([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md));
no round needed more than 78 rps. Only 74, 88 and 4108 were written, 4108
only in the finals.

## What was recorded

`idm-drive` ran `schedules/pv-clamp-0-25.toml`, reading 74, 88, 4108,
1008, 1066, 1070, 1090, 1091, 1100, 1074, 4122, 1004 and 1098 every 10 s
from 17:28:46 to 18:23:46, 4290 reads and none failed, and 334 writes,
each read back and confirmed
(`captures/navigator-10-drive-20.24-2608-2026-12-11-1728.jsonl`). Over the
same span `idm-web --watch 10 --reason --fachmann` read the system
overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER` and 12763 `N2_GLTMON`, 1999
requests and none failed, at Fachmann level from 17:28:40, renewed at
18:23:41 and left at 18:24:02
(`captures/navigator-10-webwatch-20.24-2608-2026-12-11-1728.jsonl`).
Software 20.24-2608 on both channels throughout.

Beside them ran the three captures of `detect-a-20101-outage-in-the-library`:
a Modbus watch, a web watch at Kunde level and `idm-web --status` once a
minute (`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`,
`captures/navigator-10-webwatch-20.24-2608-2026-12-11-1658.jsonl`,
`captures/navigator-10-status-20.24-2608-2026-12-11-0830.log`). No status
run read notice 20101, and every round of the drive read a draw that
moved, so no outage fell in the run.

## Before

At 17:28:48, 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, 1098
`nicht gesperrt`, B38 30.5 °C, 88 0.0, 4108 -1.0 and 74 -0.5. The last PV
stop was on 2026-12-10; a charge for the circuits had ended at 17:00. The
PV page's forecast read 0.8 kW.

## The run

0.0 to 88 once and 2.0 to 74 every 10 s until the compressor ran, then 74
as the export, clamped. With `PV011` at 0.1 min the mean of 74 is the last
value written. The speed is 6245's, the draw 4122.

| Time     | PV  | Speed (rps) | Draw (kW)   | 74 written  | What happened                                          |
| -------- | --- | ----------- | ----------- | ----------- | ------------------------------------------------------ |
| 17:28:49 |     | 0           | 0.00        | 2.0         | the first write                                        |
| 17:30:07 |     | 0           | 0.00        |             | the request, `info` 33 `RD_REQ_PV`                     |
| 17:30:57 | 2.0 | 0           | 0.15        | +0.35       | 1100 `Ein`; the clamp's upper bound                    |
| 17:32:08 |     | 50.4        | 1.18 – 1.25 | +0.35       | the start program's speed, held to 17:35:08            |
| 17:35:38 |     | 65.0 – 71.2 | 1.68 – 1.85 | +0.15–0.32  | settled near the target to 17:39:08                    |
| 17:39:18 |     | 60.0 – 78.1 | 1.50 – 2.01 | both bounds | the swing, growing; peaks 17:41:18, 17:42:08, 17:42:58 |
| 17:42:58 | 1.5 | 43.0 – 60.4 | 1.03 – 1.49 | both bounds | peaks about every 50 to 80 s                           |
| 17:48:58 | 1.2 | 27.9 – 50.7 | 0.75 – 1.22 | both bounds | peaks about every 50 to 60 s                           |
| 17:54:58 | 1.0 | 45.3 → 24.0 | 1.15 → 0.68 | +0.15       | the floor at 17:55:38                                  |
| 17:58:00 |     | 24.0 – 30.5 | 0.70 – 0.86 | +0.15–0.30  | held at the floor to the end                           |
| 18:23:46 |     |             |             | -0.5        | SIGTERM; the finals, 88 0.0, 4108 -1.0, 74 -0.5        |
| 18:23:50 |     | 0           |             |             | 1090 `Standby`; `info` cleared by 18:23:56             |

B38 rose from 31.2 °C at the start program to 37.4 °C at the end, about
0.2 K a minute at 1.5 kW and 0.07 at the floor. The PV page printed
`Überschuss` as written; its forecast read 0.8 kW to 17:54 and 0.9 after.
1004 read 0 and 1098 `nicht gesperrt` throughout.

## What it shows

- **A clamp bounds the swing but does not damp it.** Clamped to ±0.1
  around the target, the loop swung between the bounds at every PV above
  the floor, a cycle of about 50 to 80 s, much as the unclamped loop of
  2026-11-10 swung about 90 s from peak to peak. The clamp cut the amplitude
  to about 15 to 20 rps; at 2.0 kW it grew within it, 64 to 73 rps at
  17:40, 61 to 77 at 17:41 and 62 to 78 at 17:42.
- **The loop can settle, and then leaves it.** At 2.0 kW the speed held
  65 to 71 rps with 74 within ±0.1 of the target for three and a half
  minutes before the swing began; nothing written changed at its start.
- **The floor ends the swing.** At 1.0 kW the speed fell to 24 rps and
  held 24 to 30 rps for 25 minutes, 74 at +0.15 to +0.30, as a constant
  below the target held one on 2026-11-11.
- **A positive clamp keeps any run alive**: a lower bound above 0 never
  shows the controller a deficit, so a consumer that clamps this way has
  to end a run itself, with a value below 0.

## What the run does not settle

- Whether lower gains, `IV017` to `IV019`, damp the swing; the next run of
  `pv-control-of-74-and-88`.
- What the loop's lag is made of: the 10 s of the feed, 4122's own lag
  behind the speed, or the controller's.
- What the run would have ended at: it was ended at 37.4 °C, 2.6 K below
  `PV006`.

## Reproducing

With the PV menu as above and `PV011` at 0.1 min:

    IDM_PIN=... idm-web HOST --watch 10 --reason --fachmann 4768 5888 6245 10263 12763 > webwatch.jsonl
    idm-drive HOST schedules/pv-clamp-0-25.toml > drive.jsonl
    tools/runtable.py drive.jsonl --web webwatch.jsonl --mean 6

End the drive with SIGTERM to write the finals before `PV006`, and the web
watch after it.
