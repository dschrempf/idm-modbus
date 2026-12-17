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
