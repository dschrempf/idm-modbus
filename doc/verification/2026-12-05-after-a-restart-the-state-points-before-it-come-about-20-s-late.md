# After a restart, the state points before it come about 20 s late

2026-12-05, on 20.24-2608, from captures of 2026-11-06 to 2026-12-03; no
machine. A graph read after a restart holds the history from before it as
a record of its own, not as the one read before. Its state points come
16 to 43 s later. Two kinds of channel gain points. The compressor's M1
shows a stop ten minutes into every defrost, though it may have run then.
Graph 1's channels 10000 to 10004 share one set of timestamps and repeat
their state at each.
The half hour before the controller was switched off is missing. What was
recorded after the restart reads as before. A temperature's points
are not affected: how far apart they are depends on their age alone.

Two walks of 2026-11-26 and 2026-11-27 agree point for point on
2026-11-26; the walk of 2026-12-03 does not. The heat pump was switched
off between them, on 2026-11-28 from 21:27 to 21:33
([2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns](2026-11-28-the-wiring-not-a-setting-decides-which-way-a-mixer-turns.md)).
Every point of the walk of 2026-12-03 from before 21:27 is of that
record, every one from after it reads like the other walks.

## What was compared

- **The walks.** The eight-day graphs (`fromSecs` 691200, `stepSecs` 15)
  of `captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json`,
  `…-2026-11-27-0614.json` and `…-2026-12-03-2208.json`. The first two
  are at Fachmann level, the third at Kunde, so it lacks graph 2 and 106,
  which hold none of the channels compared here.
- **The night of 2026-11-26**, against the walk of 2026-11-27 and that of
  2026-12-03: 1090, 1091 and 1100 every 60 s from 21:10 to 06:13
  (`captures/navigator-10-watch-20.24-2608-2026-11-26-2110.jsonl`).
- **The evening of 2026-11-28**, against the walk of 2026-12-03: graphs 1,
  102, 104 and 105, six hours back, read at 21:14, before the restart
  (`captures/navigator-10-webgraph-20.24-2608-2026-11-28-2114.json`); and
  4789, which lists M34, every 30 s from 21:13 to 21:43
  (`captures/navigator-10-webwatch-20.24-2608-2026-11-28-2113.jsonl`).
- **The restarts of 2026-11-06 and 2026-11-07**, both `System Neustart`
  at the display
  ([2026-11-07-restart](2026-11-07-restart.md)): graph 1 in the walks of
  2026-11-06 at 11:48, 2026-11-07 at 21:22 and 2026-11-07 at 21:40
  (`captures/navigator-10-webapi-20.24-2608-2026-11-06-1148.json`,
  `…-2026-11-07-2122.json`, `…-2026-11-07-2140.json`).

A graph's time is the controller's clock. Its point for "now", the last
of every channel, put the clock 37 to 39 s ahead of the host's in the
walks of 2026-11-26 and 2026-11-27, and 40 to 41 s ahead in that of
2026-12-03: the clock drifted 3 s, which does not account for what
follows. A watch read gives a change to within its interval.

## The night of 2026-11-26

The watch's first read of each change, in the host's time and 37 s later,
so that a graph's point within the minute ending there is in time:

| Event                    | First read | +37 s    | Walk of 11-27     | Walk of 12-03                  |
| ------------------------ | ---------- | -------- | ----------------- | ------------------------------ |
| 1090 to 1, heating       | 02:28:50   | 02:29:27 | 10001 1, 02:29:23 | 10001 1, 02:30:07              |
| 1100 to 1                | 02:29:50   | 02:30:27 | M1 1, 02:30:16    | M1 1, 02:30:38                 |
| 1090 and 1100 to 0       | 03:09:50   | 03:10:27 | M1 0, 03:10:26    | M1 0, 03:10:42                 |
| 1090 to 8, defrost       | 05:41:50   | 05:42:27 | 10004 1, 05:42:07 | 10004 1, 05:42:44              |
| 1100 to 1 in the defrost | 05:42:50   | 05:43:27 | M1 1, 05:47:07    | M1 1, 05:47:44                 |
| 1090 to 1, 1100 to 0     | 05:47:50   | 05:48:27 | 10004 0, 05:48:06 | 10004 1, 05:48:00; 0, 05:53:11 |
| 1100 to 1                | 05:50:50   | 05:51:27 | none              | M1 0, 05:52:55; 1, 05:58:07    |

