# One `Clocks` record in `Duration` for every requests record and fake

A todo since 2026-12-17, from the design review of that day. Before the
merges of links and rounds, which then take it.

The clock-and-sleep triple is restated in five records, each with its own
IO instance: `Sessions{stampClock, wallClock}` (`Link/Core.hs`
131-134; no sleep since the connection paces), `RoundRequests` twice (`Rounds.hs`,
`Web/Rounds.hs`), `DriveRequests` (`Drive.hs`), `HoldRequests{holdClock,
holdSleep}` (`Installer.hs`) and `WaitClock` (`Capture/Tenacity.hs`).
`CLAUDE.md` names `IDM.Navigator.Duration` the one place that reads the
monotonic clock, yet each IO instance builds `monotonicNow`/`delayFor`/
`getZonedTime` again.

Change: `data Clocks m = Clocks {monotonic, sleep, local}` and
`systemClocks :: Clocks IO` in `Duration`; each requests record holds one.
The fakes in `test/FakeController.hs`, `test/Drive.hs` and
`test/Support.hs` shrink with it.

The idea `monotonic-instant-as-a-type-of-its-own` would change the type of
`monotonic`; decide whether to take it here, since the record is then the
one place it touches.

## Outcome

Done on 2026-12-18, the clocks alone: Dominik left
`monotonic-instant-as-a-type-of-its-own` an idea, since it reaches every
subtraction of instants and the convention of `CLAUDE.md`; it now changes
the type of the one field `monotonic`.

`IDM.Navigator.Duration` holds `data Clocks m = Clocks {monotonic, sleep,
local}`, `systemClocks` and `hoistClocks`, which moves a fake's clocks
into another monad. `Sessions` holds `sessionClocks`, both
`RoundRequests` `roundClocks`, `DriveRequests` `driveClocks` and
`HoldRequests` `holdClocks`; `capture` takes a `Clocks IO`, and
`WaitClock` and `waitClockIO` are gone. `Core.everyPeriod` takes the
`Clocks`. `Link.Core.sentNow` stamps a `SentAt` from them, which
`Link.Core` and both rounds wrote each. `core` being private, `Link`,
`Web.Link`, both `Rounds`, `Drive` and `Web.Installer` re-export `Clocks`
and `systemClocks`; `internal` now depends on `core`. `Sessions` holds a
sleep it does not call, so that the merges move one record.

The fakes: `FakeController.fakeClocks` replaces `fakeLocalClock`,
`fakeMonotonicClock` and the round's sleep, and `test/Drive.hs` hoists it
into `IO` with `run`; `Support.fakeWaitClocks` replaces `fakeWaitClock`.
`IDM.Modbus.TCP.Internal`, `Web.Connection`, `Web.Clock` and
`Web.Session.askTimed` read `Duration`'s functions directly, being no
requests record a test fakes; `scheduleDrive` still takes a bare
monotonic clock.
