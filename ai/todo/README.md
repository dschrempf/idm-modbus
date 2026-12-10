# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. Three tracks run beside each other, since each waits on
something different: the PV runs on the machine and the weather, the
clock on a session to build it, the reading questions on the
season or an evening.
Where two compete, the PV control comes first.

## 1. PV control, on the machine

`pv-control-of-74-and-88`, in its README's order: the overnight test of a
74 no one renews where a night allows, since idm-manager's first version
waits for it; the clamp around the target on a sunny day. Whichever run
comes first also tries the review's fixes and the link, which no run has
yet.

## 2. The controller's clock

`set-the-controllers-clock-it-gains-half-a-second-a-day`: measured on
2026-12-10, ahead of the PV runs since the two did not compete; a web write
at Kunde sets it within half a second and leaves a Fachmann level alone.
Its library work is decided, the write and `idm-web --set-clock`, and
waits for a session to build it; idm-manager calls it once it is worked on,
with no timer on the host meanwhile.
The library work idm-manager waits for is done, the hold's renewal by an
entry at Fachmann included; its first run on the machine rides along with
the PV runs (`next-run-tries-the-review-fixes-and-the-link.md` of
`pv-control-of-74-and-88`).

## 3. Questions about the controller, reading only

1. `what-1756-waermemenge-abtauung-counts`: it needs defrosts, which the
   cold weeks bring now.
2. `whether-the-controller-sees-a-fault-of-the-intermediate-circuits-pump`:
   any season; a watch of 1682 can ride along with the one for 1756.
3. `what-ends-the-lock-of-the-quick-setback`: it needs the change to Eco,
   any evening.
4. `whether-4124-reads-minus-one-in-a-restart-as-4122-does`: the captures
   only, any time.

## 4. Writes beyond PV

`what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all volatile,
which idm-manager wants after 74; after the overnight test of 74, which
asks the same of a consumer that dies. The targets pipeline is built,
so target 1710 can be added without the manual.
