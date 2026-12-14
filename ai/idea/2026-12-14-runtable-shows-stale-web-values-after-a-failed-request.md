# `runtable.py` shows stale web values after a failed request

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T2), not checked in
the code; check it before building a fix.

`read_web` (`tools/runtable.py`) skips a line with empty `responses`, so
`rps`, `motor`, `forecast`, `mode` and `info` keep the last value read,
where a failed Modbus read shows `error`. The review's agent made every
6245 line of the fixture after 12:00:12 an error: every later row showed
30.0 rps and 1.2 kW. The hold's `LevelUnread` goes to stderr only
(`app/web/Main.hs`), so the capture cannot tell either. Show `error` for a
failed request, as for a Modbus read.
