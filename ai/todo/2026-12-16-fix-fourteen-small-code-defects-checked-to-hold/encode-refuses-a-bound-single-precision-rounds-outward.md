# `encode` refuses a bound that single precision rounds outward

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M3). Checked in the
code on 2026-12-16: it holds.

`encode` (`lib/core/IDM/Navigator/Register.hs`) compares `float2Double
(double2Float x)` with bounds held as `Double`. A bound of 0.7 is refused,
since `double2Float 0.7` is below 0.7. No writable `FLOAT` range in the
table is affected today, and `test/Register.hs` tries only
`rangeMaximum`. Compare with the bounds rounded to single precision too,
and check both ends.

The review's agent confirmed it in `ghc -e`.
