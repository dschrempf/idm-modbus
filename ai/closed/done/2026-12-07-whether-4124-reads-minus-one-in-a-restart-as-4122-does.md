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

## Where it stands

Searched on 2026-12-11: the captures cannot settle it. No watch and no
drive read 4124; 8 scans and 25 dumps on 20.24-1574 and 20.24-2608 did,
none below 0, and in each 4124 equals 4122, from 0.00 to 3.40 kW, the
scans raw for raw. That it copies 4122 is likely, but no read of 4124
falls in a restart. The watch of 2026-12-11
(`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`) reads
it beside 4122, so the next restart a watch meets answers it; reading
only, none is caused for it.

## Outcome, 2026-12-12

Done: 4124 reads -1.0 in a restart, in the same reads as 4122, and below
0 never otherwise
(`doc/verification/2026-12-12-4124-reads-below-0-only-in-a-restart-as-4122-does.md`).
The pump stood idle, so Dominik restarted the controller from the web
interface at 20:52 under a Modbus watch every 5 s
(`captures/navigator-10-watch-20.24-2608-2026-12-12-2051.jsonl`): six
reads each of 4122 and 4124 were `0000bf80`. 4124 has the range 0 with
no maximum in `data/navigator-10-measured-ranges.tsv`, and its -1.0
decodes to `NoValue`. 1952 read 0 through the restart: a restart does
not show where a 20101 does, but in the sentinels.
