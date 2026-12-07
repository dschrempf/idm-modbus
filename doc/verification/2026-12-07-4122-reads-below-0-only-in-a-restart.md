# 4122 reads below 0 only in a restart, as the sentinel -1.0

2026-12-07, from the captures; the machine was not contacted. 4122
`Elektrische Gesamtleistung Wärmepumpe`, a `FLOAT` in kW, has no range in
812663, so `decode` could not tell its -1.0 from a draw of -1 kW and gave
`NoValueOr`. Every Modbus capture that read it was gone through for a
value below 0.

Of 6297 reads of 4122 with status `ok`, on 20.24-1574 and 20.24-2608, two
are below 0, both -1.0, `0000bf80`, both in the restart of 2026-11-07 while
the other registers watched answered their sentinels too. Every other read
is 0.0 or above, up to 4.11 kW. The draw of an inverter's motor does not go
negative, so the table states 4122's range as 0 upward, and its -1.0
decodes to `NoValue`.

## What was read

| Captures                            | Software   | Files | Reads of 4122 | Below 0 |
| ----------------------------------- | ---------- | ----- | ------------- | ------- |
| `captures/navigator-10-watch-*`     | 20.24-1574 | 5     | 2547          | none    |
| `captures/navigator-10-watch-*`     | 20.24-2608 | 13    | 3249          | 2       |
| `captures/navigator-10-drive-*`     | 20.24-2608 | 11    | 487           | none    |
| `captures/navigator-10-scan-*.json` | 20.24-1574 | 10    | 10            | none    |
| `captures/navigator-10-scan-*.json` | 20.24-2608 | 4     | 4             | none    |

The watches span 2026-10-01 to 2026-11-28, at rest and with the compressor
running, the PV runs of [pv-control.md](../pv-control.md) among them. The
largest read is 4.11 kW, at 11:31:25 in the PV run of 2026-11-06
(`captures/navigator-10-watch-20.24-2608-2026-11-06-1102.jsonl`,
[2026-11-06-pv-surplus-own-draw](2026-11-06-pv-surplus-own-draw.md)).

The two reads below 0 are in
`captures/navigator-10-watch-20.24-2608-2026-11-07-2120.jsonl`, at 21:39:53
and 21:40:01, in the 20 to 30 s after the controller answered again
following `System Neustart`, in which 1008 read -1.0 and 1090, 1091, 1100,
1004 and 1098 read -1 too
([2026-11-07-restart](2026-11-07-restart.md), "The write and the restart").
4122 read 0.0 from 21:40:11 on.

## What it shows

- **4122's -1.0 is the sentinel**, answered while the controller starts, not
  a draw.
- **4122 does not read negative otherwise**, at rest or with the compressor
  running. `data/navigator-10-measured-ranges.tsv` states its range from 0,
  with no maximum, citing this measurement.

## What it does not settle

- The maximum. The largest read, 4.11 kW, is the most these runs drew, not
  a bound the register states.

## Reproducing

For every capture of `captures/` that holds Modbus reads, the watches, the
drives and the scans: take each read of address 4122 with status `ok`, and
count those whose `value` is below 0.
