# A `BOOL` read of 2 to 253 decodes as true

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M9). Checked in the
code on 2026-12-16: it holds.

`decode` (`lib/core/IDM/Navigator/Register.hs`) reads any `BOOL` other than
0 and the sentinels as `Flag True`, so a value the manual does not define
passes for a flag that is on. Decode it as something a caller cannot take
for one, as the module does for every other distinction.
