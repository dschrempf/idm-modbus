# A PV hot water charge on 74 is untested

## Where it stands

Run once on 2026-12-14, with `PV005` at 60 °C and `IV017` at 2.0, 74
clamped around a simulated 2.25 kW
(`doc/verification/2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005.md`).
Settled: a surplus above the hot water forecast, 1.9 kW on the PV page,
starts the compressor in hot water at once; the charge holds 72.1 rps
past the start program whatever 74 says, at 2.2 to 2.5 kW. Open: it
ended after 14 min 30 s, far below `PV005`, with 74 positive and the PV
request standing on, so not for PV; the stop rule, a following store
charge and the tank reaching `PV005` are still open, the last the
household's legionella charge too.

`IV017` stays at 2.0 (the household's choice), which a store charge has
not yet run at. `idm-drive` ends every run at a compressor stop, so a
schedule cannot carry a run past one.

Dominik suspects the regular hot water settings, switch-on 38 °C and
switch-off 45 °C (1033, 1034), bound a PV charge too; no sensor crossed
45 °C during the charge, so not by a crossing.

Next, a run that tells what ended it: a constant surplus of 3.0 kW,
unclamped, until the stop, a time apart from the 15 minutes, with the
hot water menu read at installer level for a maximum loading time
first; its walk also gives `PV005`'s id
(`the-web-watch-cannot-read-pv005`).

## The question

The runs on 74 so far charged the heating store, with `PV002`
`N2_DHW_HEATING` at No (`doc/verification/2026-11-05-pv-surplus.md`). A
consumer may want hot water charged the same way, in the warm hours. 812184
contradicts itself on the stop: its `PV Leistung` text excepts hot water
from the stop at the minimum runtime, its `PV002` text stops a hot water
charge as any other, PV below the requested power past the minimum
runtime. On this path it starts the pump in heating and goes over to hot
water once the surplus exceeds the forecast draw for hot water, at least
the nominal speed (§2.3). `PV005`'s help text says the charge goes past the
usual switch-off temperature, 52 °C recommended. Not known on this machine:

- Which of the two stop rules holds.
- What `PV005` reads (it is absent from the walk of 2026-12-12 with
  `PV002` at No, so it likely shows once `PV002` is Yes), and whether the
  tank reaches it.
- What the charge draws. At its floor of 40 % a hot water charge drew 1.5 to
  1.7 kW (`doc/verification/2026-10-01-charge.md`), more than twice the
  heating floor, so the threshold on the PV page is higher too.
- Which goes first with `PV001` and `PV002` both Yes, and whether a store
  charge resumes after the hot water charge.
- How a PV charge sits with the controller's own hot water time program and
  legionella run.

## Where to read it

- 812184 (`manual/812184.txt`; `manual/812184-2023-10.pdf` reads the
  same): the `PV Leistung` text, "im Gegensatz zum Warmwasserbetrieb",
  near line 2150; `PV002` and `PV005` (default 50 °C) near line 2172; §2.3,
  the order on this path and the nominal speed, near line 1955.
- The help text `N2D_PV_DHW_HEATER_MAX_TEMP` in
  `captures/navigator-10-webui-20.24-2608-2026-11-05-1641/assets/translations/en.json`.
- `PV002` is setting 10312, `PV001` 10326
  (`captures/navigator-10-webapi-20.24-2608-2026-12-12-2022.json`).
- `doc/heat-pump.md`, "A start and a stop": the end of a hot water charge
  stops the compressor, and the mode goes back to heating in the same
  second.

## How we might solve it

1. Read the PV menu at installer level; set `PV002` to Yes at the display,
   at one EEPROM cycle (`save` is not in the web backend), and note
   `PV005` and its setting id for the web watch.
2. With the tank's top, 1014 B48, below `PV005` by its hysteresis, which
   no source states: on 2026-12-13 20:50 it read 48.0 °C against 1032 at
   46, 1012 B41 24.3 °C. At `PV005`'s default of 50 a charge may have too
   little room; 52, the help text's value, is a second EEPROM cycle.
3. A schedule for `idm-drive`. The todo's first design, a surplus
   `until = "start"`, on to `after-start = 720`, then -0.5
   `until = "stop"`, fails if §2.3 holds: the start is a store charge's,
   and -0.5 may end it before hot water begins. A schedule ends a phase
   only at a compressor start or stop or after a time. Ways, raised on
   2026-12-13 and not decided:
   - a new end, `until = "hot-water"`, the first round 1090 reads 4, the
     drive reading 1090 too: 3.0 until start, until hot-water, `for = 720`
     for the draw, then -0.5 until stop; one run for the order, the draw
     and the stop rule. Code in the `schedule` sublibrary, its tests and
     the Changelog. Recommended.
   - no code, two runs: 3.0 until stop first, then a run whose -0.5 is
     timed from the first.
   - `PV001` at No for the run, two more EEPROM cycles; leaves the order
     open, and §2.3 suggests no start at all.
   - `idm-drive-takes-a-new-value-without-ending-the-run`, built on
     2026-12-13: with `--control`, -0.5 `until = "stop"` steered in by
     hand when 1090 reads 4, a round late at most; no code.

   No schedule reaches whether a store charge resumes after the hot water
   charge: the end of the charge stops the compressor, `until = "stop"`
   ends the run there, and the finals' -0.5 rules out a new start. It
   needs a run that ends on a time instead, or a separate question.

   A constant 3.0 started a store charge on 2026-11-05; with the draw
   added back it stands well above any hot water forecast, but check the
   page's figure first. Watch 1090, 1100, 4122, 1014 B48, 1012 B41 and
   1032, and the page and `PV002` and `PV005` with the web watch of every
   run.

4. Record it in `doc/verification/`, and restore `PV002`, and `PV005` if
   changed.
