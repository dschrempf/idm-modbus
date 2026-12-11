# Whether the controller sees a fault of the intermediate circuit's pump

## The question

1682 `Störung Ladepumpe 1 Zwischenkreis (M125)`, a `UCHAR` of range 0 to
1, gives no value, also while the pump runs: it answers `ffff` in every
scan on 20.24-2608
(`captures/navigator-10-scan-20.24-2608-2026-11-05-1912.json`,
`…-2026-11-06-2120.json`, `…-2026-11-26-2048.json`), and `idm-dump`
prints `--` for it in the dumps of 2026-11-11, 11-13 and 11-17. The web
interface prints M125's control signal,
`Ladepumpe 1 Zwischenkreis Steuersignal`, as -1.0
(`doc/verification/2026-09-20-display.tsv`), the sentinel too. Neither channel shows the controller watching the pump.

A consumer that reads 1682 as "no fault" would be wrong: the sentinel
says the controller has no value, not that the pump is sound. Whether
another register or a notice reports a fault of this pump, or none does,
is open. No document covers M125 or 1682.

## How we might solve it

Reading only:

1. Read 1682 and M125's control signal with the pump at rest and running,
   in one watch on each channel.
2. Search the settings tree of a Fachmann webapi capture for M125, and the
   controller's translations for a notice naming a fault of it.
3. Record it in a dated `doc/verification/`, and what 1682's `ffff` means
   in `doc/registers.md`.

## Where it stands

M125's control signal is setting 4782, `N2_ANALOGUE_OUTPUTS`, which
Kunde reads. On 2026-12-11 at 08:35, with the compressor running, it read
100.0 % where the display read -1.0 on 2026-09-20; 1682 answered `ffff`
all the same. So the controller drives M125 now, and 1682 still gives no
value. Step 1 runs since then: 1682 in
`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`, 4782 in
`captures/navigator-10-webwatch-20.24-2608-2026-12-11-0835.jsonl`, both
to run until the pump rests.

## Outcome

Measured on 2026-12-11: 1682 answers `ffff` whatever M125 does, M125's
control signal on page 4782 reads -1.0 at rest and 60 to 100 % running,
and no walk, at Kunde or Fachmann level, reports a fault of the pump
(`doc/verification/2026-12-11-1682-gives-no-value-while-m125-runs-or-rests.md`).
`doc/registers.md` has a section on it. What the controller does at a real
fault stays open: none occurred.
