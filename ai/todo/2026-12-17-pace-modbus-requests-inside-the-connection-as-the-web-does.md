# Pace Modbus requests inside the connection, as the web does

A todo since 2026-12-17, from the design review of that day; Dominik
agreed. After `every-program-asks-through-its-link-so-the-session-level-api-goes`,
which removes two of the four places.

Modbus pacing lives in four places: `Link.Core.pace` (through
`pauseBetween = pollInterval`), `Client.readSoftware` (`Client.hs`
160-162), `Client.probe` (276-279) and `Write.requestPause` (`Write.hs:52`).
The rule that no pause follows an `Unsent` is written twice. The web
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
