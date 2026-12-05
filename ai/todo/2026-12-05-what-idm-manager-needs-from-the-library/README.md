# What idm-manager needs from the library

## What this is

The library work left by `review-for-idm-manager-design-and-defects`, a
review of 2026-12-05 aimed at making this package the basis of idm-manager.
That review's defects are fixed, and its first two design items are built:
D1, the link, and D3, an ended version read counted as a failed opening.
What is left is the layer above the session that a long-running consumer
needs: idm-manager's notes `record-every-input-before-controlling` (both
channels, several rates) and `manager-inputs-outputs-and-algorithm-sketches`
(a writer of 74 under leases that expire).

None of it touches the machine but one test in D2. The design keeps the
review's numbers, so that its commits and notes still read.

## Order

1. **D2, the web link**, with the Fachmann hold in the library. It takes along
   the session leaving the Modbus link, a check of the exit leave giving up
   on an unread software (W1), and a test on the machine of whether an entry
   at Fachmann restarts the sixty minutes.
2. **D5, `Drive` for a service**, and **D4, rates per need**: the writer and
   the recorder of idm-manager.
3. **D6, the captures into a private sublibrary**, and the checks of the
   executables' lines against `tools/` that it makes possible.
4. The rest, D3's reads and D7 to D10, as convenient.

## Decided

On 2026-12-05, in the review:

1. **The manager's recording format is idm-manager's.** The capture formats
   of this package's executables stay here, as evidence; D6 moves them into
   a private sublibrary, where they can be tested. A consumer gets what a
   record needs to round-trip: raw bytes, the software, `exceptionCode`, and
   an access-free `toWire` (D8).
2. **A writer's expiry is the manager's; the library exports the finals.**
   The finals are what `Drive` writes on every exit it sees: 74 to -0.5, 88
   to 0 and 4108 to -1 in `idm-drive`'s schedules. The controller has no
   expiry of its own and keeps 74 until a restart, so the process has to do
   it: it rewrites the value while the lease runs, and writes the release
   value when the lease lapses or the process exits. The library exports
   the finals, the writes on exit with their retries, as a function the
   manager calls on its way out (D5).
3. **The session leaves the link: fixed with D2**, not before.

## Files

- [design.md](design.md): D2 to D10, each with what holds now and what is
  proposed.
- [consumer-sketch.md](consumer-sketch.md): what a throwaway consumer,
  written against the public library on 2026-12-05, hit and could not
  express; each item names the D it feeds.

## Outside this note

- `idm-drive-reads-the-web-watch-too` and
  `idm-drive-takes-a-new-value-without-ending-the-run`, ideas: the
  executables that D2 and D5 would make a composition.
- `what-glt-requests-1710-1712-1713-do-unsettled`: the requests idm-manager
  wants to write later; not targets until measured.
