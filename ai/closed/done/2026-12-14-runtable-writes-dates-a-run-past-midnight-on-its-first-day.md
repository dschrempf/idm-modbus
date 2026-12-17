# `idm-runtable --writes` dates a run past midnight on its first day

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T6), not checked in
the code; check it before building a fix.

`--writes` dates every time on the first read's day (`IDM.Navigator.Runtable`,
`runtable`'s `writes`, as `tools/runtable.py` did), so a run past midnight
puts its writes after midnight a day early, and the mean errs. `nextAt`
takes the first row's UTC offset, so `--to` is an hour off after a change
of daylight saving time.

`runtable.py` became `idm-runtable` on 2026-12-16, its output unchanged,
this included
(`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`); fix
it there, with its check in the suite's `Runtable` group.

## Outcome (2026-12-16)

The daylight saving part is fixed: `--from` and `--to` compare a row by
what its clock showed, in its own offset (`nextAt` over `LocalTime`), with
a check in the `Runtable` group over a run across the change to summer
time, which the old code left empty. The midnight part is dropped, with
Dominik on 2026-12-16: only a `drivepv.py` write log has it, the script
is gone since commit 7bc8367d7f42, and none of the 15 logs in `captures/`
passes midnight, the latest ending at 22:18, so no input can meet it.

## Later (2026-12-17)

The midnight part is fixed after all, with Dominik, after a review found
it again: a bug is fixed whether or not an input meets it. A log's first
write is dated nearest the first read, and each later one at the next time
its clock shows, with a check in the `Runtable` group over a run moved
across midnight.
