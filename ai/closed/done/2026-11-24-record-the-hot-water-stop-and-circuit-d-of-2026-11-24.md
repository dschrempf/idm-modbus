# Record the hot water stop and circuit D of 2026-11-24

The walk of 2026-11-26 at 20:36, at Fachmann level
(`captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`), holds
eight days of every graph, back to 2026-11-19, 2026-11-24 among them. What
follows was read on 2026-11-24 near 21:10 with `graph`/`detail` of graphs
1, 102, 104, 105 and 107, 30 hours back, and printed; it is to be read
again from that capture before it is written.

The defrost finding is written:
`doc/verification/2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md`,
and M1's five minutes of 0 in a defrost are the graph's, not the
compressor's:
`doc/verification/2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md`.
What is left is below.

## The findings

- **The end of a hot water charge stops the compressor, a change into
  one does not**: heating went into hot water at 12:59:58 with the
  compressor running; the charge ended at 13:44:44 with a stop, and
  heating, requested from 13:44:44, started the compressor at 13:55:04,
  after 10 min 20 s, the minimum standstill (5419). M1's start there came
  more than five minutes after its last point, 13:44:44, so the graph
  stamps it at its time.
- **Circuit D's "demand" is a configuration**: the web's
  `system.heatingcircuit` `detail` carries `info.demand` 1 for A, C and
  D, with A and C at `activeMode` 0 "Aus"; it most likely mirrors `HSx06`
  `N2_HC_REQUEST`, "Heizkreis mit Anforderung", Ja on all three. 1501
  `Aktive Betriebsart Heizkreis D` "Heizen" stood with D's set flow at
  0.00 °C and its pump M34 off, so it is no request either.
- **D's Eco gives no set flow**: D, on `HKD01` `Zeitprogramm` with Normal
  from 04:00 to 06:00 (`HKD06`), `HKD04` 15 °C, `HKD05` 10 °C, `HKD10`
  0.3, `HKD08` 6 °C, `HSD05` 12 °C, `HSD04` 20 °C, read `T25xDES_ROOM_HCD`
  10 and `T25xDES_TEMP_HCD` 0 in Eco all day, at 0.8 °C average outdoors;
  in Normal 14.2 to 15 and 18.5 to 22. The curve would give about 13 °C
  at a room target of 10 °C; why Eco gives 0 is open.
- **Eco gives 0 only at `HKD05`'s minimum, 10 °C**: on 2026-11-28, with
  `HKD06` Normal from 04:00 to 06:00 and 17:00 to 19:00, graph 104
  (`captures/navigator-10-webgraph-20.24-2608-2026-11-28-2114.json`)
  has D in Eco at `T25xDES_ROOM_HCD` 10 with `T25xDES_TEMP_HCD` 0 and
  M34 off until 17:00, from 19:00 to 19:46 and from 20:25 to 20:55.
  `HKD05` was raised to 11 °C near 20:55, and M34 started at 20:55:17.
  In Eco at 11 °C, 1384 read 14.56 °C with 1501 "Heizen", at 22:36 and
  22:44 (read, not captured). At 10.5 °C it read 13.91 °C, at 0.57 °C
  on 1002
  (`captures/navigator-10-watch-20.24-2608-2026-11-28-2246.jsonl`). The
  step of 0.65 K per 0.5 K is the curve's, which puts 10 °C near 13.3 °C,
  above `HSD05`'s 12 °C. The cutoff is therefore at 10 °C or between 10
  and 10.5 °C. That the minimum of the range acts as "off" is the likely
  reading, not tested. At 10.5 or 11 °C the pump runs through Eco while
  1002 is below `HKD08`. From 19:46 to 20:25 the graph's room target
  averages imply 15 °C, Normal, though the schedule had Eco then: most
  likely set by hand.
- **D switched off as a whole in Normal**: from 17:38:35 to 18:13:52, inside
  the schedule's Normal, M34 stood, and `T25xDES_ROOM_HCD` and
  `T25xDES_TEMP_HCD` averaged 7.4 and 9.67 over 17:48 to 18:39, so both
  targets read 0 for about 25 minutes. B54 averaged 26.5 °C, about
  7 K above the set flow. This matches 1501 "Aus" at 21:27:20 in
  `2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns`.
  What switches a circuit off with its flow far above its set flow is
  open. Graph 104 from 2026-11-28 at 22:00 shows whether D stops again
  with its flow at its set flow.
- **D's morning run is no evidence, and is not to be written**: B54
  averaged 25.8 to 27.4 °C from 04:57 to 06:39 against a set flow of 21.6
  to 22 °C, but D's water did not flow that morning, held outside the
  controller, so B54 read standing water. `HSD04`'s value that morning is
  not recorded. The graph's points are about 50 minutes apart besides,
  each an average over its interval. The figures say nothing about the
  mixer or `HSD04`, and do not contradict the evening's measurement
  `2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum`.

## What to write

A measurement in `doc/verification/` for the stop after hot water, and
what it changes in `doc/heat-pump.md` ("A start and a stop"); the circuit
D findings into `doc/web-backend.md` for `demand`, and into
`doc/heat-pump.md` for Eco, each cited from a measurement.

## Outcome

Closed 2026-12-05. Four measurements, each figure read again from the
captures, and what each changes in `doc/heat-pump.md` and
`doc/web-backend.md` (b9a4ffe to 4ea98a0):

- `2026-11-26-the-end-of-a-hot-water-charge-stops-the-compressor`: six
  charges in the eight days of the walk of 2026-11-26 behave alike; the
  times of 2026-11-24 hold.
- `2026-11-27-a-circuits-demand-is-no-request`: `demand` 1 for A, C and D
  in all 22 walks with circuit pages; that it mirrors `HSx06` stays
  likely.
- `2026-11-28-at-its-minimum-of-10-c-a-circuits-eco-gives-no-set-flow`.
- `2026-11-28-in-its-normal-window-a-circuit-switched-off-for-35-minutes`.

Not written, as the captures do not bear them out:

- M34's start at 20:55:17 on 2026-11-28 on Eco at 11 °C: graph 104 has D
  at Normal 15 in that last minute, so the start was Normal's.
- 14.56 °C at 11 °C, and the step of 0.65 K per 0.5 K: read, not
  captured. The curve comes from two captured points instead (19.69 at
  15 °C, 13.91 at 10.5 °C), and puts 10 °C near 13.3 °C all the same.
- The Normal ranges and the 0.8 °C outdoors of 2026-11-24: the walk's
  1.6-hour means cannot check them.
- The pump running through Eco at 11 °C: confirmed for 10.5 °C only, from
  the walk of 2026-12-03.

Left as leads: the walk of 2026-12-03 has D on 2026-11-29 at a room target
mean of exactly 10.1 °C for six hours, set flow near 13.1 °C and the pump
running, which would put the cutoff between 10 and 10.1 °C, and M34
stopping about nine minutes every two hours; no capture reads `HKD05` that
day. A charge from rest on 2026-11-21 started M1 2:20 after the charge
began, against the 50 s documented for a heating start.

The house's part is in the house archive's note on the installation, "HK D".
