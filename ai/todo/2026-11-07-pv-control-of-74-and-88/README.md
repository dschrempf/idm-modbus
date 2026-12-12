# PV control through 74 and 88

The runs left to do on how a consumer drives the heat pump on a PV surplus
through 74, the surplus, 88, the target, and 4108, the power limit. What is
settled, and the open questions, are in `doc/pv-control.md`.

Whether 74 can hold a PV run at low power near the heating floor until
`PV006` is settled: 74 between 0 and +0.25 holds one at 24 rps and 0.7 kW
to `PV006`, since the controller holds 74 at +0.25
(`doc/verification/2026-11-11-the-pv-control-holds-74-at-0-25.md`). What is
left is a loop fed as a meter would feed it.

## Next

The overnight test of a 74 no one renews is done: the controller acts on
it, a charge an hour after each stop at `PV006`, which is what
idm-manager's first version waited for (`doc/verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md`).
The clamp around the target, run on 2026-12-11 with a simulated PV, bounds
the swing to about 15 to 20 rps but does not damp it: it met both bounds
every 50 to 80 s at 2.0, 1.5 and 1.2 kW of PV, and settled only at the
floor (`doc/verification/2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md`).

`IV017` at 1.0 settles it: the same schedule, run the same evening with
`IV017` lowered from 5.0 for the run alone, held 74 within the clamp at
2.0, 1.5, 1.2 and 1.0 kW, and followed a step in 1 to 1.5 minutes
(`doc/verification/2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md`).
`IV017` stands at 5.0 again; idm-manager needs it at about 1.0 before it
feeds 74 from a meter, which is the house's setting to make, not a run's.
Read as an integral behind a dead time of 12 to 20 s, the loop's
crossover at 1.0 is about 1/(2·dead time), the usual tuning for such a
loop, and at 5.0 beyond its limit of stability, which fits both runs.

`IV018` is a reset time: doubled to 20 with `IV017` at 1.0, it halved the
integral's rate at a clamp bound, 0.50 to 0.59 times, and the loop still
settled, twice as slow to follow a step
(`doc/verification/2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md`).
Their units, and why `IV017` slowed the rate more than in proportion, are
open, and no run here needs them.

1. Without the clamp, `IV017` at 1.0: whether it settles too, which a
   consumer that writes the export as measured needs.
2. A PV hot water charge, `pv-hot-water-charge-on-74-untested.md`.

Unranked: `what-ended-the-run-capped-at-1-0-before-pv006.md`.

## Before each run

- The pump idle, B38 at 31 °C or below: a start needs B38 below `PV006`
  less `PV031` 13300, 34 °C since 2026-12-10 with `PV031` at 6 K, and the
  run ends at `PV006`, 40 °C.
- At least 60 minutes since the last PV stop: a stop at `PV006` holds the
  next start off for 60, one at the minimum runtime for 30.
- `IV002` caps the speed, 96 rps at its 80 %; a run that needs the top
  needs it at 100 %, an EEPROM cycle at the display each way.
- 88 reads 0.0.

At the end the driver writes its finals, 88 to 0 among them. Check that 88
reads 0.0 and stop the web watch, which leaves the installer level. End a
schedule on the stop, `until = "stop"`, rather than a time, so the final
-0.5 does not end a run the controller would hold; a run whose question is
answered ends sooner by SIGTERM to the drive, since heating the store
further only costs COP.

Every run watches the request reason beside its settings,
`idm-web HOST --watch 10 --reason --installer SETTING...`, so a start or
stop reads as PV's or a circuit's. The settings always include 4768
`N2_SENSORS`, 5888 `N2_EVR_OVERVIEW` and 6245 `N2_MODULATION_OVERVIEW`, the
refrigerant circuit and the inverter, 5888 and 6245 at installer level only:
a run reads them live, not from a graph, since a graph is edited by hand and
can change.

## Files

- `pv-hot-water-charge-on-74-untested.md`: step 2.
- `what-ended-the-run-capped-at-1-0-before-pv006.md`: the run at 1.0 of
  2026-11-09 ended 2.1 K below `PV006`; the time of 30 minutes is left,
  and the run that tells it.

## Outside this folder

- `what-evcc-writes-to-74`, done: stock evcc counts the draw twice here,
  reported in evcc-io/evcc#19002.
- `todo/README.md`: where this folder stands among the other todos.
- `idm-drive-replaces-drivepv`, done: `idm-drive` drives every run.
- `idm-drive-takes-a-new-value-without-ending-the-run`, a todo: a run
  steered by hand, as on 2026-11-11, without a drive per step, and a run
  held at a chosen power once its question is answered; no step here
  needs it.
- `controller-behavior-when-glt-values-stop-unknown`, an idea: the question
  of the overnight test for every register a building management system writes.
- `what-a-power-cycle-does-to-74-and-the-controller`, an idea: open for a
  power cycle and an update; no run here needs it.
- `power-limit-4108-outside-pv-and-locks-4110-to-4114`, an idea: 4108 for a
  grid operator's dimming, and the locks.
