# A circuit's `demand` is no request, and neither is its "Heizen"

2026-11-27, on 20.24-1574 and 20.24-2608, from every walk that read the
circuits' pages, 22 from 2026-09-20 to 2026-11-27. The web's circuit page,
`system.heatingcircuit` `detail`, read `info.demand` 1 for each of A, C and
D in every one of them: with the circuit switched off, at `activeMode` 0,
with its pump off and on, with the heat pump at rest and in a run on
another circuit's request. It is most likely the setting `HSx06`
`N2_HC_REQUEST`, "Heizkreis mit Anforderung", `N2_YES` for all three. A
circuit's active mode, 1501 for D or the page's `activeMode`, read
"Heizen" all night with D's set flow at 0.0 °C and its pump off: it is no
request either.

## What was recorded

- The walks `captures/navigator-10-webapi-*.json` from 2026-09-20 21:38
  to 2026-11-27 06:14 that hold the three circuits' pages, at Kunde or
  Fachmann level. Of each, the `system` overview's `heatpump`, for
  `operationMode` and the request reason `info`, and the `info` of the
  pages of A, C and D: `demand`, `activeMode`, `mode`, `pumpActive`.
- The walk at Fachmann level of 2026-11-26 at 20:36
  (`captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`), for
  the circuits' settings `HSx06`.
- Through the night of 2026-11-26, a Modbus watch of 1501 and a web watch
  of the `system` overview every 60 s, 21:10 to 06:13
  (`captures/navigator-10-watch-20.24-2608-2026-11-26-2110.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-11-26-2110.jsonl`); the
  overview gives each circuit's `activeMode`, set flow and `pumpActive`.
  The night is
  [2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request](2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request.md).

Nothing was set for this; `HSx06` was not changed.

## The readings

Across the 22 walks:

| What the walk found                                                | Walks | `demand` of A, C, D |
| ------------------------------------------------------------------ | ----- | ------------------- |
| D switched off, `HKD01` `N2_OFF`, `activeMode` 0                   | 20    | 1, 1, 1             |
| A at `activeMode` 0                                                | 17    | 1, 1, 1             |
| A's and C's pumps on                                               | 4     | 1, 1, 1             |
| the heat pump in a run, `info` 513 `RD_REQ_HK_C` or 33 `RD_REQ_PV` | 4     | 1, 1, 1             |
| the heat pump at rest, no `info`                                   | 18    | 1, 1, 1             |

No page read a `demand` other than 1. The walk of 2026-11-26 read
`HSA06`, `HSC06` and `HSD06` `N2_HC_REQUEST` as 1, `N2_YES`, the parameter
the display names "Heizkreis mit Anforderung", Ja for all three on
2026-09-20 ([2026-09-20-display.tsv](2026-09-20-display.tsv)).

Circuit D through the night of 2026-11-26, on `HKD01` `N2_TIMETABLE`, with
its Normal window from 04:00 to 06:00 by the controller's clock, about
30 s ahead of the host's:

| Host time         | 1501       | `activeMode` | D's set flow | Pump |
| ----------------- | ---------- | ------------ | ------------ | ---- |
| 21:10:53–03:58:50 | 1 "Heizen" | 1            | 0.0          | off  |
| 03:59:50–05:58:50 | 1 "Heizen" | 1            | 19.6         | on   |
| 05:59:50–06:13:50 | 1 "Heizen" | 1            | 0.0          | off  |

1501 read 1 in all 544 reads. The pump stood from 05:41:50 to 05:49:50,
in a defrost. Both of the night's requests were C's, 513; D added none.

## What it shows

- **`demand` is no request.** It read 1 for a circuit switched off, at
  `activeMode` 0 and with its pump off, and for the circuit that
  requested and the ones that did not alike. That it mirrors `HSx06`,
  whether the circuit may request at all, is the likely reading, not
  tested: no `HSx06` was set to `N2_NO`. It agrees with what the first
  walk found, `demand` 1 for A while 1091 read 0
  ([2026-09-20-webapi](2026-09-20-webapi.md)).
- **"Heizen" is no request either.** 1501 and `activeMode` read "Heizen"
  for seven hours with D's set flow at 0.0 °C and its pump off, in its
  Eco hours. They say the circuit heats in its program, not that it asks
  for heat; the request reason does.

## Open

- **Whether `demand` follows `HSx06`**: a walk with one circuit's `HSx06`
  at `N2_NO` would show it.

## Reproducing

    IDM_PIN=... tools/webprobe.py HOST > webapi.json

at any level, and the `info` of the `system.heatingcircuit` pages read
from it; at Fachmann level the walk reads `HSx06` too.
