# The webwatch capture marks the reply, so runtable stops restating the rule

A todo since 2026-12-20, from the review of the design review of
2026-12-17 (todo 1, `one-rule-for-the-answer-among-a-web-query-s-messages`).

The connection states once which of a query's messages is the reply: the
last (`Web/Connection.hs`' `collect`, `Timed`). The webwatch drops that:
`Web.Rounds.roundRequestsOn` asks through `Web.Link.ask`, which flattens
the `Timed` by `timedMessages`, and idm-web's `roundEvent` writes the
list as a line's `responses`. So `Runtable.webCells` (`Runtable.hs`
397-400) picks the reply again, by two rules of its own: every message
for `SystemOverview`, the first for `SettingDetail`.

Latent: no capture in `captures/` has more than one message per request
(65 webwatch files and every webapi file, counted on 2026-12-20). One that
has a pushed message before the reply loses the 6245/10263 rows, or
doubles a Mode/Info cell.

Recommended: the round asks `askTimed`, and the webwatch line records the
reply apart from what came before it (a `reply` beside `earlier`, say), so
that every reader takes the reply as written. A changed capture format:
its parser still reads the old lines, where the reply is the last of
`responses`, and `Changelog.md` says so. `test/Web/Fake.hs` (116-117)
restates the rule for the fake; see whether the fake can build a `Timed`
instead.
