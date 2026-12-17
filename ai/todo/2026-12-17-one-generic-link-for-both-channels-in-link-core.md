# One generic link for both channels, in `Link.Core`

A todo since 2026-12-17, from the design review of that day. After
`pace-modbus-requests-inside-the-connection-as-the-web-does` and
`one-clocks-record-in-duration-for-every-requests-record-and-fake`,
which shrink `Sessions` first.

`Link.hs` (119-166) and `Web/Link.hs` (174-209) copy one skeleton:
`newLink`, `closeLink`, `withLinkOn`, `withLink`, `linkOpenings`, the
`try IOException` wrapper in `sessionRequests` (`Link.hs:103`,
`Web/Link.hs:148`), and each `LinkOn` copies the fields of its
`LinkRequests` one by one. They have drifted: only the web link has
`dropSession`, and its `linkOpenings` has no caller.

Change: a generic `LinkOn r s v o e = LinkOn {linkCore, linkRequests :: r}`
and its lifecycle in `Link.Core`, with one `ioSessions` builder that takes
the channel's open, close, view and ended. Each channel module keeps its
typed requests only: `readAt`/`writeTo`, and `ask`/`hourCall`. Decide
whether `dropSession` belongs to both channels or neither.

The session layer is copied too: `Session`/`SessionView`/`Writable`/
`writable` in `Client.hs` and `Web/Session.hs`, differing in the version
type only. Since every program asks through its link, make `SessionView`
generic over the version (`SessionView u v`, `viewWritable` taking the
agreement function) in one place.
