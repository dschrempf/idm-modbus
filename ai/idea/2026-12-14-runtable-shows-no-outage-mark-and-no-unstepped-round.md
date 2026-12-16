# `runtable.py` shows no outage mark and no unstepped round

An idea since 2026-12-14, left from `flag-a-round-read-during-a-20101`.

Since every Modbus round reads 1950 to 1958, `tools/runtable.py` shows
them as five columns at the left of a new capture, and ignores the
`unstepped` lines of a drive, so a round that was not stepped looks like
one whose step wrote nothing. One column for the mark, and the
`unstepped` rounds shown, would read better.

A watch prints no mark line, because `runtable.py` takes any line with an
`event` field for a drive file: a watch with one would refuse `--writes`
and lose its `mean74`. Telling a drive file by its `begin` line first
would let a watch print one too.

Also left, from `runtable-shows-stale-web-values-after-a-failed-request`:
the hold's `LevelUnread` goes to stderr only (`app/web/Main.hs`), so a
failed read of the user level leaves the `level` column at the last one;
fixing it is a new line of a webwatch.

Step 2 of
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`
ports `runtable.py` to `idm-runtable` with its output unchanged, and
builds this after; build it there, not in the script.
