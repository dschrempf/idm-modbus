# Circuit D's mixer turned the wrong way until its wires were swapped

2026-11-28, evening, on 20.24-2608, at -0.2 to -0.1 °C outdoors. After a
mechanical repair of circuit D's mixer, the controller drove M44 "Zu" for
the 13 minutes it was watched, with D's flow B54 at 27.4 to 27.6 °C
against a set flow of 19.7 °C, and the mixer stood fully open. Swapping
the mixer's two control wires at its actuator reversed it: "Zu" then
closed the mixer, B54 fell to the set flow nine minutes after the first
read after the restart, and the mixer opened again once B54 was below it.
The controller offers no setting that reverses a mixer.

## What was set

| Setting                                    | Value                                        |
| ------------------------------------------ | -------------------------------------------- |
| `HKD01` `N2_HC_D_MODE`, 1396               | 2, Normal, set by the household before 21:13 |
| `HKD04` room target Normal                 | 15 °C                                        |
| `HKD10` `N2_HC_HEATING_SLOPE`              | 0.3                                          |
| `HSD01` `N2_HEATING_CIRCUIT_SYSTEM`        | 2, `N2_HS_REGULATED`                         |
| `HSD04` `N2_HC_MAX_FLOW_TEMP`, 8310        | 35 °C                                        |
| `HSD07` `N2_HC_MIXER_RUNTIME`              | 150 s                                        |
| `HSD15`, `HSD16`, `HSD17` mixer I, P, `Ts` | 60 s, 100, 10 s                              |

1396 and 8310 were read during the watch; the rest is as the walk of
2026-11-26 at 20:36 read it
(`captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`), not
read again. That walk,
at Fachmann level, lists no other setting for a circuit's mixer: `HSx07`,
`HSx15`, `HSx16` and `HSx17` for A, C and D, and `CF089`
`N2_MIXERVALVE_HEATSINK`, whether the heat sink has a mixer. Nothing in it
reverses one. 812199 §6.8 wires a mixer with three conductors, brown
"Mischer auf" and black "Mischer zu".

The mixer had been repaired that day, mechanically, by the household:
before, its valve was stuck open and could not be moved at all. Its
wiring was not touched in the repair, so it was reversed before it too.
Its actuator has a terminal strip 1, 2, 3, A, B. Blue was on 1, brown on
2 and black on 3. Between 21:27 and 21:33 the heat pump was switched off,
brown and black were swapped, 2 black and 3 brown, and it was switched
on again. Nothing was written to a register.

## What was recorded

    idm-dump HOST --watch 10 1000 1002 1008 1356 1384 1396 1501 1090 1091
    idm-web HOST --watch 10 --reason --fachmann 4768 4789 8310

`captures/navigator-10-watch-20.24-2608-2026-11-28-2113.jsonl` and
`captures/navigator-10-webwatch-20.24-2608-2026-11-28-2113.jsonl`, both from
21:13 to 21:43, stopped with SIGTERM. 4768 gives B54 and B38, 4789 M34 and
M44, and the `system` overview D's set and actual flow. Both lost every read
from 21:27:39 to 21:33:09, while the heat pump was switched off, and one
round at 21:41:29. The web watch held the Fachmann level, entered it again
at 21:33:22 after the restart, and left it at 21:43:48. The times are the
host's.

Graphs 1, 102, 104 and 105, six hours back, at 21:14
(`captures/navigator-10-webgraph-20.24-2608-2026-11-28-2114.json`). A line
channel's point there is an average over about 50 minutes before 21:20, and
five minutes after; its timestamps are the controller's local time
([web-backend.md](../web-backend.md)).

What the mixer did is the household's account, from its scale and from
watching it: fully open before the swap, closing after the restart, and opening slowly at about 21:43.

## The readings

Before the swap, every 10 s from 21:13:53 to 21:27:20:

- M44 read "Zu" and M34 1 in every read, 1384 read 19.69 to 19.70 °C, B54
  27.4 to 27.6 °C, and B38 fell from 19.1 to 18.6 °C. The heat pump was at
  rest, 1090 `Standby`, and had been since about 16:02 by graph 105.
