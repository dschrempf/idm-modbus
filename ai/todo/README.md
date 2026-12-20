# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. The PV control's todos closed on 2026-12-15, with the second
PV hot water run and the first use of `idm-drive`'s steering; what is left
of them is ideas, which idm-manager's first version waits on none of. The
leak check closed on 2026-12-17. Three tracks run beside each other, since
each waits on something different: the write during an outage on an outage,
the writes beyond PV on the machine, and the coefficient of performance on
the machine and the weather; 4108 and the clamp share the coefficient's
evenings and go before its runs 2 and 3. The walk and `runtable.py` in
Haskell, which went first, closed on 2026-12-16, as did the data types
of the review of that day and the faster, narrower reads of the web.
The design review of 2026-12-17, a third track of the code's own, closed
on 2026-12-20 with its sixteen todos, and the four todos from the review
of it closed the same day.

## 1. A write during a 20101

`whether-a-write-during-a-20101-reaches-the-central-unit`: a write of
4108 in an outage. It waits for an outage; a round's mark, built on
2026-12-14, now tells one while it stands, about 20 s after its start.

## 2. Writes beyond PV

`what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all volatile,
which idm-manager wants after 74; the overnight test of 74, which asked
the same of a consumer that dies, is done. The targets pipeline is built,
so target 1710 can be added without the manual; the two fixes of
section 5 it waited on, the `BOOL` decode and a target's datatype pinned,
are in since 2026-12-16.

## 3. The coefficient of performance against the draw

`the-cop-against-the-draw-in-pv-runs-at-stepped-clamped-surplus`: PV runs
with the draw stepped by a clamped 74, on days of different air, and a
passive watch. Its runs want the heating season and a store well below `PV006`, so they go
in the evenings between the write runs of section 2; run 0 writes
nothing and can run at any time. `tools/cop.py` needs a window that
skips the minutes after a step before the step runs are read.

## 4. 4108 on 2614, set once, and the clamp

`test-4108-on-2614-set-it-once-per-schedule-and-clamp-74-at-0-1-to-0-4`:
a pre-run of 4108 on 20.24-2614, whether it can set the draw, and a
second only if the first one's sudden drop ends it; then the schedule
format with 4108 set once and checked against the phases, unless the
pre-run shows that 4108 sets the draw; and the clamp at +0.1 to +0.4
with `IV017` at 1.0. It interleaves with section 3. Its pre-run wants
the same evenings and goes first, since it writes 4108 per phase, which
the format change removes, and its outcome decides that change. The format change lands between the cop runs,
after run 1, together with the new schedules of the cop todo. Its runs 2
and 3 then use the new clamp, with `IV017` at 1.0 from after run 1 on.
