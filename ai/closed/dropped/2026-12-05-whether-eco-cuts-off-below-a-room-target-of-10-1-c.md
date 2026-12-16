# Whether Eco cuts off below a room target of 10.1 °C

A lead of `record-the-hot-water-stop-and-circuit-d-of-2026-11-24`, not
written as a measurement.

`doc/heat-pump.md` ("A circuit's Eco", and its open question) places Eco's
cutoff at 10 °C of `HKx05` or between 10 and 10.5 °C. The walk of
2026-12-03 (`captures/navigator-10-webapi-20.24-2608-2026-12-03-2208.json`)
has circuit D on 2026-11-29 at a room target mean of exactly 10.1 °C for
six hours, its set flow near 13.1 °C and its pump running. With an Eco
target of 10.1 °C that would put the cutoff between 10 and 10.1 °C. No
capture reads `HKD05` that day, so the target is inferred from a mean.
That walk's history holds from 2026-11-28 21:33 on, after the restart of
21:27, so 2026-11-29 is read as from any graph
(`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`).

The same walk has D's pump M34 stopping about nine minutes every two hours
that day; nothing explains it yet.

What settles it: `HKD05` set to 10.1 °C, then 10 °C, each for an Eco
window, under a watch of D's set flow and pump. A setting written at the
display costs an EEPROM cycle each way.

## Dropped 2026-12-16

`doc/heat-pump.md`, "A circuit's Eco", keeps the cutoff between 10 and
10.5 °C as its open question; settling it costs EEPROM cycles at the
display, and no consumer sets an Eco target. The lead of 10.1 °C is kept
above.
