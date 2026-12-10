# A 74 no one renews starts a PV charge an hour after each stop at `PV006`

2026-12-10, evening, on 20.24-2608. Step 3 of `pv-control-of-74-and-88`:
1.2 written to 74 once, and nothing written after it for three hours. The
controller acted on the value as long as it stood: it ran a charge to
`PV006`, and an hour after each stop at `PV006` it started the next, three
charges in all, until -0.5 was written. A consumer that dies after writing
a surplus leaves the pump charging the store once an hour.

The same run shows two things besides. `IV002`, the heating cap, caps a PV
run: at 80 % the speed went no higher than 96.0 rps, where a constant 74
drove it to 120 rps with `IV002` at 100 %. And the wait after a PV stop
at `PV006` is 60 minutes, not the 30 measured after a stop at the minimum
runtime.

## What was set

`PV006` 32 °C and `PV031` 13300 `N2_PV_HEATING_HYSTERESIS` 2 K, set by
hand before the write, so that a charge ends early and the next may start
from 30 °C; `idm-web --show` read both at about 17:37. `IV002` 6259
`N2_MOD_MAX_POWER_HEATING` read 80 % at about 17:55 and in the walk
(the walk of 2026-12-08 read 100). The walk at 18:52
(`captures/navigator-10-webapi-20.24-2608-2026-12-10-1852.json`) read the
rest: `PV001` Yes, `PV002` No, `PV013` Always, `PV011` 0.1 min, `PV015` 0,
`IV003` 20 %, `IV017` to `IV019` 5, 10 and 0, `SSYSPV030` 0.0 kW and
`SSYSPV031` No. Only 74 was written, 1.2 at 17:37:17 and -0.5 at 20:39:31,
both read back; 88 read 0.0 and 4108 -1.0 throughout.

## What was recorded

74, 88, 4108, 1004, 1008, 1066, 1070, 1090, 1100, 1682, 1756, 4122 and
4126 every 10 s over Modbus from 17:36:32 to 20:40:13, 14 339 reads and
none failed (`captures/navigator-10-watch-20.24-2608-2026-12-10-1736.jsonl`).
The `system` overview with its request reason, 4768 `N2_SENSORS`, 5888
`N2_EVR_OVERVIEW`, 6245 `N2_MODULATION_OVERVIEW` and 10263 `N2_PV_POWER`
every 10 s over the web from 17:36:33 to 20:40:20, 5520 lines and no error,
at Fachmann level throughout
(`captures/navigator-10-webwatch-20.24-2608-2026-12-10-1736.jsonl`). The
watches ran as `idm-dump --watch` and as `idm-web --watch` with
`--reason --fachmann`, each on its link; `idm-write` wrote with the Modbus watch
connected. The controller's clock agreed with the host's to the second
([2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s](2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md)).

