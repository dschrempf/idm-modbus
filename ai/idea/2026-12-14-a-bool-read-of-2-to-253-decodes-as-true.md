# A `BOOL` read of 2 to 253 decodes as true

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M9), not checked in
the code; check it before building a fix.

`decode` (`lib/core/IDM/Navigator/Register.hs`) reads any `BOOL` other than
0 and the sentinels as `Flag True`, so a value the manual does not define
passes for a flag that is on. Decode it as something a caller cannot take
for one, as the module does for every other distinction.
