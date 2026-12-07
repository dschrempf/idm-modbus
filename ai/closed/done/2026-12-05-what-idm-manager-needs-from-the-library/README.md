# What idm-manager needs from the library

## What this is

The library work left by `review-for-idm-manager-design-and-defects`, a
review of 2026-12-05 aimed at making this package the basis of idm-manager.
That review fixed its defects and built D1; this note took its other
design items, the rest of the layer a long-running consumer needs: idm-manager's notes
`record-every-input-before-controlling` (both channels, several rates) and
`manager-inputs-outputs-and-algorithm-sketches` (a writer of 74 under leases
that expire).

The design keeps the review's numbers, so that its commits and notes still
read.

## Outcome

Closed on 2026-12-07: every design item is built, and what is left is the
run on the machine, which `pv-control-of-74-and-88` carries in
`next-run-tries-the-review-fixes-and-the-link.md`.

- **2026-12-06.** D2, the web link: the hidden `IDM.Navigator.Link.Core`
  (e8d65d8), the `SessionView` (a446ce3), the send time (dd0a780),
  `IDM.Navigator.Web.Link` (c024259), `IDM.Navigator.Web.Rounds` (428f2e0),
  `withFachmann` (b159500), `idm-web` on them (9b4b321), the checks
  (49768c8). D3's reads, `sampleAgreement` (f98d2a6). D7 (456cd82,
  79a77a7, a446ce3, c14cd25, 6d21ca9, 68c9e7b). D8 (c67cf28, 41bc912,
  959ec01, e939782).
- **2026-12-07.** D9, `IDM.Navigator.Signals` (efb56ed); D5, the step
  handed `[Written]`, `Reopening` and `release` (f2892ae); D4, `Every`
  (7e4c9b0); D6, the private sublibrary `capture` (9df3402). The loose
  ends of D2: the web session's end is a type, `Ending` (961c0ed), and the
  pure checks of the hold are named for it (c66cce7).

A renewal without a gap stays with
`whether-an-entry-at-fachmann-restarts-the-sixty-minutes`.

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
3. **The session leaves the link: fixed with D2**, not before (done,
   a446ce3).
4. **The hold runs in a thread of its own** (2026-12-06): `withFachmann`
   takes the action, so a consumer's reads need not know of the level, and
   the hold keeps its own time.

## Files

- [design.md](design.md): D2 to D10, each with what held on 2026-12-05 and
  what was proposed, and when it was built.
- [consumer-sketch.md](consumer-sketch.md): what a throwaway consumer,
  written against the public library on 2026-12-05, hit and could not
  express; each item names the D it feeds.

## Outside this note

- `idm-drive-reads-the-web-watch-too` and
  `idm-drive-takes-a-new-value-without-ending-the-run`, ideas: the
  executables that D2 and D5 would make a composition.
- `what-glt-requests-1710-1712-1713-do-unsettled`: the requests idm-manager
  wants to write later; not targets until measured.
