# What a power cycle does to 74 and the controller is unknown

An idea since 2026-11-09, moved out of `pv-control-of-74-and-88`: none of
its runs needs a power cycle. Rewritten on 2026-12-16 to what is left.

## Answered for a restart from the display

`System Neustart` on 2026-11-07, with both watches running and a walk at
installer level on each side (`doc/verification/2026-11-07-restart.md`):
74, 88 and 4108 come back 0.0, 0.0 and -1.0, so a consumer writes 74
again; Modbus TCP stays on, Modbus answers 10 s after the connection
closed and the web 11 s, with sentinels for 20 to 30 s more; each watch
opened a new session and read the software again; the settings stood,
the PV menu included; the level fell to customer. The restart of
2026-11-06, unwatched, also brought 74 back as 0.0
(`doc/verification/2026-11-07-pv-target.md`, "Before").

## Open

- **A power cycle at the mains switch**, which may differ in all of the
  above. What matters most to a consumer: whether Modbus TCP is still
  switched on after it. One that finds it off is blind, and so is its
  recording, until someone switches it on at the service level.
- **The restart an update makes**, unannounced, as on 2026-11-05; its log
  has no `T20ERR_USER_SHUTDOWN`. Whether a request such as 1712 survives
  it is a question of `what-glt-requests-1710-1712-1713-do-unsettled`.
- **The energy counters 1746 to 1762 across a restart**: the heat
  quantities of 2026-11-06 grew by 1.96, 0.38 and 0.33 across the restart
  of 2026-11-07 with the compressor off, and the graphs' history was laid
  out anew.

The controller's own reboot control stays out of the tools (`CLAUDE.md`);
a power cycle is the one restart that can be made on purpose besides
`System Neustart`.

## How we might solve it

Once, by hand at the machine's mains switch, with the compressor off:

1. Before: a webapi capture with `idm-web HOST --walk --installer`, and
   `idm-dump --watch` and `idm-web --watch` running.
2. Write 1.0 to 74, distinct from the 0 a restart gives, and switch the
   machine off for a few minutes, then on.
3. Keep both watches running until the controller answers and has
   settled; whether Modbus answers at all is the first finding.
4. After: a webapi capture again, and the difference to step 1, the
   counters 1746 to 1762 among it.
5. Record it in a dated `doc/verification/`, the software read on each
   side in `doc/software-versions.md`, and what a consumer must do after
   a restart in `doc/modbus.md`.
