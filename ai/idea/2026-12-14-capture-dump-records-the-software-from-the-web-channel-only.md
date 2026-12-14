# `capture-dump` records the software from the web channel only

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T7), not checked in
the code; check it before building a fix.

`tools/capture-dump` records the software from the web channel only. The
`idm-dump` part's warning of other software goes to stderr, not into the
capture, against `doc/software-versions.md`, which says every capture
records it. Where both web parts fail, the capture stays a hidden
`captures/.capture-dump-*`, though the script's header says it is kept and
named.
