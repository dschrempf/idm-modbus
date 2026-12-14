# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. Two tracks run beside each other, since each waits on
something different: the PV runs on the machine and the weather, the
reading questions on the season or an evening.
Where two compete, the PV control comes first.

## 1. PV control, on the machine

`pv-control-of-74-and-88`: the PV hot water charge, the one run left,
once the tank is below `PV005`. The meter-fed 74 without the clamp ran on
2026-12-13. The overnight test of a 74 no one renews is done, which
idm-manager's first version waited for: the controller acts on it.

`idm-drive-takes-a-new-value-without-ending-the-run` beside it, built on
2026-12-13: its first use in a run is left, with `--control` on the next
PV run. The steering now refuses a change whose phases would all end on
arrival, and a phase's 88 and 74 go again until a write of each went out.

## 1a. The tools, without the machine

Left from the review of 2026-12-13, an evening's work beside both tracks:

1. `runtable-shows-stale-web-values-after-a-failed-request` and
   `runtable-mean74-averages-what-was-sent-not-what-74-read`, before the
   next PV run is read: both make a run's table look other than it went.
2. `capture-dump-records-the-software-from-the-web-channel-only` and
   `webprobe-loses-the-walk-on-sigterm`: what a capture records, cheap.

## 2. Questions about the controller, reading only

1. `flag-a-round-read-during-a-20101`, its design first: 1952 read
   20101 through the outage of 2026-12-12 18:30, and idm-manager must
   tell an outage before it trusts a round.
2. `whether-a-write-during-a-20101-reaches-the-central-unit`: a write of
   4108 in an outage, once one can be told while it stands; it waits for
   an outage, and the flag may serve it.

## 3. Writes beyond PV

`what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all volatile,
which idm-manager wants after 74; the overnight test of 74, which asked
the same of a consumer that dies, is done. The targets pipeline is built,
so target 1710 can be added without the manual.

## 4. At the machine, by hand

`find-what-drops-the-link-between-display-and-central-unit`: the question
to iDM first, asked on 2026-12-10 and waiting for an answer; the cable
and the building's network after, each a week of the display's log. It
runs beside the rest, and a PV run that meets an outage is void either
way.
