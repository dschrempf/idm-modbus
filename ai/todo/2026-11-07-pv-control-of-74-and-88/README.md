# PV control through 74 and 88

The runs left on how a consumer drives the heat pump on a PV surplus
through 74, the surplus, 88, the target, and 4108, the power limit. What is
settled, and the open questions, are in `doc/pv-control.md`. idm-manager's
first version, which writes a surplus of its own choosing, waits on none
of the runs left: they serve a consumer fed by a meter, and hot water on 74.

## Next

1. **A PV hot water charge**, `pv-hot-water-charge-on-74-untested.md`:
   run once on 2026-12-14; it ended after 14 min 30 s for a reason not
   yet known, and a second run is to tell it; its steps and schedule
   are ready, in the note's "The next run, step by step".

The todo closes once it has run. The meter-fed 74 without the clamp ran
on 2026-12-13: it settles at a steady PV, and a step of the PV below the
draw ends the run (`doc/pv-control.md`, "What sets the speed"); whether it
follows a smaller step is an idea now.

## Before each run

- The pump idle, B38 below `PV006` less `PV031` 13300, 34 °C since
  2026-12-10 with `PV031` at 6 K, which a start needs; the run ends at
  `PV006`, 40 °C. 31 °C or below leaves a store charge of half an hour.
  A hot water charge needs the tank's lower sensor `PV030`, 4 K, below
  `PV005`, 60 °C (`doc/pv-control.md`).
- At least 60 minutes since the last PV stop: a stop at `PV006` holds the
  next start off for 60, one at the minimum runtime for 30.
- `IV002` caps the speed, 96 rps at its 80 %; a run that needs the top
  needs it at 100 %, an EEPROM cycle at the display each way.
- 88 reads 0.0.

At the end the driver writes its finals, 88 to 0 among them. Check that 88
reads 0.0, stop the web watch, which leaves the installer level, and set
back what the run changed at the display. End a schedule on the stop,
`until = "stop"`, rather than a time, so the final -0.5 does not end a run
the controller would hold; a run whose question is answered ends sooner by
SIGTERM to the drive, since heating the store further only costs COP.

Every run watches the request reason beside its settings,
`idm-web HOST --watch 10 --reason --installer SETTING...`, so a start or
stop reads as PV's or a circuit's. The settings always include 4768
`N2_SENSORS`, 5888 `N2_EVR_OVERVIEW` and 6245 `N2_MODULATION_OVERVIEW`, the
refrigerant circuit and the inverter, 5888 and 6245 at installer level only:
a run reads them live, not from a graph, since a graph is edited by hand and
can change. A run that changes a setting of the PV menu watches it too.

## Files

- `pv-hot-water-charge-on-74-untested.md`: the step left.

## Outside this folder

- `todo/README.md`: where this folder stands among the other todos.
- `idm-drive-takes-a-new-value-without-ending-the-run`, a todo: a run
  steered by hand without a drive per step, and a run held at a chosen
  power once its question is answered; no step here needs it.
- `controller-behavior-when-glt-values-stop-unknown`, an idea: the question
  of the overnight test for every register a building management system writes.
- `what-a-power-cycle-does-to-74-and-the-controller`, an idea: open for a
  power cycle and an update; no run here needs it.
- `whether-an-unclamped-meter-fed-74-follows-a-step-of-the-pv`, an idea:
  a step within the margin, and a longer `PV011`.
- `what-ended-the-run-capped-at-1-0-before-pv006`, an idea: the run at
  1.0 of 2026-11-09 ended 2.1 K below `PV006`, and the run that tells why.
- `power-limit-4108-outside-pv-and-locks-4110-to-4114`, an idea: 4108 for a
  grid operator's dimming, and the locks.
