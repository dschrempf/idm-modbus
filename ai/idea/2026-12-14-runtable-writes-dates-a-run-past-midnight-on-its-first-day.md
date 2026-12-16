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
