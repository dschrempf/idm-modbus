# Whether 4124 reads -1 in a restart, as 4122 does

A todo since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (M6). Reading only:
the captures, no machine.

4122 reads -1.0 only in a restart
(`doc/verification/2026-12-07-4122-reads-below-0-only-in-a-restart.md`),
so `data/navigator-10-measured-ranges.tsv` gives it a minimum of 0 and
`decode` a `NoValue` there. 4124, `Elektr. Gesamtleist. Wärmepumpe
(Smartfox)`, likely does the same and has no measured range, so its -1.0
decodes to `NoValueOr`. Search its rows in `captures/` as that
measurement did for 4122; add a range only with that evidence, as a
measurement of its own.
