# `webprobe.py` loses the walk on SIGTERM

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T9), not checked in
the code; check it before building a fix.

`tools/webprobe.py` catches only `KeyboardInterrupt`, so on SIGTERM the
walk so far is lost, though its docstring says an interrupted walk is
written. Turn SIGTERM into the same interruption.
