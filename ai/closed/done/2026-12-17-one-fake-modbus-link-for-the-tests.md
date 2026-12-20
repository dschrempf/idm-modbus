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

## Done on 2026-12-20

`FakeController.fakeLinkIn` is the one fake, in any monad: it takes the
way into the `Controller`'s `State`, a hook that each opening, read and
write goes through after it is recorded and before it is answered, and
the sessions a write may go out on. `fakeLink`, which rounds read
through, is it in `State` with no hook and no writes; `fakeLinkIO` runs
it on an `IORef Controller` (`inIO`), where an exception in a read or
write ends its session `Abandoned`, as a connection does. A failure
ends its session by `IDM.Modbus.TCP`'s `failureEnding`, which replaced
`test/Link.hs`' copy of the rule and `FakeController.endingOf`. The
`Controller` answers writes too (`controllerWrites`, confirmed once they
run out), and a check builds one by record update from `controller`
rather than by position.

`test/Link.hs` lost its own fake: its checks run on `fakeLinkIO` with
`FakeSession`s and the host's clocks, their answers a `Controller`'s
(`readingOne`), and its hook holds a request up and times it, for the
checks of overlap and of the stamp after a wait. `test/Drive.hs`' `rig`
takes `fakeLinkIO` with a hook that throws its rigged openings and
writes, in place of wrapping `fakeLink`'s `Sessions` field by field and
of its own writer, which carried a third copy of the rules, both the
ending and the `Abandoned` one. `tableView` moved from `Link` to
`Support`, since `FakeController` no longer imports `Link`.

Choices:

- The fake is built in the target monad from a runner of its `State`,
  not built in `State` and hoisted by a `hoistSessions`. A natural
  transformation of `LinkRequests` cannot put a hook between recording a
  request and answering it, which is where `test/Link.hs` blocks, times
  and is interrupted, and where `rig` throws; and the `Abandoned` rule
  needs IO's exceptions, which the `State` fake cannot raise. No library
  change: a `hoistSessions` in `Link.Core` would have had no user.
- `test/Link.hs`' answers, IO actions per session, became a
  `Controller`'s script plus a hold-up per session in the hook: every
  check's answer was either a fixed list or a delay or block, so the
  split loses nothing. Its alarm codes now read 0, the `Controller`'s
  default, where they read 1; no check of a link looks at them.
- `rig` keeps `riggedWrites :: [Either SomeException (Outcome 'Free)]`
  and splits it: the outcomes go to `controllerWrites`, the exceptions
  to the hook, which a thrown write consumes without taking an outcome.

All 353 checks pass, as before. Net: the library and executables
unchanged; the tests 9 lines fewer (211 added, 220 removed).
