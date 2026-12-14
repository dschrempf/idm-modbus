# A closed link stays usable

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M8), not checked in
the code; check it before building a fix.

`closeLink` (`lib/internal/IDM/Navigator/Link/Core.hs`) leaves the link
usable, so a thread that outlives `withLinkOn` opens sessions that nothing
closes. A closed state could answer `NoSession` instead.
