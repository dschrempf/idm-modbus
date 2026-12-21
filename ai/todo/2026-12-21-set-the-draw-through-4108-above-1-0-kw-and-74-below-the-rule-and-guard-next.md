# Set the draw through 4108 above 1.0 kW, and through 74 below: pre-run 1b next

## Where it stands

Follows `test-4108-on-2614-set-it-once-per-schedule-and-clamp-74-at-0-1-to-0-4`,
whose pre-run on 2026-12-21, step 1 here, showed that on 20.24-2614 4108
sets the draw from 1.0 to 2.0 kW
(`doc/verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md`,
commit 45f410f).

Decided on 2026-12-21 by the user, after reviewing step 2: the draw is
set in three ranges, below; the cop todo's runs use them; and a drive
gives way to a run already going, step 2's guard. Pre-run 1b goes next,
once the store has cooled, and no code changes before it.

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
  `draw ≈ 1.0 + 0.8 × (4108 − 1.0)`, which rests on one run; below 1.0
  4108 ends the run.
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

## Step 1b: a second pre-run, longer levels and above 2.0, next

Before any code, and before a cop run uses 4108.
`schedules/pv-limit-levels-2614.toml`, written on 2026-12-21 and passed
by `idm-drive --check`: 74 at 3.0 throughout; 4108 at 1.25 written before
the start and held to 15 minutes past it; then 2.25 and 2.75, 15 minutes
each; then 1.25 to the stop. It asks:

- whether the line goes on above 2.0: 2.25 should set about 2.0 kW and
  2.75 about 2.4, near the top at `IV002`'s 80 %, 2.4 to 2.7 kW;
- whether a level holds for 15 minutes, as a cop step needs;
- 1.25 written before the start, against the start program, and 1.25
  lowered to from 2.75, if the store leaves room for it.

The store limits the run. Step 1 raised B38 from 23.3 °C at the start to
33.5 in 30 minutes, about 5 K in the start program and the top's 10
minutes and 0.2 to 0.3 K a minute after; 1b's 45 minutes of levels,
two of them near the top, take about 17 K from such a start, so it ends
at `PV006`, 40 °C, near the end of 2.75. So:

- **1.25 from below**, a 15-minute 1.0 before the last 1.25, which the
  user wanted where it fits, does not fit; the user does not count it
  a loss. Step 1 lowered to 1.0 and 1.5 without a stop, and raised to 2.0.
- **How long a run lasts at a low level**, against the run held at 1.0
  on 2608 that ended after 30 minutes, short of `PV006`
  (`what-ended-the-run-capped-at-1-0-before-pv006`), 1b does not tell:
  that needs a run held low from the start, a run of its own.

Needs as for step 1: heating, `PV002` at No, `PV001` at Yes, `IV017`
1.0, and the store near 23 °C, where step 1 began. Step 1 ended at 18:27
with B38 at 33.5 °C, and at 19:05 it read 32.9: about 1 K an hour with
the heating off from 17:00, so not that evening. Read B38 with
`idm-dump HOST 1008` before a run. Raising `PV006` for the run is the
user's call, as in the cop todo. The same watches as step 1's
"Reproducing", with this schedule:

    idm-web HOST --show 10326 10312 10333 13300 10403 6259 4768 > show.txt
    idm-web HOST --watch 10 --reason --installer 4768 5888 6245 10263 \
      10326 10312 10333 13300 10403 6259 > webwatch.jsonl &
    idm-drive --control SOCKET HOST schedules/pv-limit-levels-2614.toml > drive.jsonl

Record it in `doc/verification/`, and what it changes in
`doc/pv-control.md`, "The power limit at 4108", `Readme.md` and the
target's `note`.

## Step 2: the rule and the format, after step 1b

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
  by the line; the line rests on one run, two after step 1b.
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

Whether the 0.8 of the line is `IV002`'s 80 %: a run like step 1b with
`IV002` at 100 %, set at the display and back after. The user wants it
tested at some point, not before step 2; if the factor follows `IV002`,
the line holds only at the setting a run reads.

## Open from step 1

Why the draw falls short above 1.0; and a level through a defrost.
