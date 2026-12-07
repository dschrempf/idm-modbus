# Modularity

What makes the next change cost more than it should. The change-scenario
reviewer walked eight changes through the code; what it found smooth is in the
README.

**M1 `round-loop-in-three-copies`.** Three reviewers. The loop that runs needs
once per period exists in `Rounds.hs:181-240`, `Web/Rounds.hs:137-184` and
`Drive.hs:189-210`. `NeedOn`, `need`, `needEvery`, `dueAt`, `needed`, `handOver`
and `roundsWith` are the same in the two rounds but for the key (`Register` by
address, `Query` by `Eq`). `Every` (7e4c9b0) had to go into all three. Beside
it:

- `rounds` differs by channel: Modbus `rounds` takes `IO Session` and opens a
  link of its own, web `rounds` takes a `LinkOn`. A Modbus recorder beside a
  drive has to find `roundsWith (roundRequestsOn link)`.
- Both `roundsWith` sleep with a real `threadDelay`, where `Drive` injects
  `sleepFor`, so a round's cadence cannot be checked on a fake clock.
- The round events differ by shape. Modbus flattens the link's events into
  `ReadDone | Opened | NotOpened | Dropped | Retired`, through `fromLink`. The
  web wraps them, `AskDone | LinkDid`, and the hold names its wrapper
  `HoldLink`. `Web.Rounds` says "its names are those of `IDM.Navigator.Rounds`",
  which its events are not. A consumer logging both channels writes two handlers
  for one thing.

Kept apart rightly: `readRound` (a Modbus round stops on a loss, a web round
goes on), `AskedOn`, `Sample` vs `[Value]`.

Proposal: a hidden `IDM.Navigator.Rounds.Core`, as `Link.Core`, with a generic
need over a request key, `dueAt`, `needed` with a key projection, and one tick
loop with an injected sleep that `Drive` runs too. Both `rounds` take a link.
Both channels' events are `ReadDone … | LinkDid (LinkEventOn …)`. A medium
refactor, about 80 lines fewer, the checks unchanged but for the events' names.
Do it before T1 and T3 of [types.md](types.md), which change the same events.

**M2 `targets-pipeline-needs-the-pdf-and-checks-too-little`.** Two reviewers on
the first point. Adding a target is the next code change
(`what-glt-requests-1710-1712-1713-do-unsettled`).

1. `tools/transcribe.py:808-821` needs the manual PDF, a positional argument run
   through `pdftotext`, before it writes `Target.hs`. `manual/` is ignored by
   git. A worktree, where a sub-agent works, and anyone without the PDF cannot
   add a target, a measured enum or a gltmon join. The script already loads the
   old `registers.tsv` as `previous`. Proposal: make the manual optional, and
   carry its rows and the manual's enums over from the TSVs without it. About 40
   lines; a `--targets` mode that only writes `Target.hs` is about 15.
2. `targets.tsv` and `Target.hs` can drift unnoticed: the suite checks each
   constructor against the table (`test/Main.hs:715-724`), not against
   `targets.tsv`. A row added without running the script passes. Proposal: a
   check that reads `targets.tsv`, as `phasesWrittenBack` reads `schedules/`.
   About 10 lines.
3. A target is pinned by address only. A new revision, or a width measured anew
   as at 1072 and 4112, can replace the row at a target's address. The
   constructor then follows the new name and datatype silently, and `costAt`
   catches only a change of cost. Proposal: a name or datatype column in
   `targets.tsv`, refused on a mismatch, which forces the re-test CLAUDE.md asks
   for. About 5 lines.
4. The 1710 todo wants its answers "in the Haddock of the targets", but the
   script writes each constructor's comment from name and unit only, and
   `Target.hs` is not edited by hand. Decided 2026-12-07: a `note` column,
   written by hand, rendered into the Haddock. About 5 lines.

**M3 `idm-drive-step-glue-in-the-executable-and-unchecked`.** Reported, the code
read. `app/drive/Main.hs:117-177` decides when the schedule steps (`stepping`,
only on a writable session) and what it sees (`observation`: 1100's send time,
the readings of 1100 and 4122). `Schedule/Log.hs:17-19` documents the first as
part of the log's meaning: a phase's 88 waits for a round that can write. No
check reaches the two together. `step` is checked pure and `driveWith` with
made-up steps. A refactor that drops the guard, or stamps `observedAt` at the
step's time, passes every check. Proposal: move `stepping` and `observation`
into `schedule`, as a `scheduleDrive :: Schedule -> … -> DriveOn v Done`, and
check a two-phase schedule through `driveWith` on the `rig` fake, with a round
without a session that holds back 88. 1 to 2 h.

**M4 `test-only-exports-in-the-public-surface`.** Read.
`holding :: Maybe s -> LinkState s e` (`Link/Core.hs:148`, exported from both
links) lets a consumer hand a link a session it keeps, and use it beside the
lock. Its requests then interleave on the socket, which the link exists to
prevent. Only the tests build `holding (Just _)`. `Web.Fachmann` exports its
decisions, `Writability`, `Tries`, `Since`, `Holding`, `Decision`, `decide`,
`Attempt`, `attempt`, `afterTry`, `Claim`, `claimAfter` and `nextDue`, for the
tests alone. `app/web` uses `maxTries`, and `Untaken` stays public because
`Change` carries it. Elsewhere the package keeps what only the tests need in a
private sublibrary (`core`, `cli`). Decided 2026-12-07: `newLink` takes no
state. The hold's decisions and `holding` move into a new private sublibrary,
which the test suite reaches, as `core` and `cli` are reached.

**M5 `query-read-fence-not-in-types`.** Reported. `Web.hs:184-201`: `queryJSON`
writes the command as a free string. "Reads only" holds because no `Query`
constructor is a write, and nothing checks it. Proposal:
`data Command = Overview | Detail | Traverse`, the one way to build a request,
so that no new `Query` can render `save`. About 10 lines.

**M6 `measured-ranges-beside-the-manuals`.** Decided 2026-12-07. 4122
(`Elektrische Gesamtleistung Wärmepumpe`) documents no range, so its -1 decodes
to `NoValueOr`. It read -1.0 twice in about 6300 reads in the captures, both in
the restart of `doc/verification/2026-11-07-restart.md`, and a draw cannot be -1
kW. Only `drawOf` (`Schedule/Step.hs:66-71`) knows it; idm-manager would have to
guess again. Build: a hand-written input of measured ranges, address, minimum,
maximum and evidence, as `navigator-10-measured-enums.tsv` is for codes.
`transcribe.py` reads it and refuses a row that contradicts the manual's range.
`decode` then gives `NoValue` at 4122, and `drawOf` loses its special case. Its
rows cite a measurement in `doc/verification/`, which `doc/registers.md` names;
CLAUDE.md lists the input among the hand-written ones. Small to moderate.
