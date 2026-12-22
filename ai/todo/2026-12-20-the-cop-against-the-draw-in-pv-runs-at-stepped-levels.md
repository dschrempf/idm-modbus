# The coefficient of performance against the draw, in PV runs at stepped levels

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

## The tool: 4108 from 1.0 kW, 74 below

The draw is set as the todo
`set-the-draw-through-4108-above-1-0-kw-and-74-below-4108-outside-a-pv-run-next`
sets it, which the user decided on 2026-12-21 for these runs too:

- **1.0 kW and above: 4108 at the level, 74 at a constant 3.0** against
  the cap. A level held steady for 15 minutes on 2614, where the clamped
  74 of run 1 swung about every 45 s, ±25 % at 1.0 kW and ±15 % at 2.0,
  so that every window of `tools/cop.py`, every read within 7 % of the
  mean, failed (`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`).
  The draw lies below the limit above 1.0, on
  `draw ≈ 1.0 + 0.8 × (4108 − 1.0)` up to 2.25 and at 0.90 of the
  limit from 2.0 up; the levels below are draws, and a schedule writes
  4108 at `1.0 + (draw − 1.0) / 0.8` up to a draw of 1.8 and at
  `draw / 0.9` above, 1.75 for 1.6 kW and 2.22 for 2.0. Step 1b of that
  todo held each level for its 15 minutes, and the heat settled within 3
  minutes of a raise
  (`doc/verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md`).
- **The floor: 74 at a constant +0.1**, 4108 at -1.0, 0.63 to 0.75 kW.
- **0.75 to 1.0 kW: the clamp**, 4108 at -1.0. A phase's `pv` is a
  simulated PV, and `idm-drive` writes 74 as its export, `pv` less 4122,
  clamped to `min` and `max`, +0.10 and +0.40, around the +0.25 the
  controller holds 74 at; run 1 had +0.15 and +0.35. So the draw settles
  near `pv` less 0.25. With `IV017` at 1.0 it settled from 1.0 to 2.0 kW
  of PV; the user set `IV017` to 1.0 after run 1, and `IV018` and `IV019`
  stay at 10 and 0, as in every run that settled.
- **The top** is 74 at a constant 3.0 and 4108 at -1.0: the speed runs to
  `IV002`'s cap, 80 %, 96.0 rps, 2.1 to 2.7 kW. To reach 3.5 kW, `IV002`
  goes to 100 % at the display for a run, and back after.
- **The start program** holds its own speed, whatever 74 says and past a
  4108 written before the start, for 4 to 8 minutes, inside the first
  level's 15 minutes past the start.

No sun is needed: `idm-drive` writes 74.

## How we might solve it

**Before every run:**

- `PV002` at No, so 74 starts a store charge, not a hot water charge;
  `PV001` at Yes, `IV017` at 1.0, `IV018` at 10, `IV019` at 0. Read them
  with `idm-web --show` into the run's capture.
- The store well below `PV006`. A charge at 1.4 kW reached `PV006` in 46
  minutes, too short for more than two steps; run 1, from 15 K below with
  the circuits drawing nothing, reached it after 58 minutes, four
  steps. Run in the evening or the
  night, while the circuits draw from the store, and raise `PV006` for
  the run if a run still ends early; which, and by how much, is the
  user's call, and a run records it.
- Watch every 10 s, in the schedule's `watch`: 74, 88, 4108, 4122, 4126,
  1068, 1070, 1072, 1074, 1000, 1008, 1066, 1090, 1091, 1100, 1756, 1004, 1098. Beside it,
  `idm-web --watch 10 --reason --installer 4768 5888 6245`: 4768 has the
  evaporating and condensing temperatures, B78v and B86v, the lift the
  compressor really works against, and answers at customer level with
  every row (the walk of 2026-12-17 20:01); 6245 has the speed, which
  shows the start program's hold and `IV002`'s cap, and 5888 the
  superheat, the subcooling and the valve's position. Only 5888 and 6245
  need the installer level, and `tools/cop.py` reads neither.

**Run 0, passive.** No writes: the Modbus watch above for a few days and
nights of ordinary heating, for the floor and the colder air the
captures lack, and beside it `idm-web --watch 10 --reason 4768`, at
customer level. It holds no installer level: the hold would send the
code every 55 minutes and keep the display at that level for days, for
a speed the controller chose, which run 0 needs no more than the
analysis does.
It also catches the charge pump running with the compressor at rest,
which gives B124 against B125 with no heat between them, the offset.

Run 0 runs since 2026-12-21 07:42, with breaks, on 20.24-2614, both
watches as above, detached (`setsid nohup`, stdout to the `.jsonl`,
stderr to the `.stderr`) from the binaries of `dist-newstyle`, which a
rebuild leaves alone: those of commit b6d7621 on 2026-12-21, of 451af73
from 2026-12-22. `idm-web` refuses to start without `IDM_PIN`, at customer
level too. A pair a reboot or a stop ended is followed by one started
the same way, a row each below:

