# In ordinary heating the coefficient peaks near 0.8 kW, at 4.4 to 4.5, and B125 reads about 0.16 K over B124 with no heat between them

2026-12-21 to 2026-12-23. Run 0 of the todo
`the-cop-against-the-draw-in-pv-runs-at-stepped-levels` in `ai/`: a passive
watch of ordinary operation, nothing written, for the coefficient of
performance below 1.0 kW and for the offset between the heat sink's two
sensors, both of which
[2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md)
left open.

With the air entering the evaporator at 4.0 to 7.6 °C and the heat sink's
flow at 29 to 32 °C, the coefficient was highest at 0.81 to 0.86 kW, 4.40
to 4.48, and within 3 % of that from 0.71 to 0.98 kW in the median. It was
4.11 at the floor, 0.65 to 0.68 kW, and 3.49 at 1.8 to 1.9 kW. With the
compressor at rest and the charge pump running, B125 settled 0.13 to 0.17 K
above B124. Taken off the spread, that lowers the coefficient by 10 % at
the floor and by 6 % at 1.8 kW, and leaves the peak where it is.

The controller chose every draw, as in the captures before.

## What was recorded

`idm-dump --watch 10` read 74, 88, 4108, 4122, 4126, 1068, 1070, 1072,
1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004, 1098 and the alarm
codes 1950 to 1958, and `idm-web --watch 10 --reason 4768` the system
overview and 4768 `N2_SENSORS`, at customer level. The captures are
`captures/navigator-10-watch-20.24-2614-….jsonl` and
`captures/navigator-10-webwatch-20.24-2614-….jsonl`:

| Modbus            | Read                            | Web                                  |
| ----------------- | ------------------------------- | ------------------------------------ |
| `2026-12-21-0742` | 2026-12-21 07:42:46 to 12:19:40 | `2026-12-21-0742`, `2026-12-21-0802` |
| `2026-12-21-1259` | 2026-12-21 12:59:21 to 16:51:34 | `2026-12-21-1259`                    |
| `2026-12-22-0733` | 2026-12-22 07:33:19 to 16:54:52 | `2026-12-22-0733`                    |
| `2026-12-23-1045` | 2026-12-23 10:45:00 to 11:49:42 | `2026-12-23-1045`                    |
| `2026-12-23-1158` | 2026-12-23 11:58:04 to 15:55:00 | `2026-12-23-1158`                    |

No Modbus read failed, and none of the captures has a gap of a minute. 74
read -0.5 and 4108 -1.0 throughout, so no PV run and no limit is in them.
1000 read 5.7 to 8.7 °C. Three defrosts ended, at 08:34 on 2026-12-21 and
at 09:15 and 12:38 on 2026-12-22. Software 20.24-2614.

## The coefficient against the draw

`tools/cop.py` found 61 windows of 10 minutes, 54 of them in heating, by
the rule of the document above, which also defines `eta`. The last two
columns take 0.16 K off each window's spread, as the next section has it:

| Draw (kW) | Windows | Days                | Coefficient, median (range) | `eta`, median (range) | Air (°C) | Flow (°C) | Coefficient less 0.16 K | `eta` less 0.16 K |
| --------- | ------- | ------------------- | --------------------------- | --------------------- | -------- | --------- | ----------------------- | ----------------- |
| 0.65–0.68 | 9       | 12-23               | 4.11 (3.96–4.17)            | 0.309 (0.290–0.323)   | 5.4–7.4  | 29.2–29.9 | 3.72                    | 0.281             |
| 0.71–0.79 | 10      | 12-21, 12-22, 12-23 | 4.39 (4.17–4.45)            | 0.332 (0.315–0.354)   | 5.7–7.6  | 29.5–30.5 | 4.03                    | 0.306             |
| 0.81–0.86 | 8       | 12-21, 12-22        | 4.45 (4.40–4.48)            | 0.347 (0.340–0.354)   | 5.8–7.1  | 29.6–30.6 | 4.11                    | 0.321             |
| 0.94–0.98 | 4       | 12-21, 12-23        | 4.35 (4.32–4.43)            | 0.339 (0.337–0.352)   | 6.5–7.1  | 30.3–30.9 | 4.04                    | 0.315             |
| 1.07–1.19 | 5       | 12-21, 12-22        | 4.24 (4.12–4.33)            | 0.342 (0.332–0.356)   | 5.2–6.7  | 29.3–31.5 | 3.98                    | 0.320             |
| 1.24–1.29 | 6       | 12-21, 12-22        | 4.13 (4.03–4.18)            | 0.333 (0.330–0.350)   | 4.5–6.3  | 29.8–31.4 | 3.87                    | 0.313             |
| 1.35–1.40 | 4       | 12-22               | 3.96 (3.93–4.01)            | 0.339 (0.336–0.344)   | 4.5–4.8  | 30.1–31.2 | 3.71                    | 0.318             |
| 1.64–1.68 | 2       | 12-21, 12-22        | 3.61 (3.51–3.71)            | 0.306 (0.300–0.312)   | 4.1–5.8  | 29.6–31.8 | 3.39                    | 0.288             |
| 1.77–1.91 | 6       | 12-22               | 3.49 (3.43–3.56)            | 0.304 (0.303–0.316)   | 4.0–4.2  | 29.9–31.6 | 3.29                    | 0.287             |

