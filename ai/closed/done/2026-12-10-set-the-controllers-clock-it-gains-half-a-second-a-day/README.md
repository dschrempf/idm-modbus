# Set the controller's clock: it gains half a second a day

A todo since 2026-12-10, found while the probe of
`whether-an-entry-at-fachmann-restarts-the-sixty-minutes` ran: its first
entry put the controller 45 s ahead of the host.

## What is known

The controller's clock runs its own course (`doc/web-backend.md`, "The
user level"). Every webapi walk reads 4537 `N2_SETDATETIME`, whose value is
the controller's clock, beside the host's NTP-synchronized `captured`; the
offset, to within a second:

| Walk             | Ahead |
| ---------------- | ----- |
| 2026-09-20 21:38 | 78 s  |
| 2026-10-01 11:59 | 82 s  |
| 2026-11-05 16:21 | 27 s  |
| 2026-11-11 22:43 | 31 s  |
| 2026-11-26 20:37 | 38 s  |
| 2026-12-03 22:09 | 41 s  |
| 2026-12-08 19:55 | 45 s  |

It gains 0.4 s a day on 20.24-1574 and 0.55 s a day on 20.24-2608, about
3 min a year. Something set it back about 55 s between 2026-10-01 and
2026-11-05 16:21; the only event between is the update to 20.24-2608 and its
restart at 16:09. The restarts of 2026-11-06, 11-07, 11-28 and 12-05 kept
the offset, and `N2_LOG_HISTORY` logs no change of the clock. The myiDM
connection, `N2_MYIDM` "Ein", does not keep it either.

**No automatic setting.** No walk, at Kunde or at Fachmann, shows a time
server, NTP or time zone: `N2_GENERAL_SETTINGS` (4488) holds
`N2_SETDATETIME`, and `N2_NETWORK_SETTINGS` (4614) only `N2_DHCP`,
`N2_MYIDM`, the local code and `N2_PING`. The web interface's translations
(`captures/navigator-10-webui-20.24-2608-2026-11-05-1641/`) have no label for
one; they do have `N2_DAYLIGHT_SAVING_TIME_ENABLE`, which no walk showed.
4488 skips `idx` 4, right after `N2_SETDATETIME` (3), at both levels:
perhaps a setting of a higher level, unknown which.

**A manual setting.** 4537 is an `iparam` of type `setdt`, listed at Kunde,
whose description is "Hier können das aktuelle Datum und die aktuelle Uhrzeit
eingestellt werden". Two community projects write it:

- idm-heatpump-api's `set_datetime` sends `setting`/`save` with
  `{"settingId": "4537", "value": ISO-8601}` to a Navigator 10,
  "capture-confirmed"; its test sends `2026-09-29T12:30:00+00:00`, its docstring
  speaks of a `.000Z` suffix "the interface submits".
- hacs-idm-hpweb, on the Navigator 2.0's HTTP interface, checks once a day at
  a configured hour, corrects where the offset exceeds a threshold, leaves
  an offset over 35 min alone, and sends the host's time plus 2 s, which
  "empirical tests showed" most accurate.

## Measured

On 2026-12-10, 12:54 to 13:56, by `probe.py` here
(`doc/verification/2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone.md`):

1. The `save` takes the local time with a literal `Z`, as the web
   interface's date picker sends it; the `Z` does not mean UTC.
2. It keeps the seconds, and lands 0.23 to 0.37 s behind the host whatever
   the lead (0 to 0.6 s): no latency to add, and no better than a quarter
   of a second.
3. Kunde suffices; it answers `settingSave` "value has been saved
   successfully!".
4. No notice, no line in `N2_LOG_HISTORY`, no mark in a graph; a graph's
   five-minute record runs on the clock.
5. It does not move the end of a standing Fachmann level: that is counted
   on the controller's own count, 60 to 61 minutes from the entry.

Left open, in the measurement: why the status `timestamp` disagreed by up to
1.6 s across reads before the first write and not after any.

## Decided

Settled with the user on 2026-12-10, after the measurement, which changed
none of the proposal; to be built in a session of its own. Writing the
clock is interface, so the library does it; when to write it is a
consumer's choice:

- A web write beside those of `IDM.Navigator.Web.Level`, sent only
  where the session runs the table's software, as theirs are: `Query` keeps
  no constructor for it, and `CLAUDE.md`'s "`save` and `execute` stay out
  of them, but for the writes of `IDM.Navigator.Web.Level`" names it.
- `idm-web HOST --set-clock`: reads the offset, and writes the host's time
  only where it exceeds a threshold (5 s?) and is below a bound (35 min, as
  hacs-idm-hpweb), so that a host without NTP does not set it wrong.
- Not within 10.5 s of the turn of the hour, as `statusForCode` keeps the
  Fachmann code: the code is spelled from the controller's clock.
- The consumer sets it: idm-manager when its web session opens and once a
  day at a quiet hour, built in when idm-manager is worked on. No timer on
  the host in the meantime: the clock stays as set on 2026-12-10 until
  then.
- Each change a user or consumer sees goes into `Changelog.md` and the
  README, as `CLAUDE.md` asks; `CLAUDE.md`'s sentence on `save` names the
  new write, and `doc/web-backend.md`'s "Nothing in the package sends that
  `save`" changes with it.

## Why it matters

Little for the controller: its timetables shift by under a minute a
season. More for the evidence: every document that lines up a graph or the
log with a watch corrects by an offset read from the walk of that day
(`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`),
and a clock that the host keeps within a second would make that correction
unnecessary for captures after it.

## Files

- `probe.py`: the one-off probe of 2026-12-10, which writes 4537 and reads
  the Fachmann level until it falls back; it imports the level probe of
  `whether-an-entry-at-fachmann-restarts-the-sixty-minutes` by path.

## Outcome

Built on 2026-12-10 (`feat(web): set the controller's clock, and idm-web
--set-clock`), as decided, with three choices settled with the user first:

- `IDM.Navigator.Web.Clock`: `setClock Judged` writes only where one
  status read bounds the offset surely past `clockThreshold`, 5 s, and
  within `clockBound`, 35 min; `Forced` writes whatever the offset. It
  declines at a level neither Kunde nor Fachmann. The value is the host's
  next whole second, sent at that second, with no lead.
- The hour: it waits, as an entry does (`setClockOnce`, `HourTurnsIn`,
  `setClockAfterTheHour`), where either clock is within the entry's
  margin, 10.5 s, of the hour, and also where the two clocks stand in
  different hours, since a write then moves the controller's hour under a
  code another program may have spelled; it waits until the clock behind
  turns the hour. Past the bound, where only a forced write goes, it keeps
  the margin alone.
- The web link sends it, `WL.setClock`, with the wait outside the lock;
  `LevelWrites` became `Writes`, `EntryStep` `HourStep` (`EntryDone`
  `StepDone`), and the hour's logic moved to the hidden
  `IDM.Navigator.Web.Hour`.
- `idm-web HOST --set-clock [--force]` prints the offset before and after
  and fails where the clock is still off after the write.

On the machine at 14:26, `idm-web hotbear --set-clock` read −1.18 to
−0.17 s and sent nothing. At 14:31, with the user's leave, `--force`
wrote `2026-12-10T14:31:02.000Z` at that second; the controller answered
`settingSave` "value has been saved successfully!", and the offset read
after was −0.52 to +0.49 s. A judged run then read −0.55 to +0.46 s and
sent nothing; the level stayed Kunde, with no notice.

idm-manager calls `WL.setClock Judged` when its web session opens and once
a day at a quiet hour; that is its work, not a todo here.
