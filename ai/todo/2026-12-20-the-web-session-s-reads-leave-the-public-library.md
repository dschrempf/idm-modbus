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
