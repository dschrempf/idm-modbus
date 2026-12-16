# `idm-runtable` shows no outage mark and no unstepped round

An idea since 2026-12-14, left from `flag-a-round-read-during-a-20101`.

Since every Modbus round reads 1950 to 1958, `idm-runtable` shows
them as five columns at the left of a new capture, and ignores the
`unstepped` lines of a drive, so a round that was not stepped looks like
one whose step wrote nothing. One column for the mark, and the
`unstepped` rounds shown, would read better.

A watch prints no mark line, because `runtable` in
`IDM.Navigator.Runtable` takes a run with any `DriveEvent` for a drive
file: a watch with one would refuse `--writes` and lose its `mean74`.
Telling a drive file by its `begin` line first would let a watch print
one too.

Also left, from `runtable-shows-stale-web-values-after-a-failed-request`:
the hold's `LevelUnread` goes to stderr only (`app/web/Main.hs`), so a
failed read of the user level leaves the `level` column at the last one;
fixing it is a new line of a webwatch.

`runtable.py` became `idm-runtable` on 2026-12-16, its output unchanged
(`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`);
build this there, with its check in the suite's `Runtable` group.

## Outcome (2026-12-16)

Done, settled with Dominik on 2026-12-16. The table derives each round's
mark from its reads of the alarm codes, by `outageFrom`
(`IDM.Navigator.Rounds`), the rule `outageOf` states for a round, so a
watch and a drive file need no mark line, and every capture since
2026-12-14 has the column. It is `outage` after 1950 to 1958, which stay,
since they show other notices too, and reads `none`, `outage` or
`unknown`. A round the drive did not step reads `paused` in `written`:
the drive held back on purpose, and the mark beside it says why; the
drive file's event keeps its name `unstepped`. Over
`…-watch-20.24-2608-2026-12-12-0913`, 26 rounds read `outage`, the
270 s of
`doc/verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md`
at 10 s a round. Checks in the `Runtable` group.

`LevelUnread` stays on stderr: it is
`a-webwatch-records-no-failed-read-of-the-user-level`.
