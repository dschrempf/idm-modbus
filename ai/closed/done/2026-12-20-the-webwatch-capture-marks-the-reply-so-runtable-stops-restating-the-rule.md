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

## Done on 2026-12-20

`Web.Rounds` asks through `Web.Link.askTimed`, which the link already
had, so its interface did not change; a round's answer is a
`Timed ZonedTime` where it was the flattened `[Value]`. idm-web's
`roundEvent` hands the line `lineReplyOf` the `Timed`: `Capture.Web`'s
new `LineReply`, `lineEarlier` and `lineReply`, written as `earlier`
and `reply` in place of `responses`. `parseRequestLine` reads a line
with `reply` as written, and one without as before, the reply the last
of its `responses`. `Runtable.webCells` reads the line's reply alone,
for `SystemOverview` and `SettingDetail` alike. Every line of the 39
webwatch captures in `captures/` (59,843 lines, 59,784 requests) reads
with the new parser; none has an `earlier` message.

Choices. A line with an `error` writes `earlier` `[]` and `reply` null,
so every request line has the same keys, as `responses` `[]` was before;
omitting the two there was the alternative. The line holds a
`LineReply`, not the `Timed`: the line has neither the session's stamps
nor needs the `Response`, which `replyTo` reads off the reply again.

`test/Web/Fake.hs`: `fakeRequests`' answer is the reply alone, and
`timedFor` (was `collectedFor`) builds its `Timed`, with nothing before
it, and no answer where `replyTo` does not read it, so the fake no
longer restates the connection's "first message `replyTo` reads". The
fixture `tools/fixtures/webwatch.jsonl` is in the new form; the older
form is a case of `olderForms` in `test/Capture/Fixtures.hs`, and
`test/Runtable.hs` checks that a 6245 detail before the reply sets no
cell. `captures/README.md`, the `--watch` usage text and the Changelog
say so.

Left as found: the webapi entry of `Capture.Walk.webapiCapture` still
writes `responses` as `timedMessages`, the reply last unmarked; its
readers, `restartDating` and `tools/transcribe.py`, take every message,
so none picks a reply. `Web.Link.ask`, which flattens, has no caller in
the package now; it stays public beside `Session.ask`.
