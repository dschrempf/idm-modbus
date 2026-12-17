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
