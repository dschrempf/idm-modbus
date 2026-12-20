# The web session's reads leave the public library

A todo since 2026-12-20, from the review of the design review of
2026-12-17 (todo 2,
`every-program-asks-through-its-link-so-the-session-level-api-goes`).

`CLAUDE.md` says every read and write of a program goes through its one
link, and a consumer reaches a connection not at all. But the public
library re-exports `IDM.Navigator.Web.Session` (`idm-modbus.cabal`),
which exports `ask`, `askTimed`, `askTimedWith`, `askFor`, `answerOf`,
`askStatus`, `askNotifications` and `askSetting`: a consumer can open a
session and read without a link. The closed note does not mention it.

Inside the package they are used by `Web.Link`, `Web.Level`,
`Web.Installer`, `Web.Clock`, `Capture.Walk` (`askTimed`) and idm-web
(`askFor`), and by the tests; `Session.ask` has no caller but Haddock.

Recommended: keep what a consumer needs of `Web.Session` (the types:
`Session`, `SessionView`, `Failure`, …) public, and move the reads to
`Web.Session.Internal`, or leave `Web.Session` out of the library and
re-export its types from `Web.Link`; `Session.ask` goes. Check the
Modbus side for the same gap (`Client`'s exports). A change of the
library's exports: `Changelog.md`.

## Done on 2026-12-20

Both channels, in `refactor: leave the sessions' reads out of the public
library`. `Web.Session` keeps its types, `open`, `close`, `ended`, the
writability functions, `Timed`, `timedMessages` and `answerOf`; a
consumer gets a `Timed` from `Web.Link.askTimed` and a web round, and
`answerOf` sends nothing. `askTimed`, `askTimedWith`, `askFor`,
`askStatus`, `askNotifications` and `askSetting` moved to
`Web.Session.Internal`; `Session.ask` is gone. `answerOf` moved into
`Web.Connection` beside `Timed`, with an `askFor` on the websocket, so
that `open`'s version read and the private `askFor` share it without an
import cycle; `Web.Session` re-exports it. On Modbus, `readRaw` moved to
`Client.Internal`, and `readOne`, called only by `Link`, became its
`readSample`: it needs `sampleOf` and `sessionView` of `Client`, which
imports `Client.Internal`. The headers of both pairs, `Web.Connection`,
`IDM.Modbus.TCP` (a read goes through a link) and the comment of the
`internal` sublibrary say so; the Changelog's entries of `Client`,
`Link`, `Web.Session`, `Web.Link` and `IDM.Modbus.TCP` too.

The `Internal` modules rather than new siblings: each already holds what
the package's own modules need of a session and a consumer must not
reach, and the reads are more of it. `IDM.Modbus.TCP` exports no
`Connection` nor a function that takes one, so no gap there.

Left: the same gap for writes and one read. `Write.write` writes a target
on a `Writable` session, and `Web.Level`'s `enterOnce`, `renewOnce`,
`leaveInstaller` and the rest, `Web.Clock`'s `setClockOnce` and
`setClockAfterTheHour`, and `Web.Clock.readOffset`, a status read, take a
session: all public, so a consumer writes, and reads the clock, without a
link.
