# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. Two tracks run beside each other, since each waits on
something different: the PV runs on the machine and the weather, the
outage questions on an outage or an answer.
Where two compete, the PV control comes first.

## 1. PV control, on the machine

`pv-control-of-74-and-88`: the PV hot water charge, run once on
2026-12-14 and ended after 14 minutes for a reason not yet known; a
second run is to tell it, its steps ready in the note since 2026-12-15. The meter-fed 74 without the clamp ran on
2026-12-13. The overnight test of a 74 no one renews is done, which
idm-manager's first version waited for: the controller acts on it.

`idm-drive-takes-a-new-value-without-ending-the-run` beside it, built on
2026-12-13: its first use in a run is left. The hot water run of
2026-12-14 ran with `--control` and sent no change, so it is still left. The steering now refuses a change whose phases would all end on
arrival, and a phase's 88 and 74 go again until a write of each went out.

Since 2026-12-14 every Modbus round reads 1950 to 1958 and a drive steps
nothing after a round read during a 20101; the hot water run of that
evening was the first under it, met no outage and read the alarm codes
in every round. `tools/runtable.py` would show an `unstepped` round as
one that wrote nothing
(`runtable-shows-no-outage-mark-and-no-unstepped-round`).

## 2. A write during a 20101

`whether-a-write-during-a-20101-reaches-the-central-unit`: a write of
4108 in an outage. It waits for an outage; a round's mark, built on
2026-12-14, now tells one while it stands, about 20 s after its start.

## 3. Writes beyond PV

`what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all volatile,
which idm-manager wants after 74; the overnight test of 74, which asked
the same of a consumer that dies, is done. The targets pipeline is built,
so target 1710 can be added without the manual.

## 4. At the machine, by hand

`find-what-drops-the-link-between-display-and-central-unit`: the question
to iDM first, asked on 2026-12-10 and waiting for an answer; then the
computer's network cable out for a day, and the cable and the building's
network after, each a week of the display's log. The heat pump's operation
is ruled out since 2026-12-14. It runs beside the rest, and a PV run that
meets an outage is void either way.

## 5. Faster, narrower reads of the web

`read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`:
its first step, the notices' history in `idm-web`, serves track 4, whose
outage count is a 12-minute walk at installer level for one request. It
goes before the next weekly walk where nothing on the machine competes.
