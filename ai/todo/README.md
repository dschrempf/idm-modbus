# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. The PV control comes first, then the rest.

## 1. PV control

0. `review-for-idm-manager-design-and-defects`: its defects are fixed and
   D1, the link, is built; `loose-ends-of-the-review-fixes` says what is
   left: a decision on the session leaving the link, and the first PV run
   tries the fixes. Its design part goes with the first and the third
   below, which it answers.
1. `idm-drive-takes-a-new-value-without-ending-the-run`: the run of
   2026-11-11 was steered by hand through a drive per step, ended with
   SIGKILL; the next runs on 74 want the same, so it comes first.
2. `pv-control-of-74-and-88`, in its README's order, the clamp around the
   target first; it can run before the first is done, through a drive per
   step as on 2026-11-11.
3. `idm-drive-reads-the-web-watch-too`: no run waits for it; settle it
   together with the first, which aims at one process and one capture per
   run too.

## 2. The rest

1. `what-1756-waermemenge-abtauung-counts`: reading only, and it needs
   defrosts, which the cold weeks bring now.
2. `whether-the-controller-sees-a-fault-of-the-intermediate-circuits-pump`:
   reading only, at any season; a watch of 1682 can ride along with the
   one for 1756.
3. `what-ends-the-lock-of-the-quick-setback`: reading only, and it needs
   the change to Eco, any evening.
4. `what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all
   volatile.
5. `eeprom-guard-needs-exact-round-trip`: waits for the first EEPROM
   target.
6. `controller-behavior-when-glt-values-stop-unknown`: a register each time
   one is listed as a target.
