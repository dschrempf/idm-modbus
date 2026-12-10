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

## What to measure

On the machine, after the probe, at Kunde, with nothing else changing the
level:

1. What 4537's `save` takes: the local time with `Z`, as the status
   `timestamp` is local time as if UTC, or UTC. Read back 4537 and the
   status `timestamp` after it.
2. Whether it keeps the seconds, and what latency to add so that it lands
   within a second.
3. Whether it needs Fachmann, and what the answer to the `save` is.
4. Whether `N2_LOG_HISTORY` or the notices record it, and whether a graph's
   history shows the step.
5. Whether it moves the end of a Fachmann level that stands, which is
   counted on the controller's clock or on its own: a hold renews 55
   minutes from its entry on the host's clock.

The result goes into `doc/verification/`, and `doc/web-backend.md` replaces
its sentence on the clock.

## What to decide

Writing the clock is interface, so the library can do it; when to write it
is a consumer's choice. Proposed, to settle with the user before building:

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
  day at a quiet hour; until it runs, a daily timer on the host that will
  run it.

## Why it matters

Little for the controller: its timetables shift by under a minute a
season. More for the evidence: every document that lines up a graph or the
log with a watch corrects by an offset read from the walk of that day
(`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`),
and a clock that the host keeps within a second would make that correction
unnecessary for captures after it.
