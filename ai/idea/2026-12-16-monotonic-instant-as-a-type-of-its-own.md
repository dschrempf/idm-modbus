# A monotonic instant as a type of its own

An idea since 2026-12-16, from the review of data types (T3, in
`settle-and-build-the-data-types-for-requests-retries-commands-and-outcomes`),
which Dominik made an idea rather than build.

`CLAUDE.md` makes an instant on the monotonic clock a `NominalDiffTime`,
since an unspecified origin, on purpose. Signatures then mix instants and
durations: `Installer.Core.nextDue :: NominalDiffTime -> NominalDiffTime ->
Holding NominalDiffTime -> NominalDiffTime`, `everyPeriod`'s clock and
`Link.Core.Answer`; and `Schedule.Step` has a `newtype Instant` of its own
already.

An `Instant` in `IDM.Navigator.Duration`, the difference of two a
`NominalDiffTime`, would tell them apart. It changes the convention
`CLAUDE.md` states. Since 2026-12-18 every requests record and fake takes
its clocks as one `Clocks`, so the type changes in its field `monotonic`;
the subtractions of instants still change one by one. Left out of that
todo, `one-clocks-record-in-duration-for-every-requests-record-and-fake`,
on Dominik's choice.
