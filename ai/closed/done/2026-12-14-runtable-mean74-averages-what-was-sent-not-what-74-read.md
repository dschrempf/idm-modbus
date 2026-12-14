# `runtable.py`'s `mean74` averages what was sent, not what 74 read

A todo since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T3), not checked in
the code; check it before building a fix.

- A `did-not-stick` is averaged at the value sent, though its detail gives
  what the register held.
- A `failed`, which "may have taken effect", is left out.
- A restart that resets 74 is invisible.
- In `tools/fixtures/`, 74 reads -0.50 and then 0.10 from 12:00:31 to
  12:01:01, while `mean74` stays at -0.03, and `test_table` of
  `tools/test_runtable.py` asserts exactly that.

Average what 74 read where the run reads it, or say which it is.

## Outcome, 2026-12-14

Done in 20e284d, "fix(tools): average what 74 held in runtable's mean,
not what was sent". All four claims held. `mean74` is now of what 74
held: every read of 74 that answered, and between reads each write at
the time it went out, a `did-not-stick` at the value its detail read
back. A `failed` write that went out leaves the value unknown until the
next read or write, and a window that holds that stretch shows `-`; a
`failed` one that was not sent and a `refused` one are left out. Where
the run does not read 74, the mean is of the writes alone, as the
docstring says. On `tools/fixtures/` with `--mean 10` the column reads
-, 1.95, 0.14, -0.49, -0.50, -, -; the commit message works each out.

Not done: `read_writes` of a `drivepv.py` log still matches a write that
did not stick at the value sent, since its regex takes any `wrote`; no
log in `captures/` has one, and the reads of the watch correct it
within a round.
