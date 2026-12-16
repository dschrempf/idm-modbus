# Split the large modules, and cut CLAUDE.md's architecture to a module tree

Goal: fewer tokens per session. Two costs dominate:

- `CLAUDE.md` is 29.6 KB (about 7.5k tokens), loaded every session; its
  Architecture section is 19.2 KB of it and restates, module by module,
  what each module's Haddock header says. That is a copy that drifts, so it
  is a single-source-of-truth defect besides a cost.
- A task that touches one concern reads a whole large module: `Web.hs`
  932 lines, `test/Web.hs` 1197, `test/Capture.hs` 783, `app/web/Main.hs`
  569, `test/WebProtocol.hs` 559. Split only where a module has a seam;
  below about 400 lines, leave it.

## 1. CLAUDE.md

Keep: Commands; the one-way flow of the table and that `transcribe.py`
alone writes the TSVs and `Target.hs`; what `captures/`, `manual/` and
`community/` are; the package being interface, not strategy; the wire's
surprises; Conventions. Replace the per-module prose with a tree, one line
per module (its Haddock `Description`), plus the rules that span modules:
which sublibrary is private and why (`core`, `internal`, `capture`,
`schedule`, `runtable`, `cli`), and "read a module's Haddock header before
changing it". The paragraph on the test groups moves to the Haddock of
`test/Main.hs`, where the groups are listed. Target: under 12 KB.

## 2. `IDM.Navigator.Web` (932 lines)

Its export sections are the seams. Leaves first, then the query, which
reads them:

| Module                          | Holds                                                          | ≈ lines |
| ------------------------------- | -------------------------------------------------------------- | ------- |
| `Web.Status`                    | `UserLevel` re-export, `Status`, notifications, the notice log | 170     |
| `Web.Operation`                 | `Operation`, `OperationMode`, `Reason`, `Circuit`, reason bits | 140     |
| `Web.Setting`                   | `Setting`, `SettingValue`, `Choice`, `InfoRow`, entities       | 130     |
| `Web.Redact`                    | `redact`, `redacted`                                           | 80      |
| `Web.Query`                     | `SettingId`, the `n2…` names, `Query`, `Response`, `replyTo`   | 330     |
| `Web` (decision A)              | the protocol's Haddock, re-exports                             | 60      |

`Command` stays private to `Web.Query`, so that a `Query` still cannot
render `save` or `execute`. Every importer inside the package imports the
narrow module.

## 3. Tests

- `test/Web.hs` → `Web/Link.hs` (fake link, `webLinkChecks`, the
  one-at-a-time and reopen checks), `Web/Backend.hs` (`fakeBackend`,
  `backendChecks`), `Web/Hold.hs` (the hold in IO: `Controller`,
  `FakeLock`, `controllerRequests`, its checks). `Web.hs` keeps the group.
- `test/Capture.hs` → `Capture/Lines.hs`, `Capture/Fixtures.hs`,
  `Capture/Walk.hs`, `Capture/Tenacity.hs`, `Capture/Log.hs`, one per
  `…Checks`; the fakes of the walk go with the walk.
- `test/WebProtocol.hs` → `protocolChecks` (340 lines) and `webChecks`
  apart.
- The test layering in `CLAUDE.md` names groups, not files, so it holds.

## 4. Executables and the rest

- `app/web/Main.hs` → `Main.hs` (arguments, `run`, modes) and
  `Report.hs` (`other-modules`: the ~25 `…Text`/`report…` renderers).
- `IDM.Navigator.Capture` (482) → `Capture.Fields` (the JSON helpers
  `Capture.Web` and `Schedule.Log` share: `object`, `field`, `stamp`,
  `hex`, `value`, `number`, `Status`, software), `Capture` the watch,
  scan and widths lines. `capture` is private: no facade.
- `Register.hs` (544): types and decoding/encoding could part
  (`Register.Codec`), but every importer needs both; leave unless a task
  reads it often.
- `Web/Installer.hs` (601): about half is Haddock prose and the hold loop
  is one piece; leave.
- `Schedule/Log` (510), `Runtable` (464), `TCP/Internal` (472): one
  concern each; leave.

## Order

1, 2, 4 (`app/web`, `Capture`), 3. Each step builds, `cabal test` passes,
ormolu runs, and is a commit of its own (`refactor(web): …`). A change to
`IDM.Navigator.Web`'s exports goes into `Changelog.md` only under
decision A's second option.
