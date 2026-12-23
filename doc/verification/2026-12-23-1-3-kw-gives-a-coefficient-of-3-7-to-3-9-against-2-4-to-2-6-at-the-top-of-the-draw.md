# 1.3 kW gives a coefficient of 3.7 to 3.9, against 2.4 to 2.6 at the top of the draw

2026-12-23, evening. Run 2 of the todo
`the-cop-against-the-draw-in-pv-runs-at-stepped-levels` in `ai/`: a PV
store charge with 74 at a constant 3.0 and the draw stepped through 4108
between the top, which `IV002` at 80 % caps at 96.0 rps, and 1.3 kW, 15
minutes each. Run 1 stepped between 1.0 and 2.0 kW
([2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0](2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md)).

All five levels held for their 15 minutes. The coefficient was 3.89 and 3.66
at 1.3 kW, and 2.62 and 2.44 at the top, 2.9 and 3.1 kW; the first level,
also at the top, gave 2.72 and was not settled. Each level at 1.3 kW lies
about 45 % above the mean of its neighbors. Going from 1.3 kW to the top
added 1.6 kW of draw and 2.8 kW of heat, a coefficient of 1.7 for what was
added.

## What was set

`PV001` 10326 at Yes, `PV002` 10312 at No, `PV006` 10333 at 40 °C, `PV031`
13300 at 6 K, `IV017` 10403 at 1.0, `IV018` 10410 at 10, `IV019` 10417 at 0
and `IV002` 6259 at 80 %, read at 17:43
(`captures/navigator-10-show-20.24-2614-2026-12-23-1743.txt`) and by the web
watch throughout, unchanged. Over Modbus only 74, 88 and 4108 were written.

Two circuits drew from the store, so that it warmed more slowly and the run
held five levels. A's pump ran from before the start and stood from 17:59:56
to 18:03:36; C, switched on at the display, had its pump running from
17:47:46 to the end. Neither changed within a span the figures below are
taken over but A's stop, in the last 85 s of the first level.

## What was recorded

