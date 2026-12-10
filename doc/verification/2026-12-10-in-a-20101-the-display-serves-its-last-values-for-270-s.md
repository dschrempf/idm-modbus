# In a 20101 the display serves its last values for 270 s, with no error

2026-12-10, on 20.24-2608, from captures of 2026-09-24 to 2026-12-10; the
machine was not contacted for it. 20101 `N2_ZENOTCONN`, "Zentraleinheit
nicht verbunden.", is the display's notice that it has lost the central
unit, the board that runs the heat pump
([controller.md](../controller.md)). While one stands, Modbus and the web
answer every request, with status `ok` and no error, with what they
answered before it, byte for byte, for 270 to 280 s, and the graphs
record nothing. Since the update of 2026-11-05, which changed only the
display's software, the display's log has recorded about four a day,
against one every two and a half days before.

## What was read

- **The display's log of notices**, the `history` of `notification`
  `overview`, in the webapi captures from
  `captures/navigator-10-webapi-20.24-1574-2026-09-24-1544.json` to
  `…-20.24-2608-2026-12-10-1852.json`. It keeps the last 100 entries; the
  captures together cover 2026-08-31 10:07 to 2026-12-10 18:38, but for
  2026-11-11 12:51 to 11-14 19:25 and 2026-11-27 05:21 to 11-28 21:32. An
  entry `20101` `N2_ZENOTCONN` raises the notice, an entry `20999`
  `N2_ERR_999` with `info` `20101`, "Störung wurde quittiert", ends it.
  Three entries dated 2106 are left out, stamped without a valid time.
- **Every watch whose span holds a 20101**: on 20.24-1574 the Modbus watch
  of 2026-11-05 every 10 s
  (`captures/navigator-10-watch-20.24-1574-2026-11-05-1113.jsonl`); on
  20.24-2608 the Modbus and web watches of 2026-11-08, every 10 s
  (`captures/navigator-10-watch-20.24-2608-2026-11-08-1852.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-11-08-1854.jsonl`), and of
  the night of 2026-11-26, every 60 s
  (`captures/navigator-10-watch-20.24-2608-2026-11-26-2110.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-11-26-2110.jsonl`).
- **The evening of 2026-12-10**: 74, 88, 4108, 1004, 1008, 1066, 1070, 1090,
  1100, 1682, 1756, 4122 and 4126 every 10 s over Modbus, 10 803 reads from
  17:36 to 19:54
  (`captures/navigator-10-watch-20.24-2608-2026-12-10-1736.jsonl`), and the
  `system` overview, 4768, 5888, 6245 and 10263 every 10 s over the web
  (`captures/navigator-10-webwatch-20.24-2608-2026-12-10-1736.jsonl`), at
  Fachmann level; then a walk at 18:52 with the 30-hour graphs
  (`captures/navigator-10-webapi-20.24-2608-2026-12-10-1852.json`). The
  controller's clock had been set to the host's at 12:54; at 18:52:58 its
  status `timestamp` read 18:52:58.

## How often

| Span                            | Display software | Address | 20101 | Days | Per day |
| ------------------------------- | ---------------- | ------- | ----- | ---- | ------- |
| 2026-08-31 to 11-05 16:09       | `1.0-4002`       | DHCP    | 25    | 66.3 | 0.38    |
| 2026-11-05 16:09 to 11-11       | `1.0-4103`       | DHCP    | 22    | 5.9  | 3.75    |
| 2026-11-14 to 11-27             | `1.0-4103`       | DHCP    | 44    | 12.4 | 3.54    |
| 2026-11-28 to 12-09 21:51       | `1.0-4103`       | DHCP    | 51    | 11.0 | 4.63    |
| 2026-12-09 21:51 to 12-10 18:38 | `1.0-4103`       | static  | 7     | 0.9  | 8.08    |

The update of 2026-11-05 brought the display's `BE Version` `1.0-4103`;
the central unit's `ZE Version` and the uPC's software stayed as they were
([software-versions.md](../software-versions.md)). The first 20101 after
it came three minutes after the restart that installed it.

The display took its address by DHCP until 2026-12-09 21:51, when it was
set static; the notice 20016 `N2_ERR_DHCPCONF`, "DHCP ist aktiviert -
Kommunikationsprobleme können auftreten", which had stood since
2026-09-15, ended then. The 20101 came on as before. Nor did the
switch-off of 2026-11-28 change their rate.

