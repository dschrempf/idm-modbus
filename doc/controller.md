# The controller

What the Navigator 10 is made of, as far as a consumer of its two channels
needs to know: a central unit that runs the heat pump and a display that
serves Modbus and the web, joined by a patch cable, and what a consumer
reads while the two have lost each other.

## Its parts

| Part                                          | In E1088-03                        | Where                             |
| --------------------------------------------- | ---------------------------------- | --------------------------------- |
| Central unit, "Zentraleinheit", ZE            | `A1 Zentraleinheit 31.3-S_I/O58.3` | the indoor unit's control cabinet |
| Display, "Bedieneinheit", BE, a touch display | `A2 Bedieneinheit BCE47.0-S`       | the indoor unit's front           |
| uPC                                           | none                               | unknown                           |

- **The central unit runs the heat pump.** Every sensor, relay, pump and
  mixer has its terminal there, and so do the RS485 bus to the outdoor unit
  (130 to 132), CAN, KNX and an SD card; "Sämtliche Anschlüsse auf der
  Zentraleinheit sind steckbar ausgeführt" (812199 §6.15). It holds the
  clock, whose battery the sensor page lists as
  `Batteriespannung Zentraleinheit` and the service text of 20012
  replaces "auf der Zentraleinheit". Its software, the `ZE Version` of
  `N2_SERVICE_INFO`, is named `n2.0_…`, a Navigator 2.0's.
- **The display serves both channels.** It runs Linux, the
  `Kernel Version` of `N2_SERVICE_INFO`, and its own software, the
  `BE Version`; Modbus TCP, the web interface and its websocket, myiDM,
  the notices and their log, and the graphs are all its. The catalog sells
  it for a living space too, reaching the heat pump over the building's
  network.
- **The uPC** is listed by `N2_SERVICE_INFO` with software, an OS and a
  board size of its own. No document here says what it is or where it
  sits.

Each part's software is in [software-versions.md](software-versions.md).

## The link

E1088-03, pages 10 and 13.b: the display's `LAN2`, "LAN intern", goes by
the patch cable `XS2`, Cat.5e, 2 m, to the central unit's `X33`, "LAN BE";
its `LAN1`, "LAN extern", by `XS3`, 3 m, to the coupler `XBB1` in the
cladding, where the building's network plugs in (812663 §2.2: "an der
LAN-Buchse im Verkleidungsteil"). The central unit is not on the
building's network: every request of either channel ends at the display,
which answers from what it has of the central unit.

## 20101: the display loses the central unit

