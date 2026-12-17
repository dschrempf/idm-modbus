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