The log's end of a notice is not the end of the outage. On `1.0-4002` 20
ended in the second they were raised and 5 within 16 to 30 s; on
`1.0-4103` 99 in the same second and 26 within 268 to 274 s. Both of
2026-12-10 end in the same second, and both lasted 270 s and more.

Reading does not cause them: most came with nothing of this project
connected. Whether it adds to them is open: the watches spanned 24 hours
since 2026-11-05 and held 7, where the rate gives 3.5.

## The evening of 2026-12-10

| Logged   | Modbus: last new round | Repeated, rounds  | First new round | Web: repeated     | First new |
| -------- | ---------------------- | ----------------- | --------------- | ----------------- | --------- |
| 17:56:51 | 17:56:52               | 17:57:02–18:01:22 | 18:01:32        | 17:57:03–18:01:23 | 18:01:24  |
| 18:38:41 | 18:38:42               | 18:38:52–18:43:12 | 18:43:22        | 18:38:45–18:43:22 | 18:43:23  |

- **Modbus repeated every register raw for raw**, 27 rounds of 13 reads
  each, every one with status `ok` and no exception. 1004
  `Interne Meldung` read 0 throughout. The first new round read values, no
  sentinel among them.
- **The web repeated every answer byte for byte**, the `system` overview
  and 4768, 5888, 6245 and 10263 alike, each with no error.
- **The graph has no point inside the second.** The line channels of the
  walk at 18:52, five minutes apart in the last half hour, have points at
  18:36:52 and then 18:43:44. The first lies beyond that half hour.

The log and the watches agree to the second: the last new round came a
second after the logged raise.

## A PV run that ended inside the first

74 read 1.2 from 17:37:22 on, every read to the end of the watch. 1090
read heating from 17:38:43, 1100 the compressor from 17:39:33, 4122 2.5 to
2.7 kW, and the `system` overview's request reason 33, `RD_REQ_PV`, at
17:56:53. The first new round, 18:01:32, read 1090 and 1100 at 0: the run
ended inside the outage, after 17 to 22 minutes, past the minimum runtime.
The graph's point at 18:01:52 has `T25xPV_AVAILPOWER` at 0.52 kW and
`T25xHP_REQPOWER` at 0.84 kW, each a mean over the interval it closes
([web-backend.md](../web-backend.md#graphs)). That interval began at the
point before, 17:05:58, while 74 still read 0: 1.2 for the 24.5 of its 56
minutes after the write is about 0.52, so the point says nothing of the outage.
The run's next start, 60 minutes after B38 would have reached `PV006`,
fits a stop at `PV006` ([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)).

## Earlier ones

Every 20101 inside a watch shows the same. 2026-11-08 at 19:16 (by the log):
every float of the Modbus watch repeated for 270 s from 19:16:17, and the web
watch's answers for 4 minutes from 19:16:40. The night of 2026-11-26, with
the controller's clock about 37 s ahead: at each of the three, every float
repeated for 3 to 4 rounds of 60 s, and the web watch's answers held for
4 to 5 minutes, the longest run that night. On 20.24-1574, 2026-11-05 at
11:20: two rounds of 10 s, an outage of 20 to 40 s.

## What it shows

- **Both channels are the display's.** It answers from what it last had of
  the central unit, with status `ok`; a read during a 20101 is the reading
  of the moment it began, and nothing in the answer says so.
- **An outage lasts 270 to 280 s on `1.0-4103`**, about half a minute on
  `1.0-4002`.
- **The central unit does not restart.** No `T20ERR_NEUSTART_1`, which the
  log has for each restart; no sentinels after, as after a restart
  ([2026-11-07-restart](2026-11-07-restart.md)); 74 held its value.
- **The rate rose tenfold with the display's software**, from 0.38 to about
  4 a day, on the day of the update and nothing else measured; a static
  address did not lower it.

## What it does not settle

- **What drops the link**: the display's software, the cable between the
  two, a port, or a central unit that hangs without restarting.
- **Whether the outage ended the PV run**, and whether a write during one
  reaches the central unit.
- **Whether Modbus says so**: 1004 does not; the alarm codes 1950 to 1958
  were not read during one, nor were the web's current notices.

## Reproducing

A Modbus watch of a few registers that move, every 10 s, for some hours,
and a walk after it, whose log dates the 20101 inside the watch:

    cabal run idm-dump -- HOST --watch 10 1008 1066 1070 4122 4126 1950 1952 > watch.jsonl
    IDM_PIN=... tools/webprobe.py HOST > after.json

In the watch, find the rounds in which every float repeats the round
before raw for raw; in the walk, the `history` of `notification`
`overview`.
