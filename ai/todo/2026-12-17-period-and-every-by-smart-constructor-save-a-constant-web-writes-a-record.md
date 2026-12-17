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
