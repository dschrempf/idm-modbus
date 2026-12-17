# One rule for the answer among a web query's messages

A todo since 2026-12-17, from the design review of that day. Small, but
it may be a defect: decide which rule is right before merging.

`Session.answerOf` (`Web/Session.hs` 177-186) takes the last message and
fails where it is not the reply; `Walk.payloadOf` (`Capture/Walk.hs`
141-146) takes the last message `replyTo` recognizes. A walk and a session
can read the same messages differently, as where the backend pushes a
message after the reply. `doc/` or a webapi capture may say whether that
happens.

Change: one `answerIn :: Query -> [Value] -> Maybe Response` in `Query`,
used by both, with a check of messages after the reply.

## Outcome

Done on 2026-12-17. No defect: the connection collected a query's
messages until the first one `replyTo` read as its reply, so that message
was always last, and a message pushed after it went to the next request's
earlier messages; `answerOf` and `payloadOf` always picked the same one.
The rule was stated three times all the same, and `answerOf` had two
branches no list from the connection could reach.

Instead of `answerIn`, which would have left the connection's test as a
second statement of the rule, the connection now hands on what it read:
`Connection.askTimed` returns a `Timed` with `timedEarlier`, `timedReply`
and `timedResponse`, the reply as `replyTo` read it (redacted), and
`timedMessages` gives the list a capture keeps. `answerOf` reads a
`Timed`; the walk's `Responses` holds one, and `payloadOf` and
`restartDating` read its `timedResponse`. `Request` is gone: `exchange`
sends a `Change`, `askTimed` a `Query`. A check against the fake backend
(`Web.Backend`, a backend that pushes a message before and after each
reply) holds a pushed message to the next query.
