# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. Two tracks run beside each other, since each waits on
something different: the PV runs on the machine and the weather, the
reading questions on the season or an evening.
Where two compete, the PV control comes first.

## 1. PV control, on the machine

`pv-control-of-74-and-88`, in its README's order: the loop without the
clamp, `IV017` at 1.0, since with the clamp it settles and `IV018` is
known now to be a reset time. The overnight test of a 74 no one renews is
done, which idm-manager's first version waited for: the controller acts
on it. The review's fixes and the link have been tried with `idm-drive`
on the machine.

`idm-drive-takes-a-new-value-without-ending-the-run` beside it, built
between runs: no run waits on it, but a run held at a chosen power after
its question does, as on 2026-12-12.

## 2. Questions about the controller, reading only

1. `flag-a-round-read-during-a-20101`, its design first: 1952 read
   20101 through the outage of 2026-12-12 18:30, and idm-manager must
   tell an outage before it trusts a round.
2. `whether-a-write-during-a-20101-reaches-the-central-unit`: a write of
   4108 in an outage, once one can be told while it stands; it waits for
   an outage, and the flag may serve it.
3. `whether-4124-reads-minus-one-in-a-restart-as-4122-does`: the captures
   could not settle it; it waits for a restart in a watch.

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
