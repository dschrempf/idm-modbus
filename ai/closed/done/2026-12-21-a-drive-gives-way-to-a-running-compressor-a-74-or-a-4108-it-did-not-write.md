# A drive gives way to a running compressor, a 74 or a 4108 it did not write

## Outcome

Built on 2026-12-22 with step 2 of the 4108 todo, as designed below. How
it settled what the design left open:

- A round that misses 1100, 74 or 4108 is not stepped, so it writes
  nothing: the drive's own 74 would be a sign to the next round.
- A command an exception interrupted counts as one that may have reached
  the controller, so the finals go out after it.
- 4108's -1.0 decodes as `NoValueOr`, since the table has no range for it,
  and counts as read.
- 74 and 4108 are read by their targets' registers, not by a name of their
  own in `IDM.Navigator.Named`, which would state the address twice.
- Without finals, `idm-drive` ignores the signals and closes the steering
  itself once the drive returned.

A run whose drives each took over from one ended with SIGKILL, as on
2026-11-11, goes through `--steer` now. The exception under "Open" is in
step 3 of the 4108 todo.

## Why

The user, on 2026-12-21: a later run gives way to one already going.
The first draft of step 2's guard in the todo
`set-the-draw-through-4108-above-1-0-kw-and-74-below-4108-outside-a-pv-run-next`
looked at 4108 alone, and missed a run that sets no limit: a writer of
74 alone, or a run the controller requested itself, leaves 4108 at
-1.0. The user wants those covered too: a PV run started on such a
machine is no use as a measurement anyway. This note holds the guard's
design, all three signs; it is built with that step 2, and needs no run
on the machine.

## Decided on 2026-12-22

- **The signs, at the start only.** The first round that read 1100, 74
  and 4108 decides; a round missing one of them decides nothing, as a
  round without 1100 changes nothing in `Schedule.Step` now. A sign is:
  - 1100 reading `CompressorOn`;
  - 74 above 0. A value at or below 0 starts nothing, and covers the
    finals' -0.5 and a restart's 0.0; a positive 74 a dead consumer
    left starts a charge again 60 minutes after each stop at the
    store's maximum (target 74's `note`);
  - 4108 other than -1.0, its default at rest and in every mode
    (`doc/registers.md`, "4108 to 4114, the power limits"). It is
    volatile, so a restart clears a limit a dead consumer left.
- **Giving way is exiting, not waiting.** Nothing starts `idm-drive`
  unattended, so a person is there to start it again; a limit a dead
  consumer left stands until a restart, so a wait could be endless; and
  a waiting drive would take the other run's stop for its own, as
  `Schedule.Step.step` takes the first `CompressorOn` as the start and
  the next `CompressorOff` as the stop. Exiting also leaves the phases'
  timing as it is: a `for` counts from its phase's first round, an
  `after-start` from the start, and nothing from the clock.
- **No finals after giving way.** `IDM.Navigator.Drive` writes the
  finals on every exit, which would overwrite the 74 and the 4108 of the
  other writer. It changes to write them only once a command of the drive may
  have reached the controller: an `Outcome` `Sent`, or a failure other
  than `Unsent`. A drive that wrote nothing has nothing to release. That
  holds for every exit, a signal before the first write included.
  `IDM.Navigator.Drive` is in the library's exports, so it goes into
  `Changelog.md`. Rejected: a read in `idm-drive` before the drive
  begins, which leaves `Drive` as it is but reads the same registers
  twice.
- **What says so.** A `Done` `GaveWay`, with each sign and the value it
  read; the capture's `end` line spells it with a new `why`, an
  `EndWhy`, so that old captures still parse. `idm-drive` prints the
  signs to stderr and exits non-zero.
- **The reads.** 74 and 4108 join `observedRegisters` (4108 as a
  `heatPumpPowerLimit` in `IDM.Navigator.Named`), and the `Observation`
  gets both, every round, so that a capture shows a write of someone
  else's during the run. "1100 and 4122" becomes "1100, 4122, 74 and
  4108" in `lib/cli/IDM/Navigator/Cli/Drive.hs` (the help),
  `Schedule.Drive`'s Haddocks and `Schedule`'s `scheduleWatch`; a
  schedule's `watch` that names 74 or 4108 then overlaps the drive's
  own reads, which the build settles.
- **Tests**: a first round with each sign, alone, ends the drive with
  `GaveWay` and sends nothing, finals included; a round missing one of
  the three reads decides nothing; a first round without a sign runs
  the schedule as now; a drive interrupted before its first write sends
  no finals, one interrupted after it does; the `end` line round-trips.

## Open

- **Signs during the run**, decided against for now on 2026-12-22: the
  capture records 74 and 4108 every round, so someone else's write is
  seen afterwards. Acting on one would take:
  - a comparison of each read with the drive's last value, which misses
    a write that lands between a round's reads and the drive's write
    after them;
  - after a write whose delivery is unknown, either value as the
    drive's own;
  - a restart told apart, which resets 74 to 0 and 4108 to -1.0;
  - a rule for the finals then: none leaves the drive's own limit
    standing where the other writer wrote only 74, all of them overwrite
    the other's values, and only those still holding the drive's value
    is a read and a write that cannot be made one.

  1100 cannot tell either whose run it is, so a heating run the
  controller starts during a PV run stays unseen.

- **The exception the user can imagine**: a PV run that takes over
  ordinary operation, to raise or lower the draw of a heating run the
  controller requested; a schedule key would let it in. It waits for
  step 3 of the 4108 todo, 4108 outside a PV run, which needs the
  machine.
