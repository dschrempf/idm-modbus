# What ends the lock of the quick setback

Named by the house, in its archive's note on the installation, as a
controller question for a session here; reading only.

## The question

`HSx42` `N2_QUICK_REDUCTION`, on for circuits A and C (the walk of
2026-11-27), switches the circuit's pump off at the change from Normal to
Eco if the room is warmer than the Eco target, by the controller's help
text `N2D_QUICK_REDUCTION` (in the translations of the web UI capture of
2026-11-05). The circuit then reads "Heizen" at 1498
or 1500, a set flow of 0 and its pump off; since it does not read "Aus",
its frost protection does not act. What ends the lock the help text does
not say.

The house's note has three changes to Eco: A left the lock after five
minutes at about 1.0 K above its Eco target, and after 58 minutes at 1.9 K;
C stayed in it at about 1.0 K, on the same heating curve and in a similar
outdoor temperature. The candidates: the room falling below the Eco target,
a time, the next change of mode.

Circuit D has no room sensor (`HSD02` 0) and no `HSD42`, so its Eco at
10 °C, `doc/heat-pump.md` "A circuit's Eco", is not this lock.

## How to answer it

A watch across the change to Eco, until each circuit's pump runs again or
Normal begins:

- Modbus: 1364 and 1368, the rooms; 1378 and 1382, the set flows; 1498 and
  1500, the active modes;
- web: each circuit's pump, which no register reads, and its Eco target
  `HKx05`, at Fachmann level where the page needs it
  (`idm-web --watch --fachmann`).

The finding goes into `doc/verification/`, what it changes into
`doc/heat-pump.md`; the house's note then cites the measurement by its
path.

## Where it stands

Neither half needs the Fachmann level: Kunde reads the pumps, M31 and M33
on the digital output page 4789, and the Eco targets with `idm-web --show
6840 7736`, HKA05 18.5 and HKC05 18.0 on 2026-12-11. The change to Eco of
that evening is in two captures, which run on until the lock ends:

- `captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`, the
  Modbus registers above every 10 s since 08:31;
- `captures/navigator-10-webwatch-20.24-2608-2026-12-11-1658.jsonl`,
  4768, 4782 and 4789 every 30 s since 16:58.

C changed at 16:00 with its room at 17.9 °C, 0.1 K below its Eco target:
its set flow fell from 32.6 to 24.5 °C, not to 0, and M33 still ran at
16:58. No lock, as the help text's condition says. A changed at 17:00 with
its room at 19.9 °C, 1.4 K above: its set flow fell to 0.0 at 17:00:02,
M31 read 0 at 17:00:27, and 1498 stayed 1 "Heizen"
(`doc/verification/2026-12-11-the-quick-setback-locks-only-a-circuit-whose-room-is-above-its-eco-target.md`).

What ends the lock stays open. Dominik expects the room falling below the
Eco target; the house's three changes above, A leaving it at about 1.0 K
above and C staying at 1.0 K, do not fit that alone. The captures of
2026-12-11 run on and may hold A's end; reading them, M31 against 1364
and 18.5 °C, answers it for one night, at no cost.

## Next: from the history, no new run

Dominik's proposal: answer it from what is recorded already, the rooms and
the pumps' running of past evenings. The webapi walks hold the
controller's 30-hour graphs, among them "HK A und B" with the rooms; the
house's note reads their room temperatures as means over about 1.6 hours,
so they place the end only roughly, and a graph is exact only back to the
last restart (`captures/README.md`). For each evening a walk covers: the
change to Eco, room against `HKx05` (which the walks and dumps date), and
when the pump ran again. The dumps of those evenings add single exact
reads, and the watch of 2026-12-11 the room every 10 s.

## Outcome, 2026-12-11

Answered from the history, with no new run: the lock ends when the room
falls to the Eco target. A, locked at 17:00 on 2026-12-10 with its room
about 0.6 K above 18.5 °C, got Eco's set flow and its pump back at 00:24,
the room then at about 18.51 °C by the graph's means; locks whose room
stayed above the target held until Normal, up to 13 hours. The house's
cases that did not fit were A switching to "Aus" with `HKx09` at 4.0, not
ends of the lock. The graph read for it is
`captures/navigator-10-webgraph-20.24-2608-2026-12-11-1713.json`; the
finding is
`doc/verification/2026-12-11-the-quick-setbacks-lock-ends-when-the-room-falls-to-its-eco-target.md`,
and `doc/heat-pump.md` "A circuit's Eco" carries it. What switches a
locked circuit to "Aus" is a new open question there.
