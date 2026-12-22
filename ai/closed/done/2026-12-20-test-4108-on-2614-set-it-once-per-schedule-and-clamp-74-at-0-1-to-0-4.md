# Test 4108 on 2614, set it once per schedule, and clamp 74 at +0.1 to +0.4

**Closed 2026-12-21.** Step 1 ran on 2026-12-21: on 20.24-2614 4108 sets
the draw from 1.0 to 2.0 kW, lowered and raised under a running
compressor, short of the limit above 1.0, and 0.9 ends the run
(`doc/verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md`,
45f410f). Phase 3's drop did not end the run, so the gradual run was not
needed. Step 2 as written, 4108 set once and 74 setting the draw, was
dropped by the condition it states itself; its redesign around 4108 is
the todo `set-the-draw-through-4108-above-1-0-kw-and-74-below-4108-outside-a-pv-run-next`.
Step 3, the clamp at +0.1 to +0.4 with `IV017` at 1.0, was already in
the cop todo's schedule; its reading of a step's settling moved there.

## Why

4108 works as a cap; whether it sets a level is open. The user saw
a limit lowered on the fly below what the compressor drew end the run
outright, with no step down. The rows of `doc/pv-control.md`, "The power
limit at 4108", partly agree: 0.8 written at 3.1 kW ended the run within
9 s, and 0.9 under a draw of 0.98 did too. But 1.0 under a run at 1.19
brought the draw to 0.98 without a stop
(`doc/verification/2026-11-09-power-limit-floor.md`). So the
measurements back "below 1.0 ends the run", not "below the draw ends the
run". All of them were made on 20.24-2608, and the controller has run
20.24-2614 since 2026-12-17 (`doc/software-versions.md`). Step 1 settles
which holds now.

One reading on 20.24-2614 already, from the cop todo's run 1 (`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`,
"The run"): 4108 at 1.0 written before the start let the start program
draw 1.18 to 1.32 kW at 50.4 rps, with no stop, and when 4108 went to
-1.0 5 min 21 s past the start the speed rose within 4 s, to 63.5 rps
and 1.70 to 1.81 kW. Whether 4108 or the start program held 50.4 the run
does not tell. A limit dropped, not lowered: no answer to step 1.

Since 8fbc9c9 a run sets the draw through a clamped 74 and leaves 4108 at
-1.0 (`CLAUDE.md`; `doc/pv-control.md`). Every schedule still writes it
in every phase, though, so the format allows what the rule forbids. 4108
stays a target, and `idm-write` writes it as before.

The order: step 1 runs on the format as it stands, since it writes 4108
per phase, and the format changes after it.

## Step 1: a pre-run of 4108 on 20.24-2614

The question is whether 4108 can set the draw, not only cap it: if it
can, it is simpler than a clamped 74, which has to be fed 4122 every
round. For that a limit has to cap the draw when lowered, without ending
the run; let the draw follow when raised under a running compressor,
which no run has done (`doc/pv-control.md`, "The power limit at 4108");
and hold a level. Besides, whether a sudden drop from the top ends the
run, and whether the line still lies between 0.9 and 1.0.

The pre-runs are kept as few as possible, so one run asks all of it,
`schedules/pv-limit-steps-2614.toml`, decided on 2026-12-20:

| Phase | 74  | 4108 | Until                                         | Asks                                  |
| ----- | --- | ---- | --------------------------------------------- | ------------------------------------- |
| 1     | 3.0 | -1.0 | the start                                     |                                       |
| 2     | 3.0 | -1.0 | 10 min past the start, past the start program | the top, `IV002`'s 80 %, 2.4 to 2.7 kW |
| 3     | 3.0 | 1.0  | 5 min                                         | a sudden drop from the top            |
| 4     | 3.0 | 2.0  | 5 min                                         | a raise under a running compressor    |
| 5     | 3.0 | 1.5  | 5 min                                         | a lowered limit above 1.0             |
| 6     | 3.0 | 1.0  | 5 min                                         | lowered to the line                   |
| 7     | 3.0 | 0.9  | the stop, expected within seconds             | the line between 0.9 and 1.0          |

The finals are as usual: 4108 at -1.0, 74 at -0.5, 88 at 0.0. 74 at a
constant 3.0 keeps the controller pushing against the limit throughout,
so a stop is the limit's doing and not the PV control's. Phase 7 ends
the run on 2608; it repeats 0.9 rather than 0.8 so that it tests the
line where the old measurement put it. The top at 80 % is enough for
phase 3: what is tested is a sudden drop, not its exact size. No run has
made that large a drop to a level at or above 1.0: the 0.8 at 3.1 kW
mixed a large drop with a level below 1.0.

**If phase 3 ends the run**, the size of the drop matters, and the rest
needs a run of its own: the steps lowered gradually from the top, with
the raise, 4108 at 2.0, 1.5, 1.0, 2.0, 1.0 and 0.9, 5 min each after
phase 2, in `schedules/pv-limit-gradual-2614.toml`. If its 2.0 ends that
run too, a limit lowered below the draw ends a run at any level on
2614, as the user saw: record it, and run once more with 2.5, just
below the draw, to see whether any margin is allowed.

What the run decides for step 2: if 4108 caps when lowered and follows
when raised, it can set the draw, and step 2 is redesigned around it,
with `CLAUDE.md`'s rule that a run sets the draw "never through 4108".
If not, step 2 stands as written, and its rule that the limit is never
changed during a run rests on a measurement.

Needs: heating, `PV002` at No, `PV001` at Yes, and the store well below
`PV006`, as in the cop todo. The same watch as
`schedules/pv-cop-steps-1-0-2-0.toml`.