iDM's service tool, whose error codes Xerolux/idm-heatpump-api decoded
([sources.md](sources.md#community-work)), gives the 20000 block to the
display. 20101, which the web names `N2_ZENOTCONN`, is "Zentraleinheit
nicht verbunden.", with the service text "Verbindung zu Zentraleinheit
prüfen (Kabel, Buchse, IP-Adressenkonflikt)"; 20100 is
"Kommunikationsprobleme zu Zentraleinheit".

While one stands
([2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s](verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md)):

- **Modbus and the web answer every request as before it**, raw for raw
  and byte for byte, with status `ok` and no error. 1004 reads 0. A read
  is the reading of the moment the outage began.
- **Both channels say so.** 1952, "Alarm Code 2", reads 20101 from
  within 20 s of the start to the end, while the floats stand still; the
  web's current notices list 20101 `N2_ZENOTCONN`, its status's clock
  stops at the start, and a setting the central unit holds, the PV
  menu's gains, answers that it is not accessible
  ([2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice](verification/2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice.md)).
- **The graphs record nothing.** Their points resume once it ends.
- **It lasts 270 to 280 s** on display software `1.0-4103`, about half a
  minute on `1.0-4002`. The log's end of the notice is not the outage's.
- **The central unit does not restart**: the log records no restart, and
  values, not sentinels, follow it.
- **A PV run ended inside one**, with 74 written and unchanged; whether the
  outage ended it is open. The next start, 60 minutes after the store would
  have reached `PV006`, fits a stop at `PV006`
  ([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)).
  Another ran on through one that began with its start, at 79 rps when
  the reads moved again
  ([2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would](verification/2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)).

It came 0.38 times a day on `1.0-4002` and about 4 times a day since
`1.0-4103`, at a static address as at one by DHCP. It is the same while
this project's tools hold a session, by Modbus or the web, as while none
does
([2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night](verification/2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night.md)).
It comes only while a certain computer on the building's network is on:
since 2026-11-16, 98 while it was on, about 5 a day by night as by day,
and none in the 4.3 days it was off, a chance of 10⁻⁶·⁶; the rate's
fall after midnight is mostly that computer's off-time
([2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on](verification/2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on.md)).
The display's connection to myiDM depends on the same computer: 20017
`N2_MYIDM_NO_CONNECTION` comes 61 minutes after each of its shutdowns
and ends one to three minutes after it boots, so its on-time and the
display's myiDM connection are almost the same span; the hour between
them brought no 20101 in 15 nights, a chance of 0.04 to 0.08
([2026-12-12-myidm-drops-an-hour-after-the-computer-shuts-down-and-returns-as-it-boots](verification/2026-12-12-myidm-drops-an-hour-after-the-computer-shuts-down-and-returns-as-it-boots.md)).
Being on does not bring outages, though: none came from 2026-12-11
06:38 to the walk of 2026-12-12 18:04, 28.8 hours of them with the
computer on, where its rate gives 6.0, and 22.6 of those with three
captures of ours running
([2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on](verification/2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on.md)).
Nor do our captures keep them away: the next came on 2026-12-12 at
18:30:22, 9.3 hours into them
([2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice](verification/2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice.md)).
Nor does the heat pump's operation: with the computer on, 91 outages came
in standby, heating, a hot water charge and a defrost each at the share
of the time spent in it, about five a day whether the compressor ran or
not, and no start or stop of the compressor, a defrost or a charge in
the 10 minutes before one came more often than at the same hour on
other days
([2026-12-14-20101-comes-in-every-operating-state-at-its-share-of-the-time](verification/2026-12-14-20101-comes-in-every-operating-state-at-its-share-of-the-time.md)).

A consumer cannot take `ok` for a reading, but it can read 1950 to 1958
beside it: 1952 named the one outage read there
([2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice](verification/2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice.md)).
Every Modbus round of `IDM.Navigator.Rounds` reads them first and is
marked by them: an outage where one reads 20101, unknown where one was
not read, and `IDM.Navigator.Drive`, `idm-drive` with it, steps and
writes nothing after a round marked an outage. The mark lags the outage's start by the 20 s 1952 lagged the
floats, one or two rounds at 10 s; a check that every float repeats the
round before would close that gap, and is not made.
Every float of a Modbus round repeating the round before raw for raw is
the mark of a 20101 in the watches read too; a single temperature repeats
now and then outside one, and the web's rounded strings repeat for
minutes at rest.

## Open

- **What drops the link**: the display's software, the cable `XS2`, a
  port, or a central unit that hangs without restarting
  (`find-what-drops-the-link-between-display-and-central-unit`); and
  how the computer that is on in every outage brings it on, by its
  traffic on the building's network, to the internet, by the display's
  connection to myiDM, which it carries, or by something switched with
  it; and why none came from 06:38 on 2026-12-11 to 18:30 on
  2026-12-12, 35.9 hours, with our captures running and without. Two
  leads from the heat pump are within chance: the first half hour after
  a compressor start, at 1.7 times the rate, and the bivalent stage
  switching on, followed twice of six times by an outage within four
  minutes
  ([2026-12-14-20101-comes-in-every-operating-state-at-its-share-of-the-time](verification/2026-12-14-20101-comes-in-every-operating-state-at-its-share-of-the-time.md)).
- **Whether every outage lands in 1950 to 1958**, in 1952 or whichever
  alarm code is free, since 1950 held 20005 in the one read; the rounds'
  mark rests on it. A Modbus watch of 1950 to 1958 alone, without the web
  captures, would add outages at little cost.
- **Whether an outage ends a PV run**, which one did not, and whether a
  write during one reaches the central unit
  (`whether-a-write-during-a-20101-reaches-the-central-unit`).
- **What the uPC is**, and where it sits.
