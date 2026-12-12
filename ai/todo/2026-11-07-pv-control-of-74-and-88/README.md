# PV control through 74 and 88

The runs left on how a consumer drives the heat pump on a PV surplus
through 74, the surplus, 88, the target, and 4108, the power limit. What is
settled, and the open questions, are in `doc/pv-control.md`. idm-manager's
first version, which writes a surplus of its own choosing, waits on none
of the runs left: they serve a consumer fed by a meter, and hot water on 74.

## Next

1. **A meter-fed 74 without the clamp, `IV017` at 1.0**: whether it
   settles too, which a consumer that writes the export as measured needs.
   With the clamp of ±0.1 around +0.25 it settles at 1.0 and swings at 5.0
   (`doc/pv-control.md`, "What sets the speed"). Read as an integral
   behind a dead time of 12 to 20 s, the loop's crossover at 1.0 is about
   1/(2·dead time), the usual tuning for such a loop, and at 5.0 beyond its
   limit of stability: by that reading it settles unclamped too, and a
   swing would show the clamp, not the gain, did the damping. If 74 falls
   below 0 for a mean of `PV011` the run ends, as the meter-style runs of
   2026-11-06 to 2026-11-10 did; that is an answer, not a failed run.
   `schedules/pv-meter.toml` is `schedules/pv-clamp-0-25.toml` without
   the clamp, so the two compare phase by phase:

       IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 12763 10403 10410 10417 > webwatch.jsonl
       idm-drive HOST schedules/pv-meter.toml > drive.jsonl
       tools/runtable.py drive.jsonl --web webwatch.jsonl

   `IV017` stands at 5.0: an EEPROM cycle at the display each way, unless
   the house sets it to 1.0 for good, which idm-manager needs before it
   feeds 74 from a meter.

2. **A PV hot water charge**, `pv-hot-water-charge-on-74-untested.md`.

The todo closes once these have run.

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

- `pv-hot-water-charge-on-74-untested.md`: step 2.

## Outside this folder

- `todo/README.md`: where this folder stands among the other todos.
- `idm-drive-takes-a-new-value-without-ending-the-run`, a todo: a run
  steered by hand without a drive per step, and a run held at a chosen
  power once its question is answered; no step here needs it.
- `controller-behavior-when-glt-values-stop-unknown`, an idea: the question
  of the overnight test for every register a building management system writes.
- `what-a-power-cycle-does-to-74-and-the-controller`, an idea: open for a
  power cycle and an update; no run here needs it.
- `what-ended-the-run-capped-at-1-0-before-pv006`, an idea: the run at
  1.0 of 2026-11-09 ended 2.1 K below `PV006`, and the run that tells why.
- `power-limit-4108-outside-pv-and-locks-4110-to-4114`, an idea: 4108 for a
  grid operator's dimming, and the locks.