The walk of 2026-11-27 has each change within the watch's minute, and M1
in the defrost as the five-minute rule has it
([2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)):
the start a minute in at 5:00, the stop and start after the defrost
within five minutes of that point and so no point. The walk of
2026-12-03 has four of the changes after the watch had read them. Its M1
reads 0 at 05:52:55, while 1100 read 1 in every round from 05:50:50 to
06:13; and its 10004 reads the defrost on at 05:48:00, after it ended.

## Across the whole overlap

From 2026-11-25 22:15 to 2026-11-27 06:13, each point of the walk of
2026-11-27 against the same state in the walk of 2026-12-03:

| Channel                        | 11-27 | 12-03 | Later by, s   |
| ------------------------------ | ----- | ----- | ------------- |
| 73 `T20x_SIPHON`               | 21    | 21    | 16 to 32      |
| 80 `T15x_BETRIEBSART_SYSTEM`   | 29    | 29    | -12, 16 to 31 |
| 63 `T21x_PUMPHEATINGCIRCUIT_A` | 25    | 25    | -12, 16 to 30 |
| 65 `T21x_PUMPHEATINGCIRCUIT_C` | 25    | 25    | 16 to 30      |
| 66 `T21x_PUMPHEATINGCIRCUIT_D` | 8     | 8     | -12, 16 to 31 |
| 53 `T23x_COMPRESSOR`, M1       | 29    | 51    | -12, 16 to 43 |
| 10001 `N2_HEATING`             | 27    | 56    | 4 to 45       |
| 10003 `N2_HOTWATER`            | 4     | 56    | 31 to 43      |
| 10004 `N2_DEFROSTING`          | 22    | 56    | 32 to 45      |

The median is 23 s. The one point earlier, by 12 s, is 2026-11-26
17:04:00 in four channels at once, the end of the day's heating.

- **M1 gains a stop after every defrost.** Its 22 more points are a 0
  and a 1 after each of the 11 defrosts: the native record has M1 at 0
  when a defrost begins and at 1 five minutes later; the walk of
  2026-12-03 adds 0 at ten minutes and 1 at fifteen. The compressor does
  stop after a defrost, but the five-minute rule shows the stop only
  where the compressor still stands ten minutes from the defrost's
  start: on 2026-11-09 it stood until 10:40 and the graph read 0 at ten
  minutes
  ([2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md));
  on 2026-11-27 above it ran again at 9:00, and the walk of 2026-12-03
  reads 0 at ten minutes all the same. The native record shows the stop
  after 4 of the 25 defrosts of the walk of 2026-11-26, and in the walk
  of 2026-12-03 after some of 2026-11-29. Consecutive points of M1 come
  308 to 315 s apart in the walk of 2026-12-03 before the restart,
  against 300 to 302 s after it and in the other walks.
- **Graph 1's channels 10000, 10001, 10003 and 10004 share their
  timestamps.** Before the restart each of them has a point at the same
  110 times, repeating its state where it did not change; after it they
  have 94, 72, 12 and 44 points of their own. The same holds in graph
  105, which holds the four too.

## The evening of 2026-11-28

Circuit D's pump M34, channel 66, by the graph read at 21:14 and by the
walk of 2026-12-03:

