# `idm-drive` takes a new value without ending the run

A todo since 2026-12-12, an idea from 2026-12-05 to then. On 2026-12-12 a
PV run, its question answered, ran on at 1.0 kW for the heat, and the draw
could not be changed without ending it: the finals stop the run, and the
next start waits 30 to 60 minutes. Holding a chosen power is a feature in
its own right, not only a way to steer a measurement.

D5, `Drive` for a service, of `what-idm-manager-needs-from-the-library`
builds the library half; it makes the steerable driver interface and
leaves a schedule the measurement, which answers the first question below
for the library but not for this executable. The questions below are
raised with a recommendation before anything is built.

## The problem

A schedule is fixed when `idm-drive` starts, and every exit writes the
finals, 74 at -0.5 among them, which ends a PV run within seconds. The run
of 2026-11-11 (`doc/verification/2026-11-11-the-pv-control-holds-74-at-0-25.md`)
was steered by hand, a value of 74 at a time, and every change was a new
drive taking over from one ended with SIGKILL:

- nine captures for one run, eight of them without an `end` line;
- 4 to 11 s between the last write of one drive and the first of the next,
  and a new session each time;
- a schedule file per step, written during the run; two are kept in
  `schedules/`, the rest live only in the captures' `begin` lines;
- SIGKILL skips the finals by design, so a drive that fails to start leaves
  whatever the last one wrote standing.

Steering by hand found the target of +0.25 in half an hour; a schedule
fixed before would have needed a run per guess. The next runs on 74 will
want it again.

## Where it stands

Built on 2026-12-13 as decided below, and checked without the machine:
the step, the parser, the drive's steering, the socket over a real one,
the lines, and a smoke run against an address where nothing answers.
Step 1 of `review-of-idm-drive-and-the-repository-in-fix-order`, which
the first use waited for, is built: a value is bounded, and a stalled
stdout holds back no finals. The rest of that review, done on 2026-12-14,
changed the steering too: a `steer` line comes before the `phase` lines it
causes, a change whose phases would all end on arrival is refused, and an
accepted one says it begins from the next round, unless another change or
the drive's end comes first. Left: its first use in a run on the machine,
then close this note. A
`steer` mark in `tools/runtable.py` waits until a run shows it is missed.

## Decided (2026-12-13)

- **What it is for.** Changing a planned run when something unforeseen
  happens, in a measurement or a normal PV run alike. A change is a
  person's, recorded in the run's capture, and computes nothing from a
  surplus, a meter or a tariff, so the boundary of `CLAUDE.md` holds; its
  wording, "fixed before the run", widens to say so.
- **Message.** One or more phases in the schedule's keys, which replace the
  current phase and every later one from the next round that steps. The
  parser's rules hold for them as for a file's.
- **Channel.** A Unix socket, opt-in by `--control SOCKET`, mode 0600, its
  path in the `begin` line; `idm-drive --steer SOCKET PHASE...` sends one
  and prints the reply, accepted or refused with why. A `steer` line in the
  stream records the text and the reply.
- **Bounds.** The register's range, which a write enforces already.
  Wrong: none of 74, 88 and 4108 has one (D1 of the review). Corrected
  on 2026-12-13: ranges of `idm-drive`'s own, -1 to 4 kW for 74 and 4108,
  -1 to 1 kW for 88, for a file and a steer alike.
- **Finals.** Fixed by the file; a change cannot touch them.
- **`idm-drive-reads-the-web-watch-too`.** A design of its own; this one
  only adds lines to the stream they share.

## Ways in

- **A socket.** A Unix domain socket beside the drive, its path in the
  `begin` line, taking a value of 74, 88 or 4108, or the next phase. Its
  permissions are the access control.
- **A file.** A phase whose value is read from a file each round, or the
  schedule read again on SIGHUP.
- Either way, a change is an event in the drive's stream, with the value
  and where it came from, so that `runtable.py` lines it up and one capture
  holds the run.

## To settle before building

- **Measurement or interface.** `CLAUDE.md` keeps `idm-drive` a
  measurement because its schedule is fixed before the run. A drive that
  takes values while it runs is a general driver a consumer could steer;
  is that still a measurement, or does it move into the package's interface?
- **Bounds.** What a value from outside may be: the register's range, or
  tighter, per run.
- **The finals.** Unchanged on every exit, or settable too.
- **`idm-drive-reads-the-web-watch-too`.** Both aim at one process and one
  capture per run; one design or two.

## Outcome

Done 2026-12-15. Its first use on the machine: the PV hot water run of
that evening (`captures/navigator-10-drive-20.24-2608-2026-12-15-2055.jsonl`)
took `surplus = 0.15, until = "stop"` through `--steer` 73 minutes into a
charge, while the drive ran on its one session. The `steer` line came at
22:10:55, accepted, the `phase` line it caused 1.7 s later, the first
write of 0.15 0.3 s after that, confirmed, and the run ended on the stop it
was steered to, with the file's finals. No `steer` mark in
`tools/runtable.py` was missed: the 74 column shows the change.
