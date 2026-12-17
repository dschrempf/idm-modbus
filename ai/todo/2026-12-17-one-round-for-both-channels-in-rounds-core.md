# One round for both channels, in `Rounds.Core`

A todo since 2026-12-17, from the design review of that day. After
`link-core-reports-a-reply-s-events-so-callers-stop-deriving-sessiondropped`.

`Rounds.hs` and `Web/Rounds.hs`, about 200 lines each, define the same
`AskedOn`, `RoundEventOn`, `RoundRequests`, `roundRequestsOn`,
`readRound`, `roundsWith`, and one-line re-wrappers of `need`,
`needEvery`, `dueAt`, `needed` and `handOver`. Since 2026-12-17 both
`readRound`s stop at a lost session; they differ only in that Modbus
tracks `held` and the outage mark. `Drive.driveWith` repeats
`roundsWith`'s body, rebuilds `RoundRequests` field by field, and builds
a throwaway `need … (const (pure ()))` only to call `needed`. `test/Rounds.hs`
(121-136) and `test/Web.hs` (109-114) check the same `needed`/`dueAt`.

Change: `AskedOn k r v`, `RoundEventOn`, `RoundRequests` and one
`readRound` in `Rounds.Core`; the channel modules keep type synonyms,
Modbus its outage mark. `Drive` reuses one round. One copy of the shared
checks. `askedAt :: RoundOn v -> Address -> Maybe (AskedOn v)` replaces
the three searches by address (`outageOf`, `roundSample`,
`Schedule.Drive.compressorSent`).
