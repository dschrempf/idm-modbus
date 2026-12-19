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

## Done on 2026-12-19

`Rounds.Core` holds the round of both channels, over the key `k`, the
view `v`, the answer `a` and a mark: `AskedOver k v a` (`askedKey`,
`askedTime`, `askedSent`), `RoundOver k v a mark` (`roundReads`,
`roundSession`, `roundMark`), `RoundEventOver`, `RoundRequestsOver`
(`askThrough`, `roundClocks`), and one `readRound`, which takes the
key's projection (`registerAddress`, `id`) and a function that marks
the round. `askedAt`, `restrict`, `needed`, `handOver`, `need`,
`neededRound` and `roundsOver` are there too. Named `…Over`, like
`NeedOver`, so that each channel can export its `…On` synonym beside the
constructors.

The user chose this over keeping two round types and unifying only the
reading: the field names a consumer sees changed, `askedRegister` and
`askedQuery` to `askedKey`, `roundOutage` to `roundMark`, `roundAsked`
to `roundReads`, `readThrough` to `askThrough`; the Changelog says so. A
web round's mark is `()`, and it gains `roundSession`.

The channel modules keep type synonyms and bind the projection in
one-line wrappers (`restrict`, `needed`, `handOver`, `askedAt`, Modbus's
`neededRound`); a class over the key would have dropped those, but its
`Register` instance would have put `Rounds.Core` under `Register` or an
orphan in a channel module. Modbus keeps `Outage`, `outageFrom`, and
`outageOf`, now over the unmarked round through `askedAt`, as is
`roundSample` and `Schedule.Drive.compressorSent`. `Drive.driveWith`
calls `neededRound` with its registers, with no throwaway need, and
builds its requests from `roundRequestsOn`. The web's `needed`/`dueAt`
checks went; `test/Rounds.hs` keeps the one copy.

Behavior: a web round now asks a query given twice once, as a Modbus
round always did. Net: the modules went from 586 to 616 lines, Core's
documentation of the shared types outweighing the copies removed; the
tests lost 9.
