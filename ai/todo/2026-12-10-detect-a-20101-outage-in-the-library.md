# Detect a 20101 outage in the library

A todo since 2026-12-10. While the display has lost the central unit,
notice 20101, Modbus and the web answer every request with what they
answered before it, status `ok`, for 270 to 280 s, about four times a day
(`doc/verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md`).
A `Sample` then claims a reading it is not. `idm-drive`'s step computes
74 from a frozen 4122, a PV loop in idm-manager would too, and a write's
read-back confirms only the display's copy. idm-manager needs this before
it trusts a round.

1. **Find what says so**, reading only, with a watch running across a
   20101, about one every six hours: the alarm codes 1950 to 1958 and
   1004 over Modbus; over the web the `current` of `notification`
   `overview`, which `idm-web --status` reads, and whether its answer
   freezes as the others did. Record it as a measurement.
2. **Design how a round says so**, to be raised with Dominik before
   building: a channel's own flag where step 1 finds one, else every
   float of a round repeating the round before raw for raw, which a
   single temperature does now and then outside an outage. Whether a
   round in an outage is a failure, a `NoValue`, or marked beside its
   samples; and what `IDM.Navigator.Drive` does then, write nothing or
   the finals.
3. **Whether a write during an outage reaches the central unit**: a write
   to 4108, volatile, in one, and a read after it ends; only once 1 or 2
   can tell an outage while it stands.

## Where it stands

Step 1 started on 2026-12-11 at 08:30, with three captures beside each
other, to run across at least one 20101:

- `captures/navigator-10-watch-20.24-2608-2026-12-11-0831.jsonl`, every
  10 s: 1950 to 1958, 1004, and the registers of the todos on 1756, 1682,
  4124 and the quick setback;
- `captures/navigator-10-webwatch-20.24-2608-2026-12-11-0835.jsonl`,
  `--watch 30 --reason 4768 4782`, and from 16:58 on
  `…-2026-12-11-1658.jsonl`, with 4789 besides;
- `captures/navigator-10-status-20.24-2608-2026-12-11-0830.log`,
  `idm-web --status` once a minute, stopping after two refused PINs in a
  row.

Of its first four runs, the one at 08:33:08 had the PIN refused,
`{"authorized":false}`, with the right PIN, while the webwatch held a
session; the runs before and after it entered. Whether a second session
causes it is open; repeated wrong entries may block the input for a while
(note `web-backend-and-captures`), hence the stop. By 16:00 it had stayed
the only one, and no 20101 had come.

From 17:28 to 18:24 a PV run shared the machine with them, the clamp run
of `pv-control-of-74-and-88`
(`doc/verification/2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md`):
`idm-drive` as a second Modbus connection, and
`captures/navigator-10-webwatch-20.24-2608-2026-12-11-1728.jsonl` as a
third web session, which held the installer level from 17:28:40 to
18:24:02. So the status log reads the installer level and notice 20005 for
those minutes, and the PV charge, 74, 4122 and B38 move in the watches as
they would not otherwise. The run with `IV017` at 1.0, from 19:47 to 20:39
(`doc/verification/2026-12-11-iv017-at-1-0-settles-the-meter-fed-74-that-swings-at-5-0.md`),
did the same, with
`captures/navigator-10-webwatch-20.24-2608-2026-12-11-1946.jsonl`. No PIN
was refused and no 20101 came while either ran.

Stopped at 22:17, after 13.75 hours, `kill -TERM` on each, with no
20101 met. All three ran without a gap or a failed request, the PIN
refused only at 08:33:08. The display's log confirms it: a walk at
installer level,
`captures/navigator-10-webapi-20.24-2608-2026-12-11-2245.json`, dates the
last 20101 at 06:38:44, before the captures began, and the three before
it at 18:38:41 and 22:40:20 on 2026-12-10 and 03:23:41, none since until
the walk at 22:45. The Modbus watch agrees: an
outage freezes every float for 270 to 280 s, and no stretch held every
float unchanged longer than 90 s (21:33:00 to 21:34:30), so the replay's
120 s keeps a margin, if a narrower one at night. The status log names
none in 792 runs; whether it would name one is what step 1 asks. By each
hour's rate the span expects 2.9 outages, so none has a chance of about
0.05: unlikely, but a session does not change the rate
(`doc/verification/2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night.md`),
and they have not become rarer: the night before brought three, at the
hours they come least.

