# `capture-dump` records the software from the web channel only

A todo since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T7), not checked in
the code; check it before building a fix.

`tools/capture-dump` records the software from the web channel only. The
`idm-dump` part's warning of other software goes to stderr, not into the
capture, against `doc/software-versions.md`, which says every capture
records it. Where both web parts fail, the capture stays a hidden
`captures/.capture-dump-*`, though the script's header says it is kept and
named.

## Outcome, 2026-12-14

The first claim was wrong, and nothing was changed for it. `idm-dump HOST`
reads the registers the reference machine answered for, 522, 524 and 526
among them, so the `idm-dump` part records the software Modbus reads as
those rows (major 24, minor 2608, patch 0 in
`captures/navigator-10-dump-20.24-2608-2026-12-14-0623.txt`). Its warning
on stderr says nothing the rows and `data/navigator-10-software.tsv` do
not, and an unread version shows as those rows' refusal or failure.
Changing `idm-dump` to print a `software` line in its table, as `idm-web`
does, was rejected: it changes an executable's output for what the
capture already holds. `captures/README.md` now says where a dump capture
records the software.

The second held: where neither web part printed a `software` line, the
capture was left at `captures/.capture-dump-*`. Fixed in 1f682dd "fix(tools):
name a dump capture for software unknown where no web part printed it,
rather than leave it hidden": the capture is named
`navigator-10-dump-unknown-TIME.txt` and the script exits 1. Taking the name
from the rows 522 to 526 instead was rejected: Modbus does not read the
series, the `20` of `20.24-2608`, so the name would state software not
read. The script's header, `captures/README.md` and `Changelog.md` say so.
Tried against stub binaries in a temporary directory, not on the machine:
all parts answering, both web parts failing (before the fix the hidden
file, after it the `unknown` name), and the web parts answering without a
`software` line. A capture whose name is taken already is still left
hidden, as before.
