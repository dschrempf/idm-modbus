# Detect a 20101 outage in the library

A todo since 2026-12-10. While the display has lost the central unit,
notice 20101, Modbus and the web answer every request with what they
answered before it, status `ok`, for 270 to 280 s, about four times a day
(`doc/verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md`).
A `Sample` then claims a reading it is not. `idm-drive`'s step computes
74 from a frozen 4122, a PV loop in idm-manager would too, and a write's
read-back confirms only the display's copy. idm-manager needs this before
it trusts a round.

1. **Find what says so**, reading only, with a watch running across a
   20101, about one every six hours: the alarm codes 1950 to 1958 and
   1004 over Modbus; over the web the `current` of `notification`
   `overview`, which `idm-web --status` reads, and whether its answer
   freezes as the others did. Record it as a measurement.
2. **Design how a round says so**, to be raised with Dominik before
   building: a channel's own flag where step 1 finds one, else every
   float of a round repeating the round before raw for raw, which a
   single temperature does now and then outside an outage. Whether a
   round in an outage is a failure, a `NoValue`, or marked beside its
   samples; and what `IDM.Navigator.Drive` does then, write nothing or
   the finals.
3. **Whether a write during an outage reaches the central unit**: a write
   to 4108, volatile, in one, and a read after it ends; only once 1 or 2
   can tell an outage while it stands.

## Where it stands

Step 1 started on 2026-12-11 at 08:30, with three captures beside each
other, to run across at least one 20101:

- `captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`, every
  10 s: 1950 to 1958, 1004, and the registers of the todos on 1756, 1682,
  4124 and the quick setback;
- `captures/navigator-10-webwatch-20.24-2608-2026-12-11-0835.jsonl`,
  `--watch 30 --reason 4768 4782`;
- `captures/navigator-10-status-20.24-2608-2026-12-11-0830.log`,
  `idm-web --status` once a minute, stopping after two refused PINs in a
  row.

Of its first four runs, the one at 08:33:08 had the PIN refused,
`{"authorized":false}`, with the right PIN, while the webwatch held a
session; the runs before and after it entered. Whether a second session
causes it is open; repeated wrong entries may block the input for a while
(note `web-backend-and-captures`), hence the stop.
