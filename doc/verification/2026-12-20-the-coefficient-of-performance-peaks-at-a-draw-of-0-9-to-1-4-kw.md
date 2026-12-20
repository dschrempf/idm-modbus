# The coefficient of performance peaks at a draw of 0.9 to 1.4 kW

2026-12-20. A reading of the captures, not a run of its own: every
stretch from 2026-10-01 to 2026-12-15 in which the compressor ran steadily
while a capture read its draw, 4122, and its heat, 4126 or the web
overview's. In heating, with the air entering the evaporator at 1.9 to
5.4 °C and the heat sink's flow at 31 to 40 °C, the coefficient of
performance, heat over draw, was highest, 3.95 to 4.33, at a draw of 0.83
to 1.38 kW, and lower on either side: 3.6 at the floor's 0.67 kW, 3.3 at
2.6 kW and 2.9 at 3.5 kW. As a share of the Carnot coefficient between
the air and the flow, which takes the two temperatures out, it was 0.38
to 0.40 from 0.85 to 1.4 kW, 0.34 at the floor, 0.32 at 2.6 kW and 0.29
at 3.5 kW.

The controller chose every one of these draws, so the peak's place is
provisional: a cause that moved with the draw is not ruled out. The
draw is the compressor's alone. For 12 to 16 minutes after a start, or a
restart after a defrost, the coefficient reads 7 to 17 % low with the
draw already steady. After a change of the draw it is off too, for 5 to
10 minutes: low after a rise and high after a fall, as the heat lags the
draw. The todo
`the-cop-against-the-draw-in-pv-runs-at-stepped-clamped-surplus` in `ai/`
sets the draw rather than reading it.

## What was read

