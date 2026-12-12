# 4124 reads below 0 only in a restart, as 4122 does

2026-12-12, evening, on 20.24-2608. 4124 `Elektr. Gesamtleist. Wärmepumpe
(Smartfox)`, a `FLOAT` in kW, has no range in 812663, so `decode` could not
tell its -1.0 from a draw of -1 kW and gave `NoValueOr`. 4122 reads -1.0
only in a restart, the sentinel
([2026-12-07-4122-reads-below-0-only-in-a-restart](2026-12-07-4122-reads-below-0-only-in-a-restart.md)),
but no capture had read 4124 in one. So the controller was restarted from
the web interface, at rest, under a Modbus watch of both, and every capture
that read 4124 was gone through for a value below 0.

4124 read -1.0, `0000bf80`, in the six reads of the restart in which 4122
did, and 0.0 from the next read on, as 4122. Outside the restart it reads
no value below 0 in 9136 reads, and it equals 4122 wherever the two are
read together, but for a step of the draw between two reads. So the table
states 4124's range as 0 upward too, and its -1.0 decodes to `NoValue`.

## The restart

Every 5 s from 20:52:03 to 20:53:29 over Modbus 4122, 4124, 1008, 1090,
1091, 1100, 1004, 1098, 4108, 74, 88 and 1952, 216 reads, of which the 24 in
the restart failed
(`captures/navigator-10-watch-20.24-2608-2026-12-12-2051.jsonl`). The
compressor stood throughout; 1090 read `Standby` before the restart. The
restart was started from the web interface; the controller's log was not
read.

| Time           | What happened                                                                |
| -------------- | ---------------------------------------------------------------------------- |
| 20:52:34       | the last answers; 4122 and 4124 0.0, 1008 31.2 °C, 74 -0.5                   |
| 20:52:37       | the next request has no answer in 5 s; connecting is then refused            |
| 20:52:48       | Modbus answers again; 4122, 4124, 1008 -1.0; 1090, 1091, 1100, 1004, 1098 -1 |
| 20:52:48–53:13 | six reads each of 4122 and 4124, every one `0000bf80`; 74 0.0                |
| 20:53:13–53:14 | 1090, 1091, 1100, 1004 and 1098 read as before the restart                   |
| 20:53:17       | 4122 and 4124 0.0                                                            |
| 20:53:18       | 1008 31.1 °C                                                                 |

4108 read -1.0, its default, before and after; 88 read 0.0 and 1952 0
throughout. As after the restart from the display on 2026-11-07
([2026-11-07-restart](2026-11-07-restart.md)), 74 came back 0.0 rather than
the -0.5 written before, Modbus answered again 14 s after its last answer,
and answered sentinels for another 25 to 30 s, with status `ok`.

## What was read

| Captures                            | Software   | Files | Reads of 4124 | Below 0 |
| ----------------------------------- | ---------- | ----- | ------------- | ------- |
| `captures/navigator-10-watch-*`     | 20.24-2608 | 3     | 9103          | 6       |
| `captures/navigator-10-dump-*`      | 20.24-2608 | 30    | 30            | none    |
| `captures/navigator-10-scan-*.json` | 20.24-1574 | 4     | 4             | none    |
| `captures/navigator-10-scan-*.json` | 20.24-2608 | 5     | 5             | none    |

No drive read 4124. The watches are those of 2026-12-11 and 2026-12-12,
the one of the restart among them; the largest read is 3.40 kW, in a dump.
In every scan and dump 4124 equals 4122, the scans raw for raw. A watch
reads 4124 0.16 s after 4122: of 9103 pairs, 25 differ, all while the
compressor ran on the evening of 2026-12-11, by at most 0.16 kW.

## What it shows

- **4124's -1.0 is the sentinel**, answered while the controller starts,
  in the same reads as 4122's.
- **4124 does not read negative otherwise**, and follows 4122.
  `data/navigator-10-measured-ranges.tsv` states its range from 0, with no
  maximum, citing this measurement.
- **A restart from the web interface does to Modbus what one from the
  display does**, for the registers both watched.

## What it does not settle

- What 4124 adds to 4122: the manual names it for the Smartfox, and here
  the two read alike.
- The maximum, as for 4122.

## Reproducing

For every capture of `captures/` that holds Modbus reads of 4124, the
watches, the drives, the scans and the dumps: take each read of address
4124 with status `ok`, count those whose value is below 0, and compare it
with the read of 4122 before it, in a watch the one of the same round.
