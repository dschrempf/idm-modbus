# Review of modularity and types, with four defects

## What this is

A review of the whole repository on 2026-12-07, at `4afb2e5`, two days after
`review-for-idm-manager-design-and-defects` and the close of
`what-idm-manager-needs-from-the-library`, whose design items were all built
since. Its emphasis: design, separation of concerns and modularity, so that the
project is easy to drive forward, and whether the data types are clear, well
named, documented and adequate to the problem.

Six reviews ran in parallel, each told what the earlier review decided and
fixed: the Modbus stack below the link; the link, rounds, drive, signals and
Fachmann hold; the web protocol stack and the captures; the executables,
schedule, cabal, tests and tools; the public vocabulary as a whole; and eight
change scenarios walked through the code. Every finding marked important was
checked again by reading the code; the defects say which others were. The suite
passed; the machine was not contacted.

## Where it stands

Nothing is fixed yet; every question is answered (Decided, below). The layering
holds. Framing, decoding, the write decision, the version guard, the cost index
and `Writable` were found sound by every reviewer who reached them, and no fix
of the earlier review has come back. The idm-manager sketch of the change
scenarios needs no hidden module.

What the review found falls into five groups:

- **Four defects**, all on the web side or its edge: B1 to B4 of
  [defects.md](defects.md). One makes a graph read end the session; one lets the
  hold claim a level it may not have entered; one can block the web link for
  minutes; one authorizes a `save` to a setting id nobody checked after an
  update. Six minor ones follow, B5 to B10.
- **Duplication:** the loop of rounds exists three times (M1). It is the one
  piece of the D1/D2 work not factored like `Link.Core`.
- **Failures said as text, or said ambiguously:** the opening's failure is
  `Text` (T1, found by three reviewers independently); the web's `Failure` and
  `Ending` reuse the Modbus names for other things (T2); a skip does not say
  which software (T3).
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
   - B11, a web round that stops on no session;
   - B1 and B7, small.
2. **B4 before the controller's next update,** since only an update makes it
   bite. The fuller fix is recommended: a TSV of setting ids that the
   transcription checks.
3. **M2, with its note column, before adding target 1710**
   (`what-glt-requests-1710-1712-1713-do-unsettled`).
4. **The API series, before idm-manager builds on it,** each item with its
   Changelog entry:
   - M1, then T1, T3 and T8, which change the same events;
   - T12, durations as `NominalDiffTime`;
   - T13, the unread version typed exactly;
   - T14, `presentOnReference`;
   - M4, the test-only exports into a private sublibrary.
5. **M6, the measured ranges,** with 4122's.
6. **The rest as convenient.** C1 goes with O3, and M3 with C3.

## Decided

All on 2026-12-07, each as recommended, but for 9 and 10.

1. **B7:** `idm-drive` warns on stderr when its session runs other software, as
   `idm-dump` and `idm-web` do, and runs on.
2. **M2.4:** a `note` column in `data/navigator-10-targets.tsv`, written by
   hand, which `transcribe.py` renders into the constructor's Haddock. What the
   machine showed for a target goes there and into the Readme.
3. **M4:** the Fachmann hold's decisions, and `holding`, move into a new private
   sublibrary, which the test suite reaches. `newLink` takes no state.
4. **B11:** a web round stops at a query that found no session, as a Modbus
   round does.
5. **One table:** the Navigator 2.0, or two softwares side by side, is not in
   scope. The headers of `Client` and `Web.Session` say that a session judges
   against the one table (O6). A `Table` value is passed once a second table is
   real.
6. **An update stops a deployed service's writes until it is rebuilt,** and
   stays so: that is the guard working, and the controller falls back to its own
   settings. To do: write the consequence into idm-manager's notes, in a commit
   there, so that its operation plans for it.
7. **4122's -1:** a hand-written input of measured ranges, M6, so that `decode`
   gives `NoValue` for every consumer, and `drawOf` loses its special case.
8. **`present` becomes `presentOnReference`** (T14), its Haddock saying it is
   the reference machine's.
9. **Durations become `NominalDiffTime` now** (T12), before idm-manager builds
   on the API, against the recommendation to wait.
10. **The unread version is typed exactly, on both channels** (T13), against the
    recommendation to keep the documented narrowing.
11. **`Query`'s coverage:** the wording, O2; a read becomes a constructor when a
    consumer needs it.

## Files

- [defects.md](defects.md): B1 to B11, each with its scenario and fix.
- [modularity.md](modularity.md): M1 to M6, the rounds' core, the targets
  pipeline, the drive's glue, the test-only exports, the read fence, the
  measured ranges.
- [types.md](types.md): T1 to T14, the vocabulary as a consumer meets it.
- [checks-and-docs.md](checks-and-docs.md): C1 to C7, the suite and the tools;
  O1 to O6, what drifted in documents and notes.
