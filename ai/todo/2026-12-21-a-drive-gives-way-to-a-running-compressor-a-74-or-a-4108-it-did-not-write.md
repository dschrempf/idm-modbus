# A drive gives way to a running compressor, a 74 or a 4108 it did not write

## Why

The user, on 2026-12-21: a later run gives way to one already going.
Step 2 of the todo
`set-the-draw-through-4108-above-1-0-kw-and-74-below-pre-run-1b-next`
holds the guard on 4108: a drive sends nothing until a round has read
4108 at -1.0. That misses a run that sets no limit: a writer of 74 alone,
or a run the controller requested itself, leaves 4108 at -1.0. The user
wants those covered too: a PV run started on such a machine is no use as
a measurement anyway.

## What to decide, then build

- **The signs.** At the drive's start: the compressor running (1100);
  74 at a value the drive did not write, which needs a rule for what
  counts as idle, since the finals leave -0.5 and a restart 0; 4108 not
  at -1.0. Whether a sign seen during the run, someone else's write to
  74 or 4108, stops the drive too.
- **What giving way is.** Waiting, writing nothing, until the signs
  clear, as the 4108 guard waits; or ending at once, finals and all,
  which would overwrite the other writer's 74 and 4108, so probably
  not the finals.
- **The exception the user can imagine**: a PV run that takes over
  ordinary operation, to raise or lower the draw of a heating run the
  controller requested. That is step 3 of the same todo, 4108 outside a
  PV run; a schedule would say so, a key that lets it in.

It goes with step 2's guard, in `Schedule.Step` where the first command
is decided, with a `SkipWhy` per sign so that the capture says why the
drive waited. Not before pre-run 1b.
