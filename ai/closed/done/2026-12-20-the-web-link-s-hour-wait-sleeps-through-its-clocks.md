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

## Done on 2026-12-20

`hourCall` sleeps by `sleep (linkClocks link)`: `Link.Core` exports
`linkClocks`, the `sessionClocks` of the link's `Sessions`, whose Haddock
now says that a wait between two calls sleeps by them and a call does
not. `writeClock` takes a `Clocks IO`, and so do `readOffset`,
`setClockOnce` and `setClockAfterTheHour`, which are public; the
Changelog's entries of `Web.Clock`, `Web.Link` and `Clocks` say so.
`sessionRequests` binds `systemClocks` once and gives it to both its
`sessionClocks` and `writesOf`, so the clock's write runs on the link's
clocks.

One choice beyond the note: `Web.Clock` takes the host's local time from
the `Clocks` too, `local` for the stamps of `readOffset` and the second
`writeClock` names, not `getZonedTime`, since a sleep on one clock to a
second read on another means nothing. The alternative, the sleep alone
through the clocks, keeps `readOffset`'s signature.

The checks: `entryWaitsUnlocked` and `clockWaitsUnlocked` run on
`fakeWaitClocks`, whose sleep, `askingWhileAsleep`, asks the status
through the link from the sleeping thread; a sleep under the lock would
block it, which a `timeoutAfter 5` ends as a failure, the only real time
left, and a bound rather than a timing. They expect the sleeps `[0.3]`;
`entryLossReported`, which slept 50 ms for real, expects `[0.05]`. No
`forkIO`, `threadDelay` or `timeout` is left in them.

Left: the web session's `askTimed` stamps a `Timed` with `getZonedTime`
(`Session.askTimed`, and `Web.Fake`'s `askOn`), beside the link's
`SentAt` from its `Clocks`: two readings of the local time per request.
