# Captures

What the machine answered, kept here and out of git. A document in `doc/`
cites a capture by its name here, and `tools/transcribe.py` takes a scan to
fill the register table's `observed` column, and a webapi capture with a
widths capture to add the registers the controller's own list names.

The kind of capture is in the name:

    navigator-10-scan-SOFTWARE-YYYY-MM-DD-HHMM.json       idm-dump HOST --json
    navigator-10-watch-SOFTWARE-YYYY-MM-DD-HHMM.jsonl     idm-dump HOST --watch SECONDS ADDRESS...
    navigator-10-widths-SOFTWARE-YYYY-MM-DD-HHMM.json     idm-dump HOST --widths ADDRESS...
    navigator-10-dump-SOFTWARE-YYYY-MM-DD-HHMM.txt        tools/capture-dump HOST [SETTING...]: idm-dump HOST as printed, then idm-web HOST --status and --show SETTING...
    navigator-10-webapi-SOFTWARE-YYYY-MM-DD-HHMM.json     idm-web HOST --walk [--installer] [SETTING...]; before 2026-12-16 tools/webprobe.py HOST
    navigator-10-webwatch-SOFTWARE-YYYY-MM-DD-HHMM.jsonl  idm-web HOST --watch SECONDS [--reason] SETTING...
    navigator-10-webgraph-SOFTWARE-YYYY-MM-DD-HHMM.json   idm-web HOST --graphs [--installer] [GRAPH...] --span SPAN...; before 2026-12-16 graph/detail of given spans, through tools/webprobe.py's Session
    navigator-10-webui-SOFTWARE-YYYY-MM-DD-HHMM/          curl, below
    navigator-10-level-SOFTWARE-YYYY-MM-DD-HHMM.log       idm-web HOST --leave-installer, --enter-installer
    navigator-10-levelprobe-SOFTWARE-YYYY-MM-DD-HHMM.jsonl  the probe of the todo whether-an-entry-at-fachmann-restarts-the-sixty-minutes
    navigator-10-clockprobe-SOFTWARE-YYYY-MM-DD-HHMM.jsonl  the probe of the todo set-the-controllers-clock-it-gains-half-a-second-a-day
    navigator-10-show-SOFTWARE-YYYY-MM-DD-HHMM.txt        idm-web HOST --show SETTING...
    navigator-10-notices-SOFTWARE-YYYY-MM-DD-HHMM.jsonl   idm-web HOST --notices
    navigator-10-status-SOFTWARE-YYYY-MM-DD-HHMM.log      idm-web HOST --status, repeated, each run after a line `=== TIME`
    navigator-10-write-SOFTWARE-YYYY-MM-DD-HHMM.log       idm-write HOST ADDRESS VALUE, or tools/drivepv.py
    navigator-10-drive-SOFTWARE-YYYY-MM-DD-HHMM.jsonl     idm-drive [--control SOCKET] HOST SCHEDULE
    host-boots-YYYY-MM-DD-HHMM.json                       journalctl --list-boots -o json, on the host the display reaches the network through
    display-traffic-YYYY-MM-DD-HHMM.pcap                  tcpdump -w, of every frame to and from the display, on the same host

The time is the local minute the capture started. `SOFTWARE` is the
controller's software as `doc/software-versions.md` spells it, `20.24-2608`.
The captures from before captures recorded their software were named after
the fact, by the controller's log: `20.24-1574` before the restart of
2026-11-05 at 16:09, `20.24-2608` after it.

A capture also records the software as its session read it. A scan or a
widths capture is an object, `software` beside `entries`, the list of reads,
and since 2026-12-16 `incomplete` after them, as in a `webapi` capture, its
`request` an address, or a widths read's `address` and `quantity`;
its `software` is like a read, `status` and `exception`, with `major`,
`minor` and `patch` where registers 522, 524 and 526 answered. A webapi
capture is likewise `software` beside `entries`, and its `software` is the
string `N2_SYSTEM_INFO` prints, or an object with the `error` that kept it
from being read. Each line of a watch and a webwatch carries the `software`
of the session it was read on, null where there was none, a webwatch's
spelled as a webapi capture's, its `error` in words, and before 2026-12-07
as Haskell's `show`. What `idm-web`
prints, and so a level log or a show, starts with a `software` line. A
capture from before is a bare list and records none.

