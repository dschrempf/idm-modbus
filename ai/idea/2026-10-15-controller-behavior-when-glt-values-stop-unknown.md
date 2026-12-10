# What the controller does when written values stop arriving is unknown

An idea since 2026-12-05: it is due register by register, as each is
listed as a target, and none is planned; idm-manager's first version
writes 74 only. The doc `table-transcription`, read before adding a
target, names this note.

## The question

Several registers let a building management system replace a sensor or feed a
value: 1690 the outdoor temperature, 1692 the humidity, 1650–1662 the room
temperatures, 1716–1722 the store and hot water tank temperatures, 74 to 86
the PV and house values, 1696 the heating temperature request. 812663 asks
for some of them to be written cyclically — 1696 "alle 10 Min." — and says
nothing about what happens when they stop. Possible answers per register:
the controller falls back to its own sensor, holds the last value, uses the
default, or raises a fault.

A menu parameter gates some of them — "GLT Außentemperatur" and "GLT
Feuchtewert" for 1690 and 1692, "GLT Raumsensor" for a circuit's room
temperature, PV008 for 74 — and none is named for 1716–1722 or 1696.

A consumer that writes any of them must know what its own failure does to
the house. If the controller holds the last outdoor temperature, a crashed
consumer can stop the heating.

## How we might solve it

Per register, activated as a target together with this test:

1. Note the gate it needs, and whether setting the gate costs an EEPROM
   cycle; leave a sensor-replacing one ungated where possible.
2. Write a value distinct from the real one, cyclically, and confirm the
   controller uses it (`N2_GLTMON` shows the last value written).
3. Stop writing and watch the value the controller uses and its notices for
   longer than the cycle the manual asks for.
4. Record each in a dated `doc/verification/`, and restore the gates.

74 went first, as a consumer writes it first, and all three steps are
done: the register holds its value and the controller acts on it, starting
a charge an hour after each stop for three hours at least
(`doc/verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md`;
`doc/pv-control.md`, "A value no one renews"). What `SSYSPV030`'s five
hours do is left open. The others follow, each when it is listed as a
target.
