# The update to 20.24-2614 kept the register map and every setting

2026-12-17. The controller restarted at 16:47:57 on a new software,
20.24-2614. Read between 19:59 and 20:08, the update kept the register map,
the register page, the settings tree and every setting, and changed one
component, the BE version. The log of versions is in
[software-versions.md](../software-versions.md).

## The update

The dump of 12:52, `captures/navigator-10-dump-20.24-2608-2026-12-17-1252.txt`,
read 20.24-2608, and the one of 18:50, `…-dump-20.24-2614-2026-12-17-1850.txt`,
20.24-2614. No one started the update at the display or over the network
here, and the controller does not say who did. Its log, `N2_LOG_HISTORY` in
`captures/navigator-10-webapi-20.24-2614-2026-12-17-2005.json`, shows the
restart and nothing of an update itself:

    2026-12-17 16:47:57    997  T20ERR_NEUSTART_1

Unlike the update of 2026-11-05, no `N2_ZEVERSIONNOTVALID` followed it
([2026-11-05-software-update](2026-11-05-software-update.md)). The log holds
three restarts between the two updates, on 2026-11-06, 11-07 and 11-28, and
every capture between them read 20.24-2608.

## What changed

The register scan, `captures/navigator-10-scan-20.24-2614-2026-12-17-1959.json`,
is compared with `…-scan-20.24-2608-2026-12-11-2022.json`; the walk at
customer level, `…-webapi-20.24-2614-2026-12-17-2001.json`, with
`…-webapi-20.24-2608-2026-12-15-0816.json`; the walk at installer level,
`…-webapi-20.24-2614-2026-12-17-2005.json`, with
`…-webapi-20.24-2608-2026-12-16-1710.json`.

- **The components,** `N2_SERVICE_INFO`: the BE version went from
  `1.0-4103-g7d7c51074` to `1.0-4110-g2b218ed29`. Every other component is
  as before.
- **The register table, as the scan reads it:** the same 612 addresses, each
  with the same status, exception and width.
- **`N2_GLTMON`:** the same 134 addresses, each with the same name and
  access. Their widths,
  `captures/navigator-10-widths-20.24-2614-2026-12-17-2008.json`, read as
  `…-widths-20.24-2608-2026-11-05-1850.json` did at every address both ask;
  that one did not ask 90.
- **The settings tree:** at either level the walk asks the same requests and
  the controller lists the same items, 276 settings at installer level.
  Graph channels are the same.
- **Settings values:** the same at installer level but for the clock,
  `SETDATETIME`, and 10235 `N2_CIRCULATION_PROGRAM`, which was changed by
  hand between the last walk on 20.24-2608, 2026-12-16 21:11, and the
  update.
- **The table** was rebuilt on 20.24-2614 from the scan, the widths and the
  installer-level walk above. The two TSVs and `IDM.Navigator.Target` came
  out byte-identical; `tools/transcribe.py` found every id of
  `data/navigator-10-settings.tsv` in the walk under its name, among them
  12503, the code entry of the installer level.
- **The installer level** was entered at the display with the code of the
  hour, since a session changes the level only on the software the table
  describes ([software-versions.md](../software-versions.md#after-an-update)).
  Once the table described 20.24-2614, the level changed over the web
  (`captures/navigator-10-level-20.24-2614-2026-12-17-2013.log`, the
  host's times): a leave at 20:13:47 took; an entry at 20:13:51, 4 s after
  it, answered success and left customer level, as an entry seconds after a
  leave does on 20.24-2608
  ([web-backend.md](../web-backend.md#the-user-level)); an entry at
  20:14:05 took, and so did a leave at 20:14:13, about 8 s after it. On
  20.24-2608 a leave 3.6 s after an entry did not take
  ([2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone](2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md));
  whether the update changed that, or the least time lies between 3.6 and
  8 s, is not known.
- **A write over Modbus** went ahead on 20.24-2614 and read back: 0 to 88,
  which held 0 (`captures/navigator-10-write-20.24-2614-2026-12-17-2039.log`).

## Reproducing

    cabal run idm-dump -- HOST --json > captures/navigator-10-scan-SOFTWARE-YYYY-MM-DD-HHMM.json
    IDM_PIN=... cabal run idm-web -- HOST --walk > captures/navigator-10-webapi-SOFTWARE-YYYY-MM-DD-HHMM.json

then, with the installer level entered at the display,

    IDM_PIN=... cabal run idm-web -- HOST --walk > captures/navigator-10-webapi-SOFTWARE-YYYY-MM-DD-HHMM.json
    cabal run idm-dump -- HOST --widths ADDRESS... > captures/navigator-10-widths-SOFTWARE-YYYY-MM-DD-HHMM.json

with `ADDRESS...` the addresses `N2_GLTMON` lists in that walk. Compare each
capture with the one of the same kind from the previous software.
