# The links' session requests leave the public library

The "Left" of
[the writes' note](2026-12-20-the-sessions-writes-leave-the-public-library.md).

`CLAUDE.md` says every read and write of a program goes through its one
link, and a consumer reaches a connection not at all. After
`refactor: leave the sessions' writes out of the public library` one
public path remained: `sessionRequests`, exported by `IDM.Navigator.Link`
and `IDM.Navigator.Web.Link`. It returns a `LinkRequests` whose
`linkRequests` fields read and write on a session (`readSample`,
`readRaw`, `writerOn`; `askOn`, `writesOn`) and whose `openSession`
opens one, so a consumer could read and write without a link. Its callers
in the package: `withLink` of each link, `idm-web`
(`newLink (sessionRequests handedOver)`), and `test/Modbus.hs` and
`test/Rounds.hs`.

## Done on 2026-12-20

In
`refactor: leave the links' session requests out of the public library`,
by the user's decision: `sessionRequests` becomes private on
both channels; `withLink`, `newLink` and `withLinkOn` stay public, the
last two for a link on a consumer's own fake requests.

- Modbus: the new private `IDM.Navigator.Link.Internal` holds
  `sessionRequests` and the types it builds, `LinkRequests`,
  `ModbusRequests` and `Writer`. `Link` imports them, re-exports the
  types, and keeps `withLink`, `LinkEvent`, `LinkReply`, `LinkOn`, `Link`
  and the calls.
- Web: the new private `IDM.Navigator.Web.Link.Internal` holds
  `sessionRequests`, unexported `writesOf`, and `LinkRequests`,
  `WebRequests`, `HourWrite` and `Writes`. `Web.Link` re-exports the
  types, keeps the rest, and no longer imports `Level.Internal`,
  `Clock.Internal` or `Session.Internal`; its Haddock references to them
  are written out in full.
- Callers: `app/web/Main.hs`, `test/Modbus.hs` and `test/Rounds.hs`
  import `sessionRequests` from the `Internal` modules; a Haddock
  reference in `test/Support.hs` follows.
- Headers: `Link`, `Web.Link` (`sessionRequests` no longer among the
  names the two share; the new modules say that theirs share
  `LinkRequests` and `sessionRequests`), `Client.Internal` and
  `Web.Session.Internal` (who sends their reads). `CLAUDE.md`'s module
  list, the comment of the `internal` sublibrary, and the Changelog's
  entries of both links.

Decisions:

- The types move with `sessionRequests` into the `Internal` modules,
  rather than staying where they were: `withLink` must stay public and
  needs `sessionRequests`, so `Link` imports the module that defines it,
  and that module needs the types; keeping them in `Link` would make a
  cycle. A third module just for the types would avoid moving their
  source but add two modules for nothing a reader sees: Haddock shows a
  re-exported type's documentation on the re-exporting module's page, so
  a consumer still reads it under `Link` and `Web.Link`.
- `writesOf` stays unexported: only `sessionRequests` uses it.
- `Writes`'s field docs, now in a module that cannot import `Web.Link`,
  name `enterInstaller` and the rest fully qualified.

No other public path to a session or a connection: the public modules'
functions that take a `Session` (`close`, `ended`, `sessionView`,
`sessionIdleTime`, `writable`) send nothing, `Client.readSoftware` and
`Web.Session.readSoftware` are not exported, and `IDM.Modbus.TCP`
exports no `Connection`. A consumer can still open a session with `open`
or `openAt`, but not ask on it.

Left: nothing of this gap.
