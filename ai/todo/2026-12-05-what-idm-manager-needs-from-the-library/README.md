# What idm-manager needs from the library

## What this is

The library work left by `review-for-idm-manager-design-and-defects`, a
review of 2026-12-05 aimed at making this package the basis of idm-manager.
That review's defects are fixed, and of its design items D1 to D3, D7 and
D8 are built (2026-12-06, below). What is left is the rest of the layer a
long-running consumer needs: idm-manager's notes
`record-every-input-before-controlling` (both channels, several rates) and
`manager-inputs-outputs-and-algorithm-sketches` (a writer of 74 under leases
that expire).

The design keeps the review's numbers, so that its commits and notes still
read.

## Built on 2026-12-06

- **D2, the web link**: the hidden `IDM.Navigator.Link.Core`, which both
  links share (e8d65d8); the session leaving the Modbus link for a
  `SessionView` (a446ce3); the send time on a reply and a round's read
  (dd0a780); `IDM.Navigator.Web.Link` (c024259), `IDM.Navigator.Web.Rounds`
  (428f2e0), the public `IDM.Navigator.Web.Fachmann` with `withFachmann`,
  the hold in a thread of its own, linked to the action (b159500); `idm-web`
  on them, its captures unchanged, and `--fachmann` no longer bounds the
  period (9b4b321); the checks, W1 among them (49768c8).
- **D3's reads**: `sampleAgreement` on every `Sample` (f98d2a6).
- **D7**: `DriveSignal` (456cd82), `sessionLink` (79a77a7) and the
  connection (a446ce3, c14cd25) out of reach, the clashing names in the
  module headers (6d21ca9, 68c9e7b).
- **D8**: `exceptionCode` (c67cf28), `toWire` (41bc912), `navigatorPort`
  and `navigatorUnit` (959ec01), the named web settings (e939782). The time
  stays a `ZonedTime`; `zonedTimeToUTC` compares across processes.

None of it has run on the machine.

## Order

1. **Try the link and `withFachmann` on the machine**: an `idm-web --watch
   --fachmann` across a renewal, and an `idm-drive` dry run, whichever run of
   `pv-control-of-74-and-88` comes first.
2. **D9, signals**, next at the desk: nothing waits for it, and every
   writer needs it. `interruptOnSignals` and `ignoreSignals` are still copied
   in `app/drive` and `app/web`.
3. **D5, `Drive` for a service**, and **D4, rates per need**, for Modbus and
   now the web rounds too: the writer and the recorder of idm-manager.
4. **D6, the captures into a private sublibrary**; the web watch and level
   lines are in `app/web` still.
5. Loose ends of D2, as convenient: the web session's end is still a
   `String`; the pure checks of the hold's decisions are still named "a web
   watch …"; a renewal without a gap waits for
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
  what was proposed; the built ones are marked.
- [consumer-sketch.md](consumer-sketch.md): what a throwaway consumer,
  written against the public library on 2026-12-05, hit and could not
  express; each item names the D it feeds.

## Outside this note

- `idm-drive-reads-the-web-watch-too` and
  `idm-drive-takes-a-new-value-without-ending-the-run`, ideas: the
  executables that D2 and D5 would make a composition.
- `what-glt-requests-1710-1712-1713-do-unsettled`: the requests idm-manager
  wants to write later; not targets until measured.