- **The draw**: 4122 in every `watch` and `drive` capture that read it,
  the inverter's motor power, without the fan, the pumps and the
  controller ([registers.md](../registers.md#4122)).
- **The heat**: 4126 where a watch read it, the heat sink's flow rate
  times its spread ([registers.md](../registers.md#4126-and-1790)). Where
  none did, the heat came from the `system` `overview` of a `webwatch` with
  `--reason`: its heat pump's `performance` `production` `power`, which
  read 4126 to 0.07 kW in the median and to 0.3 kW at 90 % of 351 reads
  beside a Modbus watch on 2026-12-10, the two up to 15 s apart
  (`captures/navigator-10-watch-20.24-2608-2026-12-10-1736.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-12-10-1736.jsonl`). Its
  `performance` `number` is the coefficient: it was that heat over 4122
  to 0.05 in the median and to 0.13 at 80 % of 353 reads, the same
  quantity, not a second measurement.
- **The temperatures**: from the same overview, `source` `in`, the air
  entering the evaporator, and `temperatures` `flow` and `return`, the heat
  sink's. `flow` read 1070, B125, to 0.04 K at 80 % of 362 reads on
  2026-12-10, in the same captures. On 2026-12-14, in the 274 rounds that read the overview and
  then 4768 `N2_SENSORS`, `in` read B37 `Ansauglufttemperatur` to 0.15 K
  in every one, and `flow` and `return` B125 and B124 in 271
  (`captures/navigator-10-webwatch-20.24-2608-2026-12-14-1731.jsonl`).
  The outdoor air is 1000, or graph channel 1 where no watch read 1000.
- **The mode** from 1090, else the overview's `operationMode`; a defrost
  is 8 in either.

A window is 10 minutes of one mode, heating or hot water, with the draw
within 7 % of its mean, the heat above 0.2 kW at every read, and no
defrost, starting at least 20 minutes after the compressor started and 20
after a defrost ended; windows do not overlap. 66 windows passed, 51 of
them in heating with the air and the flow known. The Carnot coefficient
is T_flow / (T_flow − T_air), in kelvin, and its share `eta` is the
coefficient over it. Every heating window with the air known is on
20.24-2608. The windows take in the captures of 2026-10-01,
2026-10-16, 2026-11-09, 2026-11-11, 2026-12-11, 2026-12-12 and
2026-12-15; the others had no stretch that passed.

## The coefficient against the draw

Heating, every window with the air and the flow known:

| Draw (kW) | Windows | Days                | Coefficient, median (range) | `eta`, median (range) | Air (°C) | Flow (°C) |
| --------- | ------- | ------------------- | --------------------------- | --------------------- | -------- | --------- |
| 0.67–0.70 | 5       | 11-11, 12-11, 12-12 | 3.61 (3.55–3.63)            | 0.340 (0.337–0.367)   | 2.7–5.0  | 31.8–36.5 |
| 0.75–0.78 | 10      | 12-11, 12-12        | 3.01 (2.91–3.92)            | 0.344 (0.340–0.363)   | 2.4–3.5  | 31.1–40.4 |
| 0.83–0.86 | 8       | 12-12               | 4.11 (3.95–4.23)            | 0.384 (0.367–0.391)   | 3.8–4.7  | 32.1–33.3 |
| 0.91–0.97 | 8       | 12-11, 12-12        | 4.27 (4.18–4.33)            | 0.391 (0.386–0.403)   | 3.4–4.7  | 31.4–32.6 |
| 1.30–1.38 | 2       | 12-11               | 4.11 (3.95–4.27)            | 0.393 (0.388–0.398)   | 3.6–5.0  | 32.8–34.6 |
| 1.50–1.74 | 9       | 12-11               | 3.82 (3.79–4.01)            | 0.377 (0.374–0.388)   | 3.5–3.9  | 33.1–34.6 |
| 1.80–1.98 | 2       | 12-12               | 3.63 (3.56–3.71)            | 0.372 (0.366–0.378)   | 3.0–3.4  | 34.6–34.8 |
| 2.55–2.58 | 4       | 12-11               | 3.29 (3.27–3.35)            | 0.319 (0.318–0.319)   | 4.2–4.7  | 33.5–34.8 |
| 3.47–3.52 | 3       | 11-09, 11-11        | 2.86 (2.75–3.06)            | 0.293 (0.273–0.301)   | 1.9–5.4  | 32.7–34.6 |

`eta` takes out what the coefficient owes to the temperatures. The ten
windows at 0.75 to 0.78 kW show it: on 2026-12-12 from 19:07 to 20:17 the
coefficient fell from 3.07 to 2.91 at a constant draw while the flow rose
from 37.2 to 40.4 °C, and `eta` stayed at 0.341 to 0.347. Their low
coefficient is the warmer flow's; their `eta` is the floor's. Within a
day the trend holds too: on 2026-12-12 from 09:34 to 12:24 the draw fell
from 1.98 to 0.94 kW and the coefficient rose from 3.56 to 4.32, the air
within 2 K and the flow within 3 K.

Hot water, with the flow at 41 to 54 °C, gave 2.3 to 2.9 at 1.9 to 2.4
kW, `eta` 0.33 to 0.37; its flow rises 10 K in a charge, too fast for
the draw to be read apart from it. The coefficient of 4.1 at the floor
on 2026-11-05 ([2026-11-05-floor](2026-11-05-floor.md)) is outside the
table: it was read at 8.3 °C outdoors against the circuit's flow, not the
heat sink's.

## After a start, a defrost, a change

The heat is read at the heat sink, behind the intermediate circuit and
the separation heat exchanger, which take up heat before they pass it
on. In 2-minute bins after a start:

- **2026-10-16 08:11**, a heating start: the draw at 2.63 to 2.74 kW from
  10 minutes on; the coefficient 3.49 at 8 to 10 minutes, 3.67 at 10 to 12
  and 3.68 to 3.80 from 12 on.
- **2026-12-10 17:39**, a heating start: the draw at 2.51 to 2.59 kW from 6
  to 16 minutes; the coefficient 3.01 at 6 to 8 minutes, 3.16 at 10 to 12 and
  3.26 at 14 to 16, while the flow rose about 3 K, which on its own would
  lower it.
- **2026-11-09 15:53**, the restart 3 min 21 s after a defrost ended: the
  draw at 3.42 to 3.53 kW from 8 minutes on; the coefficient 2.85 at 8 to
  10 minutes, 2.96 at 12 to 14 and 3.03 to 3.07 from 16 on.
- **2026-12-11 10:19**, the restart 3 min 31 s after a defrost ended: the
  draw at 1.16 to 1.32 kW from 2 minutes on; the coefficient 3.55 to 4.01
  to 14 minutes, 4.27 to 4.40 from 14 on.

So the coefficient settles 12 to 16 minutes after a start, 7 to 17 %
low before, whether or not a defrost came before it; the windows start
20 minutes after either. Whether a defrost also lowers the coefficient
before it, as the evaporator ices, these windows do not show: the four
at 2.55 to 2.58 kW on 2026-12-11 until 09:32, 38 minutes before a
defrost began, held `eta` at 0.318 to 0.319.

After a change of the draw the heat follows it by minutes. On 2026-11-11
at 21:31 the draw fell from 1.25 to 0.69 kW: the coefficient read 4.69
over the two minutes of the fall, then 3.92, 3.78 and 3.73, and 3.50 to
3.84 in the 8 minutes after. The two windows the draw reached by a change of more than 10
% within the 10 minutes before lean the same way: 2026-12-12 18:57, after
a fall, `eta` 0.363 against 0.341 to 0.347 in the hour after, and 13:04, a
hot water charge after a rise, 0.345 against 0.364 to 0.365.

A slow change leaves no trace: on 2026-12-11 the draw rose from 1.50 to
1.74 kW from 10:59 to 11:39 and fell back to 1.38 by 12:47, about 0.006
kW a minute, and the windows near 1.55 and 1.6 kW gave `eta` 0.380 to
0.388 on the way up and 0.383 to 0.388 on the way down.

## What it does not settle

- **Whether the draw is the cause.** The controller set a low draw when
  the heat sink neared its target and a high one when it was far below
  it, so the draw went with the time of day, the store's temperature and
  the run's history. `eta` takes out the air and the flow, not the rest.
- **The floor's coefficient.** At 0.67 kW the heat sink's spread is about
  1.5 K, so an offset of 0.1 K between B124 and B125 is 7 % of the heat. No
  capture has the charge pump running with the compressor at rest, which
  would show the offset.
- **The machine's coefficient.** 4122 leaves out the fan, the pumps and the
  controller. A fixed draw of theirs weighs more at a low draw: 0.1 kW
  would lower the coefficient at 0.67 kW by 13 % and at 2.6 kW by 4 %, and
  move the peak up. Whether the fan's speed follows the compressor's is
  not measured.
- **Other temperatures.** Every heating window had the air at 1.9 to 5.4
  °C and the flow at 31 to 40 °C. A larger lift may move the peak.
- **Below 0.67 kW and between 2.0 and 2.5 kW** no window passed, and only
  two between 1.0 and 1.45.
- **Whether the direction of a change matters once the heat has caught
  up.** The windows after a step are two, and the slow change above shows
  none.

## Reproducing

    tools/cop.py captures/navigator-10-watch-*.jsonl captures/navigator-10-drive-*.jsonl \
      captures/navigator-10-webwatch-*.jsonl captures/navigator-10-webgraph-*.json \
      captures/navigator-10-webapi-*.json

prints the windows, and `--settling` with the same captures the 2-minute
bins after each start and each defrost's end.
