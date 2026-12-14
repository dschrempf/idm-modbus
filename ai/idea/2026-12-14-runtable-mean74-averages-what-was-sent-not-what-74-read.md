# `runtable.py`'s `mean74` averages what was sent, not what 74 read

An idea since 2026-12-14, left from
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
