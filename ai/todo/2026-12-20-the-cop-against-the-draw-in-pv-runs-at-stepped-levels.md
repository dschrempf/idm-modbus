# The coefficient of performance against the draw, in PV runs at stepped levels

## The question

At which draw is the coefficient of performance highest, and how far does
it fall either side? The captures put the peak at a draw of 0.9 to 1.4 kW
in heating, but the controller chose every draw there, from the store's
temperature and the run's history, so a cause that moved with the draw is
not ruled out. Here the draw is set and varied on its own, with the rest
held as still as a run allows. What is known is in `doc/heat-pump.md`, "The
coefficient of performance".

## Where it stands

| Run | Levels after the start, kW, 15 min each | State                                                                 |
| --- | --------------------------------------- | --------------------------------------------------------------------- |
| 0   | none, a passive watch                   | done, 2026-12-21 to 2026-12-23, stopped                               |
| 1   | 1.0, 2.0, 1.0, 2.0, 1.0                 | done on 2026-12-22 at 5.5 °C of air, four levels; other air is to come |
| 2   | the top, 1.3, the top, 1.3, the top     | done on 2026-12-23 at 5.0 °C of air, five levels; other air is to come |
| 3   | 1.6, 1.0, 1.6, 2.0, 1.6, 1.3            | **next**, needs its schedule                                          |
| 4   | below 1.0, as run 1 steps               | dropped: run 0 covers that range                                      |

Run 1 gave 3.99 at 1.0 kW, between 3.28 and 3.09 at 2.0
(`doc/verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md`).
Its first try, on 2026-12-20 through a clamped 74, agrees
(`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`).
Run 2 gave 3.89 and 3.66 at 1.3 kW, against 2.62 and 2.44 at the top
(`doc/verification/2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw.md`).
Between 1.0 and 1.3 kW run 3 decides: across runs 1 and 2, 1.0 reads about 6
% higher.

What the runs so far say about the next ones:

- **A level of 1.0 belongs early.** 1.0 ends a run once the store reaches
  37.9 °C, whatever `PV006` says
  (`which-limit-at-4108-ends-a-run-and-what-4108-does-outside-a-pv-run`).
  Run 3 has it second, which is early enough.
- **What a run holds depends on the circuits.** Run 1 held four levels, from
  24.5 °C to 37.9; run 2 held five, from 25.9 to 39.6, with two circuits
  drawing from the store. Run 3's six want circuits that draw. The user
  leaves `PV006` at 40. Switch no circuit while a level's figure is taken,
  and mind a time program's.
- **End the last level by SIGTERM** after its 15 minutes: with circuits
  drawing, a schedule's `until = "stop"` may come hours later. A schedule
  whose last phase has a `for` ends by itself.
- **The first level is not settled**, 15 minutes past the start. A level
  that matters belongs later too.
- **The heat settles 3 to 5 minutes after a step**, so a level's last 10
  minutes are its figure. Steps of 10 minutes would fit six levels into a
  run and leave 5 settled minutes each; 15 stands until the user decides
  otherwise.
- **2.0 was reached from below only**, 1.0 from above and from the start, 1.3
  from above only.
  Whether the direction matters is open; run 1 on a day of other air could
  begin with 2.0.
- **`eta` rises with the flow in these runs**, so it does not take the
  store's warming out. Alternating the levels does: compare a level with
  the mean of its neighbors.

## Setting a level

By `doc/pv-control.md`, "Setting the draw":

- **1.0 kW and above**: 74 at a constant 3.0 and 4108 at
  `1.0 + (draw − 1.0) / 0.8` up to a draw of 1.8, and at `draw / 0.9` above:
  1.38 for 1.3 kW, 1.75 for 1.6 and 2.22 for 2.0.
- **The top**: 74 at 3.0 and 4108 at -1.0; the speed runs to `IV002`'s cap,
  80 %, 96.0 rps, 2.1 to 3.3 kW, more as the store warms. To reach 3.5 kW, `IV002` goes to 100 % at
  the display for a run, and back after.

`schedules/pv-cop-limits-1-0-2-0.toml`, run 1's, is the pattern for run
3, its `watch` included. No sun is needed: `idm-drive` writes 74.

## Before every run

- **The settings**: `PV002` at No, so that 74 starts a store charge and not
  a hot water charge; `PV001` at Yes, `IV017` at 1.0, `IV018` at 10,
  `IV019` at 0. `idm-web --show` reads them into the run's show capture:
  10326, 10312, 10333, 13300, 10403, 10410, 10417, 6259 and 4768.
- **The store well below `PV006`**, in the evening or the night. A circuit
  that draws from the store makes the run longer.
- **The web watch** beside the drive, as the verification document's
  "Reproducing" has it. Only 5888 and 6245 need the installer level, and
  `tools/cop.py` reads neither.

Repeat runs 1 to 3 on days whose air differs, near 0, 5 and 10 °C. A
defrost during a step spoils that step and the 20 minutes after it; the
control socket can lengthen the step in place.

## Run 0, passive

Done and written up: 31 windows below 1.0 kW, nine of them at the floor, and
the offset of B124 against B125
(`doc/verification/2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest.md`,
which names the captures). The user stopped the watches on 2026-12-23. The
colder air is still missing, no window below 1.0 kW with the evaporator's
air under 5.4 °C: if it turns colder, near 2 °C or below, a further pair of
watches may be started, as that document's "Reproducing" has it and
detached (`setsid nohup`), if the user wants it.

## The analysis

`tools/cop.py` over the captures. It treats a gap of over a minute in the
Modbus watch as the end of a run whose successor nobody saw start, and a
gap in the web watch as a loss of the evaporator's air alone. Each addition
must treat a gap the same way, as unknown, and never interpolate across
it. What these runs need of it:

- a window that skips the first 5 minutes after a change of a phase's `pv`
  or `limit`, or of the draw by more than 10 %, as it skips those after a
  start: today it starts one at the step;
- a window's test on the mean draw over whole swings rather than on every
  read, for run 1's first try;
- per step, the heat's response fitted as a first-order lag: its time
  constant says how long a step must be, and its end value is the step's
  heat, read without waiting it out;
- the coefficient against the draw at each level with `eta` and the lift
  from B78v and B86v beside it, each level from below and from above.

Record each run in `doc/verification/`, and what it changes in
`doc/heat-pump.md`, "The coefficient of performance".

## What the runs leave out

The fan, the pumps and the controller, which 4122 does not hold. A fixed
draw of 0.1 kW lowers the coefficient at 0.67 kW by 13 % and at 2.6 kW by 4
%, and moves the peak up. Whether the fan's speed follows the
compressor's, and so whether its draw is fixed, a reading of the heat
pump's own supply would settle; a meter at the grid connection, the heat
pump's step against every other load's noise, only roughly.
