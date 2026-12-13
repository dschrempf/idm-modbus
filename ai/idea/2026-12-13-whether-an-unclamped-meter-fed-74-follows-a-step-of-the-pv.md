# Whether an unclamped meter-fed 74 follows a step of the PV

With `IV017` at 1.0 a meter-fed 74, written unclamped as the export a meter
reads, settles at a steady PV, and a step of the PV from 2.0 to 1.5 kW,
below the draw of 1.75, ended the run within 9 s: with `PV011` at 0.1 min
the mean turns negative long before the loop follows, in 1 to 1.5 minutes
(`doc/verification/2026-12-13-unclamped-at-iv017-1-0-a-meter-fed-74-settles-and-a-step-below-the-draw-ends-the-run.md`).
The clamped runs held through every step because the clamp's lower bound
wrote +0.15 meanwhile. Moved here from `pv-control-of-74-and-88` on
2026-12-13: idm-manager's first version writes a surplus of its own
choosing, and a consumer fed by a meter can keep a lower bound of its own,
so nothing waits on it.

## Open

- Whether the loop follows a step that keeps the export above 0, a step
  smaller than the margin of 0.25 kW over the draw.
- Whether a longer `PV011` carries a run through a step below 0. At 2 min
  the meter-style runs of 2026-11-06 and 2026-11-07 overshot to the top at
  `IV017` 5.0; at 1.0 the integral is 6 to 13 times slower, so a longer
  mean may no longer overshoot.

## How we might solve it

`schedules/pv-meter.toml` with steps of 0.1 to 0.2 kW below a draw held at
+0.25, for the first; for the second, the same schedule with `PV011` at 0.5
or 1.0 min, an EEPROM cycle at the display each way. Both with `IV017` at
1.0, set at the display while the web watch holds the installer level.
`IV017` stands at 5.0; a consumer that feeds 74 from a meter needs it at
1.0 for good.
