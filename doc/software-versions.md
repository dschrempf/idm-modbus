# Software versions

The controller's software as read, by date. Every measurement in
`verification/` is dated, so this log says which software it was made on. An
update is re-checked by what a read can check at rest: the scan, the widths,
the settings walk, which `tools/transcribe.py` checks the ids of
`data/navigator-10-settings.tsv` against. A measurement of the machine's behavior, a run watched for
hours, is not repeated at each update; it stands with the software it was
made on.

## Where the versions are read

- The web page `N2_SERVICE_INFO`, setting 4838, at installer level: every
  component below. A `webapi` capture holds it.
- The web page `N2_SYSTEM_INFO`, setting 4754, at customer level: the software
  version only.
- Since 20.24-2608, over Modbus: 522 major, 524 minor and 526 patch
  ([registers.md](registers.md#the-software-version)).

Every session of `idm-dump`, `idm-write`, `idm-drive` and `idm-web`, and
before 2026-12-16 `tools/webprobe.py`, reads the version when it opens, over Modbus from 522
to 526 or over the web from `N2_SYSTEM_INFO`, and every capture since
2026-11-05 records it. The software the table describes is stated in
`data/navigator-10-software.tsv`, and a write goes ahead only on it. A
read goes ahead on any, decoded by the table, and the library marks each
with whether the table describes the software it was read on.

A version read that ends the connection opens no session. One the
controller answers without the version leaves a session that reads but
does not write, and the session says why, by its channel's `Unread`: over
Modbus a refusal, as 20.24-1574 refuses 522 to 526, or an answer that is
not the register; over the web a refusal, an answer not recognized, a page
without the row `Software Version`, or the row spelled otherwise. A
capture records the refusal's exception, or the reason in words.

## After an update

A session reads on other software, but changes the user level on none, and
the settings walk that clears the table for a new software needs the
installer level. So a person enters the level at the display, with the code
of the hour (`IDM.Navigator.Web.Level`'s `installerCode`), and `idm-web
--walk`, which sends no code, reads at the level it finds; the scan, the
walk at customer level and, after the walk at installer level, the widths
of what `N2_GLTMON` lists need no level. Each is compared with the capture
of the same kind from the previous software. Where they agree,
`data/navigator-10-software.tsv` names the new software and
`tools/transcribe.py` rebuilds the table from them; where a row moved, a
target on it is refused until it is tried again
([2026-12-17-the-update-to-2614-kept-the-register-map-and-every-setting-but-the-circulation-program](verification/2026-12-17-the-update-to-2614-kept-the-register-map-and-every-setting-but-the-circulation-program.md)
lists the commands).

## Log

| Component               | until 2026-11-05                        | 2026-11-05 to 2026-12-17        | since 2026-12-17                |
| ----------------------- | --------------------------------------- | ------------------------------- | ------------------------------- |
| Software Version        | `T_NAV10_20.24-1574-g183d9b17a`         | `T_NAV10_20.24-2608-g0c686ed41` | `T_NAV10_20.24-2614-g9d3f130d0` |
| Version Branch          | `nav10/s_ALM50_release`                 | unchanged                       | unchanged                       |
| BE Version              | `1.0-4002-gbf2c72fab`                   | `1.0-4103-g7d7c51074`           | `1.0-4110-g2b218ed29`           |
| ZE Version              | `n2.0_navconfig1099_s_ALM50_master_112` | unchanged                       | unchanged                       |
| Bootloader Version      | `V0.58`                                 | unchanged                       | unchanged                       |
| Kernel Version          | `kernel_NAV10_20.24-653-g5e65e42d2`     | unchanged                       | unchanged                       |
| Display Type            | `MMI23`                                 | unchanged                       | unchanged                       |
| uPC SW-Version          | `V3.5 \| Prot: 24`                      | unchanged                       | unchanged                       |
| uPC OS-/Boot-Version    | `5.1.6` / `5.1.6`                       | unchanged                       | unchanged                       |
| uPC BoardSize, CoreType | `medium`, `4`                           | unchanged                       | unchanged                       |

No update went unseen between the readings of the version, on 2026-09-19,
09-24, 09-29, 10-01 and 11-05, provided every update restarts the controller
and the log keeps every restart: since 2026-09-19 `N2_LOG_HISTORY` shows two
restarts, on 2026-09-23 at 08:40 after a user shutdown, between two readings
of 1574, and on 2026-11-05 at 16:09.

The first column was read in
`captures/navigator-10-webapi-20.24-1574-2026-09-24-1544.json`,
`…-20.24-1574-2026-09-29-1333.json` and
`…-20.24-1574-2026-10-01-1158.json`, all alike, and the software version on
2026-09-19 in [2026-09-19-scan](verification/2026-09-19-scan.md). The
second was read in
`captures/navigator-10-webapi-20.24-2608-2026-11-05-1624.json`, and over
Modbus in `captures/navigator-10-widths-20.24-2608-2026-11-05-1639.json`.
The third was read in
`captures/navigator-10-webapi-20.24-2614-2026-12-17-2005.json`, and over
Modbus in `captures/navigator-10-scan-20.24-2614-2026-12-17-1959.json`.

## 2026-11-05: 20.24-1574 to 20.24-2608

The update kept the register map: a scan of the 682 addresses then in the
table read every one as before, answered or refused, with the same widths,
but for 1999, which refused and now reads `0000`. It split 4112 into single
registers, added 18 rows to the register page, two settings to the PV menu,
`SSYSPV030` and `SSYSPV031`, and renamed graph channels 112 and 365
([2026-11-05-software-update](verification/2026-11-05-software-update.md)).
The table was rebuilt on 20.24-2608 the same day.

Since the update the display loses the central unit, the notice 20101,
about four times a day for 270 s each, against 0.38 times a day for about
half a minute before
([controller.md](controller.md#20101-the-display-loses-the-central-unit)).

What the documents measured of a run on 20.24-1574 holds as far as a
heating run on 2026-11-09 re-checked it: 1074 follows M73, 1104 reads
`ffff` while the pump is driven, 4122 follows the inverter's motor power,
and the compressor starts 50 s after the request
([2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)).
Graph channels 112 and 365 read since a graph holding them was created by
hand ([2026-11-09-graphs-record-every-channel](verification/2026-11-09-graphs-record-every-channel.md)).
The heating floor ([2026-11-05-floor](verification/2026-11-05-floor.md)) and
the hot water charge
([2026-10-01-charge](verification/2026-10-01-charge.md)) stand as measured on
20.24-1574.

## 2026-12-17: 20.24-2608 to 20.24-2614

The controller restarted on 20.24-2614 at 16:47:57, an update no one
started at the display or over the network here. It kept the register map,
`N2_GLTMON` and the settings tree, changed the BE version, and changed one
setting, 10235 `N2_CIRCULATION_PROGRAM`, from no slot to one hour a day
([2026-12-17-the-update-to-2614-kept-the-register-map-and-every-setting-but-the-circulation-program](verification/2026-12-17-the-update-to-2614-kept-the-register-map-and-every-setting-but-the-circulation-program.md)).
The table was rebuilt on 20.24-2614 the same day and came out unchanged.

## Open

- **Whether every update restarts the controller and the log keeps every
  restart**, the assumption that no update went unseen rests on.
- **The heating floor and a hot water charge on 20.24-2608 or later**,
  measured on 20.24-1574 only.
- **How soon after an entry a leave takes on 20.24-2614**: one about 8 s
  after took, where on 20.24-2608 one 3.6 s after did not
  ([2026-12-17-the-update-to-2614-kept-the-register-map-and-every-setting-but-the-circulation-program](verification/2026-12-17-the-update-to-2614-kept-the-register-map-and-every-setting-but-the-circulation-program.md)).
- **Who runs an update.** The controller's log shows only the restart, and
  the one of 2026-12-17 was not started at the machine.