- At 21:27:20 1501 read "Aus", 1384 0.00 and M34 0, with 1396 still Normal,
  19 s before the controller stopped answering.

The graph's averages that evening, D's pump running from 17:00 to 17:38,
18:13 to 19:00, 19:46 to 20:25 and from 20:55:

| Time  | B54 flow | B38 buffer |
| ----- | -------- | ---------- |
| 15:15 | 21.4     | 32.8       |
| 17:47 | 26.5     | 27.7       |
| 18:38 | 26.5     | 25.0       |
| 19:29 | 27.1     | 20.8       |
| 20:46 | 25.0     | 19.6       |

After the swap:

| Time     | 1384 set flow | B54 flow | B38 buffer | M34 | M44   |
| -------- | ------------- | -------- | ---------- | --- | ----- |
| 21:33:08 | 19.71         | 26.8     | 18.5       | 1   | "Zu"  |
| 21:34:19 | 19.70         | 27.1     | 18.5       | 1   | "Zu"  |
| 21:35:19 | 19.70         | 27.0     | 18.5       | 1   | "Zu"  |
| 21:36:10 | 19.70         | 26.1     | 18.5       | 1   | "Aus" |
| 21:38:09 | 19.70         | 22.8     | 18.5       | 1   | "Aus" |
| 21:40:09 | 19.70         | 20.7     | 18.5       | 1   | "Aus" |
| 21:42:09 | 19.71         | 19.7     | 18.5       | 1   | "Aus" |
| 21:43:39 | 19.70         | 19.3     | 18.5       | 1   | "Aus" |

B54 fell by 0.2 to 0.3 K every 10 s from 21:35:20 to 21:39, and by 0.1 K
after. M44 read "Aus" in every read from 21:36:10 to 21:43:39.

## What it shows

- **The controller drives a mixer by the flow against the set flow.**
  With B54 7.8 K above 1384 it held M44 at "Zu" without a break.
- **Before the swap "Zu" opened the mixer.** It stood fully open after
  13 minutes of "Zu", far past `HSD07`'s 150 s for a full stroke, and B54
  stayed 8 to 9 K above the buffer's sensor. A closed mixer only
  recirculates D's return, which gains no heat, so the flow came from the
  buffer above its sensor, which read 32.8 °C at 15:15 and cooled from
  below as D drew on it.
- **After the swap "Zu" closed it.** B54 began to fall about two minutes
  after the first "Zu" read, as the water standing in the line reached the
  sensor, and reached the set flow at 21:42:09.
- **The controller cannot correct a mixer turning the wrong way.** No
  setting reverses it, and the PI loop only drives it further to the end
  it should leave: open while too warm, closed while too cold. D's flow
  was then bounded only by the buffer and by `HSD04`, which stops the pump
  ([2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum](2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum.md)).
- **On 2026-11-24 the stuck valve, not the wiring, let the buffer
  through.** B54 rose from 21.9 to 28.2 °C, above B38, with M44 at "Zu";
  the valve was stuck open then, so the reading says nothing about which
  way the wiring turned it.

## Open

- **Why M44 went to "Aus" at 21:36:10** with B54 still 6.4 K above the set
  flow. That it stops after a full stroke counted since the restart is the
  likely reading; when the controller started is not recorded, so "Zu" ran
  at least 182 s.
- **Whether the opening at 21:43 was pulses.** M44 read "Aus" in every
  10 s read while the household saw the mixer open; pulses shorter than
  the read interval are the likely reading, not checked.
- **Why 1501 read "Aus" at 21:27:20**, with 1396 Normal, before the
  controller was switched off.
- The display hung from about 21:41 until 21:47; both channels answered
  throughout but for the round at 21:41:29. Whether it is tied to the
  restart or to the watches is open.

## Reproducing

    cabal run idm-dump -- HOST --watch 10 1000 1002 1008 1356 1384 1396 1501 1090 1091 > watch.jsonl
    IDM_PIN=... cabal run idm-web -- HOST --watch 10 --reason --fachmann 4768 4789 8310 > webwatch.jsonl

with a circuit's pump running and its flow above its set flow: M44, or
the circuit's mixer, reads "Zu", and the flow falls within minutes where
the mixer turns the right way.
