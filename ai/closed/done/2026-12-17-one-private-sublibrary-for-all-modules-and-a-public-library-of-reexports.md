# One private sublibrary for all modules, and a public library of re-exports

A todo since 2026-12-17, from the design review of that day; Dominik
agreed. It reverses M4 of `review-of-modularity-and-types-with-four-defects`,
which moved the hold's types into `internal` so that the tests reach them.

`internal`'s boundary is "what the tests reach", and it splits types from
their homes: `Web.Types` holds `Failure`/`Ending` (home `Connection`),
`Entry`/`Renewal`/`Leave`/`LevelSent` (home `Level`) and `UserLevel`
(home `Status`), and `Writability` is a module of its own for the same
reason. Meanwhile `Rounds.Core`, `Client.Internal`, `Change` and
`Connection` stay hidden from the tests.

Change: every module of `core`, `internal` and the library in one private
sublibrary, which the test suite depends on; the public library only
`reexported-modules`, the hidden ones left out. `Web.Types` and
`Writability` fold back into their homes. Keep `capture`, `schedule`,
`runtable` and `cli` as they are unless the split stops paying; the
`idm-modbus.cabal` comments say why each is private.

Cabal and imports only, no logic. Update `CLAUDE.md`'s module list and the
cabal comments.

## Outcome

Done on 2026-12-18. `core`, `internal` and the library's modules are one
private sublibrary `internal`, in `lib/internal` like every other
sublibrary in its own directory, so `transcribe.py` writes
`lib/internal/IDM/Navigator/Target.hs`. The library holds no module: its
`reexported-modules` are the 25 a consumer reached before, less
`IDM.Navigator.Writability`.

`Web.Types` folded back: `SettingId` into `Query`, `UserLevel`,
`OtherLevel` and `otherLevelNumber` into `Status`, `Failure` and `Ending`
into `Connection`, `Entry`, `Renewal`, `Leave`, `Unleavable` and
`LevelSent` into `Level`; `Installer.Core` imports them from `Level`,
`Session` and `Status`. `Writability` folded into `Software`, beside
`writability`, which is a change a consumer sees, in `Changelog.md`.

`internal` exposing every module, a component that depends on it and on
the library uses only `internal` (`-Wunused-packages` says so), so every
component that used `core` before, the test suite, `capture`, `schedule`,
`runtable`, `cli`, `idm-dump`, `idm-drive` and `idm-web`, now depends on
`internal` alone; `idm-write` and the `readme` suite keep to the library.
`IDM.Navigator.Duration` stays out of the library, as it was.
