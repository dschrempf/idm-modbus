# idm-drive

All checked in the code.

## D1. A value has no bound

The decision of 2026-12-13 in
`idm-drive-takes-a-new-value-without-ending-the-run` bounds a value from
outside by "the register's range, which a write enforces already". None of
74, 88 and 4108 has a range: `data/navigator-10-registers.tsv` gives none,
and `data/navigator-10-measured-ranges.tsv` holds only 4122 and 4124.
`encode` checks a range only where one exists (`lib/core/IDM/Navigator/Register.hs:441`).

- `idm-drive --steer SOCKET 'surplus = 100, until = "stop"'` is accepted and
  writes 100 to 74.
- A file's phases are just as unbounded, and so are its finals:
  `--check` passes any finite number.

**Fixed** (2026-12-13): `surplusRange` and `limitRange`, -1 to 4 kW, and
`targetRange`, -1 to 1 kW, in `IDM.Navigator.Schedule`; the parser refuses
a value outside its register's range, in a phase, the finals and a steer,
an export's `pv`, `min` and `max` included, and the step clamps a computed
export to 74's range, which bounds an export with no `min`. A steer of
`surplus = 100` was refused over a real socket.

**Recommendation, as filed.** Bounds for the three registers in
`IDM.Navigator.Schedule.Parse`, applied to the phases, the finals and a
steer alike, so that a bad value is refused when it is parsed and the
`--steer` reply says why. Measured ranges in the table would serve as well,
but each needs a measurement to cite, and 74's and 4108's sensible bounds
are a choice rather than a fact of the controller. The decision in that
todo is to be corrected either way.

## D2. A write that failed counts as done

`step` records a phase's 88 as sent, and its 74 as written, when it answers
the commands, before anything goes out (`lib/schedule/IDM/Navigator/Schedule/Step.hs:307`,
`:337`). `scheduleDrive` ignores what the commands of the round before came
to (`lib/schedule/IDM/Navigator/Schedule/Drive.hs:97`, the `_` argument).

- **Scenario.** A phase's first round writes 88, 4108 and 74 in that order.
  88's write times out and ends the connection, so 4108 and 74 are skipped
  with `no-session`. 88 never goes out in that phase, since only a fresh
  phase writes it. 74 and 4108 wait a full `every`, five minutes in a phase
  of `every = 300`.
- The same happens with an outcome `failed` or `refused` that leaves the
  session standing.
- The comment at `Schedule/Drive.hs:79-84` says a phase's 88 "is not lost";
  that holds only for a round on other software, which is not stepped.

**Fix.** Hand the step what the last commands came to: 88 stays pending
until a write of it is `Sent`, and `currentWrote` moves only when the 74
went out. A check: a phase whose 88 write fails sends 88 again in the next
round, and 74 with it.

## D3. A stalled stdout leaves a drive only SIGKILL stops

- The main thread holds the line lock while `putStrLn` blocks on a full
  pipe (`app/drive/Main.hs:135`).
- The first signal's handler (`lib/idm-modbus/IDM/Navigator/Signals.hs`,
  `once`) ignores further signals, then runs `first`, which writes the
  `signal` line and so waits for that lock. Only after that does it throw
  the `Interruption`, so the interruption never comes.
- Every later SIGINT, SIGTERM and SIGHUP is ignored. SIGKILL is all that
  is left, and it skips the finals: the last 74 and 4108 stay standing.
- `lib/idm-modbus/IDM/Navigator/Drive.hs:192-194` describes this very case,
  "a signal's where stdout is a full pipe", as handled.
- The finals wait on stdout too: `release` reports `Finals` before its first
  write (`Drive.hs:295`), and each write's report before the next write.

**Scenario.** `idm-drive … | less`, with the pager scrolled back, or any
reader that stops reading without closing the pipe.

**Fix, as filed.** Throw the `Interruption` before running `first`, and write the
lines from a thread of their own behind a queue, so that neither a signal
nor the finals wait for stdout. A check: a report that blocks forever,
and a signal, still give the finals.

**Fixed** (2026-12-13), with two departures from the filed fix:

- `first` still runs before the interruption, so that the `signal` line
  keeps its place before the `finals` line, but for `firstLimit`, a
  second, at most.
- `IDM.Navigator.Cli.Output` queues idm-drive's lines and its warnings on
  stderr. A print to stdout is a foreign call no exception interrupts, so
  `killThread` on a stuck printer blocks, and so does GHC's flush of stdout
  at exit: `withOutput` waits 10 s for the queue, says `Dropped` where a
  print still waits, and idm-drive then exits by `exitImmediately`. The
  first build missed this; a run with a full 4 KiB stdout pipe hung after
  SIGTERM until it was killed. With the fix it exits 143, 30 s after the
  SIGTERM: three refused openings of the finals, then the grace.

Checks: a `first` that never returns, a print that never returns with
`Dropped`, and a drive whose reports queue behind one, interrupted in its
second round, writing its finals.

## D4. A `steer` line can follow the `phase` lines it caused

`steered` writes the `steer` line after `steerWith` has returned
(`app/drive/Main.hs:161-162`). A round can step in between and write its
`phase` lines first. `lib/schedule/IDM/Navigator/Schedule/Log.hs:31-33` says
they follow it. The window is short, but the steering can come in the middle
of a round's reads.

**Fix.** Write the line inside `steerWith`'s `modifyMVar`, or before the
phases are handed over.

## D5. "accepted" promises less than it says

- A steer accepted just before a signal never takes effect, and the reply
  cannot say so.
- A second steer before the next round replaces the first, as
  `IDM.Navigator.Schedule.Step.steer` documents; both were answered
  "accepted".
- A steer whose phases are all over on arrival ends the schedule at once and
  writes the finals: `until = "start"` after the start, or an `after-start`
  already passed. Ending a run with the finals is what the steering exists
  to avoid. It is tested as intended ("a phase steered in checks its end in
  its first round, and its last end ends the schedule", `test/Schedule.hs`).

**Recommendation.** Refuse a steer whose last phase would end on arrival,
judged by `advance` on the current progress and the last round's instant;
and say in the reply that the phases begin "from the next round, unless
another steer or the drive's end comes first".

## D6. Nits

- `withControl` checks for the path, then binds
  (`lib/schedule/IDM/Navigator/Schedule/Control.hs:204-208`). A drive that
  binds in between makes the other's error a raw `EADDRINUSE`, not
  `PathTaken`'s message.
- The signal handlers are installed after the socket's
  (`app/drive/Main.hs:141-144`): a signal in that window kills the drive
  without removing the socket's file, and the next start refuses the path.
