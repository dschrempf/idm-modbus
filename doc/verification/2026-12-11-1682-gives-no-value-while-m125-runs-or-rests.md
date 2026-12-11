# 1682 gives no value while M125 runs or rests, and nothing reports a fault of it

2026-12-11, on 20.24-2608, reading only. 1682 `Störung Ladepumpe 1
Zwischenkreis (M125)`, a `UCHAR` of range 0 to 1, answered `ffff`, the
sentinel, in every read, with the intermediate circuit's pump M125 driven
from 60 to 100 % and with it stopped. Neither channel reports a fault of
this pump anywhere: a consumer that reads 1682 learns nothing of it.

## What was read

- **1682 over Modbus** every 10 s from 08:31 to 16:48, 2984 reads, beside
  1090 and 4122
  (`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`). The
  heat pump heated, charged hot water, defrosted twice and rested.
- **M125's control signal**, `Ladepumpe 1 Zwischenkreis Steuersignal`,
  on the web's analog output page, setting 4782 `N2_ANALOGUE_OUTPUTS`,
  which the Kunde level reads, every 30 s from 08:35 to 16:49, 988 reads
  (`captures/navigator-10-webwatch-20.24-2608-2026-12-11-0835.jsonl`).
- **Every webapi capture**, the 30 that parse, from
  `captures/navigator-10-webapi-20.24-1574-2026-09-20-2138.json` to
  `…-20.24-2608-2026-12-10-1852.json`; `…-2026-11-10-2108.json` is empty.
  13 of the 22 on 20.24-2608 walked at Fachmann level, and 16 hold the
  display's log of notices. Beside them the translations of the web
  interface
  (`captures/navigator-10-webui-20.24-2608-2026-11-05-1641/assets/translations/de.json`).

## What the reads show

M125's signal read 60 to 100 % but for 10 reads of -1.0, the sentinel,
in three stretches: 10:16:37, as a defrost ended; 13:16:07 to 13:17:37,
after the second, with 1090 at 4 and 4122 at 0; and 13:44:37 to
13:46:37, with 1090 at 1 and 4122 at 0. So -1.0 is the pump stopped, and
the -1.0 the display printed on 2026-09-20
([2026-09-20-display](2026-09-20-display.md)) was most likely one.

1682 read `ffff` in all 2984 reads, in each of those states.

The translations name the fault, `N2_LOADPUMP1_SAFETYCIRCUIT_ERR`,
"Störung Ladepumpe 1 Zwischenkreis", 1682's name. No response of any
walk uses it: no page and no entry of the display's log. The notices
`N2_ERR_030` "Störung Sole-/Zwischenkreispumpe" and `N2_ERR_031`, its
lock, name another pump, M16 by the parameter list's 1105, and appear in
no walk either. The settings page 4859 holds M125's maker, `CF036`, and
its drive, `CF037`, by PWM.

## What it shows

- **1682 gives no value**, whatever M125 does; its `ffff` is no "no
  fault".
- **M125's control signal is a witness of the pump**, -1.0 at rest, a
  percentage while it runs, as 1074 is of M73
  ([registers.md](../registers.md#the-charge-pump-1074-not-1104)).
- **No page reports a fault of M125**, at Kunde or Fachmann level, and
  the display's log the walks hold has no entry of one.

## What it does not settle

- Whether the controller would fill 1682 or raise a notice at a fault of
  M125: none occurred.
- Whether a register reads M125's control signal, as 1074 reads M73's.

## Reproducing

Take the reads of 1682 from the watch and count their `raw`. From the
webwatch, take the M125 row of each 4782 response and list where it reads
below 0, beside 1090 and 4122 at the same time. Search every webapi
capture's responses for the keys.
