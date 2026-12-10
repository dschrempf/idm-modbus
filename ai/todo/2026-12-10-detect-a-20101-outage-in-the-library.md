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
