# 20101 comes as often with a session of ours as without, and seldom at night

2026-12-11, on 20.24-2608 and display software `1.0-4103`, from captures
of 2026-11-05 to 2026-12-11; the machine was not contacted for it. Every
20101 the display logged since its update of 2026-11-05 lined up against
the times this project's tools held it open, by Modbus or the web. The
rate is the same with one as without, once the hour of the day is
allowed for: a session neither keeps the display connected to the central
unit nor brings an outage on. The hour does matter: from midnight to
04:00 the rate is a quarter of the afternoon's.

**Note.** The hour is mostly a computer's: outages come only while a
certain computer on the building's network is on, and while it is on, the
night's rate is close to the day's
([2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on](2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on.md)).

## What was read

- **The display's log**, the `history` of `notification` `overview`, in
  the webapi captures from
  `captures/navigator-10-webapi-20.24-2608-2026-11-05-1624.json` to
  `…-2026-12-10-1852.json`, as in
  [2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s](2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md).
  A walk covers its log's oldest entry to the walk itself. Together they
  cover 2026-11-05 16:09, the update, to 2026-12-10 18:52, but for
  2026-11-11 22:41 to 11-14 19:25 and 2026-11-27 06:14 to 11-28 21:32:
  30.6 days, holding 126 entries 20101, 4.1 a day.
- **When a session of ours stood**, from every capture in `captures/`:
  the time stamp of every line of a watch, a webwatch, a drive log, a
  probe and the status log; for a dump, a scan, a show, a walk and a
  widths probe, which stamp no line, the minute in its name to its
  file's time of modification, or two minutes where the file was touched
  later. Requests of one capture less than 90 s apart make one span, and
  each span is widened by 60 s at both ends, for the controller's clock,
  up to 40 s off the host's. 1.16 of the 30.6 days lie in a span; most are
  the watches, every 10 s over Modbus and the web together.
- **2026-12-11, 08:31 to 18:55**, a Modbus watch every 10 s, a webwatch
  every 30 s and a web login every minute, 594 in all
  (`captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-12-11-0835.jsonl`,
  `…-1658.jsonl`, `captures/navigator-10-status-20.24-2608-2026-12-11-0830.log`).
  No walk covers it yet; the Modbus watch does, since every 20101 inside
  a watch of 10 s so far held every float unchanged for 270 s. In this
  one no float held longer than 80 s, and the status log names no 20101.

## The hour of the day

| Hours | 20101 | Days covered | Per day |
| ----- | ----- | ------------ | ------- |
| 0–4   | 8     | 5.17         | 1.5     |
| 4–8   | 14    | 5.09         | 2.7     |
| 8–12  | 20    | 5.00         | 4.0     |
| 12–16 | 26    | 5.00         | 5.2     |
| 16–20 | 31    | 5.14         | 6.0     |
| 20–24 | 27    | 5.21         | 5.2     |

Midnight to 07:00 holds 29 % of the time covered and 16 of the 126; even
chance would put 37 there, and 16 or fewer has a chance of 8·10⁻⁶. The
gaps between outages have a mean equal to their spread, 5.9 h each, a
median of 3.7 h and a shortest of 5 minutes: no period, but a rate that
follows the hour.

## With a session and without

Each hour's rate without a session of ours, applied to the hours with
one, gives the count expected with one:

| Span                                  | With a session | Observed | Expected | Chance of this or further |
| ------------------------------------- | -------------- | -------- | -------- | ------------------------- |
| 2026-11-05 to 12-10, the log          | 1.16 d         | 7        | 4.5      | 0.17                      |
| 2026-12-11, 08:31 to 18:55, the watch | 0.43 d         | 0        | 2.2      | 0.11                      |
| Both                                  | 1.59 d         | 7        | 6.7      | 0.51                      |

The seven of the log came in the watches of 2026-11-08, 2026-11-24, the
night of 2026-11-26 (three) and the evening of 2026-12-10 (two). Counting
only spans of more than ten minutes, or Modbus or the web alone, changes
none of this by more than one outage. Before the hour was allowed for,
the watches looked as if they drew outages, 7 against 4.8, since they ran
mostly by day and evening; the day of 2026-12-11 looked as if a session kept
them off.

## What it shows

- **A session of ours does not change the rate.** Neither an open Modbus
  connection read every 10 s, nor a web session, nor a fresh web login
  every minute raised or lowered it beyond what chance gives.
- **The rate follows the hour of the day**, lowest after midnight and
  highest in the late afternoon, about fourfold between them.

## What it does not settle

- **What varies with the hour.** The heat pump's operation varies with it,
  and so does the use of the display, the myiDM app and a browser, none
  of which any capture records. 16 outages at night, when they are least
  used, rule out their use as the only cause, not as one.
- **Whether a browser's visit brings one on**: the web interface in a
  browser loads more than the tools' requests do, and no capture records
  a visit.
