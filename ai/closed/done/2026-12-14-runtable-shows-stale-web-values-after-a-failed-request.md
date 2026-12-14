# `runtable.py` shows stale web values after a failed request

A todo since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T2), not checked in
the code; check it before building a fix.

`read_web` (`tools/runtable.py`) skips a line with empty `responses`, so
`rps`, `motor`, `forecast`, `mode` and `info` keep the last value read,
where a failed Modbus read shows `error`. The review's agent made every
6245 line of the fixture after 12:00:12 an error: every later row showed
30.0 rps and 1.2 kW. The hold's `LevelUnread` goes to stderr only
(`app/web/Main.hs`), so the capture cannot tell either. Show `error` for a
failed request, as for a Modbus read.

## Outcome, 2026-12-14

Done in efb2ba0, "fix(tools): mark a failed web request in runtable's
table rather than carry the last value". The claim held: `read_web`
skipped a line with empty `responses`. A line with an `error` now gives
the fields its request asks for, `rps` and `motor` for 6245, `forecast`
for 10263, `mode` and `info` for the heat pump's state, the value
`error` until the next answer. Every line of the webwatches in
`captures/` with empty `responses` has an `error`. `test_failed_request`
and `test_failed_reason` check it.

Not done: the hold's `LevelUnread` still goes to stderr only, so a
failed read of the level leaves the `level` column at the last level.
