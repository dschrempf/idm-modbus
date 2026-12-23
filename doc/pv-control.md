# The PV control

What the controller does with a PV surplus written to 74, and with the two
registers beside it that bear on a PV run, the target at 88 and the power
limit at 4108. Every claim cites the run that measured it; a claim of a
source alone says so. All runs but two charged the heating store, those
two the hot water tank ([below](#a-pv-hot-water-charge)), on software
20.24-2608 but the last, on 20.24-2614.

## The path

812184 and 812170 §4.3.10 describe it: a building management system writes
the surplus to 74, in kW, and the pump starts "sobald der PV-Überschuss höher
ist als die Aufnahmeleistung". It takes, besides Modbus TCP, `PV008` at
"Gebäudeleittechnik/Smartfox", a setting no register reaches. The PV menu,
`PV001` to `PV031`, is not on Modbus either
([sources.md](sources.md#the-supporting-documents)). The settings that
matter here:

| Setting                            | What it is                                                   | Here                                                             |
| ---------------------------------- | ------------------------------------------------------------ | ---------------------------------------------------------------- |
| `PV001` 10326                      | PV charges the heating store                                 | Yes                                                              |
| `PV002` 10312                      | PV charges the hot water tank                                | No; Yes since 2026-12-14                                         |
| `PV005` 10319                      | the tank's maximum for a PV charge                           | 60 °C since 2026-12-14                                           |
| `PV030` 13299                      | a charge is allowed once the tank is this far below `PV005`  | 4 K                                                              |
| `PV006` 10333                      | the heating store's maximum for a PV charge                  | 32 to 40 °C                                                      |
| `PV031` 13300                      | a charge is allowed once the store is this far below `PV006` | 2 to 6 K                                                         |
| `PV011` 10389                      | the interval 74 is averaged over                             | 2.0 min; 0.1 min since 2026-11-10                                |
| `PV015` 10396                      | a shift of the forecast draw                                 | 0                                                                |
| `IV017` to `IV019`, 10403 to 10417 | the gains, P, I and D                                        | 5.0, 10.0, 0.0; `IV017` 2.0 from 2026-12-14, 1.0 from 2026-12-20 |

`PV005` and `PV030`, and `PV025` `N2_BIVALENCE_WW`, the electric heater's
share of a PV charge, at No, show in a walk only with `PV002` at Yes: the
walk of 2026-12-12, at No, leaves them out, that of 2026-12-14 holds them
(`captures/navigator-10-webapi-20.24-2608-2026-12-14-1825.json`). The help
text `N2D_PV_HOT_WATER_HYSTERESIS` reads `PV030` against the tank's lower
sensor, as `N2D_PV_HEATING_HYSTERESIS` reads `PV031` against the store's.

The compressor's minimum runtime, 5412, and minimum standstill, 5419, are
in [heat-pump.md](heat-pump.md#a-start-and-a-stop).

The PV page, 10263 `N2_PV_POWER`, prints 74 as `Überschuss` and the forecast
the surplus is weighed against as `mom./prog. Leistung Heizen`, 0.7 to 0.9
kW, rising with the store's temperature
([below](#the-power-limit-at-4108)), and for hot water as `mom./prog. Leistung Vorrang`, 1.9 kW
([2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005](verification/2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005.md)).
4122 reads 0.0 at standstill; the forecast is on the page alone
([2026-11-05-pv-surplus](verification/2026-11-05-pv-surplus.md)). While a PV
run stands the request reason reads `RD_REQ_PV`
([web-backend.md](web-backend.md#the-request-reason)).

## What 74 is

**A surplus in kW.** 3.0 written to a machine with no request of its own
started a store charge within two minutes, and the charge ran with 74 at 3.0
until the store reached `PV006`
([2026-11-05-pv-surplus](verification/2026-11-05-pv-surplus.md)).

**A surplus measured at the grid.** The controller adds its own draw back to
74, as a surplus measured at the grid needs; the help text of `PV010` says so
for an "Excess" signal. A running charge held past the minimum runtime with
1.7 and with 0 written against a draw of 3.9 kW, and stopped within 72 s of
-0.5. So 0 is not "no surplus": to a running charge it is a surplus exactly
covering the draw. A value below 0 ends a charge
([2026-11-06-pv-surplus-own-draw](verification/2026-11-06-pv-surplus-own-draw.md)).

**Weighed as its mean over `PV011`**, for the start, the speed and the stop
alike, so a change at 74 reaches the controller as a ramp
([2026-11-06-pv-surplus-loop](verification/2026-11-06-pv-surplus-loop.md)).

## What starts a run

812184: a mean surplus above the forecast draw, shifted by `PV015`. Measured:
1.0 against a forecast of 0.8 kW started nothing in 12 minutes; a mean of
about 1.0 against 0.7 kW did, and one of about 1.2 against 0.7 kW did within
71 s. A margin of about 0.3 kW over the forecast fits all three; `PV015` is
0, so it is not that
([2026-11-06-pv-surplus-own-draw](verification/2026-11-06-pv-surplus-own-draw.md),
[2026-11-06-pv-surplus-loop](verification/2026-11-06-pv-surplus-loop.md),
[2026-11-07-pv-target](verification/2026-11-07-pv-target.md)).

The compressor and its start program follow the request as in any other
run ([heat-pump.md](heat-pump.md#a-start-and-a-stop)).

**A PV start waits 30 or 60 minutes after a PV stop.** After a stop at the
minimum runtime, with 74 at 0, a request came 29 min 59 s after it, with
2.0 standing at 74 for the 20 minutes past the standstill of 5419; on
2026-11-06 none came from 9 to 19 minutes after one
([2026-11-07-pv-target](verification/2026-11-07-pv-target.md)). After a
stop at `PV006` it came 60 minutes after, twice, with the store below the
hysteresis for 56 of them
([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)).
No source names the setting. B38 falls about 2.5 K in the four minutes
after a stop, so the wait, not the hysteresis, decides when the next
charge may start.

A power limit at 4108 of 1.0 to 1.5 kW written before the start does not
hold it off ([below](#the-power-limit-at-4108)).

## What sets the speed

The help texts name a PID controller per mode, `N2_CA20PV_PID_HEAT_Y`,
`…_PRIO_Y` and `…_COOL_Y`, and a target consumption, `N2_PV_POWERTARGET`.
The PV menu at installer level holds one set of gains, `IV017` to `IV019`;
with D at 0 it is a PI controller. `IV018` is a reset time: doubled from
10 to 20, it slowed the speed's rate at a bound to 0.50 to 0.59 times
([2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would](verification/2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)).
`IV017` scales the integral too: from 5.0 to 1.0 it slowed the rate 6 to
13 times, more than in proportion, though between runs a month apart
([2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0](verification/2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md)).
No source states the units of either, and no step of the speed answered
a step at 74, the proportional term a PI controller has, at either
setting.

The runs read as such a controller on the error "mean of 74 over `PV011`
less 0.25 kW", bounded by the heating floor, 24 rps, and the top, 120 rps,
which is `IV002` at its 100 %
([heat-pump.md](heat-pump.md#the-compressors-speed-and-draw)):

- **The target is +0.25 kW at 74, not 0.** With `PV011` at 0.1 min, past
  the start program, 74 at +0.25 held the speed where it stood, at 26.6,
  45.8 and 27.7 rps; above it the speed rose and below it fell, 5.8 to 7.5
  rps a minute for each 0.01 kW off 0.25, from +0.2 to +0.3 and at any
  speed: the integral term
  ([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
  Whether 0.25 is a setting, `N2_PV_POWERTARGET` or a constant, no source
  states. A consumer that writes the export as measured leaves 0.25 kW to
  the grid while a run holds.
- **A constant between 0 and +0.25 holds a run at the floor**, 24 rps at
  0.63 to 0.75 kW: +0.1 held one there for 45 minutes, and the run, at the
  floor or above, went on to `PV006` 77 minutes after its start
  ([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
- **A constant well above +0.25 drives the speed to the top**, from the
  start program to 120 rps
  ([2026-11-06-pv-surplus-own-draw](verification/2026-11-06-pv-surplus-own-draw.md)).
  The top is `IV002`'s: at 80 % a constant 1.2 held 96.0 rps, 2.4 to 2.7
  kW, to `PV006`, three times
  ([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)).
- **The start program's speed holds for 4 to 9 minutes.** At +0.1 the
  speed held 50.4 rps for 8 min 20 s after the start and then fell to the
  floor within 40 s
  ([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md));
  on 2026-11-10 a 74 of about +0.8 raised it after about 4 minutes
  ([2026-11-10-pv-loop-at-0-1-min-swings](verification/2026-11-10-pv-loop-at-0-1-min-swings.md)).
  A mean of 0 held 50.4 for nine minutes, to the minimum runtime
  ([2026-11-07-pv-target-ignored](verification/2026-11-07-pv-target-ignored.md)).
- **A meter-style 74 overshoots.** Written as a meter reads it, with `PV011`
  at 2 minutes, the speed climbed from the start program to the top while
  the mean was still positive, and fell back once it turned; the run ended
  before the minimum runtime
  ([2026-11-06-pv-surplus-loop](verification/2026-11-06-pv-surplus-loop.md),
  [2026-11-07-pv-target](verification/2026-11-07-pv-target.md)). With
  `PV011` at 0.1 min it no longer ran to the top but swung between about 35
  and 95 rps, some 90 s from peak to peak: the lag left is the feed's, 74
  written every 10 s from a 4122 read every 10 s, and the gains are too high
  for it ([2026-11-10-pv-loop-at-0-1-min-swings](verification/2026-11-10-pv-loop-at-0-1-min-swings.md)).
  Clamped to ±0.1 kW around the target, the swing shrank to about 15 to
  20 rps, 0.4 to 0.5 kW, but did not die down: it met both bounds every 50
  to 80 s at 2.0, 1.5 and 1.2 kW of PV, after three and a half minutes at
  2.0 in which it had settled, and ended only at the floor, at 1.0
  ([2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it](verification/2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md)).
- **With `IV017` at 1.0 a meter-style 74 settles.** The same clamp and
  schedule held the written value within +0.16 to +0.30 at 2.0, 1.5, 1.2
  and 1.0 kW of PV, the speed within 2 to 5 rps at each; a step of the PV
  took 1 to 1.5 minutes to follow
  ([2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0](verification/2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md)).
  With `IV018` at 20 as well it settles too, and takes twice as long
  ([2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would](verification/2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)).
  Without the clamp it settles at 2.0 kW as well, the written value within
  +0.21 to +0.30 and the speed within 3 rps, but a step of the PV larger
  than the margin of 0.25 kW makes 74 negative before the loop follows,
  and ends the run ([2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run](verification/2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run.md)): it was the
  clamp's lower bound that carried the loop through each step.
- **At `IV017` 2.0 a clamped 74 swings.** The same clamp brought the
  draw to 1.0 and 2.0 kW, `pv` 1.25 and 2.25, within 78 to 108 s of a step
  and held it there as a mean, but the draw swung about every 45 s, 0.72
  to 1.26 kW at 1.0 and 1.66 to 2.28 at 2.0, 74 meeting a bound in about
  half the writes, and did not die down within 15 minutes
  ([2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s](verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md)).
- **How long the top holds once the mean falls below the target varies**:
  20 s, 10 s and 100 s in three runs, and a mean of 0 held 120
  rps for three minutes
  ([2026-11-07-pv-target-ignored](verification/2026-11-07-pv-target-ignored.md)).

So 74 alone holds a run at low power, the floor's 0.7 kW, as long as the
store takes; 4108 holds one at 1.0 kW and above.

## What stops a run

812184: available PV power below the requested, after the minimum runtime.
The stops measured:

| Run                                                                                                                                            | After         | Speed, rps  | 74                                     | Ended by                                     |
| ---------------------------------------------------------------------------------------------------------------------------------------------- | ------------- | ----------- | -------------------------------------- | -------------------------------------------- |
| [2026-11-05](verification/2026-11-05-pv-surplus.md)                                                                                            |               | top         | 3.0                                    | the store at `PV006`                         |
| [2026-11-06, morning](verification/2026-11-06-pv-surplus-own-draw.md)                                                                          | past 10 min   | 81, falling | -0.5, mean negative 72 s               | the mean                                     |
| [2026-11-06, evening](verification/2026-11-06-pv-surplus-loop.md)                                                                              | 8 min 10 s    | floor       | meter-style, mean back to 0 from below | ?                                            |
| [2026-11-07, noon](verification/2026-11-07-pv-target.md)                                                                                       | 8 min 0 s     | 60, falling | meter-style, mean -1.23                | ?                                            |
| [2026-11-07, noon](verification/2026-11-07-pv-target.md)                                                                                       | 10 min 21 s   | floor       | 0, 88 at +1.0                          | the minimum runtime                          |
| [2026-11-07, evening](verification/2026-11-07-pv-target-ignored.md)                                                                            | 10 min 10 s   | 50.4        | 0                                      | the minimum runtime                          |
| [2026-11-07, late](verification/2026-11-07-power-limit.md)                                                                                     | 5 min 10 s    | 112.5       | 2.0                                    | 4108 at 0.8                                  |
| [2026-11-08](verification/2026-11-08-power-limit-cap.md)                                                                                       | 46 min 30 s   | 52–59       | 2.0                                    | the store at `PV006`, 4108 at 1.5            |
| [2026-11-09, noon](verification/2026-11-09-power-limit-floor.md)                                                                               | 17 min 30 s   | 38          | 2.0                                    | 4108 at 0.9                                  |
| [2026-11-09, evening](verification/2026-11-09-power-limit-held-at-1-0.md)                                                                      | 30 min 50 s   | 37          | 2.0                                    | 4108 at 1.0, store 2.1 K below `PV006`       |
| [2026-11-10](verification/2026-11-10-pv-loop-at-0-1-min-swings.md)                                                                             | 8 min 0 s     | 82, rising  | meter-style, 6 s mean -0.18            | ?                                            |
| [2026-11-11](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)                                                                       | 77 min 3 s    | 34, rising  | +0.255, at +0.1 to +0.3 before         | the store at `PV006`                         |
| [2026-12-10](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)                                            | 19 and 20 min | 96, `IV002` | 1.2, written once                      | the store at `PV006`, twice                  |
| [2026-12-11](verification/2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md)                           | 52 min 53 s   | floor       | +0.15 to +0.35                         | -0.5, the finals, store 2.6 K below `PV006`  |
| [2026-12-11, `IV017` 1.0](verification/2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md)                                 | 31 min 54 s   | 25          | +0.15 to +0.35                         | -0.5, the finals, store 2.5 K below `PV006`  |
| [2026-12-12, `IV018` 20](verification/2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)                                   | 108 min 39 s  | floor       | +0.15 to +0.35                         | the store at `PV006`                         |
| [2026-12-13, unclamped](verification/2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run.md)       | 12 min 10 s   | 71          | meter-style, -0.25 after a step        | the mean, within 9 s                         |
| [2026-12-14, hot water](verification/2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005.md)           | 14 min 30 s   | 72.1        | +0.15 for 10 min 19 s, +0.35 before    | 74 below +0.25 for 10 min                    |
| [2026-12-15, hot water](verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md)                           | 83 min 50 s   | 39.9        | +0.15 for 10 min 19 s, 3.0 before      | 74 below +0.25 for 10 min                    |
| [2026-12-20, `IV017` 2.0](verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md)           | 57 min 41 s   | 33–65       | +0.15 to +0.35                         | -0.5, the finals, store 0.15 K below `PV006` |
| [2026-12-21, 4108](verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md) | 30 min 8 s    | 39.6        | 3.0                                    | 4108 at 0.9                                  |
| [2026-12-21, late](verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md)                   | 43 min 0 s    | 79          | 3.0                                    | the store at `PV006`, 4108 at 2.75           |
| [2026-12-22](verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md)               | 62 min 20 s   | 36          | 3.0                                    | 4108 at 1.0, store 2.1 K below `PV006`       |
| [2026-12-23](verification/2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw.md)                    | 75 min 11 s   | 96, `IV002` | 3.0                                    | -0.5, the finals, store 0.4 K below `PV006`  |

What they show, the store charges first:

- **The store's maximum ends a run** that nothing else ends, with 74 still
  positive. It is B38 that reaches it: B45 and B125 stood above `PV006` for
  11 minutes before a stop that came with B38 at 40.01 °C
  ([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
- **0 at 74 ends a run at the minimum runtime** from the start program's
  speed, the store 9 K below `PV006`; at the top it held one past it.
- **A meter-style run ends at about 8 minutes**, its mean at or below 0,
  three times, before the 10 minutes of 5412, whose help text excepts only a
  fault. A constant 0 at 74 held to 5412, and a negative mean of 40 s at 6
  to 7 minutes did not end a run.
- **A negative mean past the minimum runtime ends a run within one
  round** with `PV011` at 0.1 min: -0.25 at 12 minutes, 8.7 s
  ([2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run](verification/2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run.md)); with
  `PV011` at 2 min, -0.5 took 72 s.
- **A mean above 0 ends no store charge**, below the target as well as
  above it: +0.1 to +0.3 held one for 77 minutes, to `PV006`, with no stop
  at 8 minutes, the minimum runtime or 30 minutes.
- **4108 below 1.0 ended a run at once**, within 10 s, three times, the
  minimum runtime notwithstanding, and 1.0 ends one once the store reaches
  37.9 °C ([below](#the-power-limit-at-4108)).
- **A hot water charge ends ten minutes after 74 falls below +0.25**,
  though 74 stays positive: twice, 10 min 9 s to 10 min 19 s after the write,
  once with 74 falling before the minimum runtime ran out and once 63
  minutes after, at 72.1 and at 39.9 rps
  ([2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25](verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md)).
  So 812184's `PV002` text holds for it, a charge ending once the PV power
  falls below the requested past the minimum runtime, if the requested is
  the draw and the 0.25 kW margin; 3.0 held one for 73 minutes.

## The PV target at 88

812170 prints 88 as `PV-Zielwert (Smartfox und Solar-Log)`, a volatile
`FLOAT` in kW, default 0, beside 74; the Smartfox, for which this path was
built, has a setting "Zielwert standardmäßig „0"" for an iDM pump. Both
read as though 88 were the export the controller holds the mean of 74 at.

It does not move the speed. With 74 at 0 and the speed steady, 88 at -1.0
for 3 minutes moved nothing, and +1.0 for 3 minutes moved nothing either; a
fall that once followed +1.0 came at the end of the minimum runtime
([2026-11-07-pv-target](verification/2026-11-07-pv-target.md),
[2026-11-07-pv-target-ignored](verification/2026-11-07-pv-target-ignored.md)).
Those steps came while the speed held the start program's; past it, with
the speed at the floor and 74 at +0.1, 0.15 below the target, -1.0 for 4
minutes moved nothing either
([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
12763 lists 88 as written, and the PV page prints nothing that follows it.
On a Navigator 2.0 a user reports no visible effect either.

## The power limit at 4108

The power limit at 4108 is in
[registers.md](registers.md#4108-to-4114-the-power-limits). Beside 74 at
2.0, and at 3.0 from 2026-12-21 on, the runs on 20.24-2614:

| Run                                                                                                                                            | 4108 | Written          | What it did                                                                                      |
| ---------------------------------------------------------------------------------------------------------------------------------------------- | ---- | ---------------- | ------------------------------------------------------------------------------------------------ |
| [2026-11-07](verification/2026-11-07-power-limit.md)                                                                                           | 0.8  | at 3.1 kW        | ended the run within 9 s, without coming down first                                              |
| [2026-11-08](verification/2026-11-08-power-limit-cap.md)                                                                                       | 1.5  | before the start | capped the draw near 1.4 kW for 42 min, one step past the start program, to `PV006`              |
| [2026-11-09, noon](verification/2026-11-09-power-limit-floor.md)                                                                               | 1.2  | before the start | let the start program draw 1.24 to 1.30 kW, then held 1.19 on average past the minimum runtime   |
|                                                                                                                                                | 1.0  | under the run    | brought the speed to 38.4 rps within 20 s and the draw to 0.98 kW                                |
|                                                                                                                                                | 0.9  | under the run    | ended the run within 8 s                                                                         |
| [2026-11-09, evening](verification/2026-11-09-power-limit-held-at-1-0.md)                                                                      | 1.0  | before the start | let the start program draw up to 1.43 kW, then held 1.01 on average, 37 to 41 rps, for 26 min    |
| [2026-12-21, 2614](verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md) | 1.0  | at 2.79 kW       | brought the draw to 1.00 kW within a minute, without a stop                                      |
|                                                                                                                                                | 2.0  | under the run    | let the draw rise within 37 s, to 1.80 kW, held for 5 min                                        |
|                                                                                                                                                | 1.5  | under the run    | brought the draw to 1.39 kW within 27 s, held for 5 min                                          |
|                                                                                                                                                | 1.0  | under the run    | brought the draw to 1.02 kW within 27 s, held for 5 min                                          |
|                                                                                                                                                | 0.9  | under the run    | ended the run within 10 s                                                                        |
| [2026-12-21, late](verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md)                   | 1.25 | before the start | let the start program draw 1.13 to 1.47 kW for 9 min, then held 1.21 for 6 min to the next step  |
|                                                                                                                                                | 2.25 | under the run    | let the draw rise within 28 s, to 2.04 kW, held for 15 min                                       |
|                                                                                                                                                | 2.75 | under the run    | let the draw rise within 18 s, to 2.49 kW, held for 12 min, to `PV006`                           |
| [2026-12-22](verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md)               | 1.0  | before the start | let the start program draw 1.13 to 1.31 kW for 10 min, then held 1.00 for 5 min to the next step |
|                                                                                                                                                | 2.22 | under the run    | let the draw rise within 48 s, to 2.01 kW, held for 15 min, twice                                |
|                                                                                                                                                | 1.0  | under the run    | brought the draw to 1.00 kW within 48 s, held for 15 min                                         |
|                                                                                                                                                | 1.0  | under the run    | brought the draw to 1.00 kW, and the run ended after 2 min 19 s, the store at 37.9 °C            |
| [2026-12-23](verification/2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw.md)                    | 1.38 | at 2.8 to 2.9 kW | brought the draw to 1.29 kW within 58 s, held for 15 min, twice                                  |
|                                                                                                                                                | -1.0 | under the run    | let the draw rise to `IV002`'s top within 58 s, held for 15 min, twice                           |

So a limit from 1.0 to 2.75 sets the draw of a PV run after its start
program. Lowered, from the top as well, it caps the draw within a minute
without a stop; raised under a running compressor, the draw follows within
a minute too; and a level holds, steady, for 15 minutes
([2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run](verification/2026-12-21-on-2614-4108-sets-the-draw-from-1-0-to-2-0-kw-short-of-the-limit-above-1-0-and-0-9-ends-the-run.md),
[2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75](verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md)).
Above 1.0 the draw falls short of the limit, the inverter's own power with
it, for a reason not known ([below](#open)): on 20.24-2614, 1.21 kW at
1.25, 1.29 at 1.38, 1.39 at 1.5, 1.80 at 2.0, 2.0 at 2.22, 2.03 at 2.25 and 2.47 at
2.75. Up to 2.0 the levels lay on `draw ≈ 1.0 + 0.8 × (4108 − 1.0)`, which
puts 2.75 0.07 kW low; from 2.0 up the draw read 0.90 of the limit. On
20.24-2608 1.5 capped a run near 1.4 kW too. A limit of 1.0 to 1.5 does
not hold off a start, the request coming 68 s to 1 min 24 s after the first
write as without one.

**A limit too low for the store ends the run.** 0.8 ended one at once with
the store at 30.1 °C, and 0.9 two, at 33.5 and 36.1 °C, however close to
the draw; 1.0 ended both runs that held it to a store of 37.9 °C, after 30
and 62 minutes. Both softwares, 2608 and 2614, do so. The likely rule
is the forecast the PV page prints for heating
([above](#the-path)): it does not follow the limit but rises with the
store, past 0.75 kW near 29.5 °C and 0.85 near 35.2 °C, so to about 0.90
at 37.9 °C, and each of the five stops came with the limit no more than
about 0.1 kW above it. By that rule 1.05 holds to about 40.5 °C, 1.1 to
about 43, and 0.9 below about 32 °C; none of the three is tried
([2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0](verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md#what-ended-it)).
The line is the controller's, not the compressor's, whose floor is 0.7 kW.

The start program draws past a limit: on
20.24-2614, at 1.0 written before the start, 1.18 to 1.32 kW at 50.4
rps, and 1.70 within 17 s of 4108 going to -1.0, 5 min 21 s past the
start ([2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s](verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md));
at 1.25, 1.13 to 1.47 kW at the same 50.4 rps for 9 minutes
([2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75](verification/2026-12-21-on-2614-4108-holds-a-level-for-15-minutes-and-sets-the-draw-to-2-5-kw-at-2-75.md)).

## Setting the draw

74 stays in every range: it requests the run and keeps it going, and 4108
only caps the draw. A run that sets the draw does it in one of three:

| Draw                               | 4108      | 74                              |
| ---------------------------------- | --------- | ------------------------------- |
| 1.0 kW and above, to `IV002`'s top | the level | a constant 3.0, against the cap |
| the floor, 0.63 to 0.75 kW         | -1.0      | a constant +0.1                 |
| between, 0.75 to 1.0 kW            | -1.0      | a clamped export                |

- **4108 from 1.0**, measured up to 2.75. A level holds steady, where a
  clamped 74 at `IV017` 2.0 swings about every 45 s
  ([above](#what-sets-the-speed)). The draw falls short of the limit
  above 1.0, and a limit below 1.0 has ended every run
  ([above](#the-power-limit-at-4108)), so `idm-drive` takes for 4108 only
  -1.0 or a value from 1.0 up. 1.0 itself holds only up to a store of 37.9
  °C; a run that goes on past it wants a limit a little higher.
- **The floor by a constant.** +0.1 held a store charge at the lowest
  speed for 45 minutes and on to `PV006`
  ([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
  It holds no hot water charge: one ends ten minutes after 74 falls below
  +0.25 ([above](#what-stops-a-run)).
- **The clamp between.** Neither register alone reaches 0.75 to 1.0 kW.
  There 74 is the export of a simulated PV, clamped around the +0.25 the
  controller holds 74 at, a schedule's `pv`, `min` and `max`. It settled
  at every level from 1.0 to 2.0 kW of PV with `IV017` at 1.0
  ([above](#what-sets-the-speed)).

The start program draws past every range for its 4 to 9 minutes.

## A value no one renews

The register holds a value nobody renews
([modbus.md](modbus.md#what-a-write-does)), and a restart drops it to 0 ([modbus.md](modbus.md#a-restart)). 812184 and
the help text of `N2D_PVStaticHousepwrActive`, `SSYSPV031`, have a fallback
house consumption, `SSYSPV030`, take over "when the smart meter hasn't
delivered any new values for more than 5 hours"; here `SSYSPV031` reads No.
`SSYSPV030`, set from 1.0 to 0 kW under a run with 74 renewed every 10 s,
moved nothing
([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
**The control acts on it.** 1.2 written once, and nothing after it, ran a
charge to `PV006` and started the next 60 minutes after each stop, three
charges in three hours, until -0.5 was written
([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)).
A consumer that stops writing has to write a value that ends a charge
first; one that dies leaves the pump charging the store once an hour. On
a Navigator 2.0 the controller kept acting overnight on the last value
written, by an evcc user's report. What `SSYSPV030`'s five hours do to it is
not measured.

## A PV hot water charge

Two runs, with `PV001` and `PV002` at Yes: 74 the export of a simulated
2.25 kW clamped to +0.15 to +0.35
([2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005](verification/2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005.md)),
and 74 at a constant 3.0, lowered to +0.15 after 73 minutes
([2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25](verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md)):

- **A surplus above the forecast for hot water starts a hot water
  charge.** The request began in heating, and went over to hot water 40
  to 50 s later, with no store charge before it, as 812184 §2.3 says: a
  start in heating that goes over once the surplus exceeds the forecast
  for hot water. What a surplus between the two forecasts starts is not
  measured.
- **The controller, not the PV loop, sets its speed.** Past the start
  program the speed went to 72.1 rps at +0.15 and to 68.4 to 68.8 at
  3.0, so a larger surplus did not raise it. From a condensation
  temperature of 59 °C it fell as the flow rose, to 39.9 rps, the
  throttling and the floor of the controller's own hot water charges
  ([heat-pump.md](heat-pump.md#hot-water)); there it drew 1.4 to 1.7 kW,
  below the page's forecast of 1.9, and at 68 to 72 rps 2.1 to 2.5,
  above it.
- **74 below +0.25 for ten minutes ends it**
  ([above](#what-stops-a-run)), where a store charge holds at its floor.
  A consumer that holds a store charge with the export near 0 ends a hot
  water charge after ten minutes; one that wants the charge to go on
  writes +0.25 or more.
- **The hot water switch-off does not bound it**: the tank's lower
  sensor crossed 1034's 45 °C and the charge ran 54 minutes past it. Nor
  does a time: 3.0 held one for 73 minutes, until it was lowered, and the
  tank's lower sensor read 53.6 °C at the stop, rising 0.12 K a minute.

## Sources

- **812170 rev. 12, §4.3.10**, which 812663 prints word for word, and **812184
  rev. 13, chapter 2.5**: the path, the forecast at standstill, the mean over
  `PV011`, `PV015`'s shift, and the stop rule. For Solar-Log 812184 names an
  "Aktueller Aufnahme Zielwert" the GLT path does not show.
- **The Navigator 10 sheet**: the block for the GLT path, and the Smartfox's
  own settings for an iDM pump, a target of 0 and the pump's electrical power
  at nominal speed. What the Smartfox writes to 74 is not documented.
- **The controller's help texts**
  (`captures/navigator-10-webui-20.24-2608-2026-11-05-1641/`), in its
  English: `N2D_PV_HEATING_HYSTERESIS`, `N2D_PVTIMECONST`,
  `N2D_PVCONSUMPTIONOFFSET` ("the 'Actual/Predicted Power Consumption'
  value"), `N2D_MIN_RUNTIME_COMPRESSOR` ("In the event of an error, the
  minimum running time does not apply!"), `N2D_MIN_DWELL_TIME_COMPRESSOR`,
  and `N2D_PV_SIGNAL_TYPE` ("the signal value is reduced by the electrical
  power consumption of the heat pump when it is switched on"). Names without
  a setting in any capture: the PID outputs `N2_CA20PV_PID_*_Y`,
  `N2_PV_POWERTARGET` "Target Consumption", `N2_PV_TARGET` "PV target value",
  and `N2_ELECTRIC_POWER_WITH_PVOFFSET`. iDM's other controllers name an I
  term a reset time (`N2_PID_HEAT_TN`, `N2_HC_MIXER_I`), but the cascade's
  help texts use it as a gain once.
- **The PV menu**, 10256 `N2_PV`, at installer level
  (`captures/navigator-10-webapi-20.24-2608-2026-11-06-1148.json`): the gains
  `N2_MOD_POWER_CONTROL_P`, `_I` and `_D`, `float`, no unit, 0 to 1000,
  steps 0.1, 1.0 and 0.1. Their help texts are the untranslated keys.
- **The register page**, 12763: per address the controller's value and the
  last written `GLT Value`; during a run both read 74 and 88 as written.
- **The PV graph**, 101: channels 183 `T25xPV_AVAILPOWER` "akt.
  PV-Überschuss" and 184 `T25xHP_REQPOWER` "Mom/prog. Aufnahme", thinned as
  every graph is ([web-backend.md](web-backend.md#graphs)).
- **Community reports**, unverified here, in
  [sources.md](sources.md#community-work): the Home Assistant thread's 500 W
  margin and 10-minute runtime, evcc's overnight report, kodebach's on 88.

## Open

- **A meter-style loop through a step of the PV**: with `IV017` at 1.0 it
  settles unclamped at a steady PV, and a step below the draw ends the
  run; whether it follows a step that keeps 74 above 0, whether a longer
  `PV011` carries it through one below, and whether the target is the same
  with `PV011` at 2.0 min.
- **What made the speed fall** 11 to 12 rps in 20 to 30 s at 2.0 kW, with
  nothing written to call for it, three times, each 8 to 9 minutes after
  the start.
- **The speed's rate at a larger error**: past the start program an error
  of about +0.58 raised it 0.26 rps a minute per 0.01 kW, where ±0.10
  moved it 0.55 to 0.98 at the same `IV017`.
- **Why the start program's speed held 8 minutes** at +0.1 and about 4 at
  +0.8.
- **How long the top holds** once the mean falls below the target.
- **What "requested" is** in 812184's stop rule, why the minimum runtime
  does not hold, and why 0 held one run and ended another.
- **Whether the forecast is what ends a capped run**, and by which margin
  ([above](#the-power-limit-at-4108)): 1.05 or 1.1 past a store of 37.9
  °C, and 0.9 with the store below 30 °C, would tell
  (`which-limit-at-4108-ends-a-run-and-what-4108-does-outside-a-pv-run`).
- **Whether 88 weighs in the start or the stop.**
- **Why the draw falls short of 4108 above 1.0**, and its form: the
  line's factor of about 0.8, whether that is `IV002`'s 80 %, or 0.90 of
  the limit, which fits from 2.0 up; and whether a level holds through a
  defrost.
- **4108 beyond what was measured**: whether a limit below 1.0 holds off a
  start, and what 4108 does outside a PV run.
- **What `SSYSPV030`'s five hours do** to a 74 no one renews: the run
  that tried one ended after three.
- **A PV hot water charge** ([above](#a-pv-hot-water-charge)): where
  between +0.25 and 3.0 the line of its stop lies; whether a return
  above it inside the ten minutes resets them, and whether a negative 74
  ends it sooner; whether the ten minutes are `WP010`'s; whether a store
  charge follows it; and whether the tank reaches `PV005`, so whether a
  PV charge serves as a legionella charge
  (`pv-hot-water-charge-where-its-stop-line-lies-and-whether-it-reaches-pv005`).
- **What holds a PV start off for 30 or 60 minutes**, and whether the
  request reason shows a start that waits.
- **Whether the display's loss of the central unit ends a run**: one ended
  inside a 20101, with 74 unchanged; the next start, 60 minutes after the
  moment the store reached `PV006`, fits a stop at `PV006`
  ([controller.md](controller.md#20101-the-display-loses-the-central-unit)).
  Another ran on through one that began with its start
  ([2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would](verification/2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)).
- **What the Smartfox writes to 74**, which no source documents.
- **The units of `IV017` and `IV018`**, why `IV017` slows the integral
  more than in proportion, and why no proportional step shows; and
  whether the target of +0.25 is `N2_PV_POWERTARGET`; an installer-level
  walk during a run, searched for `CA20PV` and `POWERTARGET`, would show
  whether a page lists them.
