# The web link's hour wait sleeps through its clocks

A todo since 2026-12-20, from the review of the design review of
2026-12-17 (todo 4,
`one-clocks-record-in-duration-for-every-requests-record-and-fake`).

`Web.Link.hourCall` waits for the hour by `delayFor t` (`Web/Link.hs`
~241), not through the link's `Clocks`, while `Link.Core`'s `Sessions`
says the link does not sleep. So the hour-wait checks of
`test/Web/Link.hs` (~172-180, ~218-226: `HourTurnsIn 0.3`,
`threadDelay 100000`, `timeout 150000`) run on real time, the timing
dependence that `Clocks` was meant to remove. `Web.Clock.writeClock`
(~228) sleeps to the next second by `delayFor` as well.

Recommended: both sleep through the `Clocks` they are given (the link's;
`writeClock` takes one), and the checks run on a fake clock.
