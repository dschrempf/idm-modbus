# 20101 comes in every operating state at its share of the time

2026-12-14, on 20.24-2608 and display software `1.0-4103`, from captures
of 2026-11-05 to 2026-12-12; the machine was not contacted for it. The
outages 20101 the display logged, each lined up against what the heat
pump was doing when it began: its mode, 1090 in the graphs, and its
compressor, 1100, and whether either had changed in the minutes before.
With the computer on, on whose on-time every outage since 2026-11-16 fell
([2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on](2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on.md)),
91 outages came in standby, heating, a hot water charge and a defrost
each as often as the share of the time the heat pump spent in it, and as
often as the same hour on other days gives; no start or stop of the
compressor, defrost or charge in the 10 minutes before one came more
often than chance gives. The heat pump's operation is not what varies
with the hour. One lead is left, within chance: a compressor start in
the 30 minutes before, 18 where the same hour gives 10.5.

## What was read

- **The outages**, the entries `20101` `N2_ZENOTCONN` of the display's
  log, the `history` of `notification` `overview`, in every walk at
  installer level on 20.24-2608, from
  `captures/navigator-10-webapi-20.24-2608-2026-11-05-1624.json` to
  `…-2026-12-12-2022.json`, united and stripped of duplicates, as in
  [2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s](2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md).
  They cover 2026-11-05 16:09, the update, to 2026-12-12 20:22, but for
  2026-11-11 22:41 to 11-14 19:25 and 2026-11-27 06:14 to 11-28 21:32:
  32.7 days, 130 outages, from 2026-11-05 16:12 to 2026-12-12 18:30. An
  outage's start is the entry's time, which the watches put within a
  second of the last new read; its end is not, so each is taken to last
  300 s.
- **The operating state**, the graphs' eight-day span (`fromSecs` 691200) in every walk on 20.24-2608 that holds them, at either level:
  80 `T15x_BETRIEBSART_SYSTEM`, the mode 1090 shows (0 standby, 1
  heating, 4 hot water, 8 defrost;
  [2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour](2026-11-26-on-a-day-of-snow-the-heat-pump-defrosted-every-hour.md)),
  53 `T23x_COMPRESSOR`, M1, the compressor 1100 shows, and beside them
  10000 `N2_STAGES`, the heating circuits' pumps 63, 65 and 66, 60
  `T23x_PRIORITY_VALVE`, 73 `T20x_SIPHON` and 59
  `T26x_BIVALENTSTAGE`. Each instant is read from the first walk after
  it whose span reaches it, so that no restart lies between the two; the
  switch-off of 2026-11-28 falls in the log's gap. The graphs reach
  2026-11-01 to 11-11 22:41 and 2026-11-19 05:15 to 12-12 20:22: the 16
  outages from 2026-11-14 19:25 to 11-18 16:39 have no state, which
  leaves 114.
- **When the computer was on**, the shutdowns and boots of the table of
  [2026-12-12-myidm-drops-an-hour-after-the-computer-shuts-down-and-returns-as-it-boots](2026-12-12-myidm-drops-an-hour-after-the-computer-shuts-down-and-returns-as-it-boots.md),
  and its night off from 2026-12-12 00:22 to 06:57
  ([2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on](2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on.md));
  its nine reboots of under 10 minutes are left out. Before its journal
  begins, 2026-11-16 05:43, its on-time is not known.
- **The Modbus watches** whose span holds an outage and that read 1090
  and 1100, every 10 s or 60 s:
  `captures/navigator-10-watch-20.24-2608-2026-11-08-1852.jsonl`,
  `…-2026-11-26-2110.jsonl`, `…-2026-12-10-1736.jsonl`, and
  `…-2026-12-12-0913.jsonl` with
  `captures/navigator-10-drive-20.24-2608-2026-12-12-1828.jsonl` for 1100.

Both the log and the graphs run on the controller's clock, so the
clock's offset from the host's, up to 40 s before 2026-12-10, does not
enter the comparison.

## How it was compared

