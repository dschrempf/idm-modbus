# Two walks disagree on the graph history of 2026-11-26

Found on 2026-12-05 while weighing the leads of
`loose-ends-of-the-review-fixes`; reading only, no machine.

The eight-day graphs (`fromSecs` 691200, `stepSecs` 15) of three walks
overlap on 2026-11-26:

- `captures/navigator-10-webapi-20.24-2608-2026-11-26-2036.json` and
  `captures/navigator-10-webapi-20.24-2608-2026-11-27-0614.json` agree point
  for point from 05:00 to 20:30: M1 (53) 24 points, `N2_HOTWATER` (10003)
  4, the charge at 12:59:59 to 13:12:01 and from 13:18:01 to 14:10:25.
- `captures/navigator-10-webapi-20.24-2608-2026-12-03-2208.json` has 44
  points of M1 and 47 of 10003 in the same span. Its points come 20 to 45 s
  later (the heating start of 05:15:00 at 05:15:36, M1's of 05:15:54 at
  05:16:24, the charge at 13:00:42), and between them are extra points that
  repeat the state, about every five minutes. Through 2026-11-27 its heating
  starts from rest show M1 31 s after the mode, against 51 to 54 s in the
  other walks and in its own from 2026-11-30 on.

`doc/web-backend.md` documents that a restart lays the history out anew,
and the thinning of a temperature channel; neither covers a state channel's
points moving and multiplying between two reads of the same day.

## To do

- Say which walk holds what happened: compare each with the watch captures
  of 2026-11-26 and 2026-11-28, which read the registers live.
- Check whether the controller restarted between 2026-11-27 06:14 and
  2026-12-03 22:08 (`N2_LOG_HISTORY`, `doc/software-versions.md`).
- Recheck the measurements that cite the walk of 2026-12-03, among them
  `2026-11-28-at-its-minimum-of-10-c-a-circuits-eco-gives-no-set-flow`,
  for any figure that rests on a state channel's time to the second.
- Write what holds as a measurement, and into `doc/web-backend.md`.
- Tell the ideas that rest on that walk what holds:
  `does-a-hot-water-charge-from-rest-start-the-compressor-late` and
  `whether-eco-cuts-off-below-a-room-target-of-10-1-c`.

## Outcome

Done 2026-12-05, from the captures alone:
`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`.
The walks of 2026-11-26 and 2026-11-27 hold what happened; the overnight
watch of 2026-11-26 puts every edge of the second within its minute, and
four of the walk of 2026-12-03 after it. The heat pump was switched off
on 2026-11-28 from 21:27 to 21:33 for the mixer's wiring, and the walk of
2026-12-03 holds the history before that as a restart lays it out: points
16 to 43 s late, M1 a stop ten minutes into every defrost, graph 1's
binary channels on shared timestamps, the half hour before the switch-off
lost. Its history after 21:33 holds. The same shared timestamps show at
the restarts of 2026-11-06 and 2026-11-07. `doc/web-backend.md` says so,
and states the thinning of a temperature by age, which was wrong there.
The two measurements of 2026-11-28 that cite the walk keep their figures:
their pre-restart uses are to the minute, the rest after 21:33; they now
cite the new measurement. Both ideas read 2026-11-29, after the restart,
and were told so.
