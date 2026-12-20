# Capture names stated once, and no derived `Show` in a capture

A todo since 2026-12-17, from the design review of that day. Before
`messages-a-person-reads-stated-once`, which builds on its name functions.

A capture is evidence, and `Capture.Fields`' header says its format is
stated once, but writers and parsers list the same names apart:

- the level-change names, `Capture/Web.hs` 175-185 and 202-211;
- in `Schedule/Log.hs`: `entryName` (207-224) and `parseEntry`'s cases
  (268-311), `skipText` (346-350) and 275, `outcomeFields` (456-466) and
  296-306, `EndWhy` (260-264, 302-307), `SteerOutcome` (254-256, 290-295).

`outageText` and `parseLevelText` do it right: one name function, parsed
by `lookup` over the constructors. Apply that everywhere.

`writeOutcome` (`Schedule/Log.hs` 439-445) writes `show f` and `show r`
into the drive file, so renaming a constructor changes the evidence
format; idm-write does the same (`app/write/Main.hs` 64, 89-93). Give each
a name function. The output must not change: the drive and watch fixtures
pin it, and `captures/` must still parse.

## Done on 2026-12-20

Each name a capture line spells is stated once, in a function from the
value to its spelling, and read back by `parseSpelled` (new, in
`Capture.Fields`), which looks up the one value among those a line may
stand for that is spelled as read. A constructor with a payload is a
candidate built from the line's detail, so one lookup covers them all:

- `Capture.Web`: `changeSpelling :: LevelChange -> (String, Maybe String)`,
  the `level` and its `error`, and `changesWith`, the candidates for an
  `error`.
- `Schedule.Log`: `outcomeSpelling`/`outcomesWith`, `steerSpelling`/
  `steersWith`, `endSpelling`/`endsWith`, each the name and its `detail`;
  `deliveryText`, the end of a failed write's detail, which the parser
  strips by the same text; `skipText` over `SkipWhy`, now `Enum` and
  `Bounded`; `outageText` as before, through `parseSpelled`.
- An event's name goes through a private `EntryKind`: `entryKind`,
  `kindName`, `entryName = kindName . entryKind`, and `parseEntry` looks
  the name up over `[minBound ..]` and cases on the kind, so both
  directions are checked for exhaustiveness. The new export `entryNames`
  replaced the test's hand-written list of the sixteen names, a third copy.

`failureText :: Failure d -> String` and `refusalText :: Refusal -> String`
in `Capture.Fields`, beside `endingText`, spell a failure and a refusal in
Haskell's syntax, exactly as the derived `Show` did, each constructor of
`Failure`, `Ending`, `ExceptionCode`, `UnitId`, `TransactionId`,
`Refusal`, `Datatype`, `Value`, `DriveSignal`, `Range` and `Access` named
by hand; only base types (numbers, `String`, `ByteString`, `Bool`) go
through their own `Show`. `writeOutcome` and idm-write's `report` use
them, and idm-dump's line of a failed read, which `show`ed the failure
too. idm-write now depends on `idm-modbus:capture` (not on `internal`),
and its no-session line uses the existing `openFailureText`.

Choices:

- Keep the derived `Show`'s spelling rather than switching the drive's
  detail to words: the note says the output must not change. Rewording
  belongs to `messages-a-person-reads-stated-once`, which can now do it in
  one place, `failureText`/`refusalText`, with a Changelog line.
- Name them `failureText`/`refusalText` in `Capture.Fields`, the names and
  place that todo asks for, so it does not add a second pair; its
  `unreadText` for Modbus and the `T.pack . show` of an `Unread` in
  `Cli.warn`, idm-write's `refusal` and `Capture.modbusViewText` are left
  to it.
- A kind type for `Entry` only: its constructors carry targets, phases and
  versions, so no candidate list can be built from a line before its
  fields are parsed; the others carry strings only, so candidates suffice
  and need no new type.
- idm-write's "no session" line changed: `CouldNotConnect …` or
  `VersionReadEnded NoAnswer` became `openFailureText`'s words, as idm-dump
  and the drive's `unopened` line say it (Changelog). The alternative, a
  second spelling of `OpenFailure` in `Show` syntax, would have kept a
  person's message no capture records at the cost of a duplicate.
- Parse errors read `("failed",Nothing): not a change of level` rather than
  the former hand-written messages; no test or capture depends on them.

Checked: the fixtures' tests pass unchanged; new checks pin
`failureText`/`refusalText` on literal strings, nested and negative
arguments and the `Range` record included, and round-trip every write
outcome, skip, steer, end and change of level. A one-off GHCi script
compared `failureText`/`refusalText` with `show` over 141 values, every
constructor, all equal. Another parsed every line of the main checkout's
`captures/` with the new parsers: 17 drive files (41264 lines) and 34
watches (248735) by `parseDriveLine`, 39 webwatches (59843) by
`parseWebLine`, 6 notices (610) by `parseNoticesLine`, no failure.

Left: `statusOf`/`parseStatus` (`ok`, `exception`, `error`) and the phase's
`until` (`start`, `stop`) in `phaseKeys`/`parsePhase` still state their
names twice; the note did not list them.

Net: the modules gained 169 lines, 114 of them `failureText` and
`refusalText` in `Capture.Fields`, 58 the kinds and spellings of
`Schedule.Log`, while `Capture.Web` lost 4; the tests gained 54.
