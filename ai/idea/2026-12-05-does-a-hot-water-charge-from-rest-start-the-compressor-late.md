# Does a hot water charge from rest start the compressor late?

A lead of `record-the-hot-water-stop-and-circuit-d-of-2026-11-24`, checked
against the captures on 2026-12-05.

`doc/heat-pump.md` ("A start and a stop") has the compressor start 50 s
after the request. In the eight-day graphs of the walks of 2026-11-26 and
2026-11-27, which agree:

- nine heating starts from rest, 2026-11-20 to 2026-11-27, show M1 (53)
  51 to 54 s after `N2_HEATING` (10001) turned 1;
- the one hot water charge from rest, 2026-11-21, shows M1 at 13:17:24,
  2 min 20 s after `N2_HOTWATER` (10003) turned 1 at 13:15:04, after a
  standstill of 36 minutes, past the minimum one.

One charge is no measurement. What to read: a charge from rest under a
watch, 1090, 1074, 1100 and the valve's state each round, to see what the
80 s beyond a heating start wait for (the switching valve's stroke is a
guess). Charges began at 13:00 on most days of the walks, so a watch from
12:55 on a day the pump rests at noon catches one.

The walk of 2026-12-03 has a heating start from rest on 2026-11-29 at
3 min 40 s; that walk's times are suspect,
`two-walks-disagree-on-the-graph-history-of-2026-11-26`.
