# 20101 comes only while a computer on the building's network is on

2026-12-12, on 20.24-2608 and display software `1.0-4103`, from captures
of 2026-11-05 to 2026-12-11 and the boot list of a computer on the
building's network; the machine was not contacted for it. Of the 98
outages 20101 from 2026-11-16 to 12-11, every one came while that
computer was on, and none in the 4.3 days it was off; even within each
hour of the day, chance puts all of them in its on-time with a
probability of 10⁻⁶·⁶. While it is on, the night brings outages at about
the day's rate: the hour that the rate followed
([2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night](2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night.md))
is mostly the computer being off at night. Weekends bring slightly more
than weekdays, within chance.

## What was read

- **The display's log**, the `history` of `notification` `overview`, in
  every webapi capture on 20.24-2608 from
  `captures/navigator-10-webapi-20.24-2608-2026-11-05-1624.json` to
  `…-2026-12-11-2245.json`, as in
  [2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s](2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md).
  Together they cover 2026-11-05 16:09, the update, to 2026-12-11 22:45,
  but for 2026-11-11 22:41 to 11-14 19:25 and 2026-11-27 06:14 to 11-28
  21:32: 31.8 days, holding 129 entries 20101.
- **When the computer was on**, `journalctl --list-boots` on it,
  `captures/host-boots-2026-12-12-1119.json`: each boot's first and last
  entry. Its journal reaches back to 2026-11-16 05:43, so the comparison
  starts there: 24.1 days of the log, holding 98 of the 129. It did not
  suspend in that time; the journal holds no suspend and no hibernation.
  The last entry of a boot is taken for its shutdown.
- **What the computer does on the network** was not read.

## On and off

|             | On      | Off    | 20101 on | 20101 off | Per day on |
| ----------- | ------- | ------ | -------- | --------- | ---------- |
| 00:00–06:00 | 2.79 d  | 3.22 d | 11       | 0         | 3.9        |
| 06:00–24:00 | 16.97 d | 1.09 d | 87       | 0         | 5.1        |
| All         | 19.77 d | 4.30 d | 98       | 0         | 5.0        |

Taking each hour's outages as falling in its on- and off-time by their
share of that hour, the chance that all 98 fall in the on-time is 10⁻⁶·⁶;
the night alone, 11 in 2.79 days on and none in 3.22 off, gives about
10⁻³·⁷.

By night, from midnight to 06:00: the computer stayed on through 11
nights, those of 2026-11-22, 11-23, 11-27, 12-01 and 12-05 to 12-11, the
last seven on end, a boot from 2026-12-04 07:01 to 12-12 00:22; these
nights brought 10 outages, and 8 of them at least one. It was off through
13 nights, which brought none. On 2026-11-16 it booted at 05:43 and an
outage came 5 minutes later.

A boot does not bring one on: the first outage after a boot came 5 to
about 1000 minutes after it, with no time favored.

## Weekday and weekend

Each hour's rate over the 31.8 days, applied to the hours each day of the
week was covered, gives the count expected for it:

| Days    | Covered | 20101 | Expected | Per day | Chance of this or more |
| ------- | ------- | ----- | -------- | ------- | ---------------------- |
| Mon–Fri | 23.5 d  | 88    | 95.1     | 3.75    | 0.78                   |
| Sat–Sun | 8.3 d   | 41    | 33.9     | 4.94    | 0.13                   |
| Sun     | 5.0 d   | 28    | 20.3     | 5.60    | 0.06                   |
| Sat     | 3.3 d   | 13    | 13.7     | 3.95    | 0.61                   |

The weekend's surplus lies in the afternoon and evening: from noon to
midnight it brought 31 where the weekdays' rate gives 22.8, a chance of
0.03; before noon 10 against 11.1. That split was chosen after seeing the
counts, and Sunday is one of seven days, so neither is more than a lead.
The computer was on almost every hour from 08:00 to 22:00, so its on-time
does not explain the weekend's afternoons.

## What it shows

- **20101 comes only while the computer is on**, at about five a day, by
  night as by day. With it off, none came in 4.3 days, most of them
  nights.
- **The hour of the day matters far less than it seemed.** With the
  computer on, the night's rate is 3.9 a day against the day's 5.1; the
  fourfold difference between night and afternoon was mostly the
  computer's off-time.

## What it does not settle

- **How the computer brings it on**: by its traffic on the building's
  network, which the display's `LAN1` is on; by its traffic to the
  internet, which the display reaches for myiDM through the same
  connection; or by something switched on and off with it. Nothing here
  reads its traffic.
- **What else changed on 2026-11-05.** The computer presumably ran before
  the display's update too, when 20101 came 0.38 times a day; the update
  of the display's software and the computer together bring it on, not
  the computer alone. Its journal does not reach back before 2026-11-16.
- **Whether the weekend matters**, beyond chance.

## Reproducing

Collect every 20101 from the logs of the walks and the spans they cover,
each walk from its log's oldest entry, or the update where the log holds
fewer than 100 entries, to the minute in its name. Take a computer's
`journalctl --list-boots -o json` for its on-time. Count the outages and
the covered time, minute by minute, by hour of the day and by whether the
computer was on.
