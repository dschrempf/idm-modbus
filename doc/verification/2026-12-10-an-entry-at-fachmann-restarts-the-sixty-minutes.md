# An entry at Fachmann restarts the sixty minutes

2026-12-10, late morning, on 20.24-2608. A probe entered the Fachmann level
from Kunde, sent the code of the hour again 20 minutes later while the
level was Fachmann, and read the level every 30 s until it fell back, to
see whether the second entry restarts the sixty minutes after which the
controller ends the level. Times are the host's; the controller's clock ran
44 s ahead.

It does: the level fell back sixty minutes after the second entry, eighty
after the first. The notice `N2_USERLEVELACTIVE` kept the time of the
first entry.

## What was done

`idm-web --status` read Kunde at 10:46. The probe, a one-off that sends
the `setting`/`save` of item 12503 that `IDM.Navigator.Web.Level` refuses
at Fachmann, then ran from 10:48 to 12:08
(`captures/navigator-10-levelprobe-20.24-2608-2026-12-10-1048.jsonl`). Each
entry spelled its code from the controller's clock read just before it, as
`fachmannCode` does. Nobody touched the display, and no other session of
ours ran.

## What the probe read

| Time       | Since the first entry | What                           |
| ---------- | --------------------- | ------------------------------ |
| 10:48:37   |                       | Kunde                          |
| 10:48:40.3 | 0 s                   | first entry sent               |
| 10:48:40.8 | 2.0 s                 | Fachmann                       |
| 11:08:41.9 | 1203.0 s              | second entry sent, at Fachmann |
| 11:08:42.4 | 1203.6 s              | Fachmann                       |
| 12:08:11.4 | 4772.6 s              | Fachmann, the last read so     |
| 12:08:42.5 | 4803.7 s              | Kunde                          |

The level fell back between 3569.6 s and 3600.6 s after the second entry
was sent. The 154 reads between the first entry and 12:08:11 all read
Fachmann; none was lost, none needed a new connection. Sixty minutes after
the first entry, at 11:48:40, the level held.

The notifications listed one current notice throughout, from the first
entry to the last read at Fachmann: `N2_USERLEVELACTIVE`, code 20005, dated
10:49:23 by the controller's clock, the first entry's time. The second
entry neither changed its time nor raised another.

## What it settles

- **An entry sent at Fachmann restarts the sixty minutes**: the level
  holds sixty minutes from the last entry, not the first. A hold can renew
  the level with one entry, without leaving it, and so without a pause in
  which a page reserved for Fachmann answers "not accessible".
- **The entry at Fachmann neither fails nor ends the level**: the level
  read right after it was Fachmann, and no notice of a blocked input came.
- **`N2_USERLEVELACTIVE` dates only the entry from Kunde.** A hold cannot
  read the start of its sixty minutes off the notice after a renewal; it
  keeps the time of its own last entry.

## What it does not settle

- **Whether an entry at Fachmann restarts a level someone else entered**,
  at the display or remotely; the probe renewed its own.
- **Whether an entry at the display restarts it too**, which could be what
  held the level 73 minutes on 2026-11-06 while a setting was changed at the
  display.

## Reproducing

    IDM_PIN=... python3 probe.py HOST > levelprobe.jsonl

with the `probe.py` of the todo
`whether-an-entry-at-fachmann-restarts-the-sixty-minutes` in `ai/`, from
the level at Kunde, with nobody at the display; `--second`, `--every`
and `--limit` set the minutes to the second entry (20), the seconds between
reads (30) and the minutes after the second entry before the probe leaves
the level itself (70).