What the captures did show: 1950, "Alarm Code 1", read 20005
`N2_USERLEVELACTIVE` for exactly the two installer holds, 17:28:40 to
18:24:10 and 19:47:00 to 20:39:50, and 0 otherwise. It carries an active
notice; whether it carries 20101 or freezes with the rest, an outage
will show. 1952 to 1958 and 1004 read 0 throughout. It goes into step
1's measurement; alone it would be a measurement of 1950, not of an
outage.

The display's log comes only in a walk at installer level: the walk at
customer level before it,
`captures/navigator-10-webapi-20.24-2608-2026-12-11-2217.json`, holds
`notification` `overview` with its `current` alone (note
`web-backend-and-captures`).

On 2026-12-12 at 09:13 the three captures started again, as transient
user units of systemd, so that they outlive the session that started them,
each stopped by SIGTERM at 22:15 (`RuntimeMaxSec`):

- `idm-20101-watch`:
  `captures/navigator-10-watch-20.24-2608-2026-12-12-0913.jsonl`, the
  addresses of 2026-12-11;
- `idm-20101-webwatch`:
  `captures/navigator-10-webwatch-20.24-2608-2026-12-12-0913.jsonl`,
  `--watch 30 --reason 4768 4782 4789`;
- `idm-20101-status`:
  `captures/navigator-10-status-20.24-2608-2026-12-12-0913.log`, which
  exits after two refused PINs in a row.

`systemctl --user status 'idm-20101-*'` shows whether they still run, and
`systemctl --user stop 'idm-20101-*'` stops them sooner. They run the
binaries of `dist-newstyle` as built at 09:13; a rebuild does not touch
the running processes. They do not survive a logout: the user does not
linger.

By the walk at installer level at 18:04
(`captures/navigator-10-webapi-20.24-2608-2026-12-12-1804.json`), they
had met none either, and nor had the hours without them: the log holds
no 20101 after 2026-12-11 06:38:44, 35.4 hours, 28.8 of them with the
computer of `find-what-drops-the-link-between-display-and-central-unit`
on, where its rate gives 6.0
(`doc/verification/2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on.md`).
The notice of the morning was 20017 `N2_MYIDM_NO_CONNECTION`, 01:22 to
06:58, which follows that computer's shutdown by an hour
(`doc/verification/2026-12-12-myidm-drops-an-hour-after-the-computer-shuts-down-and-returns-as-it-boots.md`).
Our captures ran for 22.6 of the 28.8 hours and began two hours after
the last outage, so whether they keep outages away is the question
now, before more of the same: the 6.2 hours without them would bring
none with a chance of 0.27.

## Next

1. **A day without our captures**, the units stopped at 22:15 as set,
   and nothing of ours connected until a walk at installer level the
   evening after: outages back says the captures keep them away, the new
   web login every minute first among them, since no earlier session
   that left the rate alone had one; none says something else changed
   about 06:38 on 2026-12-11.
2. If they come back, the captures again without the status loop, to
   tell the loop from the watches; then "To finish step 1", below, with
   the captures that let outages come.

## To finish step 1

The freeze itself needs no new capture: the measurement of 2026-12-10
shows it in four watches. What step 1 adds is what those did not read
while one stood: the `current` of `notification` `overview`, which the
display, raising 20101 itself, may report while every value freezes, and
1950 to 1958; 1004 two of them read. Nobody needs to watch for it as it
happens.

1. The three captures of 2026-12-11 again, by day, when outages come
   most, until one meets a 20101.
2. A walk at installer level, `idm-web --enter-installer`,
   `tools/webprobe.py` and `idm-web --leave-installer`, for the display's
   log, whose 20101 and 20999 entries date each outage.
3. At those times, the status log's runs, and 1950 to 1958 and 1004 in
   the Modbus watch. Replaying a freeze, every float of the watch and
   web 4768 unchanged for 120 s, found both outages of 2026-12-10, two
   minutes after each began, and none outside them.
4. Stop the captures, `kill -TERM` on each, and write the measurement.
