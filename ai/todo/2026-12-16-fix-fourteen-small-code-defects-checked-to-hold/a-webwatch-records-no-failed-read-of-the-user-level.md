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
