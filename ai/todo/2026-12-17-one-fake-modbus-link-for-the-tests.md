# One fake Modbus link for the tests

A todo since 2026-12-17, from the design review of that day. Last: after
the todos that change `Sessions` and the link, and after
`modbus-unread-as-the-bad-answer-of-a-read-s-failure`, which adds
`failureEnding`.

Three fakes of the Modbus link: `test/Link.hs` (71-120, IO),
`test/FakeController.hs` (150-185, `State`) and `test/Drive.hs`'s `rig`,
which wraps `fakeLink`'s `Sessions` field by field. The rule that a
failure that ended the connection ends the session is in `test/Link.hs`
(111-115) and `FakeController.endingOf` (204-208).

Change: one fake in any monad, with a `hoistSessions` to run it in IO,
and `failureEnding` from `IDM.Modbus.TCP` in place of both copies of the
rule.
