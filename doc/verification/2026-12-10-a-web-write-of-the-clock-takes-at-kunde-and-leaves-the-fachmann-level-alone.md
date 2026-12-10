# A web write of the clock takes at Kunde, and leaves the Fachmann level alone

2026-12-10, early afternoon, on 20.24-2608. A probe set the controller's
clock, 4537 `N2_SETDATETIME`, over the websocket four times: twice to the
host's time at Kunde, once three minutes ahead after an entry at
Fachmann, and once back to the host's time after the level fell back. It
read the offset after each write, and the level every 15 s in between.
Times are the host's, NTP-synchronized.

A `setting`/`save` at Kunde sets the clock to within half a second. It
leaves no trace in the log or the notices. The Fachmann level is not
counted on the clock: set three minutes ahead, the level still fell back
about sixty minutes after the entry.

## What was done

The probe ran from 12:54 to 13:56
(`captures/navigator-10-clockprobe-20.24-2608-2026-12-10-1254.jsonl`), with
the level at Kunde when it began. Nobody touched the display, and no other
session of ours ran. Each write sent the value the web interface's own
date picker sends (`idm-settings-datetimepicker` in `main-7UP7UE6I.js`,
`captures/navigator-10-webui-20.24-2608-2026-11-05-1641/`): the local time
with a literal `Z`, `yyyy-MM-ddTHH:mm:ss.SSS` and `"Z"`. The picker reads
the value back with the `Z` stripped, as local time:

    {"controller": "setting", "command": "save",
     "data": {"settingId": "4537", "value": "2026-12-10T12:54:41.000Z"}}

Each value named a whole second and was sent a lead before it. An offset is
the controller's clock less the host's, read from 16 `status` reads. Each
read's `timestamp`, whole seconds, bounds the offset to a window between
the time it was sent and the time its answer came. The offset is the
middle of the windows' intersection. A graph read at 14:01, every graph's
last four hours at `stepSecs` 15
(`captures/navigator-10-webgraph-20.24-2608-2026-12-10-1401.json`), shows
how the history took the writes.

## What the probe read

| Write   | Level    | Value sent     | Lead   | Offset after       |
| ------- | -------- | -------------- | ------ | ------------------ |
| before  | Kunde    |                |        | +45.2 s            |
| first   | Kunde    | 12:54:41       | 0 s    | −0.54 to −0.20     |
| second  | Kunde    | 12:54:53       | 0.37 s | −0.25 to −0.22     |
| shift   | Fachmann | 12:59:05, +3 m | 0.60 s | +179.54 to +179.91 |
| restore | Kunde    | 13:56:08       | 0.60 s | −0.44 to −0.08     |

Every write answered `settingSave` with "value has been saved
successfully!" and a redirect to 4488, the menu that holds 4537. Read back,
4537's `detail` gave the value sent, as `2026-12-10 12:54:42`, a second on
by the time it was read. The notifications listed no current notice after
a write at Kunde. After the shift they listed only `N2_USERLEVELACTIVE`,
still dated 12:55:03, the entry's time. The log `N2_LOG_HISTORY` (4831),
read at Fachmann after the second write and after the shift, logged
neither: its newest line was from 09:39:45, and it did not log the entry
either.

Before the first write, the sixteen reads did not agree on one offset:
their windows reached from 43.9 to 46.5 s, and no one second lay in all of
them. After every write they agreed, to a window 0.04 to 0.37 s wide.

The level, read every 15 s from the entry on:

| Time       | Since the entry | What                       |
| ---------- | --------------- | -------------------------- |
| 12:55:03.8 | 0 s             | entry sent, at Kunde       |
| 12:55:05.9 | 2.0 s           | Fachmann                   |
| 12:56:04.4 | 60.5 s          | the clock set 3 min ahead  |
| 13:55:49.7 | 3645.9 s        | Fachmann, the last read so |
| 13:56:05.7 | 3661.9 s        | Kunde                      |

All 223 reads from the entry to 13:55:49 read Fachmann, none lost. By the
controller's clock, which ran three minutes ahead from 12:56 on, the level
fell back 63:45 to 64:01 minutes after the entry.

## What it settles

- **The clock is a setting at Kunde.** A `save` of 4537 needs no
  Fachmann level, and the controller takes the value the web interface
  sends as local time; the `Z` does not mean UTC.
- **It lands within half a second, whatever the lead.** Sent 0, 0.37 and
  0.60 s ahead of the second it named, the clock came out 0.37, 0.23,
  0.27 and 0.26 s behind the host's. The controller does not set its
  clock at the instant the value arrives, or a lead would show; a write
  cannot set it closer than about a quarter of a second.
- **The seconds are kept.** Every value named a second other than :00, and
  the offset after it was within a second.
- **A write of the clock leaves no trace**: no notice, no line in the
  log, and no mark in a graph.
- **The Fachmann level is not counted on the clock.** Had it been, the
  level set three minutes ahead would have fallen back about 57 minutes
  after the entry. It fell back 60:46 to 61:02 after it. On 2026-12-10 in
  the morning it fell back 59:30 to 60:01 after the entry that renewed it
  ([2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes](2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md)):
  taken together, the end comes 60 to 61 minutes after the entry, as a
  count of minutes would have it. A hold that renews 55 minutes from its
  entry on the host's clock is not moved by a write of the controller's.
- **A graph's points take the clock's time, and its five-minute record
  runs on it.** The temperatures of graph 1 have points at 13:34:46 to
  13:55:12, stamped three minutes ahead of when they were recorded. The
  next comes at 14:00:12, 5:00 later by the stamps and eight minutes later
  by the host. The step back of 13:56 left neither a repeated stamp nor a
  gap.

## What it does not settle

- **Why the offset did not hold to one second before the first write.**
  The reads of the status `timestamp` disagreed by up to 1.6 s, as if the
  clock stepped unevenly while it ran 45 s ahead; after a write, it did
  not.
- **Whether a write of the clock at the display behaves as one over the
  web**, and whether a step forward leaves a graph's five-minute record
  short by the step, as a step back left it long.
- **What the controller does with a value outside the local time**, such
  as a UTC time or one with an offset: no write sent one.

## Reproducing

    IDM_PIN=... python3 probe.py HOST > clockprobe.jsonl

with the `probe.py` of the todo
`set-the-controllers-clock-it-gains-half-a-second-a-day` in `ai/`, from the
level at Kunde, with nobody at the display; `--shift` sets the seconds the
clock is set ahead at Fachmann (180), `--every` the seconds between reads
of the level (15), and `--limit` the minutes after the entry before the
probe leaves the level itself (70). It sets the clock back on every exit.
