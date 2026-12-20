# `Period` and `Every` by smart constructor, `Save` a constant, the web's writes a record

A todo since 2026-12-17, from the design review of that day; Dominik
agreed, and asked for smart constructors or GADTs. A smart constructor
behind an abstract type, since every invariant here is a number's
(positive), which a GADT's index does not express; a GADT pays where an
index selects the constructors, as `Failure d` and `Target c` do. After
`one-round-for-both-channels-in-rounds-core`
(which moves `Period` and `Every`) and
`every-program-asks-through-its-link-so-the-session-level-api-goes`
(which changes the web's writes).

- `Period(..)` exports its constructor (`Rounds/Core.hs:24`), so a zero or
  negative period compiles; `Every` hides its own. Every producer has a
  `PositiveSeconds` (`Cli.periodArg`, `Schedule.roundPeriod`): make
  `Period` abstract, built from one; tests that use `Period 10` take a
  literal constructor.
- `Every`/`every`/`everyRounds` copy `PositiveSeconds`/
  `positiveSecondsOf`/`positiveSeconds` (`Duration.hs` 74-88). One
  positive natural newtype, with its literal constructor through the type
  family `Positive`, serves both; the seconds wrap it.
- `data Save = Save` with `saveText` (`Web/Change.hs` 53-57) enforces
  nothing that the module's privacy does not: a constant.
- The `HourWrite`/`WebWrite` GADTs and the rank-2 `Writes`
  (`Web/Link.hs` 96-126, 164-172) re-enumerate six functions of `Level`
  and `Clock`; a record of the functions fakes as well in
  `test/Web/Link.hs`, with less machinery. Fewer survive the first todo,
  which may settle it.

## Done on 2026-12-20

`Duration` holds one `PositiveNatural`, built by `positiveNatural` or,
from a literal, `positiveNaturalOf @n` through the type family
`Positive`, read by `fromPositiveNatural`. `PositiveSeconds` wraps it, and
so does `Every`: `positiveSeconds`/`positiveSecondsOf` and
`everyRounds`/`every` are one line each over it, so the check and the
`natVal` are stated once.

`Period` is abstract in `Rounds.Core`, holding a `PositiveSeconds`, made
by `period :: PositiveSeconds -> Period`; `everyPeriod` takes its
`toDuration`. `Cli.periodArg` and `Schedule.roundPeriod` build it with
`period`. Both channels' `Rounds` re-export `period`, `PositiveSeconds`,
`positiveSeconds` and `positiveSecondsOf`, so that a consumer of Modbus
alone, which does not import `IDM.Navigator.Web`, can make one. The tests
write `period (positiveSecondsOf @10)`: no `periodOf @n` beside it, which
would copy `positiveSecondsOf` once more. A `Period` now holds whole
seconds only; every producer had them already.

`Web.Change` names its command by the constant `save :: Text`.

`Web.Link`'s `HourWrite`/`WebWrite` GADTs and the rank-2 `Writes` became
two records: `HourWrite m a` of `writeOnce` and `writeAfterTheHour`, and
`Writes m` of `enterWrite`, `renewWrite`, `clockWrite` (taking the
`Force`) and `leaveWrite`. `hourCall` takes the projection of an
`HourWrite` from `Writes`, `writeCall` a function of `Writes`. The two
steps stay one `HourWrite` rather than six flat fields, so that
`hourCall` takes one projection for both. `test/Web/Link.hs` builds a
fake from `unexpectedWrites`, every write a failure, updating the fields
it expects; its logs name the step in words ("enter once") where they
showed the GADT. The module and the test lost their GADTs, LambdaCase,
RankNTypes and StandaloneDeriving extensions.

A consumer sees the change: `Period`'s constructor, `WebWrite` and the
GADT `HourWrite` went; the Changelog says so. `Drive`'s argument `period`
became `p`, since `period` is now imported there.

Net: the library and executables +14 lines (120 added, 106 removed):
`Duration` +26 for `PositiveNatural`, `Web.Link` -17, `Web.Change` -4.
The tests +10, the record fakes needing a default.
