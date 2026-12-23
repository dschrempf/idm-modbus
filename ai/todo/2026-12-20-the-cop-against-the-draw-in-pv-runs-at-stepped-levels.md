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
| 0   | none, a passive watch                   | 2026-12-21 07:42 to 2026-12-22 16:54, again from 2026-12-23 10:45, running, not analyzed |
| 1   | 1.0, 2.0, 1.0, 2.0, 1.0                 | done on 2026-12-22 at 5.5 °C of air, four levels; other air is to come |
| 2   | the top, 1.3, the top, 1.3, the top     | **next**, `schedules/pv-cop-limits-top-1-3.toml`                      |
| 3   | 1.6, 1.0, 1.6, 2.0, 1.6, 1.3            | needs its schedule                                                    |
| 4   | below 1.0, as run 1 steps               | only if run 0 leaves that range thin                                  |

Run 1 gave 3.99 at 1.0 kW, between 3.28 and 3.09 at 2.0
(`doc/verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md`).
Its first try, on 2026-12-20 through a clamped 74, agrees
(`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`).

What the runs so far say about the next ones:

- **A level of 1.0 belongs early.** 1.0 ends a run once the store reaches
  37.9 °C, whatever `PV006` says
  (`which-limit-at-4108-ends-a-run-and-what-4108-does-outside-a-pv-run`).
  Run 3 has it second, which is early enough.
- **A run holds four levels, five at best**, from 24.5 °C to `PV006` at 40.
  Raising `PV006` for more is the user's call, and a run records it.
- **The first level is not settled**, 15 minutes past the start. A level
  that matters belongs later too.
- **The heat settles 3 to 5 minutes after a step**, so a level's last 10
  minutes are its figure. Steps of 10 minutes would fit six levels into a
  run and leave 5 settled minutes each; 15 stands until the user decides
  otherwise.
- **2.0 was reached from below only**, 1.0 from above and from the start.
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
  80 %, 96.0 rps, 2.1 to 2.8 kW. To reach 3.5 kW, `IV002` goes to 100 % at
  the display for a run, and back after.
- **The floor**: 74 at a constant +0.1 and 4108 at -1.0, 0.63 to 0.75 kW.
- **0.75 to 1.0 kW**: 4108 at -1.0 and the clamp, `min` 0.10 and `max`
  0.40, with a `pv` 0.25 above the draw, `IV017` at 1.0.

`schedules/pv-cop-limits-1-0-2-0.toml`, run 1's, is the pattern for runs 2
and 3, its `watch` included. No sun is needed: `idm-drive` writes 74.

## Before every run

- **The settings**: `PV002` at No, so that 74 starts a store charge and not
  a hot water charge; `PV001` at Yes, `IV017` at 1.0, `IV018` at 10,
  `IV019` at 0. `idm-web --show` reads them into the run's show capture:
  10326, 10312, 10333, 13300, 10403, 10410, 10417, 6259 and 4768.
- **The store well below `PV006`**, in the evening or the night. A circuit
  that draws from the store makes the run longer.
- **No watch of run 0** beside it is needed; one left running does no harm.
- **The web watch** beside the drive, as the verification document's
  "Reproducing" has it. Only 5888 and 6245 need the installer level, and
  `tools/cop.py` reads neither.

Repeat runs 1 to 3 on days whose air differs, near 0, 5 and 10 °C. A
defrost during a step spoils that step and the 20 minutes after it; the
control socket can lengthen the step in place. Run 4, if it is needed: the
floor, and the clamp at a `pv` of 1.05 and 1.15 for 0.8 and 0.9 kW.

## Run 0, passive

Ordinary heating, for the floor and the colder air the captures lack, on
20.24-2614. It also catches the charge pump running with the compressor at
rest, which gives B124 against B125 with no heat between them, the offset
that weighs most at the floor. Each pair is an `idm-dump HOST --watch 10`
of run 1's `watch` and an `idm-web HOST --watch 10 --reason 4768`, in
`captures/navigator-10-…-20.24-2614-….jsonl`:

| Modbus, `watch-…`                       | Web, `webwatch-…`                                               | Ended by                      |
| --------------------------------------- | --------------------------------------------------------------- | ----------------------------- |
| `2026-12-21-0742`                       | `2026-12-21-0742`, to 08:01:58, then `2026-12-21-0802`          | a reboot                      |
| `2026-12-21-1259`, last read 16:51:34   | `2026-12-21-1259`                                               | the user, for the day         |
| `2026-12-22-0733`, 07:33:19 to 16:54:52 | `2026-12-22-0733`, 07:33:26 to 16:54:46                         | the user, before run 1        |
| `2026-12-23-1045`, last read 11:49:42   | `2026-12-23-1045`                                               | a reboot                      |
| `2026-12-23-1158`                       | `2026-12-23-1158`                                               | running                       |

The analysis leaves out every span from a drive's `begin` to 20 minutes
after its `end`. If the range below 1.0 kW or the colder air stays thin, a
further pair starts the same way, detached (`setsid nohup`), with `IDM_PIN`
set for `idm-web`, at customer level so that the display does not stay at
installer level for days.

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
  read, for run 1's first try and for run 4's clamp;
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
