# In its Normal window a circuit switched off for 35 minutes

2026-11-28, on 20.24-2608, from graph 104. Inside circuit D's Normal
window, from 17:38:35 to 18:13:52, its pump M34 stood, and the graph's
means put both its room target and its set flow at 0 for that time: the
circuit switched off as a whole, then on again. Its flow B54 averaged
26.4 to 26.5 °C, about 7 K above its Normal set flow of 19.7 °C and
below its maximum, `HSD04` 35 °C. The heat pump was at rest. What
switched the circuit off is open.

## What was set

D on `HKD01` `N2_TIMETABLE`, with its Normal windows from 04:00 to 06:00
and 17:00 to 19:00, `HKD04` 15 °C, `HKD05` 10 °C, `HSD04` 35 °C, as the walk
of 2026-11-26 at 20:36 read them
(`captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`). That
evening D's mixer turned the wrong way, so its flow came from the heating
store
([2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns](2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns.md)).

## What was recorded

Graphs 1, 102, 104 and 105, six hours back, at 21:14
(`captures/navigator-10-webgraph-20.24-2608-2026-11-28-2114.json`): of
104 `HK D`, channels 12 `T25x_AIN_THCD_VL`, B54, 66
`T21x_PUMPHEATINGCIRCUIT_D`, M34, 102 `T25xDES_TEMP_HCD`, the set flow,
and 109 `T25xDES_ROOM_HCD`, the room target. A line channel's point there
is the mean over the interval it closes, about 50 minutes before 20:46;
M34's are its changes. The times are the controller's clock. The walk of
2026-12-03 at 22:08
(`captures/navigator-10-webapi-20.24-2608-2026-12-03-2208.json`) has the
same changes of M34 16 to 31 s later, its history laid out anew by the
restart of 21:27
([2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late](2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md)).

## The readings

M34: 1 at 17:00:00, 0 at 17:38:35, 1 at 18:13:52, 0 at 19:00:00. Each came
more than five minutes after the one before, so each is stamped at its
time
([2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)).

| Point    | Mean since | Room target | Set flow | B54   | B38 store |
| -------- | ---------- | ----------- | -------- | ----- | --------- |
| 16:57:01 | 16:05:58   | 10          | 0        | 21.22 | 28.83     |
| 17:47:56 | 16:57:01   | 11.92       | 14.78    | 26.45 | 27.70     |
| 18:38:51 | 17:47:56   | 7.40        | 9.67     | 26.54 | 24.95     |
| 19:29:43 | 18:38:51   | 12.08       | 8.17     | 27.09 | 20.83     |

The Normal set flow is 1384's 19.69 to 19.70 °C at 15 °C that evening, from
21:13 (`captures/navigator-10-watch-20.24-2608-2026-11-28-2113.jsonl`).
Taking both targets at 0 from the pump's stop to its start, at Eco's 10 °C
and 0 outside the Normal window, and at 15 °C and 19.7 °C elsewhere, gives
the four means as 10 and 0, 11.95 and 14.93, 7.36 and 9.67, 12.08 and
8.19: within 0.15 of what the graph read. Taking them at 15 °C and 19.7 °C
through the stop gives 14.71 and 18.55 for the point of 17:47:56, and
15.0 and 19.7 for that of 18:38:51, against 7.40 and 9.67.

The heat pump stood throughout: graph 1's 10001 `N2_HEATING` went to 0 at
16:02:13 and has no later point to 21:15. Graph 1's outdoor means were
0.1 to 0.5 °C.

## What it shows

- **A circuit can switch off as a whole inside its Normal window.** Its
  pump stood, and its room target and set flow read 0, for 35 minutes,
  while the heat pump stood.
- **Its maximum did not do it.** B54 stood about 7 K above the set flow,
  but 8.5 K below `HSD04`, the maximum that stops a circuit's pump
  ([2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum](2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum.md));
  the pump's stop there leaves the set flow standing.
- **It matches the "Aus" of 21:27:20** that evening: 1501 "Aus", 1384
  0.00 and M34 0, with 1396 Normal and B54 7.8 K above the set flow. That
  one came 19 s before the controller stopped answering, as it was
  switched off, and its cause is open as well
  ([2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns](2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns.md)).

## Open

- **What switches a circuit off** with its flow far above its set flow:
  a limit on the difference, or a time the mixer stood at an end. Graph
  104 after the mixer's wires were swapped shows whether D switches off
  again with its flow at its set flow; the walk of 2026-12-03 holds it
  from 2026-11-28 21:33 on, as means over 1.6 to 3.1 hours.
- **What 1501 reads** while it is off; no register was read then.

## Reproducing

    IDM_PIN=... cabal run idm-web -- HOST --enter-fachmann
    IDM_PIN=... tools/webprobe.py HOST > webapi.json
    IDM_PIN=... cabal run idm-web -- HOST --leave-fachmann

and graph 104, or the graph holding a circuit's pump, flow, set flow and
room target, read from it; or a watch through the circuit's Normal window,
with its flow above its set flow:

    idm-dump HOST --watch 10 1356 1384 1396 1501 > watch.jsonl
