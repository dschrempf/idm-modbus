# Review of modularity and types, with four defects

## What this is

A review of the whole repository on 2026-12-07, at `4afb2e5`, two days after
`review-for-idm-manager-design-and-defects` and the close of
`what-idm-manager-needs-from-the-library`, whose design items were all built
since. Its emphasis: design, separation of concerns and modularity, so that
the project is easy to drive forward, and whether the data types are clear,
well named, documented and adequate to the problem.

Six reviews ran in parallel, each told what the earlier review decided and
fixed: the Modbus stack below the link; the link, rounds, drive, signals
and Fachmann hold; the web protocol stack and the captures; the
executables, schedule, cabal, tests and tools; the public vocabulary as a
whole; and eight change scenarios walked through the code. Every finding
marked important was checked again by reading the code; the defects say
which others were. The suite passed; the machine was not contacted.

## Where it stands

Nothing is fixed yet. The layering holds. Framing, decoding, the write
decision, the version guard, the cost index and `Writable` were found sound
by every reviewer who reached them, and no fix of the earlier review has
come back. The idm-manager sketch of the change scenarios needs no hidden
module.

What the review found falls into five groups:

- **Four defects**, all on the web side or its edge: B1 to B4 of
  [defects.md](defects.md). One makes a graph read end the session; one lets
  the hold claim a level it may not have entered; one can block the web link
  for minutes; one authorizes a `save` to a setting id nobody checked after
  an update. Six minor ones follow, B5 to B10.
- **Duplication:** the loop of rounds exists three times (M1). It is the one
  piece of the D1/D2 work not factored like `Link.Core`.
- **Failures said as text, or said ambiguously:** the opening's failure is
  `Text` (T1, found by three reviewers independently); the web's `Failure`
  and `Ending` reuse the Modbus names for other things (T2); a skip does not
  say which software (T3).
- **The targets pipeline,** which the next code change, target 1710, runs
  through: it needs the PDF, and checks too little (M2).
- **Small naming and documentation debts,** in [types.md](types.md) and
  [checks-and-docs.md](checks-and-docs.md).

## Recommended order

1. **Before the next run on the machine,** which tries the link and the hold
   (`next-run-tries-the-review-fixes-and-the-link.md` of
   `pv-control-of-74-and-88`), so that it tries the fixes too:
   - B2 with T2, the web failure that says whether the save went out;
   - B3, the bounded close;
   - B5, the drive's gate;
   - B1, small.
2. **B4 before the controller's next update,** since only an update makes it
   bite. The fuller fix is recommended: a TSV of setting ids that the
   transcription checks.
3. **M2 before adding target 1710** (`what-glt-requests-1710-1712-1713-do-unsettled`).
4. **M1, then T1, T3 and T8,** which change the same events, as one series.
5. **The rest as convenient.** C1 goes with O3, and M3 with C3.

## Questions for the owner

Each needs a decision before its item is built; the recommendation comes
first.

1. **B7, `idm-drive` on other software:** warn on stderr (recommended,
   the least change), or end the run at once.
2. **M2.4, a measured note in a target's Haddock:** a `note` column in
   `targets.tsv` (recommended), or the Readme alone.
3. **M4, where the test-only exports go:** a private sublibrary `hold` for
   the Fachmann decisions, with `holding` behind the same wall (recommended),
   or into `core`.
4. **A web round after a query that found no session** goes on to the next
   query (`Web/Rounds.hs:129`). So with the backend unreachable, each query
   of a round is an opening of up to 10 s under the lock: four queries at
   `--watch 10` make rounds of 40 s and more, and as many connection
   attempts. The old `idm-web` did the same. Stop the round on `NoSession`
   alone, as Modbus does; recommended, about one line.
5. **The table as a global** (`Client.hs:59`, `Web/Session.hs:58`,
   `Web.hs:100`, `Capture.hs:99`). A session judges against the one table,
   and `sampleOf` labels any `Register` by `navigator10Enums`, also one a
   consumer built. Is the Navigator 2.0, or two softwares side by side, in
   scope? Recommended: no; say in `Client`'s header that a session judges
   against the one table, and pass a `Table` value once a second one is
   real.
6. **A deployed service stops writing at an update until it is rebuilt.**
   The software is spliced at compile time, and `parseSoftware` takes one
   row. `version-guard.md` of `adapt-to-software-20-24-2608` decided that
   writes refuse with no override, for `idm-write`. New since then: a
   long-running idm-manager stops writing 74 after any overnight update until
   the library is re-checked, rebuilt and redeployed. Recommended: keep it,
   since that is the guard working, and say so in idm-manager's notes. The
   alternative is several rows, one per software re-checked.
7. **4122's -1** is decided private to the schedule (`Schedule/Step.hs:69-73`,
   `drawOf`); a consumer reading 4122 gets `NoValueOr` and must guess again.
   Should a measured range go into the table by hand, as
   `navigator-10-measured-enums.tsv` does for codes, so that `decode` gives
   `NoValue`? Recommended, if the measurement that `drawOf` rests on stands.
8. **One installation's presence in the public `Register`:** `registerPresence`
   and `present` say what the reference machine answered, which is wrong for
   another installation and tells which circuits this one has. Recommended:
   rename `present` to `presentOnReference`, a small change, or move it into
   a map apart from `Register`.
9. **Durations in three representations:** `Int` microseconds (`Patience`,
   `Poll`, `Pace`), `Int` seconds (`Period`, no unit in its name) and
   `Double` seconds (`Reopening`, the link's idle and pause, `HourTurnsIn`).
   A consumer configuring a link, rounds and a drive writes `150000`, `10`
   and `10.0`. Recommended: `NominalDiffTime` throughout, in one mechanical
   series, whenever idm-manager's configuration makes it bite; not before.
10. **The web's `Unread` holds a `Failed Failure`** that `open` narrows,
    documented and not typed, as the fix of M1 of the earlier review, the
    finals on a session whose version read ended, accepted for Modbus. Recommended: keep it so, for symmetry.
11. **`Query`'s coverage:** O2 says "each read the library needs", or the
    circuit, statistic, home, weather and energy-flow reads become
    constructors. Recommended: the wording.

## Files

- [defects.md](defects.md): B1 to B10, each with its scenario and fix.
- [modularity.md](modularity.md): M1 to M5, the rounds' core, the targets
  pipeline, the drive's glue, the test-only exports, the read fence.
- [types.md](types.md): T1 to T11, the vocabulary as a consumer meets it.
- [checks-and-docs.md](checks-and-docs.md): C1 to C7, the suite and the
  tools; O1 to O5, what drifted in documents and notes.
