# The heat pump

How the machine behaves, as far as a consumer of the registers needs to
know: the compressor's speeds and draws, its coefficient of performance,
a start, a hot water charge,
frost protection, a circuit's Eco, pump and mixer. What the PV control adds is
in [pv-control.md](pv-control.md). The measurements were made on the
machine of [sources.md](sources.md#the-machine), configured with the
separation heat exchanger kit, `CF085` 2
`N2_YES_WITHSEPERATIONHEATEXCHANGER_KIT`: the heat pump heats the
intermediate circuit, its flow B33 and return B34, and a heat exchanger
passes the heat on to the heat sink, its return B124 and flow B125
([2026-11-06-frost-protection](verification/2026-11-06-frost-protection.md),
[2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request](verification/2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request.md)).
B38 is the heating store's sensor.

## The compressor's speed and draw

The modulation settings are percent of a speed, 1.2 rps per percent: the
defrost's `IV007` at 65 % ran at 78.0 rps, and the heating floor, `IV003` at
20 %, held 24.0 rps
([2026-11-05-floor](verification/2026-11-05-floor.md)). The draw is 4122,
the inverter's figure ([registers.md](registers.md#4122)).

| State                                              | Speed, rps | 4122, kW  | Measured                                                                                                                                                                                                                                                                                                                                                                               |
| -------------------------------------------------- | ---------- | --------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Heating floor, at 8.3 °C outdoors and 27.8 °C flow | 24.0       | 0.61–0.72 | [2026-11-05-floor](verification/2026-11-05-floor.md)                                                                                                                                                                                                                                                                                                                                   |
| Start program, every mode                          | 50.4       | 0.9–1.4   | [2026-10-16-draw](verification/2026-10-16-draw.md), [2026-11-08-power-limit-cap](verification/2026-11-08-power-limit-cap.md)                                                                                                                                                                                                                                                           |
| Hot water, held at the floor of the charge         | 39.9       | 1.5–1.7   | [2026-10-01-charge](verification/2026-10-01-charge.md)                                                                                                                                                                                                                                                                                                                                 |
| Hot water, a PV charge, past the start program     | 68.4–72.1  | 2.1–2.5   | [2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005](verification/2026-12-14-a-pv-hot-water-charge-starts-at-once-holds-a-fixed-speed-and-ends-short-of-pv005.md), [2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25](verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md) |
| Heating, unrestricted                              | 101–120    | 2.5–3.5   | [2026-10-16-draw](verification/2026-10-16-draw.md), [2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)                                                                                                                                                                                                                                             |
| Top, in a PV run                                   | 120        | about 4   | [2026-11-06-pv-surplus-own-draw](verification/2026-11-06-pv-surplus-own-draw.md)                                                                                                                                                                                                                                                                                                       |
| Top, in a PV run, `IV002` at 80 %                  | 96.0       | 2.1–3.3   | [2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md), [2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw](verification/2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw.md)         |

Colder air or a warmer flow draws more at the same speed; the floor was
measured at one point. The heating cap, `IV002`, set
to 50 %, 60 rps, did not bind in the one run that lowered it, which never
asked for more than the start program's speed. At 80 % it capped a PV run:
a constant surplus held the speed at 96.0 rps exactly, to the store's
maximum ([2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop](verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md)).

## The coefficient of performance

The coefficient is the heat over the draw, 4126 over 4122, so the
compressor's alone: the fan, the pumps and the controller are not in it.
The web overview's `performance` `number` is the same ratio
([web-backend.md](web-backend.md#the-heat-and-the-coefficient)). In heating,
with the air entering the evaporator at 1.9 to 5.4 °C and the heat sink's
flow at 31 to 40 °C, it was highest at a draw of 0.83 to 1.38 kW, 3.95 to
4.33, and lower on either side: 3.6 at the floor's 0.67 kW, 3.8 at 1.5 to
1.75 kW, 3.3 at 2.6 kW and 2.9 at 3.5 kW. As a share of the Carnot
coefficient between the air and the flow it was 0.38 to 0.40 from 0.85 to
1.4 kW, 0.34 at the floor, 0.32 at 2.6 kW and 0.29 at 3.5 kW. The
controller chose every one of these draws, so a cause that moved with
the draw is not ruled out, and the peak's place is provisional
([2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](verification/2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md)).
With the draw set, by a clamped 74 in a PV run, and the air at 8 °C, it
was 3.83 at 1.0 kW, the flow at 36.5 °C, and 3.26 and 3.03 at 2.0 kW, the
flow at 33.6 and 40.4 °C; `eta` 0.35, and 0.28 and 0.31, below the
captures' at either draw, for a reason the run does not tell
([2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s](verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md)).
Set through 4108, which holds the draw steady, and with the air at 5.5 °C,
it was 3.99 at 1.0 kW, the flow at 35.1 °C, between 3.28 and 3.09 at 2.0
kW, the flow at 32.7 and 38.4 °C; `eta` 0.38, and 0.29 and 0.33. So 1.0 kW
beats 2.0 with the draw set too, by 22 to 29 %
([2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0](verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md)).
Set the same way, with the air at 5.0 °C, it was 3.89 and 3.66 at 1.3 kW, the
flow at 32.9 and 37.3 °C, and 2.62 and 2.44 at the top, `IV002` at 80 %, 2.9
and 3.1 kW, the flow at 36.0 and 40.4 °C; `eta` 0.36 and 0.38, and 0.26 and
0.28. So 1.3 kW beats the top by about 45 %, and what the top adds over 1.3
kW, 2.8 kW of heat for 1.6 of draw, comes at a coefficient of 1.7
([2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw](verification/2026-12-23-1-3-kw-gives-a-coefficient-of-3-7-to-3-9-against-2-4-to-2-6-at-the-top-of-the-draw.md)).
With the draw chosen by the controller again, the air at 4.0 to 7.6 °C and
the flow cooler, at 29 to 32 °C, it was highest at 0.81 to 0.86 kW, 4.40 to
4.48, and 4.1 at the floor's 0.65 to 0.68 kW and 3.5 at 1.8 to 1.9 kW; at one
temperature of the air the order stayed
([2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest](verification/2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest.md)).
At the floor on 2026-11-05, at 8.3 °C outdoors, it was 4.1, against the
circuit's flow rather than the heat sink's
([2026-11-05-floor](verification/2026-11-05-floor.md)).

These coefficients are likely too high, by about 10 % at the floor and 6 % at
1.8 kW. With the charge pump
running and the compressor at rest, B125 reads 0.13 to 0.17 K above B124,
most likely the sensors' offset, and the heat is computed from their
spread, which is 1.7 K at the floor and 2.8 K at 1.8 kW. Taking 0.16 K off
gives 3.7 at the floor, 4.1 at 0.81 to 0.86 kW and 3.3 at 1.8 kW, the peak
in the same place. The offset was read at 28 to 29 °C and 33 l/min only
([2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest](verification/2026-12-23-in-ordinary-heating-the-coefficient-peaks-near-0-8-kw-at-4-4-to-4-5-and-b125-reads-about-0-16-k-over-b124-at-rest.md#the-offset-between-b124-and-b125)).

The heat is read at the heat sink, behind the intermediate circuit and
the separation heat exchanger, and lags the draw. For 12 to 16 minutes
after a start, or a restart after a defrost, the coefficient reads 7 to
17 % low with the draw already steady; for 5 to 10 minutes after a change
of the draw it reads low after a rise and high after a fall. A slow
change, 0.006 kW a minute, left none
([2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](verification/2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md#after-a-start-a-defrost-a-change)).
After a step of the draw set from outside it settled 3 to 5 minutes after
the step ([2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s](verification/2026-12-20-at-iv017-2-0-a-clamped-74-holds-1-0-and-2-0-kw-as-a-mean-and-swings-every-45-s.md#the-coefficient-at-the-levels)).

## A start and a stop

On a request 1090 turns to the mode, and in the same round the charge pump's
signal at 1074 rises to 100. The compressor, 1100, starts 50 s later and the
signal drops to 60; 4122 leaves 0 a round after that. The start program
then holds 50.4 rps for three to four minutes in heating and hot water
runs ([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md),
[2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md));
how long in a PV run is in
[pv-control.md](pv-control.md#what-sets-the-speed).
At a stop the compressor and the mode stop together, and the pump's signal
goes to -1 a round later, the flow with it
([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md)).

A hot water charge that interrupts a heating run takes the compressor over
running, but its end stops it, though the mode goes back to heating in the
same second; the compressor starts again after the minimum standstill,
10 min 19 s to 10 min 21 s after the stop in six charges
([2026-11-26-the-end-of-a-hot-water-charge-stops-the-compressor](verification/2026-11-26-the-end-of-a-hot-water-charge-stops-the-compressor.md)).

A heating run without the PV loop comes down to the floor on its own once
the flow nears its target, and held it for seven minutes
([2026-11-05-floor](verification/2026-11-05-floor.md)). A circuit requests
heat once its flow has stood below its set flow for its add-on time, `HKx59`,
15 min as set
([2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)).

The compressor's minimum runtime is 10 minutes (setting 5412, `WP010`) and
its minimum standstill 10 minutes (5419)
([2026-11-07-pv-target](verification/2026-11-07-pv-target.md)); the PV
control does not always keep the first
([pv-control.md](pv-control.md#what-stops-a-run)).

## Hot water

The charge pump stands at its minimum, with no flow at 1072, for the first
four to ten minutes of a charge; 4126 reads 0 meanwhile. Two charges on
2026-10-16 stood there four to five minutes, the charge of 2026-10-01 ten
([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md),
[2026-10-01-charge](verification/2026-10-01-charge.md)).

**A charge ends at the refrigerant circuit's limit, not at a time
limit.** Every charge from 2026-09-17 to 09-28 left the top of the tank at
59.0 to 59.7 °C, from different starts and against targets of 60 and 62 °C,
after different durations. Sampled every 10 s on 2026-10-01, a charge to
64 °C throttled the compressor from a condensation temperature of about
60 °C, held it at 39.9 rps for its last 58 minutes, and stopped with the
condensation temperature at 69.4 °C; nothing reported a fault. 812199
limits heating to a flow of 70 °C, falling below -10 °C outdoors to 60 °C at
-20 °C (p. 11). The top of the tank ends about ten
degrees below the limit because the heat passes the intermediate circuit
and the heat exchanger first; 812199 p. 37 puts the loss at its
`Sicherheitswärmetauscher` at up to 5 K
([2026-10-01-charge](verification/2026-10-01-charge.md)). The charge that took
the top from 44 to 60 °C gave 2.7 units of heat per unit of electricity.
A PV charge is throttled the same way, from a condensation temperature of
59.0 °C to 39.9 rps
([2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25](verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md)).

## Defrost

1090 reads 8 `Abtauung`; the compressor stops, for a minute on
20.24-2608 and 2 min 20 s on 20.24-1574, then runs up to 78 rps, and 4126
goes negative, to -7 to -8.6 kW, heat taken from the heat sink's water
([2026-10-16-draw](verification/2026-10-16-draw.md),
[2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](verification/2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)).
The 4-way valve M51 switches 15 to 22 s in and back as the defrost ends.
On 20.24-2608 a defrost lasts six minutes, and the machine goes back to
the mode it interrupted, a hot water charge included
([2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour](verification/2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md)).
The request reason is absent during it ([web-backend.md](web-backend.md#the-request-reason)).
Two defrosts took 0.41 and 0.35 kWh of heat from the heat sink, which
1756 `Wärmemenge Abtauung` counts
([2026-12-11-1756-counts-the-heat-a-defrost-draws-from-the-heat-sink](verification/2026-12-11-1756-counts-the-heat-a-defrost-draws-from-the-heat-sink.md)).

How often one comes is not the outdoor temperature's. On a day of snow at
0.5 to 1.8 °C the heat pump defrosted ten times in 11.8 hours of
operation, eight of them 53 to 60 minutes after the one before; on the
seven days before, at -3.9 to 11.7 °C, once in 2.9 to 10.8 hours
([2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour](verification/2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md)).

## Frost protection

Below `AE025`, 3 °C, each circuit with its frost protection on, `HSx40`,
runs its pump with a flow target of 10 °C, whatever its mode: a circuit
switched off ran too, until its `HSx40` was turned off. The target is not
`AE026`'s 20 °C. It keys on a current temperature, B32 or B37, not the
average at 1002, and asks nothing of the heat pump while the flows stay
above 10 °C. A circuit not in frost protection reads 0.0 at its target
([2026-11-06-frost-protection](verification/2026-11-06-frost-protection.md)).
Only the system's mode "Aus", -1 at 1005, is documented to stop it.

812199 §5.7 describes a second frost protection, of the outdoor unit: below
the frost protection outdoor temperature, `AE025`, while the heat pump's
flow is below an adjustable minimum, it starts the charge pump M73. It does
not key on the intermediate circuit's flow or return, B33 or B34, against
`AE026`'s 20 °C: for five hours at 0.1 to 0.6 °C, with B33 down to 13.9 °C
and B34 to 8.6 °C, M73 stood, and it ran only for a circuit's heating request, whose
reason never read `RD_REQ_FROST_PROT`
([2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request](verification/2026-11-26-below-ae025-the-charge-pump-ran-only-for-a-circuits-request.md)).
812199 §1.8 requires a heating-side minimum of 20 °C for the defrost, which
is what the web interface says `AE026` secures, so `AE026` is read as the
heat sink's minimum, B124 and B125; they stayed above 21.4 °C that night,
so this is not tested. Whether M73 runs is 1074 and the flow at 1072, not 4789's M73
([registers.md](registers.md#the-charge-pump-1074-not-1104)).

## A circuit's Eco

A circuit's Eco hours heat to its Eco room target, `HKx05`, on the same
heating curve as Normal. At the minimum of `HKx05`'s range, 10 °C, Eco
gives no set flow: the set flow reads 0 and the pump stands through the
Eco hours, below the heating limit, while 1501 reads "Heizen". At 10.5 °C
the set flow read 13.91 °C, the curve's, and the pump ran through the
night. The curve puts 10 °C at about 13.3 °C, above the minimum flow
`HSx05`, so the cutoff is at 10 °C or between 10 and 10.5 °C; that the
minimum of the range acts as "off" is the likely reading, not tested
([2026-11-28-at-its-minimum-of-10-c-a-circuits-eco-gives-no-set-flow](verification/2026-11-28-at-its-minimum-of-10-c-a-circuits-eco-gives-no-set-flow.md)).

The quick setback, `HSx42`, adds a lock at the change from Normal to Eco:
a circuit whose room is above its Eco target reads a set flow of 0 and its
pump stops, while its active mode still reads "Heizen"; one whose room is
below heats at Eco's set flow. A at 1.4 K above locked, C at 0.1 K below
did not
([2026-12-11-the-quick-setback-locks-only-a-circuit-whose-room-is-above-its-eco-target](verification/2026-12-11-the-quick-setback-locks-only-a-circuit-whose-room-is-above-its-eco-target.md)).
The lock ends when the room falls to the Eco target, and the circuit
heats at Eco's set flow from then on: A's ended seven hours in, at about
18.5 °C, with no change of mode, while locks whose room stayed above the
target held until Normal, up to 13 hours. The room was known as a mean
over 51 minutes, so the end lies within about 0.05 K of the target. With
`HKx09` at 4.0, A switched from its lock to "Aus" on four evenings,
within an hour of the change to Eco and with its room above the target,
and below `AE025` its pump ran in frost protection; what switched it was
not measured
([2026-12-11-the-quick-setbacks-lock-ends-when-the-room-falls-to-its-eco-target](verification/2026-12-11-the-quick-setbacks-lock-ends-when-the-room-falls-to-its-eco-target.md)).

## A circuit's pump

A circuit's pump stops while the circuit's flow is above its maximum flow,
`HSx04`, though the circuit is in "Heizen" with a request, and starts by
the round after the first read of a maximum raised above the flow. The set
flow does not stop it: the pump runs with the flow above the set flow.
`HSx04` also caps the set flow. With a mixer that lets the heating store's water through, the
flow rises to the store's temperature, and a maximum below that stops the
pump minutes after it starts
([2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum](verification/2026-11-24-a-circuits-pump-stops-while-its-flow-is-above-its-maximum.md)).

A circuit can also switch off as a whole inside its Normal window: its
pump stood, and its room target and set flow read 0, for 35 minutes, with
its flow about 7 K above its set flow and 8.5 K below `HSx04`. What
switches it off is open
([2026-11-28-in-its-normal-window-a-circuit-switched-off-for-35-minutes](verification/2026-11-28-in-its-normal-window-a-circuit-switched-off-for-35-minutes.md)).

## A circuit's mixer

A mixed circuit, `HSx01` `N2_HS_REGULATED`, drives its mixer by its flow
against its set flow: "Zu" while the flow is above it, held without a
break 7.8 K above, with `HSx07` the time of a full stroke and `HSx15` to
`HSx17` its PI loop. The controller offers no setting that reverses a
mixer, so the wiring decides which way "Zu" turns it, 812199 §6.8 brown
"auf" and black "zu". With the two reversed at the actuator, "Zu" opened
a mixer: it stood open after 13 minutes of "Zu", and the flow stayed 8 to
9 K above the store's sensor, B38. With the two swapped, "Zu" closed it,
and the flow fell from 27 °C to its set flow of 19.7 °C, seven minutes
after it began to fall and nine after the first read
([2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns](verification/2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns.md)).

## Open

- **The heating cap**, `IV002`: how it acts once it binds in a heating
  run.
- **The floor elsewhere**: what it draws in colder air or at a warmer flow.
- **Whether the draw sets the coefficient**: at which draw it peaks when
  the draw is set rather than chosen by the controller, at other
  temperatures, and with the fan and the pumps counted; whether the
  direction of a change matters once the heat has caught up; and whether
  the offset of B124 and B125 is the same at other temperatures and flow
  rates.
- **Why the end of a hot water charge stops the compressor** where heating
  follows, and a change from heating into a charge does not.
- **What starts and what ends a defrost.**
- **Where a circuit's frost protection lets go.**
- **Whether the frost protection keys on the heat sink**, `AE026` against
  B124 and B125, which a night below `AE025` with both below 20 °C would
  show.
- **What fills the intermediate circuit**, and so whether B33 and B34 below
  `AE026` are a frost risk: 812199 §5.8 fills it with brine behind an
  intermediate heat exchanger.
- **Where Eco's cutoff lies**, between 10 and 10.5 °C of `HKx05`, and
  whether it is the range's minimum or the set flow below `HSx05`.
- **What switches a locked circuit to "Aus"** with its room above its
  Eco target, which A did with `HKx09` at 4.0 and not at 2.0.
- **What switches a circuit off inside its Normal window**, and whether
  it does so with its flow at its set flow.
- **At what flow a stopped circuit pump starts again**, and whether the
  maximum, `HSx04`, stops a circuit's frost protection too.
- **Why M44 stops**, "Aus", with the flow still above its set flow, and
  whether the mixer opens in pulses shorter than 10 s.
