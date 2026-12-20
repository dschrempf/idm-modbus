# A Modbus connection pauses after an exception too

A todo since 2026-12-20, from the review of the design review of
2026-12-17 (todo 3,
`pace-modbus-requests-inside-the-connection-as-the-web-does`).

`IDM.Modbus.TCP.Internal.transact` sleeps the connection's pause after
every request it sent, but an exception in `exchange` ends the connection
`Abandoned` and skips it; one that lands inside the pause cuts it short.
Before that todo, `Link.Core.callIO`'s `interrupted` stamped the time of
the exception as that of the last answer, "the request may have gone
out", so the next request or opening waited a pause. The todo was done
"the web's way", which does not pause after an exception either; its
note states the gap but not this case:

SIGTERM lands in a round's read in idm-drive. `Interruption` reaches
`driveWith`, whose `release` writes the first final `AtOnce`
(`Drive.hs` ~300-305): the link opens a new connection and sends the
version reads and the write at once, where it waited `pollInterval`
(0.15 s) before. `doc/modbus.md` says why the controller wants the pause.

Recommended: pause after an exception too, `finally`-style around the
request that went out, uninterruptibly or masked so that a second signal
cannot cut it, and the web alike if its connection has the same gap.
Check the signal handling's `firstLimit` still holds the interruption
back long enough. A check: an exception thrown into a request, then the
next opening, comes a pause later.

## Done on 2026-12-20

As recommended, and the web alike, which had the same gap: `paced` in
`Web.Connection` ended the session `Abandoned` and went on without the
pause too. One mechanism serves both, `Duration.pausedAfter sleep pause
action`, ``action `finally` uninterruptibleMask_ (sleep pause)``: the pause
follows the request whatever ended it, an exception goes on only after
it, and one thrown into it is raised after its end, its thrower blocked
as long. `transact` and `paced` run everything after their `Unsent` test
under it, so a request not sent still waits nothing. Haddock of both
connections, `Link`, `Link.Core`, `Poll`, `Pace` and `Signals`,
`doc/modbus.md`'s "Pacing" and the Changelog's Client and web session
entries say so.

`firstLimit` needs no change. It bounds only the first signal's action;
the `throwTo` after it is unbounded and now blocks for at most one pause
where the thread sits in one. Wherever the `Interruption` lands, in
`exchange`, in the pause, or between requests, the finals go out at least
a pause after the last request, without relying on `firstLimit`; the
interruption comes at most `firstLimit` plus a pause after the signal,
1.15 s on Modbus by default and 1.5 s on the web. No second signal can
land anyway, since the first ignores the rest; what the uninterruptible
pause now holds back are the other asynchronous exceptions: a `timeout`
around a request returns a pause late, and `withAsync`'s cancel of the
installer hold waits out a web request's pause before the leave.

Checks: in the `Modbus` group, `pausedAfter` with `fakeWaitClocks` (it
sleeps after an answer and after an exception, which goes on), and with a
gated sleep, polled by `threadStatus` until the thrower blocks in
`throwTo`, an exception thrown into the pause neither cuts it nor
returns to its thrower before it ends. The connection checks stay in real
time against the loopback listener, as `connect` sleeps by `delayFor`, not
by `Clocks`: the interrupted Modbus request and the interrupted web
request go on at least the pause (0.3 s) after the throw, and the
opening's check, whose exception lands in the version read's pause,
pauses 0.5 s where it paused 10 s, and checks that the opening returns a
pause after the answer. Each new check failed against a `pausedAfter` that pauses only
after an answer.

Left open: in `transact`, an asynchronous exception landing after
`exchange` returned a failure that ends the connection, but before it is
recorded, leaves the connection open and not ended; the window was there
before and is a few instructions wide.