No capture holds the myiDM identifier, which names the machine. A read that
takes in a register of it, 500 or 501, records `"<redacted>"` for its `raw`
and its `value`, and a webapi capture has the same marker where a page
prints it. Nor does a capture hold the mainboard's serial number, setting
4866: a webapi capture and a webwatch record the marker for its value and
for the entry of its `types` that spells it. The webapi captures from before
2026-12-14 held it and were redacted in place by the fixed redaction, which
changed nothing else in them.

A read's `value` is the number its `raw` bytes spell as written, null where
the read got none and where they spell a NaN or an infinity, which JSON
cannot write.

The entries of a `webapi` capture are requests with the responses they drew.
It may hold only part of the walk, and it covers only what the user level
exposed; its first `status` response names that level. Since 2026-12-16 21:11
a walk of a part, of the settings below the menus given, names them in
`below`, beside `software`: its entries are the status, the `overview`s of
the menus above them it opened to find them, and the settings below them as
the whole walk asks them. A capture without `below` is a whole walk. Where the walk
stopped before its end, its `incomplete` names the request in flight, null
between two, and why, `interrupted by SIGTERM` for a SIGTERM and before
2026-12-16 `KeyboardInterrupt: SIGTERM`; since 2026-12-16 a walk goes on
past a request that failed, and stops only where it gave up, the PIN was
refused, a new session ran other software, or a signal came. `incomplete`
is null where the walk finished, and absent from a capture from before
2026-12-05. Since 2026-12-16 an entry holds `answered` beside `captured`,
the local time to the millisecond its answer came, or, where it got no
reply, an `error` and no responses; `captured` is to the millisecond too, and
the capture stands an entry to a line. A `webgraph` capture is a `webapi`
capture of the graphs alone: their overview, the channels, a `detail`
per graph and span, and since 2026-12-16 12:31 the `detail` of the log
4831 `N2_LOG_HISTORY`, refused at customer level; before 2026-12-16 the
span's `detail`s alone, and the first of them a bare list. A walk asks the
log after its graphs too, and at installer level again in the settings
tree.

A graph in a `webapi` or `webgraph` capture is exact only back to the
controller's last restart. The history from before it is laid out anew, and
a graph does not mark where: its state points come 16 to 43 s late, gain
points that did not happen, and lose the half hour before a switch-off.
Before reading a graph's time to the minute, date the last restart, by the
log `N2_LOG_HISTORY` of a walk or a `webgraph` capture at installer level, or
by a watch that lost the controller (`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`).

A `watch` capture is a line per read, each a `scan` entry with a `time` field:
the local time, with its offset, at which the read was sent, after any wait
for another request and the pause after it; where nothing was sent, the time
it was asked. A read that got no answer, because the connection was lost or
not yet made again, is a line with status `error` all the same, so a gap in
the series is in the file.

The entries of a `widths` capture are reads, three for each address given: the
address as one register, as two, and the address after it as one. An entry
carries `quantity` and no `value`, since no datatype is known to spell the
bytes as a number.

A `webwatch` capture is a line per request, each an entry of a `webapi`
capture — `request`, `captured` — with the time to the millisecond and an
`error`, null unless nothing came back, in words; before 2026-12-07 it is
what Haskell's `show` printed. Since 2026-12-20 a line holds the message the
connection read as the reply in `reply`, null with an `error`, and what
arrived before it in `earlier`; before, `responses` held them all, the
reply last. Its requests are
`setting` `detail`s, and with `--reason` the `system` `overview` first in
every round, whose `heatpump` holds `operationMode` and, while a request
stands, `info`. With `--installer`, a change of level is a line of its own,
with `level` and `userLevel` and no `request`: its `level` is `entered`,
`renewed`, the code sent again at installer level, which never leaves the
level, `fell-back`, `failed`, `gave-up`, `not-writable`, the program's own
refusal on other software than the table describes, with its `error`, both
softwares, since 2026-12-17 and null before, `left`, `unread`,
a read of the level that failed, with its `error` and a null `userLevel`,
on every one that failed since 2026-12-16, or `read`, the first read
answered after one. Before
2026-12-10 the hold left the level and entered it again in place of a
renewal: a line `leaving`, and the entry after it `renewed`.

