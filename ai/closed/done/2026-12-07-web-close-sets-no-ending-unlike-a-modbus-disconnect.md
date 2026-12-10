# The web close sets no `Ending`, unlike a Modbus disconnect

A todo since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (B3, B6). Small, with a
check; the review's order put it first of what its build found.

`disconnect` in `IDM.Modbus.TCP.Internal` records `Closed` as the
connection's `Ending` where no request had ended it, so a later request
fails `Unsent Closed` without touching the socket. `close` in
`IDM.Navigator.Web.Connection` sends the close frame, closes the socket and
kills the reader, and records nothing: a query after it goes to a closed
socket and fails as whatever the websocket throws, not as unsent. Make it
record the web `Ending` the way `disconnect` does, and check that a query
after `close` fails unsent.

## Outcome

Built on 2026-12-10. The web `Ending` gains `Closed`, which `close`
records first, keeping a reason a request had recorded before; a capture
prints it "closed at this end", as the Modbus one. Before, the reader
thread raced to record a `Lost` of the socket's error, `threadWait:
invalid argument (Bad file descriptor)` in the check. The check in
`WebProtocol`, "a closed web session ended Closed, and a later request
fails unsent with it", failed with that `Lost` without the fix.
