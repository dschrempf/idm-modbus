# The sessions' writes leave the public library

The "Left" of
[the reads' note](2026-12-20-the-web-session-s-reads-leave-the-public-library.md).

`CLAUDE.md` says every read and write of a program goes through its one
link, and a consumer reaches a connection not at all. After
`refactor: leave the sessions' reads out of the public library` the
public library still exported functions that write, or read, on a session
without a link: `IDM.Navigator.Write.write` on a `Writable`;
`IDM.Navigator.Web.Level`'s `enterOnce`, `enterAfterTheHour`,
`renewOnce`, `renewAfterTheHour` and `leaveInstaller`; and
`IDM.Navigator.Web.Clock`'s `setClockOnce`, `setClockAfterTheHour` and
`readOffset`, a status read on any session. Their only caller in the
package was the link of their channel.

## Done on 2026-12-20

In `refactor: leave the sessions' writes out of the public library`, by
the decision taken for the reads: the public modules keep the types, the
pure decisions and the requests as they are sent; the functions that act
on a session move to private modules of `internal`.

- Modbus: `write` moved to `IDM.Navigator.Write.Core`, beside
  `writeWith`, which it applies to a target, and now reads with
  `Client.Internal.readRaw` rather than restating it. `Write` keeps
  `Outcome`, `Confirmation`, `targetAt` and `freeTarget`; `Link` imports
  `write` from `Write.Core`.
- Web: the new private `IDM.Navigator.Web.Level.Internal` holds the five
  writes of the level and their helpers; the new private
  `IDM.Navigator.Web.Clock.Internal` holds `setClockOnce`,
  `setClockAfterTheHour` and, unexported, the status read and the write of
  the clock. `Level` keeps `Entry`, `Renewal`, `Leave`, `Unleavable`,
  `LevelSent`, `HourStep`, `installerCode`, `codeRequest`, `leaveRequest`
  and `settleTime`; `Clock` keeps `Offset`, `ClockRead`, `offsetOf`,
  `Force`, `ClockSetting`, `ClockSent`, `judged`, `clockMargin`,
  `hourWait`, `clockRequest` and `clockText`. `Web.Link` imports the
  writes from the two `Internal` modules.
- `readOffset` is no longer exported at all: only the clock's own writes
  call it.
- `acknowledging`, the `Change` of a leave, moved to the private
  `IDM.Navigator.Web.Change`: both the public `leaveRequest` and the
  private leave spell from it, and the public module could not export it
  without exposing a hidden type.
- Headers updated: `Write`, `Write.Core`, `Client`, `Client.Internal`,
  `IDM.Modbus.TCP`, `Target.Splice`, `Web`, `Web.Change`,
  `Web.Connection`, `Web.Hour`, `Web.Session`, `Web.Session.Internal`,
  `Web.Level`, `Web.Clock`, `Web.Link`; `CLAUDE.md`'s module list and its
  paragraph on the web channel, the comment of the `internal` sublibrary,
  and the Changelog's entries of writing, `IDM.Modbus.TCP`, `Web.Level`
  and `Web.Clock`.

Decisions:

- `Write.Core` rather than a new `Write.Internal` or `Client.Internal`:
  it already holds what a write is apart from its target, and is private.
  It now imports `Client` and `Target`, neither of which imports it.
- New `Level.Internal` and `Clock.Internal` siblings that import their
  public module, rather than the types moving into the `Internal` module
  and being re-exported: the types keep their Haddock where a consumer
  reads it, and no cycle arises. `Session.Internal` could not take the
  writes: `Level` and `Clock` import it, and the writes need their types.
- Not folded into `Web.Link` as `readOne` became `Link`'s `readSample`:
  the writes are a module's worth each, with their own helpers.

Left: `sessionRequests`, public in `IDM.Navigator.Link` and
`IDM.Navigator.Web.Link`, returns a `LinkRequests` whose `linkRequests`
fields (`readSample`, `readRaw` and `writerOn`; `askOn` and `writesOn`)
are the session-level reads and writes, and `openSession` of its
`linkSessions` opens a session for them: a consumer can still read and
write on a session it opened without a link. Closing it means making
`sessionRequests` private, which leaves `newLink` and `withLinkOn` public
for links on a consumer's own fake requests; `idm-web`, which calls
`newLink (sessionRequests …)`, and the tests reach it from `internal`.
