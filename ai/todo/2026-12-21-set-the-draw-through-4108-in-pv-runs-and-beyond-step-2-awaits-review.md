# Set the draw through 4108, in PV runs and beyond: step 2 awaits review

## Where it stands

Follows `test-4108-on-2614-set-it-once-per-schedule-and-clamp-74-at-0-1-to-0-4`,
whose pre-run on 2026-12-21 showed that on 20.24-2614 4108 sets the draw
from 1.0 to 2.0 kW
(`doc/verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md`,
commit 45f410f):

- a drop from the top, 2.79 kW, to 1.0, and lowerings to 1.5 and 1.0,
  capped the draw within a minute without a stop;
- a raise to 2.0 under the running compressor let the draw follow within
  37 s;
- each level held, steady, for its 5 minutes;
- above 1.0 the draw fell short: 1.39 kW at 1.5, 1.80 at 2.0, on
  `draw ≈ 1.0 + 0.8 × (4108 − 1.0)`, the inverter's power alike;
- 0.9 ended the run within 10 s, as on 2608.

The user, on 2026-12-21: 4108 can control PV runs, and the pump in
general; review step 2 before any code. The session's proposal, which the
user picked pending that review: a level of 1.0 kW and above through
4108, with 74 at a constant above it so that the controller pushes
against the cap; below 1.0 through the clamped 74. Nothing of it is built;
a draft of the range check was reverted unbuilt.

## Step 1: a second pre-run, longer levels and above 2.0

Before a cop run uses 4108. A schedule still to write,
`schedules/pv-limit-levels-2614.toml`, on the format as it stands: 74 at
3.0 throughout; 4108 at 1.25 from before the start and 15 minutes past
it; then 2.25 and 2.75, 15 minutes each; then 1.25 to the stop. It asks:

- whether the line goes on above 2.0, so whether 2.75 sets about 2.4;
- whether a level holds for 15 minutes, as a cop step needs, and the
  draw's steadiness over it against the clamped 74's swing;
- 1.25 from below and from above;
- 4108 at 1.25 written before the start, against the start program.

Whether the factor 0.8 is `IV002`'s 80 % a run at `IV002` 100 % would
tell; that is the user's call at the display.

Needs as before: heating, `PV002` at No, `PV001` at Yes, `IV017` 1.0, the
store well below `PV006` (it ended the pre-run at 33.5 °C at 18:27, so let
it cool), the same watches. Record it in `doc/verification/`, and what
it changes in `doc/pv-control.md`, "The power limit at 4108",
`Readme.md` and the target's `note`.

## Step 2: the proposal, for review

- **The rule.** `CLAUDE.md`'s "never through 4108, which it leaves at
  -1.0" and `doc/pv-control.md`'s paragraph "So a run that sets the draw
  does it through 74" become: a level of 1.0 kW and above through 4108,
  74 a constant above it; below 1.0 the clamped 74.
- **The format** keeps 4108 per phase, as now: a limit changed under a
  running compressor is measured safe from 1.0 up. The set-once format
  of the old step 2 is dropped.
- **A value of 4108 is -1.0 or at least 1.0**, in a phase, the finals
  and a `--control` change alike: `limitFloor` and `isLimit` in
  `IDM.Navigator.Schedule`, checked by `Schedule.Parse`'s `to4108`,
  whose refusal names the floor. `schedules/pv-limit-steps-2614.toml`'s
  last phase, 0.9, then fails: end it with 1.0 to the stop, and say in its
  header and in the verification document's "Reproducing" that the 0.9
  goes through `idm-write HOST 4108 0.9`.
- **The guard**, kept from the old step 2: where the first phase has no
  `limit`, the drive sends nothing until a round has read 4108 at -1.0,
  so that a limit someone else left cannot cap the run unseen. 4108
  joins `observedRegisters` (a `heatPumpPowerLimit` in
  `IDM.Navigator.Named`), the `Observation` gets it, and the step an
  event that `Schedule.Log` renders as a `skip` of 74 with `why`
  `limit-stands`, a new `SkipWhy`, so that old captures still parse.
  "1100 and 4122" becomes "1100, 4122 and 4108" in
  `lib/cli/IDM/Navigator/Cli/Drive.hs` (the help),
  `Schedule.Drive`'s Haddocks and `Schedule`'s `scheduleWatch`.
- **Not proposed**: a phase key that states the draw and maps it to 4108
  by the line; the line rests on one run.
- Tests, `Changelog.md` under "Unreleased" (`idm-drive`'s input and its
  reads).

For the review: whether the guard still earns its keep, and whether the
cop todo's runs 2 and 3 move to 4108 levels, which a steady draw would
suit better than the clamped 74's swing.

## Step 3: 4108 outside a PV run

"The pump in general": what 4108 does in a heating or hot water run the
controller requests itself, which `doc/pv-control.md`'s "Open" lists. Does
it cap, does the draw follow a raise, and does a value below 1.0 end that
run too? A write with `idm-write HOST 4108 …` during an ordinary heating
run, the run 0 watches beside it, would tell; it needs a request of the
controller's own, in the heating's hours. This is interface: what a
consumer then sets, idm-manager decides.

## Open from the pre-run

Why the draw falls short above 1.0; a level through a defrost; and on
2608 the run held at 1.0 ended after 30 minutes, short of `PV006`
(`what-ended-the-run-capped-at-1-0-before-pv006`), which a longer level
at 1.0 or 1.25 would test again on 2614.
