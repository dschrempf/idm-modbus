# `runtable.py --writes` dates a run past midnight on its first day

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T6), not checked in
the code; check it before building a fix.

`--writes` (`tools/runtable.py`) dates every time on the first read's day,
so a run past midnight goes out of order and `mean`'s `bisect` errs.
`next_at` takes the first row's UTC offset, so `--to` is an hour off after
a change of daylight saving time.

Step 2 of
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`
ports `runtable.py` to `idm-runtable` with its output unchanged, this
included, and fixes this after; build it there, not in the script.
