# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. The PV control's todos closed on 2026-12-15, with the second
PV hot water run and the first use of `idm-drive`'s steering; what is left
of them is ideas, which idm-manager's first version waits on none of. The
leak check closed on 2026-12-17. Three tracks run beside each other, since
each waits on something different: the write during an outage on an outage,
the writes beyond PV on the machine, and the coefficient of performance on
the machine and the weather; the draw through 4108, its pre-runs done on
2026-12-21, is code now. The walk and `runtable.py` in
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

`the-cop-against-the-draw-in-pv-runs-at-stepped-levels`: PV runs
with the draw stepped through 4108 from 1.0 kW and through 74 below, on
days of different air, and a passive watch. Its runs want the heating season and a store well below `PV006`, so they go
in the evenings between the write runs of section 2; run 0 writes
nothing and can run at any time. `tools/cop.py` needs a window that
skips the minutes after a step before the step runs are read.

## 4. The draw through 4108

`set-the-draw-through-4108-above-1-0-kw-and-74-below-the-rule-and-guard-next`:
the pre-runs of 2026-12-21 showed that 4108 sets the draw from 1.0 to
2.75 kW on 2614 and holds a level for 15 minutes, and on that day the
user decided the draw's three ranges: 4108 from 1.0 kW, a constant 74 at
the floor, the clamped 74 between. With pre-run 1b done, the cop todo's
runs need nothing more from here, and step 2's code, the rule, the
format and the guard, goes next, on the days between them.
`a-drive-gives-way-to-a-running-compressor-a-74-or-a-4108-it-did-not-write`
holds step 2's guard, decided on 2026-12-22, and is built with it; both
need nothing from the machine.
