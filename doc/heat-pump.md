# The heat pump

How the machine behaves, as far as a consumer of the registers needs to
know: its configuration, the compressor's speeds and draws, a start, a hot
water charge, frost protection, a circuit's pump and mixer. What the PV
control adds is in [pv-control.md](pv-control.md).

## The installation

|                                                                   |                                                                        |
| ----------------------------------------------------------------- | ---------------------------------------------------------------------- |
| Model                                                             | iDM AERO ALM 2-8, R290                                                 |
| Controller                                                        | Navigator 10 ([software-versions.md](software-versions.md))            |
| Heating circuits                                                  | A, C, D (D without a room unit), and B, the machine's internal circuit |
| Heat sink                                                         | an intermediate circuit and a safety heat exchanger to the house side  |
| Buffer                                                            | 300 l                                                                  |
| Domestic hot water                                                | 300 l                                                                  |
| Zone modules, solar, ISC, cascade, second heat generator, cooling | none                                                                   |

## The compressor's speed and draw

The modulation settings are percent of a speed, 1.2 rps per percent: the
defrost's `IV007` at 65 % ran at 78.0 rps, and the heating floor, `IV003` at
20 %, held 24.0 rps
([2026-11-05-floor](verification/2026-11-05-floor.md)). The draw is 4122,
the inverter's figure ([registers.md](registers.md#4122)).

| State                                              | Speed, rps | 4122, kW  | Measured                                                                                                                                   |
| -------------------------------------------------- | ---------- | --------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Heating floor, at 8.3 °C outdoors and 27.8 °C flow | 24.0       | 0.61–0.72 | [2026-11-05-floor](verification/2026-11-05-floor.md)                                                                                       |
| Start program, every mode                          | 50.4       | 0.9–1.4   | [2026-10-16-draw](verification/2026-10-16-draw.md), [2026-11-08-power-limit-cap](verification/2026-11-08-power-limit-cap.md)               |
| Hot water, held at the floor of the charge         | 39.9       | 1.5–1.7   | [2026-10-01-charge](verification/2026-10-01-charge.md)                                                                                     |
| Heating, unrestricted                              | 101–120    | 2.5–3.5   | [2026-10-16-draw](verification/2026-10-16-draw.md), [2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md) |
| Top, in a PV run                                   | 120        | about 4   | [2026-11-06-pv-surplus-own-draw](verification/2026-11-06-pv-surplus-own-draw.md)                                                           |

At the heating floor the compressor gave 2.8 kW of heat, a coefficient of
performance of about 4.1. Colder air or a warmer flow draws more at the same
speed; the floor was measured at one point. The heating cap, `IV002`, is
untested: set to 50 %, 60 rps, it did not bind in the one run that lowered
it, which never asked for more than the start program's speed.

## A start and a stop

On a request 1090 turns to the mode, and in the same round the charge pump's
signal at 1074 rises to 100. The compressor, 1100, starts 50 s later and the
signal drops to 60; 4122 leaves 0 a round after that. The start program
then holds 50.4 rps for three to four minutes, in heating, hot water and PV
runs alike ([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md),
[2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)).
A PV run with 74 below the PV control's target held it 8 min 20 s from the
compressor's start, and then fell to the floor within 40 s; why it held so
long is open
([2026-11-11-the-pv-control-holds-74-at-0-25](verification/2026-11-11-the-pv-control-holds-74-at-0-25.md)).
At a stop the compressor and the mode stop together, and the pump's signal
goes to -1 a round later, the flow with it
([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md)).

A heating run without the PV loop comes down to the floor on its own once
the flow nears its target, and held it for seven minutes
([2026-11-05-floor](verification/2026-11-05-floor.md)). A circuit requests
heat once its flow has stood below its set flow for its add-on time, `HKx59`,
15 min here; the operator gives the margin as 1 K
([2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)).

