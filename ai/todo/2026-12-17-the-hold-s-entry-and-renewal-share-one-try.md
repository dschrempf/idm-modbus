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
