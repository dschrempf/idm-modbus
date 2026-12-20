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