A `level` log is what `idm-web` printed when it changed the user level
during a watch, each change after the laptop's time. It says which stretch of
a `webwatch` capture was asked at which level.

A `levelprobe` capture is a line per request of the probe that enters the
installer level from customer level, sends the code of the hour again at
installer level, and reads the level until it falls back. Each line has
`captured`, the local time to the millisecond, `event`, and from the first
entry on `elapsed`, seconds since that entry was sent; a request's line has the
`request` and its `responses`, redacted as a webapi capture's, and a read of
the status adds `userLevel` and the controller's `clock`. An entry keeps the
code it sent.

A `clockprobe` capture is a line per request of the probe that writes the
controller's clock, 4537, at customer level, enters the installer level, sets
the clock ahead, reads the level until it falls back, and sets the clock back.
Its lines are a `levelprobe` capture's; a write's line adds `sent`, the host's
local time it went out as seconds since 1970 as if local time were UTC,
`lead` and `shift`, and each read of an offset adds `sent`, `received` and
the status `timestamp`, and a line ending `-offset` the window they bound.

A `dump` capture is what `tools/capture-dump` printed: each part after a
line `# COMMAND, TIME` naming it, `HOST` for the address. A part that failed
is followed by a line `# COMMAND exited N`, and the parts after it ran all
the same; a setting the user level does not reach reads `not accessible at
user level`. It records the software twice: the web parts' `software` line,
which names it, and the `idm-dump` part's rows 522, 524 and 526, the major,
minor and patch number Modbus reads. Where neither web part printed the
software, its name has `unknown` for `SOFTWARE`; before 2026-12-14 such a
capture was left at a hidden `captures/.capture-dump-*`.

A `show` capture is what `idm-web --show` printed, after the laptop's
time: the settings as they stood before, during and after an experiment that
changed them. Since 2026-12-16 it enters the installer level where the level
refuses a setting; a capture that took in its stderr holds the changes of
level as a webwatch's level lines, before the `software` line.

A `notices` capture is the display's log of notices, its last 100, a line
per notice, newest first, as the controller orders them: `captured`, the
time the log was asked, `software`, spelled as a webwatch's, and then the
notice's fields as the controller names them, `code`, a number, `textEnum`,
`textEnum2` and `info`, null where it gives none, and `dateTime`, the
controller's local time. On 999 and 20999 `info` names the code they close.
The changes of level the read took, from customer level an `entered` and a
`left`, are a webwatch's level lines and come first. A webapi capture at
installer level holds the same log, the `history` of its `notification`
`overview`.

A `write` log is what `idm-write` printed, a line per write, each after the
laptop's time. The write logs of the PV runs before `idm-drive` are what
`tools/drivepv.py` printed, which commit 7bc8367d7f42 is the last to have.

A `drive` capture is what `idm-drive` printed: a line per read, as a
`watch` has it, and a line per event, with an `event` field, `begin` first,
with the pid, the control socket and the schedule's text, and `end` last,
with why the run ended. A `steer` line is a change of phases from the
socket, its text and whether it was accepted; the `phase` lines of the
round that begins it follow. `IDM.Navigator.Schedule.Log` says which lines
a round leaves.

A `host-boots` capture is not the controller's: it is the boot list of
the host the display reaches the building's network through, read on
that host, which dates when the display was on the network. Each boot
has `first_entry` and `last_entry`, its journal's first and last entry
in microseconds since 1970, UTC.

A `display-traffic` capture is not the controller's either: tcpdump's
record of every frame to and from the display, taken on the host the
display reaches the building's network through, filtered by the
display's MAC. It likely holds the PIN of the tools' sessions, in the
websocket's URL, so it stays here, is never cited by content, and is
deleted once read.

A `webui` capture is a directory of the web interface's own files, as the
controller serves them over HTTP on port 80, each at its path on the server
and beside a `.headers` file with the response headers it came with. It holds
only the files a document cites. The script it loads is a `main-*.js`, as
`index.html` names it, and its name changes with the software; MAIN is that
name:

    for p in index.html MAIN assets/translations/{de,en}.json; do
      curl -sS -D "DIR/$p.headers" -o "DIR/$p" "http://HOST/$p"
    done
