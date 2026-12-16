# Correct `IDM.Navigator.Write`'s Haddock: no register known once writes stop

`lib/idm-modbus/IDM/Navigator/Write.hs`, its module header, says "What the
controller does once repeated writes stop is not known for any register."
That no longer holds for 74: a value no one renews stands, and the
controller acts on it, starting a charge an hour after each stop at the
store's maximum
(`doc/verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md`).
`Readme.md`, the `note` of 74 in `data/navigator-10-targets.tsv` and
`doc/pv-control.md` say so; found on 2026-12-16 while reworking the Readme.

Rewrite the sentence to say it is known for 74, citing the measurement or
`doc/pv-control.md`, and open for 88 and 4108 (4108 is lost on a restart,
which is not the same question). Better: let the header point to the
targets' Haddock and `doc/pv-control.md` rather than state per register
what they hold, so that it cannot go stale again. `docs:` commit; no
Changelog entry, since no behavior changes.

## Outcome

Done on 2026-12-16, the better way: the header says what the controller
does once writes stop differs by register, and points to the constructors
of `Target` and `doc/pv-control.md`; it states nothing per register.
