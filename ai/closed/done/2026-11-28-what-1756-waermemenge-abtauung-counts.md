# What 1756 `Wärmemenge Abtauung` counts

## The question

1756 `Wärmemenge Abtauung` is, by its name, the heat the defrosts take,
and 1748 Heizen, 1754 Warmwasser and 1756 sum to 1750 Gesamt
(`doc/registers.md`, "The Wärmemenge counters, 1746 to 1762"). Nothing
has confirmed the name: the measurement
`doc/verification/2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md`
reads 43.82 kWh at 20:48 and leaves what a defrost costs open. Whether it
counts the heat a defrost takes from the heating side, the heat the heat
pump delivers while 1090 reads 8 `Abtauung`, or something else, is not
known.

It grows. The dumps read, in kWh:

| Dump                                                        | 1756  |
| ----------------------------------------------------------- | ----- |
| `captures/navigator-10-dump-20.24-2608-2026-11-11-0917.txt` | 20.70 |
| `captures/navigator-10-dump-20.24-2608-2026-11-13-1001.txt` | 25.12 |
| `captures/navigator-10-dump-20.24-2608-2026-11-17-0953.txt` | 32.01 |

About 2 kWh a day in that week, against no figure for the defrosts of the
same days.

## How we might solve it

Reading only:

1. Watch 1756 beside 1090, 4126 and 4122 every 10 s through several
   defrosts, with `idm-dump --watch`. If 1756 rises only while 1090 reads
   8, it is the defrosts' counter; what 4126 reads meanwhile, and whether
   1756's rise matches its integral, says which heat.
2. Scans a day apart, with the graph's state channel for the defrosts
   between them
   (`doc/verification/2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md`),
   for a day's figure per defrost.
3. Record it in a dated `doc/verification/`, and what it settles in
   `doc/registers.md` and `doc/heat-pump.md`, "Defrost".

## Where it stands

Step 1 runs since 2026-12-11 at 08:31, in the watch of the todo
`detect-a-20101-outage-in-the-library`
(`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`), which
reads 1756, 1090, 4122 and 4126 every 10 s. 1756 read 73.66 kWh at its
start, 41.65 more than on 2026-11-17.

## Outcome

Measured on 2026-12-11, step 1 alone: 1756 counts the heat a defrost
takes from the heat sink, 4126's negative integral to 1 %, and nothing
else; 0.41 and 0.35 kWh on the two defrosts of the watch
(`doc/verification/2026-12-11-1756-counts-the-heat-a-defrost-draws-from-the-heat-sink.md`).
`doc/registers.md` and `doc/heat-pump.md`, "Defrost", say so. Step 2, a
day's figure per defrost, needed no more once the watch read each one.
