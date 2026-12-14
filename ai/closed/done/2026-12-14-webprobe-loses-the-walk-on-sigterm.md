# `webprobe.py` loses the walk on SIGTERM

A todo since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T9), not checked in
the code; check it before building a fix.

`tools/webprobe.py` catches only `KeyboardInterrupt`, so on SIGTERM the
walk so far is lost, though its docstring says an interrupted walk is
written. Turn SIGTERM into the same interruption.

## Outcome, 2026-12-14

The claim held: nothing in `tools/webprobe.py` handled a signal, so SIGTERM
ended the process before the capture was written. Fixed in d6b5b47
"fix(tools): write the walk webprobe.py was on when SIGTERM stops it, as on
SIGINT": `main` installs a handler that raises `KeyboardInterrupt("SIGTERM")`,
so the walk is written as far as it went with `incomplete` naming the
request in flight and `KeyboardInterrupt: SIGTERM`, and exits 1; the
handler ignores a second SIGTERM, so that it does not cut short the writing
of the capture. `tools/test_webprobe.py` checks it against a fake
controller that has the process sent SIGTERM at the second request; without
the handler the test process is killed. The docstring, `captures/README.md`,
`Changelog.md` and the test's line in `CLAUDE.md` say so. SIGHUP still
ends the walk unwritten, as the task asked for SIGTERM only.
