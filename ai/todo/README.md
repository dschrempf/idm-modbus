# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. All four wait on the machine, each on something different, so
they run beside each other rather than one after the other.

1. `which-limit-at-4108-ends-a-run-and-what-4108-does-outside-a-pv-run`:
   first, since its first question, a write of 0.9 with a cool store, takes
   one short run, and its answer says which levels the runs of 2 may hold
   as the store warms. Its second question needs a run the controller
   requests itself, in the heating's hours.
2. `the-cop-against-the-draw-in-pv-runs-at-stepped-levels`: runs 2 and 3,
   in the evening, with the store well below `PV006`; then all three on days
   of other air, so it needs the heating season. `tools/cop.py` needs a
   window that skips the minutes after a step before they are read
   together.
3. `what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all
   volatile, which idm-manager wants after 74. Nothing holds them up; they
   and the runs of 2 want the machine at different hours.
4. `whether-a-write-during-a-20101-reaches-the-central-unit`: waits for an
   outage, so it comes whenever one does.