Record it in `doc/verification/`, and what it changes in the 4108 section
of `doc/pv-control.md`, `Readme.md`'s line on `HeatPumpPowerLimit`, and
its `note` in `data/navigator-10-targets.tsv`.

## Step 2: 4108 set once per schedule, not per phase

The format change:

- **A top-level `limit`**, optional, written once before the drive's first
  command, so that it stands before the start, the case measured best (a
  limit of 1.0 to 1.5 before the start capped the run after the start
  program). It is in the range -1.0 or 1.0 to 4. Below 1.0 the run ends
  (step 1 confirms where). The finals reset 4108 to -1.0 only when the
  schedule set it.
- **Without `limit`**, the drive never writes 4108. It refuses to send its
  first command until a round has read 4108 at -1.0, so that a limit
  someone else left cannot cap the run unseen. If a limit turns up during
  the run, the watch records it.
- **The check that the phases honor the limit**: with `limit` set, every
  `pv` phase's target draw, `pv` less 0.25, is at or below it. A phase
  that aims above the cap is refused with its index and both numbers. A
  `Constant` 74 above +0.25 pushes to the top by design. Allow it, since
  the cap is then the point, but say so in the Haddock. If step 1 shows
  that a draw above a lowered limit ends the run, the check is all the
  more needed, and so is the rule that `limit` is written before the
  start and never changed during the run.
- **The same check on every change of phases through `--control`**,
  against the running schedule's `limit`. It is one function of the limit
  and the phases, called by the file's parse and by a change's
  acceptance, so the two cannot differ. A refused change gets a
  `steerRefusal` case, naming the phase and both numbers. It goes into
  the `steer` line and the reply like the refusals there now, and the
  running phases stay as they were.
- **A `--control` change may not carry `limit`**: changing the limit
  during the run is exactly what step 1 tests and the rule forbids.

What it touches:

- `IDM.Navigator.Schedule`: `phaseLimit` goes, `finalLimit` becomes the
  schedule's `Maybe` limit. Update the header and `app/drive/Main.hs`'s
  Description.
- `Schedule.Parse`: the top-level key and the check. A phase's `limit` is
  refused, with the reason, so that an old schedule fails loudly.
- `Schedule.Step`: `commands` no longer writes 4108, the first round
  writes it once, and `finalCommands` writes it only when it was set.
  The guard on -1.0 goes where the first command is decided.
- `Schedule.Log`: a phase line has no `limit`. A capture written before
  the change still has to parse. Check whether `idm-runtable` reads a
  phase's `limit` or reads the 4108 writes from the command lines, and
  keep old captures readable either way. A test with a line from an old
  capture covers this.
- `schedules/*.toml`: drop every phase's `limit` and every final's.
  `pv-limit-1-0.toml` becomes a top-level `limit = 1.0`.
- Tests, `Changelog.md` under "Unreleased" (`idm-drive`'s input changes),
  and `CLAUDE.md`'s sentence on 4108 ("never through 4108, which it leaves
  at -1.0"), which allows a cap set once.

Timing: wait until the current run of
`the-cop-against-the-draw-in-pv-runs-at-stepped-levels` has
ended. A rebuilt `idm-drive` refuses every schedule and `--control`
change that still has a phase's `limit`, so that todo's schedules have to
change in the same commit.

## Step 3: the clamp at +0.1 to +0.4, with `IV017` at 1.0

Today a `pv` phase writes `74 = clamp(pv − 4122, min, max)`, at +0.15 to
+0.35 around the +0.25 the controller holds. With the error
`e = (pv − 0.25) − draw`, that is `0.25 + clamp(e, −0.1, +0.1)`. The
speed changes at a rate proportional to `74 − 0.25`, so the clamp limits
how fast the draw follows a step. A fixed clamp already depends on the
error: within the band 74 is the export, and only a large error is
clamped. The lower bound has to stay above 0, because a mean of 74 below
0 ends the run
(`doc/verification/2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run.md`).
So a step down can be at most 0.25 − `min` fast.

Decided: `min` 0.1 and `max` 0.4, with `IV017` at 1.0, set at the
display. Everything else is already measured at `IV017` 1.0:

- the clamp at ±0.1 settled at every level from 1.0 to 2.0 kW of PV;
- unclamped, 74 settled at a steady PV, within +0.21 to +0.30;
- a constant +0.1 held a run at the floor for 45 minutes.

A band of ±0.15 lies between them, with no new code, and steps 1.5 times
as fast as ±0.1. The first step run on it reads how long a 1.0 kW step
takes to settle, up and down, and whether the draw overshoots. That
reading goes into `doc/verification/`, and what it changes into
`doc/pv-control.md`, "What sets the speed".

Locked in on 2026-12-20. The cop todo's run 1 tried `IV017` at 2.0 with
the clamp at ±0.1: the draw swung about every 45 s, 0.72 to 1.26 kW at
1.0 and 1.66 to 2.28 at 2.0, and did not die down within a step
(`doc/verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md`). The user set `IV017` to 1.0 after it, and that todo's
schedule now has +0.1 to +0.4.

### Considered: `IV017` at 2.0 or 5.0, and a clamp that narrows to ±0.05

That is, wide far from the target and +0.2 to +0.3 near it. Not taken,
for three reasons:

- At 5.0 the clamp at ±0.1 bounded the swing, 0.4 to 0.5 kW, but did
  not damp it
  (`doc/verification/2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md`).
- The swing comes from the feed's lag of about 10 s and from the gain,
  and it happens near the target, where a band of ±0.05 only makes it
  smaller.
- It needs a new `Surplus` variant, and its behavior at 2.0 or 5.0 is
  measured nowhere.

`IV017` at 1.0 removes the cause and needs no code. Revisit this only if
1.0 proves too slow for a consumer, idm-manager's included.
