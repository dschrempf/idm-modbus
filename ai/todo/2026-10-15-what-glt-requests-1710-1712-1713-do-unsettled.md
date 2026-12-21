# What the requests 1710, 1712 and 1713 do is unsettled

## The question

Three volatile `BOOL` registers let a building management system ask the
controller to run. 812663 says this much:

- 1710 `Anforderung Heizen`: in a system that only manages its store and
  runs no heating control, the heat request comes through 1710, with the
  target from 1694. It "should be written cyclically, so the request is there
  again after the display or the machine restarts".
- 1712 `Anforderung Warmwasserladung`: starts a charge regardless of the tank
  temperature, and only withdrawing the request ends it.
- 1713 `Ext. Ansteuerung „Einmalige WW-Ladung“`: must be ended with 0.

Not said:

- Does 1710 start a store charge on a machine whose circuits run on their own
  time program and heating curve, or only on a pure store system?
- Does 1712 respect the setpoint 1032, or the refrigerant limit, and what
  ends a charge whose request is never withdrawn?
- Does 1713 end its charge at the setpoint by itself, so that the 0 only
  re-arms it?
- Does a request survive a restart of the controller, which the advice to
  write 1710 cyclically suggests it does not?
- What do 1091–1093, the demands, show while a request stands?

A consumer that drives the heat pump through these registers needs every
answer, and the second one is a safety question: a consumer that dies after
writing 1712 = 1 leaves the request standing.

## How we might solve it

Activate each in `data/navigator-10-targets.tsv` as its test begins; the
activation goes with the test. All three are volatile, so no EEPROM cycle is
spent:

1. With the tank below its setpoint, write 1713 = 1 and watch 1090, 1093,
   B48/B41 and the web backend until the charge ends; then write 0.
2. The same with 1712 = 1, withdrawn after a few minutes; then once more,
   left standing, to see what ends it — watched throughout, ready to
   withdraw.
3. With the circuits idle above the heating limit, write 1710 = 1 and watch
   1090, 1091, B38 and the store's target.
4. Record each in a dated `doc/verification/`, and the answers in the
   Haddock of the targets.

## Two reports from other machines

Both unmeasured here, and both from the Navigator 2.0; `doc/sources.md`,
"Community work", cites them.

- 1712 ends after exactly one hour
  (analogausgaenge-erweiterung-pumpen, github.com/kodebach/hacs-idm-heatpump#269),
  which would answer what ends a charge whose request is never withdrawn.
- 1710 clears itself after exactly one hour, and its target at 1696
  governs only above the heating circuits' own targets or once their
  "Heizkreis kann Anforderung stellen" is off (sensorwerte-fachmannebene,
  github.com/AndyNew2/hacs-idm-hpweb#10, a discussion). Step 3 should read 1710 back
  past the hour.
