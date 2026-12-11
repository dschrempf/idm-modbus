# 1756 counts the heat a defrost draws from the heat sink

2026-12-11, on 20.24-2608, reading only. 1756 `Wärmemenge Abtauung`, a
`FLOAT` in kWh, rises only while 1090 reads 8 `Abtauung`, and by the
integral of 4126 where it reads negative, the heat a defrost takes from the
heat sink's water, to within 1 %. It does not count the compressor's draw
during the defrost.

## What was read

1090, 1756, 4122 and 4126 every 10 s over Modbus from 08:31 to 16:48,
2984 rounds with no failed read
(`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`). The heat
pump heated, charged hot water and rested, and defrosted twice:

| 1090 reads 8      | 1756 before | 1756 after | Rise      | 4126 below 0, integrated | 4122 in it, integrated |
| ----------------- | ----------- | ---------- | --------- | ------------------------ | ---------------------- |
| 10:10:10–10:16:00 | 73.658      | 74.071     | 0.413 kWh | 0.416 kWh                | 0.094 kWh              |
| 13:09:10–13:15:40 | 74.071      | 74.417     | 0.346 kWh | 0.343 kWh                | 0.101 kWh              |

The integrals run over 10:09 to 10:20 and 13:08 to 13:20, a read's value
held until the next. 4126 went negative 70 s and 3.5 min into the
defrosts, to -8.7 and -8.3 kW. 1756 rose in steps of 0.001 to 0.024 kWh
a round while it did, and by none before.

Outside the two defrosts 1756 did not change: 73.658 from 08:31 to 10:10,
74.071 from 10:16 to 13:09, 74.417 from 13:16 on. Each defrost's last step
lands on the first read after 1090 left 8, 10:16:11 and 13:15:51, one
round late.

## What it shows

- **1756 is the defrosts' counter**, and counts heat taken from the heat
  sink: 4126's negative integral, not the compressor's electricity, 0.094
  and 0.101 kWh, which the rise would hold otherwise.
- **A defrost cost 0.35 to 0.41 kWh of heat** on these two.

## What it does not settle

- Why 1750 `Gesamt`, which 1748, 1754 and 1756 sum to
  ([registers.md](../registers.md#the-wärmemenge-counters-1746-to-1762)),
  adds heat the heat sink gave up to heat it delivered.

## Reproducing

Take the reads of 1090, 1756 and 4126 with status `ok` from the watch.
For each stretch where 1090 reads 8, sum 4126's negative values times the
time to the next read of 4126, from a minute before to four minutes after,
and compare with 1756's last value less its first.
