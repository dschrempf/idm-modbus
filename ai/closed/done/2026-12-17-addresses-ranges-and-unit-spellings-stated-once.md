# Addresses, ranges and unit spellings stated once

A todo since 2026-12-17, from the design review of that day. Small,
independent of the other todos.

- The check that a number is a register address, 0 to 65535, is written
  at `Table.hs:74`, `Table/Parse.hs:148`, `Capture.hs:133` and
  `Cli/Write.hs:99`; `Cli/Dump.hs:86` stops below 65535 on purpose, since
  `--widths` reads the next address too. Add
  `addressOf :: Integer -> Maybe Address` to `IDM.Modbus.TCP` (by
  `toIntegralSized`), and build Dump's on it.
- A target is looked up by address in `Cli/Write.hs` (96-103) and
  `Schedule/Log.hs` (329-336), the second hand-rolling `free`. Add
  `targetAt :: Address -> Maybe SomeTarget` and
  `freeTarget :: Target c -> Maybe (Target 'Free)` beside `Target`, in
  `Target.Splice` or `Write`, since `Target.hs` is generated.
- `Schedule/Parse.hs` (143-145) passes the literals 74, 88 and 4108 to
  `within` for its error text; take them from `targetRegister PvSurplus`
  and its siblings. `Schedule.Range{rangeMin, rangeMax}` (`Schedule.hs`
  167-171) is `Register.Range{rangeMinimum, rangeMaximum}`: reuse it.
- `parseUnit` (`Table/Parse.hs` 201-215) and idm-dump's `unitText`
  (`app/dump/Main.hs` 221-234) are inverse case tables: one
  `unitSpellings :: [(Unit, Text)]` in `Register`, both directions derived.

## Done on 2026-12-20

`addressOf :: Integer -> Maybe Address` is in `IDM.Modbus.TCP.Internal`,
by `toIntegralSized`, and `IDM.Modbus.TCP` exports it. `Table.readableAt`,
`Table.Parse.parseAddress`, `Capture.parseWatchLine` and idm-write's
`plan` use it; idm-dump's `--widths` takes a number whose `addressOf` and
whose successor's are both `Just`, which says why 65535 is out. The
messages a person reads are unchanged.

`targetAt :: Address -> Maybe SomeTarget` and
`freeTarget :: Target c -> Maybe (Target 'Free)` are in
`IDM.Navigator.Write`: `Target.Splice` cannot hold them, since
`IDM.Navigator.Target` imports it and they need `targets` and
`targetCost`. Generating them into `Target.hs` from `tools/transcribe.py`
would put them in the module a reader looks in, but the generator would
then carry Haskell that never varies with the TSV. idm-write's `plan`
and `Schedule.Log`'s drive-file parser use them; `freeTargetAt` went.

`Schedule.Parse.within` takes the `Target` and prints its register's
address, so 74, 88 and 4108 are stated by the targets only.
`Schedule.Range` went; `surplusRange`, `targetRange` and `limitRange` are
`Register.Range`, and their shared comment is the named chunk `$ranges`
of `Schedule`'s export list. `Schedule` no longer re-exports a `Range`.

`unitSpellings :: [(Unit, Text)]` in `IDM.Navigator.Register`, with
`unitText` and `unitOfText` derived from it there rather than at the two
sites, so that the fallbacks (`UnknownUnit`) are written once too.
`unitText` shows a constructor the list misses as Haskell shows it; the
table check that no register's unit is `UnknownUnit` catches a missing
spelling in the parsing direction. `Register` gained `OverloadedStrings`.

Tests: `addressOf`'s bounds; each spelling round-trips and names one
unit; each target is found at its address and is free as its cost says;
idm-write refuses 65610, which wraps to 74 as a `Word16`; idm-dump's
`--widths -1`. The Changelog names the five new exports.

Net: `lib` and `app` +100 −92, the tests +24 −1.
