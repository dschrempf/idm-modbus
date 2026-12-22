# The locks at 4110 to 4114

What the locks 4110 `Sperre`, 4113 and 4114 `Sperre Booster 1` and `2` do,
all `RW` and 0 at rest on 20.24-2608. It needs writes of its own, each
volatile as far as 4108 shows. No consumer waits on it: the PV control does
not need the locks. 4108 outside a PV run, once the other half of this
note, is a todo since 2026-12-21, now in
`which-limit-at-4108-ends-a-run-and-what-4108-does-outside-a-pv-run`.

## Why the locks matter (2026-12-16)

idm-manager's notes call blocking "the hard direction": over Modbus it
knows no "not now" but an EEPROM mode change, a lie at 1690, or an
SG-Ready relay. If 4110 `Sperre` holds off a run and costs no EEPROM
cycle, it is that lever, without hardware. The table reads its
persistence `unknown`, so the first write settles that too. This is the
question of the note a consumer is most likely to ask; it would join the
writes beyond PV of `what-glt-requests-1710-1712-1713-do-unsettled` once
one does.

The history is in the closed `power-limit-4108-semantics-unknown`, the
dropped mail to iDM support in
`ask-idm-support-for-812170-covering-20-24-2608`.

## How we might solve it

Each lock written 1 at rest and during a run, with the request reason
watched, and 0 after.
