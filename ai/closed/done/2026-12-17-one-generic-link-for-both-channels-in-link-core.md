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

## Outcome

Done on 2026-12-18. `Link.Core` folds `LinkCore` into one generic
`ChannelLink r s v o e`, which holds a `LinkRequestsOn r m s v o e`
(`linkSessions`, and the channel's typed requests `linkRequests :: r m s`)
beside its state and opening count. `newLink`, `closeLink`, `dropSession`,
`withLinkOn`, `linkOpenings` and `callIO` are defined there once; each
channel re-exports the first five and keeps `ModbusRequests` or
`WebRequests`, `sessionRequests`, `withLink` and its typed calls. Each
channel's `LinkOn s v` and `LinkRequests m s v` are synonyms.

Decided with the user, against the change as proposed:

- No `ioSessions` builder of positional arguments: the copy was only the
  `try IOException` wrapper, now `openingCaught`, which wraps a channel's
  `Sessions` record and keeps its named fields.
- `dropSession` belongs to both channels: the web hold uses it, and the
  generic definition costs Modbus nothing.

The session layer: `IDM.Navigator.Software` holds `SessionViewOn u v`
(constructor `SessionView`, field `viewSoftware`) and `Writable s`, which
only `writableBy` makes. Each channel's `SessionView` and `Writable` are
synonyms. `viewWritable` stays in each channel as `checked agreement
navigator10Software . viewSoftware`: `Software` cannot import the table,
which imports it, and a generic version taking the expected software too
would only restate `checked`. The Modbus `viewWritable`'s `(() <$)` was a
no-op and is gone.