The compressor's minimum runtime is 10 minutes (setting 5412, `WP010`) and
its minimum standstill 10 minutes (5419); the PV control does not always
keep the first ([pv-control.md](pv-control.md#what-stops-a-run)).

## Hot water

The charge pump stands at its minimum, with no flow at 1072, for the first
four to ten minutes of a charge while the compressor heats the intermediate
circuit; 4126 reads 0 meanwhile. Two charges on 2026-10-16 stood there four
to five minutes, the charge of 2026-10-01 ten
([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md),
[2026-10-01-charge](verification/2026-10-01-charge.md)).

**A charge ends at the refrigerant circuit's limit, not at a time limit.** Every
charge from 2026-09-17 to 09-28 left the top of the tank at 59.0 to 59.7 °C,
from different starts and against targets of 60 to 64 °C, after different
durations. Sampled every 10 s, a charge to 64 °C throttled the compressor from a
condensation temperature of about 60 °C, held it at 39.9 rps for its last 58
minutes, and stopped with the condensation temperature at 69.4 °C; nothing
reported a fault. 812199 limits heating to a flow of 70 °C, falling below -10 °C
outdoors to 60 °C at -20 °C. The tank top ends ten degrees below because the
heat passes the intermediate circuit and the safety heat exchanger first
([2026-10-01-charge](verification/2026-10-01-charge.md)). So a legionella target
of 60 °C, `FW045`'s lowest, is out of reach of the heat pump alone on this tank.
The charge that took the top from 44 to 60 °C gave 2.7 units of heat per unit of
electricity.

## Defrost

1090 reads 8 `Abtauung`; the compressor stops, for a minute on
20.24-2608 and 2 min 20 s on 20.24-1574, then runs up to 78 rps, and 4126
goes negative, to about -7 to -8 kW, heat taken from the heat sink's water
([2026-10-16-draw](verification/2026-10-16-draw.md),
[2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](verification/2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)).
The 4-way valve M51 switches 15 to 22 s in and back as the defrost ends.
On 20.24-2608 a defrost lasts six minutes, and the machine goes back to
the mode it interrupted, a hot water charge included. The request reason is
absent during it ([web-backend.md](web-backend.md#the-request-reason)).

How often one comes is not the outdoor temperature's. On a day of snow at
0.5 to 1.8 °C the heat pump defrosted ten times in 11.8 hours of
operation, every 53 to 60 minutes of running; on the seven days before, at
-3.9 to 11.7 °C, once in 2.9 to 10.8 hours
([2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour](verification/2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md)).
What starts and what ends a defrost is open.

## Frost protection

Below `AE025`, 3 °C, each circuit with its frost protection on, `HSx40`,
runs its pump with a flow target of 10 °C, whatever its mode: circuit D,
switched off, ran too, until `HSD40` was turned off. The target is not
`AE026`'s 20 °C. It keys on a current temperature, B32 or B37, not the
average at 1002, and asks nothing of the heat pump while the flows stay
above 10 °C. A circuit not in frost protection reads 0.0 at its target
([2026-11-06-frost-protection](verification/2026-11-06-frost-protection.md)).
Only the system's mode "Aus", -1 at 1005, is documented to stop it. Where it
lets go is open. Since 2026-11-26 all three circuits' `HSx40` read `N2_NO`.

812199 §5.7 describes a second frost protection, of the outdoor unit: below
the frost protection outdoor temperature, `AE025`, while the heat pump's
flow is below an adjustable minimum, it starts the charge pump M73. It does
not key on the intermediate circuit's B33 or B34 against `AE026`'s 20 °C:
for five hours at 0.1 to 0.6 °C, with B33 down to 13.9 °C and B34 to
8.6 °C, M73 stood, and it ran only for a circuit's heating request, whose
reason never read `RD_REQ_FROST_PROT`
([2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request](verification/2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request.md)).
812199 §1.8 requires a heating-side minimum of 20 °C for the defrost, which
is what the web interface says `AE026` secures, so `AE026` is read as the
heat sink's minimum, B124 and B125; they stayed above 21.4 °C that night,
so this is not tested. The intermediate circuit holds antifreeze and cannot
freeze (the household's account), so B33 and B34 below 20 °C are no risk. Whether M73 runs is 1074 and the flow at 1072; 4789's M73
`Ladepumpe Wärmesenke EIN/AUS` reads 100 at rest too.

## A circuit's pump

A circuit's pump stops while the circuit's flow is above its maximum flow,
`HSx04`, though the circuit is in "Heizen" with a request, and starts within
30 s once the maximum is raised above the flow. The set flow does not stop
it: the pump runs with the flow above the set flow. `HSx04` also caps the
set flow. With a mixer that lets the buffer through, D's flow rises to the
buffer's temperature, and a maximum below that stops the pump minutes
after it starts
([2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum](verification/2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum.md)).
At what flow a stopped pump starts again, and whether the maximum stops a
circuit's frost protection too, is open.

## A circuit's mixer

A mixed circuit, `HSx01` `N2_HS_REGULATED`, drives its mixer by its flow
against its set flow: "Zu" while the flow is above it, held without a
break 7.8 K above, with `HSx07` the time of a full stroke and `HSx15` to
`HSx17` its PI loop. The controller offers no setting that reverses a
mixer, so the wiring decides which way "Zu" turns it, 812199 §6.8 brown
"auf" and black "zu". D's mixer turned the wrong way: once its stuck valve
was repaired, it stood open after 13 minutes of "Zu", and D's flow
stayed 8 to 9 K above the buffer's sensor, B38. With its two control wires
swapped at the actuator, "Zu" closed it, and D's flow fell from 27 °C to
its set flow of 19.7 °C in about seven minutes
([2026-11-28-circuit-ds-mixer-turned-the-wrong-way-until-its-wires-were-swapped](verification/2026-11-28-circuit-ds-mixer-turned-the-wrong-way-until-its-wires-were-swapped.md)).
Why M44 stops, "Aus", with the flow still above its set flow, and whether
the mixer opens in pulses shorter than 10 s, is open.
