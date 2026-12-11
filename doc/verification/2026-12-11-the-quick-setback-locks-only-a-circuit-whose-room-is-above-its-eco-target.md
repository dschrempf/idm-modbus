# The quick setback locks only a circuit whose room is above its Eco target

2026-12-11, on 20.24-2608, reading only. `HSx42` `N2_QUICK_REDUCTION`,
on for circuits A and C, switches a circuit's pump off at the change from
Normal to Eco if the room is warmer than the Eco target, by the help text
`N2D_QUICK_REDUCTION`. Two changes the same evening, one on each side of
the target, did what it says: C, 0.1 K below, went on heating at Eco's
set flow; A, 1.4 K above, read a set flow of 0 and its pump stopped,
while its active mode stayed "Heizen". What ends the lock was not watched.

## What was read

- **Modbus** every 10 s from 08:31
  (`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`): the
  rooms 1364 (A) and 1368 (C), the set flows 1378 and 1382, the active
  modes 1498 and 1500, and 1090 and 4122.
- **The web** at Kunde level: the digital output page 4789, with the
  circuits' pumps M31 (A) and M33 (C), every 30 s from 16:58
  (`captures/navigator-10-webwatch-20.24-2608-2026-12-11-1658.jsonl`),
  and the Eco targets `HKA05` 18.5 and `HKC05` 18.0, read with
  `idm-web --show 6840 7736` at 16:58; the walk of 2026-12-10 had the
  same (`captures/navigator-10-webapi-20.24-2608-2026-12-10-1852.json`).

| Circuit | Change to Eco | Room | Eco target | Set flow before | Set flow after | Pump                |
| ------- | ------------- | ---- | ---------- | --------------- | -------------- | ------------------- |
| C       | 16:00:02      | 17.9 | 18.0       | 32.6            | 24.5           | M33 1 at 16:58:27   |
| A       | 17:00:02      | 19.9 | 18.5       | 28.6            | 0.0            | M31 0 from 17:00:27 |

All in °C. C's set flow then stayed between 24.4 and 25.1; M33 read 1 in
every read of 4789. 1498 and 1500 read 1 "Heizen" throughout. 1090 read 0
at 17:00:12, the heat pump stopped, with C's set flow at 25.0.

## What it shows

- **The lock keys on the room against the Eco target at the change**:
  above it the circuit gets a set flow of 0 and its pump stops, below it
  the circuit heats at Eco's set flow.
- **The lock is not "Aus"**: 1498 reads "Heizen" while it stands, so a
  consumer cannot tell it from 1498; a set flow of 0 at 1378 to 1384
  with the mode at "Heizen" is the sign, which Eco at a `HKx05` of 10 °C
  gives too ([heat-pump.md](../heat-pump.md#a-circuits-eco)).

## What it does not settle

- **What ends the lock.** The room falling below the Eco target is the
  likely reading; it was not watched. It is the room falling to the
  target, read since from the controller's history
  ([2026-12-11-the-quick-setbacks-lock-ends-when-the-room-falls-to-its-eco-target](2026-12-11-the-quick-setbacks-lock-ends-when-the-room-falls-to-its-eco-target.md)).
- Whether C's pump ran from 16:00 on: 4789 was read from 16:58 only.

## Reproducing

From the Modbus watch, list 1364, 1368, 1378, 1382, 1498 and 1500
around 16:00 and 17:00; from the webwatch, M31 and M33 of each 4789
response; and read `HKA05` and `HKC05`, settings 6840 and 7736.