- **The air does not make the peak.** The higher draws came with the
  colder air, which alone lowers their coefficient. Among the windows with
  the air at 5.2 to 5.9 °C, the flow at 29.2 to 31.8 °C, the order stays:
  4.08 to 4.10 at 0.65 to 0.67 kW, 4.40 to 4.43 at 0.81 to 0.82, 4.31 at
  1.07, 4.12 to 4.24 at 1.17 to 1.29 and 3.51 at 1.64.
- **`eta` is flatter than the coefficient**, 0.33 to 0.35 in the median
  from 0.71 to 1.40 kW, and lower on either side.
- **The floor is one day's.** All nine windows are of 2026-12-23. At
  0.94 to 0.97 kW that morning the coefficient was 4.32 to 4.36, the flow
  within 1.4 K of the floor's, so the fall towards the floor holds within
  the day.
- **Against the captures before**, at a flow of 31 to 40 °C: `eta` is lower
  here at the same draw, 0.309 against 0.340 at the floor and 0.33 to 0.34
  against 0.39 near 1.3 kW. It rose with the flow in the runs with the draw
  set too
  ([2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0](2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md)),
  so it does not compare days of another flow.

Hot water, the flow at 44 to 51 °C, gave 2.28 to 2.47 at 2.07 to 2.37 kW,
`eta` 0.28 to 0.32.

## The offset between B124 and B125

After each of the three hot water charges the compressor rested about 10
minutes and the charge pump ran for the last 8 of them, 1074 at 100 and
1072 at 33 l/min, on the heating side. The spread, 1070 less 1068, fell from
4.7 K as the charge's heat left, and then stayed. Over the last 3 minutes
before the compressor started, 18 reads each:

| Day        | Span           | Spread, mean (range) (K) | B125 (°C) | B33, B34 (°C)        |
| ---------- | -------------- | ------------------------ | --------- | -------------------- |
| 2026-12-21 | 14:10 to 14:13 | 0.17 (0.10–0.26)         | 28.7–29.2 | 28.6–29.1, 28.7–29.2 |
| 2026-12-22 | 13:53 to 13:56 | 0.17 (0.11–0.24)         | 27.9–28.3 | 27.7–28.2, 28.0–28.3 |
| 2026-12-23 | 13:49 to 13:52 | 0.13 (0.03–0.21)         | 29.0–29.4 | 28.6–29.1, 29.2–29.4 |

At 33 l/min, 0.16 K would be a heat of about 0.37 kW. The intermediate
circuit, the only source left, was not cooling: over the spans B33 and B34
held or rose, and neither stood more than 0.2 K above B125. So the spread is
most likely the sensors' offset, not heat. 4126 read 0 all the while, with
the flow and the spread above 0, so it does not show the offset itself.

The spread in operation is small enough for it to matter: 1.7 K in the
median at the floor, 2.1 K at 0.81 to 0.86 kW and 2.8 K at 1.8 to 1.9 kW. An
offset of 0.16 K is 10 %, 8 % and 6 % of these.

The pauses after the defrosts are too short to tell: the pump ran for 3 to
4 minutes, and the spread was still rising from below 0 when the
compressor started.

## What it does not settle

- **Whether the draw is the cause.** The controller chose it, with the
  store's temperature and the run's history. The runs with the draw set
  have compared 1.0 and 2.0 kW only.
- **The offset at another temperature or flow rate.** It was read at 28 to
  29 °C and 33 l/min only. That the table takes the same 0.16 K off every
  window assumes it constant.
- **Colder air.** No heating window had the air below 4.0 °C, and none
  below 1.0 kW had it below 5.4 °C.
- **The machine's coefficient**, with the fan, the pumps and the controller,
  which 4122 leaves out.

## Reproducing

    idm-dump HOST --watch 10 74 88 4108 4122 4126 1068 1070 1072 1074 1000 1008 \
      1066 1090 1091 1100 1756 1004 1098 > watch.jsonl &
    idm-web HOST --watch 10 --reason 4768 > webwatch.jsonl &

with `IDM_PIN` set for `idm-web`, both ended with SIGTERM. `tools/cop.py`
over the captures of the table prints the windows. The offset is 1070 less
1068 over the spans given.