Two outages of the display's link to the central unit, 20101, fell into
the run, 17:56:51 to 18:01:32 and 18:38:41 to 18:43:22; inside each both
channels repeated their last answers
([controller.md](../controller.md#20101-the-display-loses-the-central-unit)).

## Before

At 17:36:32 1090 read `Standby`, 1100 `Aus`, 4122 0.0, 1004 0, B38 25.7 °C,
74 and 88 0.0, 4108 -1.0. There had been no PV run since 2026-11-11. The
PV page's forecast read 0.7 kW.

## The run

The times are the watch's rounds, 10 s apart. The speed is 6245's, the
draw 4122.

| Charge | Request, `info` 33 | Compressor | 50.4 rps from | 96.0 rps from | Stop      | B38 at the stop | 4122 at 96 rps |
| ------ | ------------------ | ---------- | ------------- | ------------- | --------- | --------------- | -------------- |
| 1      | 17:38:43           | 17:39:33   | 17:40:35      | 17:44:24      | see below | see below       | 2.43–2.71 kW   |
| 2      | 18:58:33           | 18:59:33   | 19:00:24      | 19:04:24      | 19:18:33  | 32.04 °C        | 2.13–2.67 kW   |
| 3      | 20:18:33           | 20:19:23   | 20:20:24      | 20:24:14      | 20:39:23  | 32.01 °C        | 2.37–2.71 kW   |

- **The first request came 86 s after the write**, as after a write that
  is renewed. Each charge started from B38 at 25.6 to 25.7 °C.
- **Each charge ran its start program**, 50.4 rps for about 3 minutes, and
  then rose within a minute to **96.0 rps and held it exactly**, the draw
  at 2.56 to 2.59 kW on average, until the stop. 96.0 rps is 80 % at 1.2
  rps per percent ([heat-pump.md](../heat-pump.md#the-compressors-speed-and-draw)).
- **The second and third charges ran 19 and 20 minutes** from the
  compressor's start and ended with B38 at `PV006`, both outside an
  outage. 4122 summed over each is 0.71 and 0.75 kWh.
- **The first stop fell inside the first outage.** The last new round,
  17:56:52, read B38 at 31.26 °C, rising about 0.3 K a minute; the first
  after it, 18:01:32, read the pump off. At that rate B38 reached 32 °C
  at about 17:59; the second request came at 18:58:33, 60 minutes after
  the round of 17:58:33.
- **The third request came 60 min 0 s after the second stop**, to the
  round. B38 had been below the 30 °C the hysteresis asks for since
  19:22:22, four minutes after the stop: it falls about 2.5 K in the first
  four minutes after a stop.
- **74 read 1.2 at every read from 17:37:22 to 20:39:32**, and the PV page
  printed `Überschuss` 1.2 kW against a forecast of 0.7 kW throughout.
- **-0.5, written 8 s after the third stop**, read back.

The Fachmann level held through the run: `withFachmann` entered it at
17:36:37, renewed it at 18:31:37, 19:26:37 and 20:21:37, each 55 minutes
after the last, and left it at 20:40:20, on SIGTERM. 1004 read 0
throughout, 1756 71.74 kWh, unchanged, and 1682 -1.

## What it shows

- **The controller acts on a 74 no one renews.** A value that starts a
  charge starts one after every wait for as long as it stands; three hours
  after the write nothing had changed. A consumer that stops writing must
  write a value that ends a charge first, and only something outside the
  consumer covers one that dies.
- **A PV start waits 60 minutes after a stop at `PV006`.** Twice the
  request came 60 minutes after the stop, with B38 below the hysteresis for
  56 of them. On 2026-11-07 it came 30 minutes after a stop at the minimum
  runtime, with 74 at 0
  ([2026-11-07-pv-target](2026-11-07-pv-target.md)).
- **`IV002` caps a PV run.** At 80 % a constant 74 held the speed at 96.0
  rps, 2.4 to 2.7 kW, past the start program to `PV006`, three times.
- **The start program holds about 3 minutes** before a constant 74 above
  the target raises the speed, as on 2026-11-10.

## What the run does not settle

- What `SSYSPV030`'s five hours do: the run ended three hours after the
  write. With `SSYSPV031` at No the help text has nothing take over.
- Whether the wait is 60 minutes because the run ended at `PV006`, or has
  changed since 2026-11-07; no source names it.
- Whether the first outage ended the first charge: the second start, an
  hour after the moment B38 would have reached `PV006`, fits a stop at
  `PV006`, but nothing inside the outage was read.

## Reproducing

With `PV006` a few kelvin above the store and the pump idle:

    IDM_PIN=... idm-web HOST --watch 10 --reason --fachmann 4768 5888 6245 10263 > webwatch.jsonl
    idm-dump HOST --watch 10 74 88 4108 1008 1066 1070 1090 1100 4122 4126 1004 > watch.jsonl
    idm-write HOST 74 1.2

and nothing more until the run is to end, then `idm-write HOST 74 -0.5`.