The main comparison takes the 91 outages from 2026-11-19 09:15 to
2026-12-12 18:30 that came with the computer on and with the state
known, and as the baseline the 18.05 days of the same span in which the
log and the graphs are both covered and the computer was on, less each
outage's 300 s: 5.0 outages a day. None came with it off. In them the
heat pump started its compressor 106 times, defrosted 63 times and
charged hot water 17 times.

The state an outage began in is that of the graphs a second before its
start. Two expectations stand beside the count:

- **By its share**: the outages times the share of the baseline the
  heat pump spent in the state, as if outages fell evenly over the
  computer's on-time.
- **At the same hour**: each outage moved by whole days to another day
  on which the same minute is covered with the computer on, 9 to 21
  days for each, the median 20, and the state read there. This keeps
  the hour of the day, with which the heat pump's operation varies:
  every day's heating begins at 05:15, and the charge runs at a fixed
  time. 10 000 such draws, one day for each outage, give the chance:
  for a state of either sign, two-sided; for an event, of as many or
  more.

A state channel keeps at most one point per five minutes: a change
within five minutes of the channel's last point is stamped up to five
minutes late, and M1 reads 0 for the first five minutes of a defrost
([2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)),
so its edges count among the compressor's starts. A compressor start
after a standstill is stamped to the second. The windows of 10 and 30
minutes are coarse enough for both.

## The state an outage began in

| State                   | Share of the time | Outages | By its share | At the same hour | Chance | Per day |
| ----------------------- | ----------------- | ------- | ------------ | ---------------- | ------ | ------- |
| Standby, 0              | 0.483             | 46      | 43.9         | 47.8             | 0.73   | 5.3     |
| Heating, compressor on  | 0.388             | 33      | 35.4         | 32.2             | 0.94   | 4.7     |
| Heating, compressor off | 0.076             | 9       | 6.9          | 7.3              | 0.62   | 6.5     |
| Hot water, 4            | 0.036             | 2       | 3.3          | 2.7              | 0.97   | 3.1     |
| Defrost, 8              | 0.017             | 1       | 1.5          | 1.0              | 1.00   | 3.3     |
| Compressor on, any mode | 0.432             | 36      | 39.3         | 35.2             | 0.94   | 4.6     |

The rate is the same while the heat pump stands and while it runs.

## What changed before it

The outages with a change stamped in the 10 or 30 minutes before their
start:

| Change                       | 10 min | At the same hour | Chance | 30 min | At the same hour | Chance |
| ---------------------------- | ------ | ---------------- | ------ | ------ | ---------------- | ------ |
| Compressor start, M1 0 to 1  | 5      | 3.5              | 0.27   | 18     | 10.5             | 0.010  |
| Compressor stop, M1 1 to 0   | 2      | 4.7              | 0.97   | 15     | 12.6             | 0.26   |
| Defrost start, mode to 8     | 1      | 1.5              | 0.80   | 8      | 5.9              | 0.23   |
| Defrost end, mode from 8     | 4      | 1.9              | 0.11   | 7      | 6.3              | 0.45   |
| Hot water charge, mode to 4  | 0      | 0.0              | 1.00   | 0      | 0.2              | 1.00   |
| Heating start, mode 0 to 1   | 1      | 1.3              | 0.76   | 7      | 3.5              | 0.058  |
| Any change of the mode or M1 | 9      | 8.4              | 0.48   | 24     | 18.9             | 0.10   |

Within 5 minutes after a compressor start, where a fault in its
switching would show, came 1, where the same hour gives 1.8: the outage
of 2026-12-12 at 18:30:22, which began in the second the compressor of a
PV run of ours started
([2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would](2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)).

The 30 minutes' excess lies 5 to 30 minutes after the start, 17 where
the same hour gives 8.7, and is made up for 2 to 4 hours after it, 11
against 18.3; it holds in both halves of the span, 8 of the 43 outages
before 2026-12-01 and 10 of the 48 after. But it is one of 63
statistics compared: the states above, the seven changes at 5, 10, 15
and 30 minutes, and the state, the switching on and the switching off
within 10 and 30 minutes of the six other channels named above. Drawn
from the same-hour baseline, the smallest of 63 chances is as small as
the smallest here, 0.005, that of `N2_STAGES` switching on within 30
minutes, the compressor's start by another channel, with a chance of
0.10. And in the first week below it does not show: 5 where the same
hour gives 7.1.

