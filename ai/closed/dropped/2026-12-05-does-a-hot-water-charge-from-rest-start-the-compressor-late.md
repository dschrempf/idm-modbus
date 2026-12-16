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
05:15:01 with M1 at 05:18:41, 3 min 40 s; that part of the walk holds
(`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`),
and from 2026-11-30 on it shows 51 to 54 s again. It is the first start
after the switch-off of 2026-11-28 21:27 to 21:33: whether the first start
after a power-on waits longer is a question of its own. The same walk's
starts before that restart, at 31 s, do not count.

## Dropped 2026-12-16

A question of the heat pump's behavior that no consumer needs: a start a
minute or two later changes nothing a manager decides. One charge is the
evidence, kept above.
