# Review for idm-manager: design and defects

## What this is

A review of the whole repository on 2026-12-05, at `6eb77e8`, aimed at
making the package the basis of idm-manager, the manager that decides when
the heat pump runs. Its plans are the notes
`manager-inputs-outputs-and-algorithm-sketches` and
`record-every-input-before-controlling` in that repository: a long-running
service that records both channels at several rates, and writes 74 (and later
1710, 1712, 1713) under leases that expire.

Four reviews ran beside a read of the library: the Modbus stack, the web
stack, the executables with the tools and tests, and a throwaway consumer
written against the public library only. Each finding below names whether it
was reproduced, checked by reading the code path, or only reported.

## Where it stands

On 2026-12-05 the defects of [defects.md](defects.md) were fixed, each in a
commit of its own, and D1 removed M4. The sdist and the bounds of
[tests-and-packaging.md](tests-and-packaging.md) are fixed too. Each
defect's **Status** names its commit. None of the fixes ran on the machine;
the next PV run is their first. What is left of them is the note
`loose-ends-of-the-review-fixes`.

D1, the link, is done (c06ee29 to 1dd868a), but for one departure that
`loose-ends-of-the-review-fixes` puts to a decision: a session still leaves
the link. D2 to D10 are untouched.

The library is sound below the session: framing, decoding, the write
decision and the version guard are well separated and tested against fakes.
The gaps for a consumer are all above it. The loop that owns a connection
exists twice in the library (`Rounds.rounds`, `Drive.driveWith`) and once more
in `app/web/Main.hs`, and none of them can be shared. So a consumer has to
write its own loop, which is the part of the package hardest to get right.

## Recommended order

1. Done: **the safety defects** of [defects.md](defects.md), M1, W1 and
   W2, with D3 of [design.md](design.md), their shared cause.
2. Done: **D1, the link**, which owns a session per channel and serializes every
   request through it. `Rounds` and `Drive` become its clients. It settles
   defects M4 and M5 by construction.
3. **D2, the web side** to the same shape, with the Fachmann hold in the
   library. That makes `idm-drive-reads-the-web-watch-too` a composition.
4. **D5, `Drive` for a service** and D4, rates per need. With D1, this answers
   `idm-drive-takes-a-new-value-without-ending-the-run`.
5. **D6, captures into a private sublibrary**, with the tests that then
   become possible ([tests-and-packaging.md](tests-and-packaging.md)).
6. The rest, as convenient.

## Decided

All three on 2026-12-05.

1. **The manager's recording format is idm-manager's.** The capture formats
   of this package's executables stay here, as evidence; D6 moves them into
   a private sublibrary, where they can be tested. A consumer gets what a
   record needs to round-trip: raw bytes, the software, `exceptionCode`, and
   an access-free `toWire` (D8).
2. **A writer's expiry is the manager's; the library exports the finals.**
   The finals are what `Drive` writes on every exit it sees: 74 to -0.5, 88
   to 0 and 4108 to -1 in `idm-drive`'s schedules. A lease, in the manager's
   `outputs.md`, is a value with an expiry, so that a manager that dies
   leaves the controller in charge. The controller has no expiry of its own
   and keeps 74 until a restart, so the process has to do it. It rewrites
   the value while the lease runs, and writes the release value when the
   lease lapses or the process exits. The library exports the finals, the
   writes on exit with their retries, as a function the manager calls on its
   way out (D5).
3. **Two parts of a program share one connection through a lock, grafted
   carefully.** A `Session` is one Modbus TCP connection. The manager wants a
   recorder and a writer in one process. If both used one `Session` from
   their own threads, their requests would interleave on the socket and end
   the connection. If each opened its own, the controller would have two
   clients, each pacing only itself, which is what stalls it. So one
   session sits behind an `MVar`, and every request goes through it. D1 of
   [design.md](design.md) says what "carefully" means and the order of the
   graft.

## Files

- [design.md](design.md): separation of concerns, D1 to D10, with the
  layering proposed.
- [defects.md](defects.md): bugs and risks by channel, each with its
  scenario.
- [tests-and-packaging.md](tests-and-packaging.md): the sdist, the suite's
  diagnostics, the invariants it does not check, the bounds.
- [consumer-sketch.md](consumer-sketch.md): what the throwaway consumer hit,
  and what it could not express.
