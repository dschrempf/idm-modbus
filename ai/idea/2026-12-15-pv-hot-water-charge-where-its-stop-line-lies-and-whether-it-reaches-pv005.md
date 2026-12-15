# A PV hot water charge: where its stop line lies, and whether it reaches `PV005`

Left of `pv-control-of-74-and-88` when it closed on 2026-12-15. Two runs
settled how a PV hot water charge starts, what sets its speed and what
ends it: 74 below +0.25 for ten minutes
(`doc/verification/2026-12-15-a-pv-hot-water-charge-ends-ten-minutes-after-74-falls-below-0-25.md`,
`doc/pv-control.md`, "A PV hot water charge"). A consumer has what it
needs to hold a charge, +0.25 or more; nobody waits on the rest. The
open questions there, and a run for each:

- **Where the line lies**, between +0.24, which ended a charge, and 3.0,
  which did not. 3.0 to the start, then +0.30 until the stop: past ten
  minutes at +0.30 puts it at +0.25 to +0.30; a stop ten minutes in puts
  it higher, and +0.5 next.
- **Whether a return above it resets the ten minutes.** +0.15 for five
  minutes, 3.0 for two, +0.15 again: a stop ten minutes after the second
  fall resets, five minutes after it adds up.
- **Whether a negative 74 ends it sooner**, within a round, as a store
  charge's past the minimum runtime. -0.25 once the speed has settled.
  One run can take this after either of the two above, by `--steer`.
- **Whether the ten minutes are `WP010`'s.** `WP010` to 15 at the
  display, an EEPROM cycle each way, and a stop 15 minutes after the fall.
  Worth it only if a consumer needs the length.
- **Whether the tank reaches `PV005`**, 60 °C, so whether a PV charge
  serves as a legionella charge. 3.0 until the stop, from a tank as on
  2026-12-15 (B41 43 °C), let run: that one was 6.4 K short after 84
  minutes, rising 0.12 K a minute at 39.9 rps, the condensation
  temperature at 65.8 °C against the 69.4 °C at which a charge of the
  controller's own stopped. Two hours of grid power at night; on a sunny
  afternoon it costs nothing.
- **Whether a store charge follows.** `idm-drive` ends every run at a
  compressor stop, and its finals end the PV request. 74 written once with
  `idm-write` and watched with `idm-dump --watch` instead, -0.5 written by
  hand once the next start shows or does not, 30 to 60 minutes later.

What to check before each run, and how to end one, is in the closed
todo's [README](../closed/done/2026-11-07-pv-control-of-74-and-88/README.md#before-each-run);
its schedules are `schedules/pv-hot-water-*.toml`.
