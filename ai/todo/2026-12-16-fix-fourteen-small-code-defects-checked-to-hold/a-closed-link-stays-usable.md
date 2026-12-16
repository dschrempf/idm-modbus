# A closed link stays usable

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M8). Checked in the
code on 2026-12-16: it holds.

`closeLink` (`lib/internal/IDM/Navigator/Link/Core.hs`) leaves the link
usable, so a thread that outlives `withLinkOn` opens sessions that nothing
closes. A closed state could answer `NoSession` instead.
