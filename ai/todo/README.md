# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. The PV control's todos closed on 2026-12-15, with the second
PV hot water run and the first use of `idm-drive`'s steering; what is left
of them is ideas, which idm-manager's first version waits on none of. The
leak check closed on 2026-12-17. Two tracks run beside each other, since
each waits on something different: the write during an outage on an outage,
the writes beyond PV on the machine. The walk and `runtable.py` in
Haskell, which went first, closed on 2026-12-16, as did the data types
of the review of that day and the faster, narrower reads of the web.
The design review of 2026-12-17, a third track of the code's own, closed
on 2026-12-20 with its sixteen todos.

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

## 3. After the design review

Four todos from the review of the closed design review of 2026-12-17, the
code's own track, waiting on nothing outside. In this order: the latent
defect first, then the pause the controller may need, then the two that
only tighten the interface and the tests.

1. `the-webwatch-capture-marks-the-reply-so-runtable-stops-restating-the-rule`:
   a capture format change; idm-runtable misreads a line whose reply is
   not its only message.
2. `a-modbus-connection-pauses-after-an-exception-too`.
3. `the-web-session-s-reads-leave-the-public-library`.
4. `the-web-link-s-hour-wait-sleeps-through-its-clocks`.