| Graph of 21:14 | Walk of 12-03 |
| -------------- | ------------- |
| 1, 17:00:00    | 1, 17:00:20   |
| 0, 17:38:35    | 0, 17:38:51   |
| 1, 18:13:52    | 1, 18:14:11   |
| 0, 19:00:00    | 0, 19:00:23   |
| 1, 19:46:25    | 1, 19:46:44   |
| 0, 20:25:01    | 0, 20:25:32   |
| 1, 20:55:17    | none          |

17:00 and 19:00 are the ends of D's Normal window, set to the minute. The
web watch read M34 at 1 from 21:13:53 to 21:27:21, 0 then, nothing from
21:28:00, and 1 from 21:33:08. The walk of 2026-12-03 has M34 at 0 from
20:25:32 to 21:33:28. Its last point before the restart in any channel
is at 20:36:42; the ones after begin at 21:33:28. A line channel
five days old has a point every 3.1 hours, so its silence says nothing;
M34's start at 20:55:17 and its stop at the switch-off are lost.

## The restarts of 2026-11-06 and 2026-11-07

Graph 1's four channels show the same in walks either side of a restart
from the display. From 2026-11-06 20:45 to 2026-11-07 21:30, the walk
after the restart of 21:39 has them at the same 32 times, the one before
at 19, 19, 3 and 9; from 2026-11-05 16:30 to 2026-11-06 11:40, the walk
after the restart of 2026-11-06 at 20:41 has them at the same 24 times,
the one before at 15, 13, 2 and 6. The points of 10001, 10003 and 10004
come 4 to 47 s later after the restart. Graph 1 holds no other state
channel then.

## A temperature's points

How far apart a line channel's points are depends on their age when read,
alike in walks before and after a restart. B38, channel 5, in four walks:

| Age when read | Points every |
| ------------- | ------------ |
| up to a day   | 0.85 hours   |
| one to 3 days | 1.6 hours    |
| 3 to 8 days   | 3.1 hours    |

(`…-2026-11-09-1829.json`, `…-2026-11-26-2036.json`,
`…-2026-11-27-0614.json`, `…-2026-12-03-2208.json`; the steps fall
between 2.5 and 3.3 days, and at 0.9 to 1.1.) The walks of 2026-11-27 and
2026-12-03 have the points of 2026-11-26 at different times, 50 minutes
and 3.1 hours apart, for their age.

## What it shows

- **A walk after a restart misreports the history before it.** Its state
  points come 16 to 43 s late, by a different amount in each channel for
  the same change; consecutive points of a channel are 5:08 to 5:15
  apart where the native record has 5:00; M1 shows a stop at ten minutes
  into every defrost, even where the compressor ran again; and graph 1's four
  channels repeat each other's times. A figure to the second, or a
  duration under ten minutes, is not read from there.
- **The walk of 2026-12-03 holds from 2026-11-28 21:33 on.** Its
  heating starts from 2026-11-30 on show M1 51 to 54 s after 10001, as in
  the other walks.
- **A switch-off loses the half hour before it**: M34's changes of
  20:55:17 and about 21:27 are in no graph read after it.
- **A graph does not mark a restart.** Only the log, `N2_LOG_HISTORY`,
  read at Fachmann level, dates one
  ([software-versions.md](../software-versions.md)); the switch-off of
  2026-11-28 is known from the watches that lost it.

## Open

- Whether M1's stop after every defrost is the stop the native record
  hides, kept and moved five minutes on, or an artifact of laying the
  history out again.
- Whether a restart from the display loses minutes too; its walks were
  read within minutes of it, where a lost state change would have shown
  only in a channel that changed then.
- Whether a line channel's means move as well; their points, thinned by
  age, never fall at the same time in two walks.

## Reproducing

A walk at Fachmann level, then a restart from the display or at the mains
switch, then another walk, with a watch of 1090 and 1100 across the span
both graphs cover:

    cabal run idm-dump -- HOST --watch 10 1090 1100 > watch.jsonl
    IDM_PIN=... tools/webprobe.py HOST > before.json
    IDM_PIN=... tools/webprobe.py HOST > after.json
