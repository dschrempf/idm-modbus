# The coefficient of performance against the draw, in PV runs at stepped power limits

## The question

At which draw is the coefficient of performance highest, and how far does
it fall either side? The captures put the peak at a draw of 0.9 to 1.4 kW
in heating, `eta` 0.38 to 0.40 against 0.34 at the floor and 0.29 at 3.5
kW (`doc/verification/2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md`).
But the controller chose every draw there, from the store's temperature
and the run's history, so a cause that moved with the draw is not ruled
out. Here the draw is set and varied on its own, with the rest held as
still as a run allows.

What the measurement showed has to shape the runs:

- **The heat lags the draw.** It is read at the heat sink, behind the
  intermediate circuit and the separation heat exchanger. The coefficient
  reads 7 to 17 % low for 12 to 16 minutes after a start, or a restart
  after a defrost, and after a change of the draw it is off for 5 to 10
  minutes, low after a rise and high after a fall.
- **The direction may matter beyond the lag.** Whether the settled
  coefficient at a draw depends on whether the draw came from below or
  from above is open: the captures have two windows after a step, and a
  slow ramp showed no difference.
- **The temperatures move during a run.** A store charge raises the heat
  sink's flow several K, and the air drifts with the hour. `eta` takes both
  out to first order; alternating the levels keeps a drift from lining up
  with the draw.
- **The floor's figure rests on a spread of 1.5 K**, so an offset of 0.1 K
  between B124 and B125 is 7 % of its heat.

## The tool: 4108 under a constant 74

A PV store charge with 74 at a constant well above +0.25 drives the speed
to the top, `IV002`'s cap, and 4108 caps the draw below it: from 1.0 to
1.5 kW it held the draw after the start program and followed a lowered
value without a stop; below 1.0 it ends the run
(`doc/pv-control.md`, "The power limit at 4108"). So:

- **1.0 kW to the top** through 4108. That 4108 holds at 2.0 and above,
  and that a raised value lifts the cap without a stop, are not measured:
  run 1 tries both first.
- **The top** is `IV002` at 80 %, 96.0 rps, 2.1 to 2.7 kW. To reach 3.5
  kW, `IV002` goes to 100 % at the display for a run, and back after.
- **Below 1.0 kW** 4108 cannot go. `IV002` lowered at the display, to 25
  to 35 % (30 to 42 rps), caps the speed instead, a run per value; or
  run 0's passive watch catches the controller's own floor runs.

No sun is needed: `idm-drive` writes 74.

## How we might solve it

**Before every run:**

- `PV002` at No, so 74 starts a store charge, not a hot water charge;
  `PV001` at Yes. `IV017` stays at 2.0. Read all three with
  `idm-web --show` into the run's capture.
- The store well below `PV006`. A charge at 1.4 kW reached `PV006` in 46
  minutes, too short for more than two steps. Run in the evening or the
  night, while the circuits draw from the store, and raise `PV006` for
  the run if a run still ends early; which, and by how much, is the
  user's call, and a run records it.
- Watch every 10 s, in the schedule's `watch`: 74, 88, 4108, 4122, 4126,
  1068, 1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004,
  1098. Beside it,
  `idm-web --watch 10 --reason --installer 4768 5888 6245`: 4768 has the
  evaporating and condensing temperatures, B78v and B86v, the lift the
  compressor really works against, and 6245 the speed.

**Run 0, passive.** No writes: the watch above for a few days and nights
of ordinary heating, for the floor and the colder air the captures lack.
It also catches the charge pump running with the compressor at rest,
which gives B124 against B125 with no heat between them, the offset.

**Runs 1 to 3, steps.** Each holds its first level 20 minutes past the
start, so that the start's lag settles and gives a reading of its own,
then steps every 20 minutes, of which the last 10 count. The levels
alternate, so that each is reached from below in one run and from above
in another:

| Run | After the start, 20 min | Then, 20 min each, to the stop         |
| --- | ----------------------- | -------------------------------------- |
| 1   | 1.0                     | 2.0, 1.0, 2.0, 1.0                     |
| 2   | the top, 4108 at -1.0   | 1.3, the top, 1.3, the top             |
| 3   | 1.6                     | 1.0, 1.6, 2.0, 1.6, 1.3                |

A draft of run 1 for `schedules/`, written there when it runs:

    # 74 at a constant 3.0, 4108 stepped: 1.0 for 20 min past the start,
    # then 2.0 and 1.0 by turns, 20 min each, to the stop.
    round = 10
    watch = [74, 88, 4108, 4122, 4126, 1068, 1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004, 1098]

    [final]
    surplus = -0.5
    target = 0.0
    limit = -1.0

    [[phase]]
    surplus = 3.0
    target = 0.0
    limit = 1.0
    until = "start"

    [[phase]]
    surplus = 3.0
    limit = 1.0
    after-start = 1200

    [[phase]]
    surplus = 3.0
    limit = 2.0
    for = 1200

    [[phase]]
    surplus = 3.0
    limit = 1.0
    for = 1200

    [[phase]]
    surplus = 3.0
    limit = 2.0
    for = 1200

    [[phase]]
    surplus = 3.0
    limit = 1.0
    until = "stop"

Repeat runs 1 to 3 on days whose air differs, near 0, 5 and 10 °C. A
defrost during a step spoils that step and the 20 minutes after it; the
control socket can lengthen the step in place.

**Runs 4, below 1.0 kW**, if run 0 leaves the range thin: `IV002` at 25,
30 and 35 %, a run each, 74 at 3.0 and 4108 at -1.0, held to the stop.

**The analysis.** `tools/cop.py` over the captures. It needs, for these
runs:

- a window that skips the 10 minutes after a change of 4108, or of the
  draw by more than 10 %, as it skips those after a start;
- per step, the heat's response to the step fitted as a first-order lag:
  its time constant says how long a step must be, and its end value is
  the step's heat, read without waiting it out;
- the coefficient against the draw at each level with `eta` and the lift
  from B78v and B86v beside it, each level from below and from above.

Record each run in `doc/verification/`, and what it changes in
`doc/heat-pump.md`, "The coefficient of performance".

## What the runs leave out

The fan, the pumps and the controller, which 4122 does not hold. A
fixed draw of 0.1 kW lowers the coefficient at 0.67 kW by 13 % and at
2.6 kW by 4 %, and moves the peak up. Whether the fan's speed follows
the compressor's, and so whether its draw is fixed, a reading of the
heat pump's own supply would settle; a meter at the grid connection, the
heat pump's step against every other load's noise, only roughly.
