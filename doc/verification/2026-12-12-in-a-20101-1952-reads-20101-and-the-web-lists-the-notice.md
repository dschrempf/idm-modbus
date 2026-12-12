# In a 20101, 1952 reads 20101 and the web lists the notice

2026-12-12, on 20.24-2608 and display software `1.0-4103`, from the
captures of `detect-a-20101-outage-in-the-library` and a PV run beside
them. A 20101 stood from 18:30:22 to 18:34:55 by the display's log, the
first since 2026-12-11 06:38:44, 35.9 hours, and 9.3 hours into our three
captures. While it stood, the floats froze on both channels as on
2026-12-10
([2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s](2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md)),
but three things said so: 1952, "Alarm Code 2", read 20101; the web's
current notices listed 20101 `N2_ZENOTCONN`, and the controller's clock
in the web's status stood still; and the settings of the PV menu answered
that they were not accessible.

## What was read

- **The display's log**, the `history` of `notification` `overview`, in
  `captures/navigator-10-webapi-20.24-2608-2026-12-12-2022.json`, walked
  at installer level
  (`captures/navigator-10-level-20.24-2608-2026-12-12-2022.log`): 20101
  at 18:30:22 and 20999 with `info` 20101 at 18:34:55, and before them
  only the 20017 of the night, 01:22:24 to 06:58:09.
- **The Modbus watch**, 1950 to 1958, 1004, 1090 and eleven more every
  10 s (`captures/navigator-10-watch-20.24-2608-2026-12-12-0913.jsonl`).
- **The status log**, `idm-web --status` once a minute, a login of its
  own each time (`captures/navigator-10-status-20.24-2608-2026-12-12-0913.log`).
- **The web watch at customer level**, the system overview, 4768, 4782
  and 4789 every 30 s
  (`captures/navigator-10-webwatch-20.24-2608-2026-12-12-0913.jsonl`).
- **The PV run's two captures**, a second Modbus connection reading every
  10 s and a web watch at installer level of the overview, 4768, 5888,
  6245, 10263, 12763 and the gains 10403, 10410 and 10417 every 10 s
  (`captures/navigator-10-drive-20.24-2608-2026-12-12-1828.jsonl`,
  `captures/navigator-10-webwatch-20.24-2608-2026-12-12-1827.jsonl`;
  [2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would](2026-12-12-iv018-doubled-halves-the-integral-as-a-reset-time-would.md)).

Every request of the five answered without an error, Modbus with status
`ok`.

## What each channel did

| Channel                         | Before   | Said so from | To       | Afterwards |
| ------------------------------- | -------- | ------------ | -------- | ---------- |
| The display's log               |          | 18:30:22     | 18:34:55 |            |
| Modbus floats, both connections | 18:30:13 | 18:30:23     | 18:34:53 | 18:35:02   |
| Modbus 1952                     | 18:30:32 | 18:30:42     | 18:34:52 | 18:35:02   |
| Web status, notice 20101        | 18:30:00 | 18:31:00     | 18:34:00 | 18:35:00   |
| Web status, clock at 18:30:22   | 18:30:00 | 18:31:00     | 18:34:00 | 18:35:00   |
| Web, 10403 to 10417             | 18:30:25 | 18:30:35     | 18:34:45 | 18:34:54   |

"Before" is the last read that did not say so, "Afterwards" the first
after; each channel reads at its own times, so an edge lies between the
two.

- **1952 read `4e85`, 20101**, from the read 20 s after the log's start
  to the last read before the floats moved again. 1950 held 20005
  `N2_USERLEVELACTIVE`, of the installer level the PV run held; 1954 to
  1958 and 1004 read 0 throughout.
- **The status listed `notice 20101 N2_ZENOTCONN`** beside 20005 at each
  of its four runs inside the outage, and its `clock` read 18:30:22 at
  each, the log's start; at 18:35:00 it read 18:35:02 and the notice was
  gone.
- **The gains of the PV menu answered**
  `setting item [10403] is not accessible!`, a note of type `danger`
  with a redirect to the menu 10256, from 13 s after the start to 10 s
  before the end; the info pages
  4768, 5888, 6245, 10263 and 12763 answered as before, with their
  values frozen, at either level.
- **The floats** of both Modbus connections repeated raw for raw from
  the round at 18:30:23 to that at 18:34:53, and the web's pages their
  strings, as on 2026-12-10.

## What it shows

- **A consumer can tell a 20101 from Modbus**: 1952, one of the alarm
  codes, reads 20101 while one stands, within 20 s of its start, while
  every float the controller serves stands still. A read of 1950 to 1958
  each round names it without comparing rounds.
- **The web names it too**, in the current notices that
  `idm-web --status` reads, and by a clock that stops at the outage's
  start.
- **Our captures do not keep outages away.** This one came 9.3 hours
  into them, after 35.9 hours without one
  ([2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on](2026-12-12-no-20101-came-for-35-hours-29-of-them-with-the-computer-on.md)).
- **It lasted 273 s** by the log, as the outages on `1.0-4103` did.
- **The computer was on**, the one on whose on-time every 20101 since
  2026-11-16 fell
  ([2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on](2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on.md)),
  from its boot at 06:57 throughout, as its user reports; this one fell
  on it too.

## What it does not settle

- Whether 1952 says so in every outage, or whether the alarm code it
  lands in depends on which codes stand already: 1950 held 20005 here.
- Whether the gains' note comes for every setting the central unit
  holds, and why the info pages answer.
