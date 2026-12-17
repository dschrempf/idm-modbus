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
