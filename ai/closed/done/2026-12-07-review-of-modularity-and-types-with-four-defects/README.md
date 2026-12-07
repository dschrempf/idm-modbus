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

Closed on 2026-12-07: every item is built, in worktrees, one commit per item,
each building and passing. B1 to B11, M1 to M6, T1 to T14, C2 to C7, O1 and
O4 to O6 first, then what [left-open.md](left-open.md) held: O2 (1cf2058),
N1 (6a4c041), and C1 with O3 (9f86133 to f0743e6). What the build found
moved to entries of its own, which left-open.md names. Its
answer to whether the fixes hold on the machine is the next run of
`pv-control-of-74-and-88`, whose
`next-run-tries-the-review-fixes-and-the-link.md` lists what to watch for.

Where the build went past a proposal:

- B2: `afterTry` also records a try that sent nothing as `Unentered`, since
  `decide` would otherwise take a Fachmann level read after it for a late
  entry of its own and renew it.
- M4: the hold's decisions need seven web types and `holding` needs
  `Link.Core`, so all of them moved into the private sublibrary `internal`,
  re-exported from their old modules.
- T3: `NotWritableOn`, since `NotWritable` is a `Refusal` already.
- M6: a missing maximum is `Infinity`, so `Range` keeps both bounds.
- T13: one `error`, which N1 removes.
- N1: `Failure` is indexed by its `Direction`, a GADT, rather than split
  into a read's type and a write's, decided by the owner: a read's failure
  holds no echo and a write's no count, and a failure shows as before, so
  no capture changes. A consumer naming it needs `DataKinds`, and matching
  it in a local binding `GADTs`.
- C1: the checks print grouped by layer; `test/FakeController.hs` is the one
  home of the `State` controller rounds and drives share, and
  `test/Support.hs` holds what several groups share.
- T12: a monotonic instant is a `NominalDiffTime` too, since an unspecified
  origin; a link's `idleLimit` is a `Maybe`, as the web's "never" was
  `1 / 0`; a schedule's round and the executables' periods stay whole
  seconds. CLAUDE.md gained a convention for it, to confirm.

What the review found, as it stood at `4afb2e5`. The layering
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

## Order of what remains

None. N1 and O2 were built side by side, then C1 with O3 alone. What the build found is in
[left-open.md](left-open.md), each item with the entry it moved to.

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
- [left-open.md](left-open.md): what remained after the first build, N1,
  decided while building, and what the build found, with where each went.
