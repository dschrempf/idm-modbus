# A PV hot water charge on 74 is untested

## Outcome

Tested 2026-12-15, the run below in "The next run, step by step", and
steered by hand to +0.15 after 73 minutes at 3.0
(`doc/verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md`).
What ended the run of 2026-12-14 was 74 below +0.25 for ten minutes: +0.15
ended this one 10 min 10 s to 10 min 19 s after it was written, the
first having stood below +0.25 for the same time. At 3.0 the charge ran
73 minutes with no time limit and past 1034's 45 °C on both sensors; the
controller throttled its speed from a condensation temperature of 59 °C
to 39.9 rps, as in its own charges. Dominik's guess that 1033 and 1034
bound a PV charge does not hold. `doc/pv-control.md`, "A PV hot water
charge", says what is settled; what is left, the line between +0.24 and
3.0, a reset, a negative 74, `WP010`, `PV005` and a following store
charge, is `pv-hot-water-charge-where-its-stop-line-lies-and-whether-it-reaches-pv005`.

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
unclamped, until the stop. A stop again about 14 min 30 s after the
start, with 74 unmoved, points to a time limit; a stop at another time
or at a sensor's crossing points elsewhere.

## The next run, step by step

Prepared 2026-12-15 and not run, as no one was home. The schedule is
`schedules/pv-hot-water-constant-3-0.toml`: 74 at 3.0 until the start,
then 3.0 for at most 4 h, which the stop ends; it watches 1033 and 1034
too. `idm-drive --check` takes it.

Already read, so not to repeat: the walk at installer level
`captures/navigator-10-webapi-20.24-2608-2026-12-15-0820.json` holds the
whole hot water menu, 9941 `N2_HOTWATER_CHARGE` (`FW021` to `FW028`), and
no maximum loading time; the time limit is still a candidate, unread.
It read `PV001` and `PV002` at Yes, `PV005` 60, `PV030` 4, `CF025`
`N2_HOTWATER_CHARGE_2_SENSORS` 5013 at Yes (a charge on two sensors, so
B41's part in the stop is a candidate), `WP002`
`N2_MAX_HP_FLOW_TEMP_PRIORITY` 5664 at 72 °C (not what ended a charge at
a 54 °C flow), `IV022` 70 %, `IV023` 40 %, `IV002` 80 %, `WP010` 10 min.
The hot water time program `FW025` 9997 is 13:00 to 15:00 daily, so a
run outside it shows the PV charge alone.

1. Check the state, the "Before each run" list of `README.md`:

       cabal run idm-dump -- HOST 1090 1100 1008 1012 1014 1032 1033 1034 88 74 4108 4122 1004 1098 1950 1952 1000

   Standby, 1100 `Aus`, 88 0.0, B41 1012 below 56 °C, no alarm code, the
   last PV stop more than 60 min back. On 2026-12-15 16:30 it read B38
   25.8, B41 46.5 and B48 48.8 °C, outside 7.8 °C.
2. Start the web watch, then the drive, each to its capture, in the
   background:

       IDM_PIN=... cabal run idm-web -- HOST --watch 10 --reason --installer 4768 5888 6245 10263 10312 10326 10319 13299 10403 10410 10417 > captures/navigator-10-webwatch-SOFTWARE-YYYY-MM-DD-HHMM.jsonl
       cabal run idm-drive -- --control "$XDG_RUNTIME_DIR/idm-drive.sock" HOST schedules/pv-hot-water-constant-3-0.toml > captures/navigator-10-drive-SOFTWARE-YYYY-MM-DD-HHMM.jsonl

   Check the first lines of both: the software, the installer level, the
   first write of 74.
3. Follow it with `tools/runtable.py DRIVE --web WEBWATCH --last`: the
   request in heating, then 1090 at 4 and 1100 `Ein`. Note the times of
   the start and of the stop, B41 and B48, B45 1066, the speed and the
   request reason at the stop.
4. The drive ends at the stop and writes its finals. Check 88 reads
   0.0, then stop the web watch with SIGTERM, which leaves the installer
   level. Nothing was set at the display, so nothing to set back.
5. Record it in `doc/verification/`, and what it settles in
   `doc/pv-control.md`, "A PV hot water charge".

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
- Whether the tank reaches `PV005`, 60 °C (it shows in a walk only with
  `PV002` at Yes, `captures/navigator-10-webapi-20.24-2608-2026-12-14-1825.json`).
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
- The PV menu's settings and their ids: `doc/pv-control.md`, "The path".
- `doc/heat-pump.md`, "A start and a stop": the end of a hot water charge
  stops the compressor, and the mode goes back to heating in the same
  second.

## How we might solve it

1. Done 2026-12-14: `PV002` at Yes, `PV005` 10319 at 60 °C, `PV030` 13299
   at 4 K, read in a walk at installer level.
2. With the tank's lower sensor below `PV005` by `PV030`
   (`N2D_PV_HOT_WATER_HYSTERESIS`). On 2026-12-13 20:50 the tank's top,
   1014 B48, read 48.0 °C against 1032 at 46, 1012 B41 24.3 °C.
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
   1032, and the page, `PV002` 10312, `PV005` 10319 and `PV030` 13299
   with the web watch of every run.

4. Record it in `doc/verification/`, and restore `PV002`, and `PV005` if
   changed.