`idm-drive --control` ran `schedules/pv-cop-limits-top-1-3.toml`, unsteered
(`captures/navigator-10-drive-20.24-2614-2026-12-23-1744.jsonl`, which holds
the schedule's text). It read 74, 88, 4108, 4122, 4126, 1068, 1070, 1072,
1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004, 1098 and the alarm
codes 1950 to 1958 every 10 s from 17:44:08 to 19:01:30, 10695 reads and
none failed, and wrote 74 and 4108 465 times each and 88 twice, each read
back and confirmed. `idm-web --watch 10 --reason --installer` read the
system overview, 4768 `N2_SENSORS`, 5888 `N2_EVR_OVERVIEW`, 6245
`N2_MODULATION_OVERVIEW`, 10263 `N2_PV_POWER` and the settings above, 6082
requests and none failed, at installer level from 17:44:36 to 19:02:05
(`captures/navigator-10-webwatch-20.24-2614-2026-12-23-1744.jsonl`). 1950
read 0 or 20005 `N2_USERLEVELACTIVE` and 1952 to 1958 read 0. 1090 read
heating from 17:45:30 to the end, never a defrost. Software 20.24-2614 on
both channels.

## The run

The first write, 74 at 3.0 with 4108 at -1.0, went out at 17:44:11. The
overview gave the request reason 33, `RD_REQ_PV`, from 17:45:26, and 1100 the
compressor from 17:46:20, with B38, the store, at 25.9 °C. The start program
held 50.4 rps from 17:47:18 to 17:50:18, and the speed reached 96.0 rps at
17:51:08.

The draw's range is from a minute past each write to the level's end, but
at the first level from 17:57:20:

| 4108 | From     | Draw within 5 % of its level | Draw, range (kW) | Speed, settled (rps) | B38 (°C)  |
| ---- | -------- | ---------------------------- | ---------------- | -------------------- | --------- |
| -1.0 | 17:46:21 | (the start program)          | 2.73–2.82        | 96.0                 | 26.2–29.5 |
| 1.38 | 18:01:20 | after 48 s                   | 1.23–1.35        | 51.6–52.8            | 29.7–30.7 |
| -1.0 | 18:16:20 | after 58 s                   | 2.83–2.98        | 96.0                 | 30.5–34.9 |
| 1.38 | 18:31:21 | after 58 s                   | 1.24–1.35        | 48.0–49.2            | 35.0–36.9 |
| -1.0 | 18:46:20 | after 58 s                   | 2.98–3.27        | 96.0                 | 36.9–39.6 |

1.38 set 1.29 kW both times, on the line `draw ≈ 1.0 + 0.8 × (4108 − 1.0)`,
which gives 1.30. At 96.0 rps the draw rose with the store, from 2.78 kW to
3.10 in the mean, and past the 2.1 to 2.7 kW that speed had drawn before
([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)),
where the store went no higher than 32 °C.

SIGTERM ended the drive at 19:01:31, 15 min 10 s into the fifth level, with
B38 at 39.6 °C, 0.4 K short of `PV006`. The finals, 88 at 0.0, 4108 at -1.0
and 74 at -0.5, were written by 19:01:32; the overview gave no request from
19:01:46.

## The coefficient at the levels

As for run 1: the mean heat, 4126, over the mean draw, 4122, over each
level's last 10 minutes, and at the first over its last 4; the air is B37,
the return and the flow 1068 and 1070, B124 and B125, and B78v and B86v the
evaporating and condensing temperatures of 4768; `eta` as in
[2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md).
The last column takes the 0.16 K by which B125 likely reads high off the
spread
([2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest](2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest.md#the-offset-between-b124-and-b125)).

| Level   | From     | Draw (kW), s.d. | Heat (kW), s.d. | Coefficient | Air (°C) | Return, flow (°C) | B78v, B86v (°C) | `eta` | Less the offset |
| ------- | -------- | --------------- | --------------- | ----------- | -------- | ----------------- | --------------- | ----- | --------------- |
| the top | 17:57:20 | 2.78, 0.9 %     | 7.56, 1.3 %     | 2.72        | 4.9      | 28.9, 32.2        | -6.8, 44.2      | 0.243 | 2.59            |
| 1.3     | 18:06:20 | 1.29, 1.9 %     | 5.01, 1.3 %     | 3.89        | 5.0      | 30.5, 32.9        | -2.8, 40.0      | 0.355 | 3.64            |
| the top | 18:21:21 | 2.91, 0.9 %     | 7.63, 1.1 %     | 2.62        | 5.0      | 32.7, 36.0        | -7.0, 47.3      | 0.263 | 2.50            |
| 1.3     | 18:36:21 | 1.29, 1.6 %     | 4.72, 1.8 %     | 3.66        | 5.0      | 34.9, 37.3        | -2.4, 43.5      | 0.381 | 3.41            |
| the top | 18:51:30 | 3.10, 1.9 %     | 7.56, 1.3 %     | 2.44        | 4.9      | 37.1, 40.4        | -6.7, 51.1      | 0.276 | 2.32            |

Outdoors, 1000 read 5.7 to 6.0 °C.

- **1.3 kW beats the top on both sides of every step.** Against the mean of
  its neighbors, 3.89 stands 46 % above and 3.66 45 % above, so the store's
  warming does not explain the difference. The first of the two has the
  unsettled first level for a neighbor; the third level, 2.62, is 31 %
  below the mean of the two at 1.3 kW, all three settled.
- **What the top adds is poor.** The third level gave 2.8 kW more heat than
  the mean of its neighbors for 1.6 kW more draw, a coefficient of 1.7. The
  heat stayed at 7.6 kW while the draw at the top rose from 2.78 to 3.10.
- **The temperatures say where it goes.** At the top the evaporating
  temperature lies 4 K lower, and the condensing temperature 11 to 12 K above the
  flow against 6 to 7 K at 1.3 kW.
- **`eta` rose with the flow again**, 0.355 to 0.381 at 1.3 kW and 0.263 to
  0.276 at the top, as in run 1.

**Beside run 1**, whose air was warmer, at 5.3 to 5.7 °C: it
gave 3.99 at 1.0 kW with the flow at 35.1 °C. The two levels at 1.3 kW have
the flow at 32.9 and 37.3 °C, and a line between them puts 3.78 at 35.1. So
1.0 kW reads about 6 % higher, across two runs, which is no test.

**After a step**, in 1-minute means, the heat came within 5 % of its level
in the third minute after a rise, 5.2, 6.3, 7.4 and 7.7 kW, and in the
fourth after a fall, 7.3, 6.3, 5.3 and 5.1 kW; the other rise and the other
fall took as long.

**The forecast** for heating on 10263 passed 0.75 kW with B38 at 29.4 to 29.5 °C and
0.85 at 35.2 to 35.3 °C, where the earlier watches had it pass them.

## What it settles

- With the draw set, the coefficient at 1.3 kW is about 45 % above that at
  the top, `IV002` at 80 %, at the air and the flow of this run.
- 4108 at -1.0 under a running compressor brings the draw to the top within
  a minute, and 1.38 brings it back to 1.3 kW as fast, without a stop.

## What it does not settle

- **Where between 1.0 and 1.6 kW the coefficient falls off.** 1.0 and 1.3
  kW have not been stepped in one run.
- **The top at `IV002` 100 %**, 120 rps.
- **Whether the direction of a step matters**: 1.3 was reached from above
  only, and the top from below and from the start.
- **Another air.** It stayed within 0.1 K here.

## Reproducing

    idm-web HOST --show 10326 10312 10333 13300 10403 10410 10417 6259 4768 > show.txt
    idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 \
      10326 10312 10333 13300 10403 10410 10417 6259 > webwatch.jsonl &
    idm-drive --control SOCKET HOST schedules/pv-cop-limits-top-1-3.toml > drive.jsonl

with `IDM_PIN` set for both `idm-web`, the store near 26 °C and two circuits
drawing from it. The schedule's last level runs to the compressor's stop:
SIGTERM to the drive ends it after 15 minutes, and SIGTERM to the web watch
after the drive's `end`. `tools/cop.py` over the two captures starts a window
within 2 minutes of three of the steps, in the heat's lag; the figures here
are over the spans the tables give.
