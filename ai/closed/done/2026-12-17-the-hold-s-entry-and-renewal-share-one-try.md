# The hold's entry and renewal share one try

A todo since 2026-12-17, from the design review of that day. After
`every-program-asks-through-its-link-so-the-session-level-api-goes` and
`link-core-reports-a-reply-s-events-so-callers-stop-deriving-sessiondropped`,
which shrink what is shared.

In `Installer.holdAct`, `entry` and `renewal` (`Installer.hs` 496-545)
each: read the clock, read the code before, send, read the clock again,
report the link's events, `codeAfter`, report `LevelChanged` by `Attempt`
(the `untakenLevel` case included), `afterTry`, `dropped`. Turn the
renewal into an `Attempt` first (`renewalAttempt` nearly does) and share
one `tried`.

`holdRequestsOn (fileLock lock) (writability . viewWritable) link` is at
`Installer.hs` 226 and 297, and `writability . viewWritable` again at
`app/drive/Main.hs` 151 and 217: a `viewWritability` in each channel's
session module.

## Done on 2026-12-20

`Installer.Core`'s `Attempt` covers a renewal: `RenewalFoundCustomer`
and `RenewalUnsent` moved into it from `RenewalAttempt`, which went, and
`renewalAttempt` returns an `Attempt`. `afterTry` and `codeAfter` cover
the two, as the renewal branch did by hand: one that found Customer
leaves the hold `Unknown` and no code, one that could not read the level
leaves both as they stood, and neither counts a try. `holdAct` sends
either code through one top-level `tried`, which takes the change a code
that took reports (`LevelEntered`, `LevelRenewed`), what a skip reports
(nothing for an entry, `RenewalNotSent (RenewalSkipped …)` for a
renewal), the request, and the function to an `Attempt`; it reports by
`Attempt`, the renewal's two included.

Two choices. The renewal's outcomes went into `Attempt` rather than a
wrapper type both codes map into, as the note's "turn the renewal into an
`Attempt`" says; the price is two constructors only a renewal gives, and
`RenewalUnsent` beside `Untaken (FailedWith …)`, which an entry counts as
a try and a renewal does not. Folding the renewal's unread into
`FailedWith` would have dropped that difference and the consumer-visible
`RenewalUnread`; not done. And the renewal now marks its code
`CodePending` before it is sent, as the entry did, rather than `tried`
taking a flag: a renewal cut short in flight, as when the action returns
during it, makes the leave on exit wait `tryGap` after it, as the
`withInstallerOn` Haddock already promised of every code. Without a
renewal cut short nothing differs; a check in `test/Web/Hold.hs`,
`cancelledInRenewal`, covers it, and the Changelog says so.

`viewWritability` in `IDM.Navigator.Client` and `IDM.Navigator.Web.Session`
replaces `writability . viewWritable` in `Installer` and `app/drive`, and
in a check of `test/Software.hs`; it is public, so the Changelog's three
`viewWritable` entries name it.

Net: `Installer.hs` 588 to 584 lines, `Installer/Core.hs` +1, the two
session modules +5 each, `app/drive/Main.hs` -1; the tests +35, 30 of
them the new check.