| Pid    | Program                                 | Capture, `.jsonl` and `.stderr`                             |
| ------ | --------------------------------------- | ----------------------------------------------------------- |
| 20129  | `idm-dump HOST --watch 10 …`            | `captures/navigator-10-watch-20.24-2614-2026-12-21-0742`    |
| 26669  | `idm-web HOST --watch 10 --reason 4768` | `captures/navigator-10-webwatch-20.24-2614-2026-12-21-0802` |
| 101146 | `idm-dump HOST --watch 10 …`            | `captures/navigator-10-watch-20.24-2614-2026-12-21-1259`    |
| 101147 | `idm-web HOST --watch 10 --reason 4768` | `captures/navigator-10-webwatch-20.24-2614-2026-12-21-1259` |
| 22832  | `idm-dump HOST --watch 10 …`            | `captures/navigator-10-watch-20.24-2614-2026-12-22-0733`    |
| 22998  | `idm-web HOST --watch 10 --reason 4768` | `captures/navigator-10-webwatch-20.24-2614-2026-12-22-0733` |

The first two ended with the reboot. The user stopped the second pair
with `kill -TERM` for the day on 2026-12-21 at 16:51, as the heating stops
at 17:00; the Modbus watch's last read is 16:51:34. The third pair runs
since 2026-12-22 07:33, its first reads at 07:33:19 and 07:33:26. The
first pair's web watch
began at installer level, `--installer 4768 5888 6245`,
`captures/navigator-10-webwatch-20.24-2614-2026-12-21-0742`, which ended
at 08:01:58 and left the level; the one at customer level took over at
08:02:08, so the web watch misses 10 s.

- **It is not passive while something writes.** A drive run or a write
  beside it, such as run 1's repeat, may go ahead, since two Modbus
  connections at once stall nothing (`doc/modbus.md`, "Pacing"), and so
  may the drive run's own web watch at installer level; but the analysis
  of run 0 leaves out every span from a run's `begin` to the 20 minutes
  after its `end`, as the drive captures date them.
- **It needs the host it runs on awake and on the network.** A sleep or
  a lost network is a gap, recorded as lines with status `error`, and
  the watches go on after it; a reboot ends them, and the end is the
  last line. Restart them as above, under a new capture name, and add the
  pair to the table. The analysis takes every gap as it comes (below).
- **Stop it** after a few days and nights, when the user says: check
  with `pgrep -af 'idm-(dump|web) .*--watch'` that the pids are still
  those of the table's last row, then `kill -TERM` them. Then record the stop here and
  read it as "The analysis" says.

**Runs 1 to 3, steps.** Each holds its first level 15 minutes past the
start, then steps every 15 minutes: longer would warm the store toward
`PV006` before the steps are through, and 10 would leave no settled
minutes, since the heat lags a step by 5 to 10 minutes and a start by
12 to 16. A step's heat is read from the last 5 to 10 minutes and from
its fit as a first-order lag (below). The levels
alternate, so that each is reached from below in one run and from above
in another. A level is the draw, in kW, set through 4108 as above:

| Run | After the start, 15 min | Then, 15 min each, to the stop |
| --- | ----------------------- | ------------------------------ |
| 1   | 1.0                     | 2.0, 1.0, 2.0, 1.0             |
| 2   | the top                 | 1.3, the top, 1.3, the top     |
| 3   | 1.6                     | 1.0, 1.6, 2.0, 1.6, 1.3        |

Run 1's first try, on 2026-12-20 from 21:51 at `IV017` 2.0,
`schedules/pv-cop-steps-1-0-2-0.toml`, began with 74 at 3.0 and 4108
at 1.0 and was steered to the clamp at 21:59, five minutes past the
start, with 4108 at -1.0; to steps of 10 minutes at 22:02, and of 15 at
22:04, so that its first level had 10. It gave 3.83 at 1.0 kW and 3.26
and 3.03 at 2.0 kW over the steps' last 10 minutes, as means over the
swing (`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`).
**Repeat it** through 4108, now that step 1b held a level for 15 minutes:
a schedule of its own beside that one, which its verification document
reproduces, with the first level's full 15 minutes and nothing steered.
Runs 2 and 3 get one each. 4108 at 1.0 lies at the edge of what ends a
run, 0.9, and a run capped at 1.0 on 2608 ended after 30 minutes short
of `PV006` (`what-ended-the-run-capped-at-1-0-before-pv006`): should a
run end at a 1.0 level, 1.05 is the next try.

Repeat runs 1 to 3 on days whose air differs, near 0, 5 and 10 °C. A
defrost during a step spoils that step and the 20 minutes after it; the
control socket can lengthen the step in place.

**Run 4, below 1.0 kW**, if run 0 leaves the range thin: the floor, 74
at +0.1, and the clamp at `pv` 1.05 and 1.15, for 0.8 and 0.9 kW, as
run 1 steps.

**The analysis.** `tools/cop.py` over the captures. Run 0's watches have
gaps, and more will come: a sleep, a lost network, a reboot. `cop.py`
already handles one safely: a Modbus gap of over a minute splits a run
(`runs()`), and the part after it counts as a run whose start nothing
saw, so its windows begin `--after-start` after its first read; that
covers a start, a stop or a defrost hidden in the gap. A gap in the web
watch alone loses only the evaporator's air, and `eta` takes the
outdoor air 1000 instead. Each addition below must treat a gap the same
way, as unknown, never interpolate across it. It needs, for these
runs:

- a window that skips the 10 minutes after a change of a phase's `pv`
  or `limit`, or of the draw by more than 10 %, as it skips those after a start;
- a window's test on the mean draw over whole swings rather than on
  every read, for run 1's first try and for run 4's clamp;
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
