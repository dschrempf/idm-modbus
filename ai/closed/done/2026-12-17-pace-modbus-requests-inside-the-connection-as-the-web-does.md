# Pace Modbus requests inside the connection, as the web does

A todo since 2026-12-17, from the design review of that day; Dominik
agreed. After `every-program-asks-through-its-link-so-the-session-level-api-goes`,
which removed one of the four places, `Client.probe`.

Modbus pacing lives in three places: `Link.Core.pace` (through
`pauseBetween = pollInterval`), `Client.readSoftware` and
`Write.requestPause` (`Write.hs:52`), which paces a write's requests
inside the link's lock. The rule that no pause follows an `Unsent` is
written in `readSoftware`. The web
connection paces itself, and its link sets the link's pacing to 0
(`Web/Link.hs` 152-154).

Change: the Modbus connection paces its own requests, as the web one does.
`Sessions` loses `pauseBetween`, `idleFor` and the pacing clock and sleep;
`Link.Core` loses `Answer` and `pace`.

Mind: the link today waits the pause after the answer that ended a session
before it opens the next (a check in the `Link` group); the pause must
outlive the connection, so it belongs to what opens connections, not to
one connection. `doc/modbus.md` says how a session paces; update it, and
move the link's pacing checks to the connection.

## Outcome

Done on 2026-12-17, the web's way, as Dominik chose: `transact` sleeps
the connection's pause, `connect`'s new argument and `Client.open`'s
`pollInterval`, after every request it sent, answered or ended, before it
returns; not after an `Unsent`, nor after an exception, as on the web. The
pause outlives the connection without any state of its own: the request
that ended a session returns only after it, under the link's lock, so the
next opening comes a pause later. A `SentAt` is stamped after the last
request's pause, so it stays the time the request went out.

Gone: `Link.Core`'s `Answer`, `stateLastAnswer` and `pace`,
`Sessions`' `pauseBetween`, `pacingSleep` and `pacingClock`,
`readSoftware`'s pause and its `Unsent` rule, and `Write.Core`'s
`requestPause`. `idleFor` and `idleLimit` merged into `idlePast`, the idle
time where past the limit, so the web gives `const (pure Nothing)`; the
link's monotonic clock remains only to stamp a request, `stampClock`
(`monotonicClock` would clash with `RoundRequests`'). The link's checks
`pacing` and `openingPaced` became two connection checks against the
loopback listener. Two checks against the `State` fake changed with its
clock, which moves at every look and is now looked at less: a round's
stamps, and a schedule's second-phase 74, which was sent twice only
because the round after the start came over half a period late.