## What the watches show

Seven outages fell in a Modbus watch of 1090 and 1100:

| Outage           | 1090, 1100 before it                                        |
| ---------------- | ----------------------------------------------------------- |
| 2026-11-08 19:16 | heating, compressor on 20 min before                        |
| 2026-11-26 23:36 | standby for an hour                                         |
| 2026-11-27 02:59 | heating, compressor on 30 min before                        |
| 2026-11-27 05:16 | heating, compressor on 19 min before                        |
| 2026-12-10 17:56 | heating, a PV run's, compressor on 17 min before            |
| 2026-12-10 18:38 | standby since the PV run ended, 37 min before               |
| 2026-12-12 18:30 | heating, a PV run's, compressor on in the read at its start |

Neither register changed in the 15 minutes before any of them but the
last. Four of the seven fall in the 30 minutes after a start, as the
lead above would have them, but the watches ran mostly to see PV runs
start, so they are no test of it.

## Two leads that are no more than leads

- **The bivalent stage.** 59 `T26x_BIVALENTSTAGE`, whose load no
  document here names, switched on seven times, all from 2026-12-03 to
  12-09 in heating mode; the graphs show no switching from 2026-11-18 to
  12-03 or after 12-09. Of the six with the computer on, two were
  followed by an outage within four minutes: 2026-12-08 05:43:47 by one
  at 05:45:36, and 2026-12-09 01:52:00 by one at 01:55:48. Within five
  minutes, the 43 outages since the stage's first switching would put
  0.09 there, and two or more has a chance of 0.004; but the channel and
  the window were chosen after seeing these two, among some 70
  statistics, and it switched off seven times with no outage after.
- **The hot water charge at 10:00 in the first week.** The 23 outages
  from 2026-11-05 16:12 to 11-11 12:51, before the computer's journal
  begins, have a state too. Six of them came from 10:02 to 10:45, on
  2026-11-06 (two), 11-08, 11-09 (two) and 11-10, each in the daily hot
  water charge, which then ran from 10:00 for 40 to 80 minutes; that
  week's rate gives 0.85 in the hour from 10:00 to 11:00, a chance of
  0.0003, or 0.006 for any of the 24 hours. From 2026-11-19 the charge
  ran at 13:00 and held 2 of the 91, and the hour from 10:00 none in 22
  hours, where 4.6 were due, a chance of 0.01. So the charge does not
  bring outages now; what made 10:00 that week is open.

## What it shows

- **20101 does not follow the heat pump's operating state.** With the
  computer on, it comes at about five a day in standby, heating, a hot
  water charge and a defrost alike, whether the compressor runs or not.
- **No change of the state brings one on at once.** In the 10 minutes
  before an outage the compressor started, stopped, a defrost or a
  charge began or ended no more often than at the same hour on other
  days; one outage of 91 began within five minutes of a compressor
  start, against 1.8 by chance.
- **The hour of the day is not the heat pump's.** What remained of the
  rate's hour after the computer's off-time
  ([2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night](2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night.md))
  is not its operation.

## What it does not settle

- **Whether the first half hour of a compressor run matters**, at a
  rate of about 1.7 times the rest: within chance among the statistics
  compared, and absent in the first week.
- **Whether the bivalent stage's switching on brings one on**: two
  outages after six switchings, picked after the fact.
- **A state shorter than five minutes**, which the graphs may not
  record, and anything the graphs do not plot: the inverter's speed, the
  fan, the electric heater's power, the pumps' signals.
- **The 16 outages from 2026-11-14 to 11-18**, which no walk's graphs
  reach, and the computer's on-time before 2026-11-16.

## Reproducing

Collect every 20101 from the logs of the walks at installer level, and
the spans they cover, as in
[2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on](2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on.md).
Build each state channel's steps from the eight-day graphs of every
walk, each instant from the first walk after it. Keep the minutes the log
and the graphs both cover with the computer on, less 300 s from each
outage's start. For each outage, read the state a second before its
start and whether a change was stamped in the window before; compare
with the share of the kept minutes, and with the same minute on the
other kept days, drawn 10 000 times.
