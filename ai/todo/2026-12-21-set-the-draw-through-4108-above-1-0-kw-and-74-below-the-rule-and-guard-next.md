# Set the draw through 4108 above 1.0 kW, and through 74 below: the rule and the guard next

## Where it stands

Follows `test-4108-on-2614-set-it-once-per-schedule-and-clamp-74-at-0-1-to-0-4`,
whose pre-run on 2026-12-21, step 1 here, showed that on 20.24-2614 4108
sets the draw from 1.0 to 2.0 kW
(`doc/verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md`,
commit 45f410f).

Decided on 2026-12-21 by the user, after reviewing step 2: the draw is
set in three ranges, below; the cop todo's runs use them; and a drive
gives way to a run already going, step 2's guard. Pre-run 1b ran the
same evening, from 22:51, and held each level for its 15 minutes
(`doc/verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md`);
step 2 goes next.

## The three ranges

74 stays in every range: it is what requests a PV run and keeps it
going. 4108 only caps the draw. A run starts once 74 is above the draw,
and ends once the mean of 74 is negative past the minimum runtime
(`doc/pv-control.md`, "What stops a run"). What 4108 makes unneeded
above 1.0 kW is the loop, `Export` (a phase's `pv`, `min` and `max`),
not 74.

| Draw                               | 4108      | 74                              | Loop |
| ---------------------------------- | --------- | ------------------------------- | ---- |
| 1.0 kW and above, to `IV002`'s top | the level | a constant 3.0, against the cap | no   |
| the floor, 0.63 to 0.75 kW         | -1.0      | a constant +0.1                 | no   |
| between, 0.75 to 1.0 kW            | -1.0      | `Export`, clamped               | yes  |

- **4108 from 1.0.** A level holds steady, where the clamped 74 swings
  about every 45 s, 0.72 to 1.26 kW at a mean of 1.0 at `IV017` 2.0
  (`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`).
  The draw falls short of the limit above 1.0, on
  `draw ≈ 1.0 + 0.8 × (4108 − 1.0)` up to 2.25, and 0.90 of the limit
  from 2.0 up, 2.47 kW at 2.75; below 1.0 4108 ends the run. Two runs.
- **The floor by a constant.** +0.1 held a store charge at 24 rps for
  45 minutes and on to `PV006`
  (`doc/verification/2026-11-11-the-pv-control-holds-74-at-0-25.md`). It
  holds no hot water charge: one ends ten minutes after 74 falls below
  +0.25 (`doc/verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md`).
- **The loop between.** Neither register alone reaches 0.75 to 1.0 kW,
  so `Export` stays in `idm-drive`. The verification documents' runs
  use it too, and their "Reproducing" sections run it.
- The start program draws past every range for its 4 to 9 minutes, and
  past a 4108 of 1.0 written before the start.

Which range a consumer picks for a given surplus, the floor or 1.0 kW
for one in the gap, is a strategy and belongs to idm-manager.

## Step 1: the pre-run of 2026-12-21, done

`schedules/pv-limit-steps-2614.toml`: 74 at 3.0 throughout, 4108 at -1.0
to the top, then 1.0, 2.0, 1.5 and 1.0, 5 min each, and 0.9 to the stop.

- the drop from the top, 2.79 kW, to 1.0, and the lowerings to 1.5 and
  1.0, capped the draw within a minute without a stop;
- the raise to 2.0 under the running compressor let the draw follow
  within 37 s;
- each level held, steady, for its 5 minutes;
- above 1.0 the draw fell short: 1.39 kW at 1.5, 1.80 at 2.0, on the
  line above, the inverter's power alike;
- 0.9 ended the run within 10 s, as on 2608.

## Step 1b: the second pre-run of 2026-12-21, done

`schedules/pv-limit-levels-2614.toml`, from 22:51 with the store at
24.3 °C and `PV006` at 40, the user's call
(`doc/verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md`):

- each level held for its whole length, within 0.10 kW once settled:
  1.21 kW at 1.25, 2.03 at 2.25 for 15 minutes, 2.47 at 2.75 for 12;
- the line holds to 2.25, and puts 2.75 0.07 kW low: from 2.0 up the
  draw read 0.90 of the limit, 1.80, 2.03 and 2.47;
- a raise reached its level within 30 s, and the heat settled within 3
  minutes of it, against 4 after a step of the clamped 74 and the 5 to
  10 the captures gave;
- 1.25 written before the start capped nothing in the start program,
  which drew 1.13 to 1.47 kW at its own 50.4 rps for 9 minutes;
- the store reached `PV006` 13 minutes into 2.75, as estimated, though
  the heating drew on it: 1.25 lowered to from 2.75 never ran.

## Step 2: the rule, the format and the guard, next

- **The rule.** `CLAUDE.md`'s "never through 4108, which it leaves at
  -1.0" and `doc/pv-control.md`'s paragraph "So a run that sets the draw
  does it through 74" become the three ranges above.
- **The format** keeps 4108 per phase, as now: a limit changed under a
  running compressor is measured safe from 1.0 up. The set-once format
  of the closed todo's step 2 is dropped. `Export` and `Constant` stay
  as they are.
- **A value of 4108 is -1.0 or at least 1.0**, in a phase, the finals
  and a `--control` change alike: `limitFloor` and `isLimit` in
  `IDM.Navigator.Schedule`, checked by `Schedule.Parse`'s `to4108`,
  whose refusal names the floor. `schedules/pv-limit-steps-2614.toml`'s
  last phase, 0.9, then fails: end it with 1.0 to the stop, and say in its
  header and in the verification document's "Reproducing" that the 0.9
  goes through `idm-write HOST 4108 0.9`.
- **The guard**: a drive gives way to a run already going, the user
  decided on 2026-12-21. The closed todo's step 2 guarded only a
  schedule whose first phase has no `limit`; now every drive sends
  nothing until a round has read 4108 at -1.0, so that it neither caps
  a run someone else set nor overwrites their limit, and a limit a
  consumer left when it died is seen, not obeyed or erased. 4108 is
  volatile, so a restart clears such a limit. 4108 joins `observedRegisters` (a `heatPumpPowerLimit` in
  `IDM.Navigator.Named`), the `Observation` gets it, and the step an
  event that `Schedule.Log` renders as a `skip` of 74 with `why`
  `limit-stands`, a new `SkipWhy`, so that old captures still parse.
  "1100 and 4122" becomes "1100, 4122 and 4108" in
  `lib/cli/IDM/Navigator/Cli/Drive.hs` (the help),
  `Schedule.Drive`'s Haddocks and `Schedule`'s `scheduleWatch`.
- **Not proposed**: a phase key that states the draw and maps it to 4108
  by the line; the line rests on two runs, and its form above 2.0 is
  open.
- Tests, `Changelog.md` under "Unreleased" (`idm-drive`'s input and its
  reads).

A run that sets no limit, a writer of 74 alone or a run the controller
requested itself, the user wants given way to as well: the todo
`a-drive-gives-way-to-a-running-compressor-a-74-or-a-4108-it-did-not-write`.

## Step 3: 4108 outside a PV run

"The pump in general": what 4108 does in a heating or hot water run the
controller requests itself, which `doc/pv-control.md`'s "Open" lists. Does
it cap, does the draw follow a raise, and does a value below 1.0 end that
run too? A write with `idm-write HOST 4108 …` during an ordinary heating
run, the run 0 watches beside it, would tell; it needs a request of the
controller's own, in the heating's hours. This is interface: what a
consumer then sets, idm-manager decides.

## Step 4: the factor 0.8 against `IV002`

Whether the 0.8 of the line, or the 0.90 of the limit from 2.0 up, is
`IV002`'s 80 %: a run like step 1b with `IV002` at 100 %, set at the
display and back after. The user wants it tested at some point, not
before step 2; if the factor follows `IV002`, the line holds only at the
setting a run reads.

## Open from steps 1 and 1b

Why the draw falls short above 1.0, and in which form; a level
through a defrost; and a limit lowered to from 2.75.
