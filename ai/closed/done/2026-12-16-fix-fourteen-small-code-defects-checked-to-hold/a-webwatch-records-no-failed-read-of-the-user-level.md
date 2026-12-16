# A webwatch records no failed read of the user level

An idea on 2026-12-16, left from
`runtable-shows-no-outage-mark-and-no-unstepped-round`, which had it from
`runtable-shows-stale-web-values-after-a-failed-request`. Checked in the
code on 2026-12-16: it holds.

The hold's `LevelUnread` goes to stderr only (`app/web/Main.hs`), so where
a read of the user level fails, `idm-runtable`'s `level` column stays at
the last level read. Fixing it is a new line kind of a webwatch, or a
constructor of its level line, written and read in
`IDM.Navigator.Capture.Web`, and `-` in the column until the next read.

## Decided

Dominik, 2026-12-16: two new `LevelChange` constructors in
`IDM.Navigator.Capture.Web`: `ChangeUnread String`, a line `"level":
"unread"` with the failure in `error` and `userLevel` null, and
`ChangeRead`, `"level": "read"`, which the hold reports on its first
read of the level that succeeds after an unread one. A level line is
printed only on a change, so without `ChangeRead` the column would stay
`-` until the next change. The hold needs to remember that its last read
failed, a field of its state in `IDM.Navigator.Web.Installer.Core`, and
`IDM.Navigator.Web.Installer`'s `HoldEvent` a constructor for the read
(`LevelUnread` is reported at `Installer.hs` line 339). `idm-runtable`
already shows a level line's null `userLevel` as unknown
(`Runtable.hs`, `WebLevel`). The fixture of a webwatch in
`tools/fixtures/` needs a line of each kind.
