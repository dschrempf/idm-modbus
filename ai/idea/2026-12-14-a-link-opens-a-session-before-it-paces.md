# A link opens a session before it paces

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M5), not checked in
the code; check it before building a fix.

`lib/internal/IDM/Navigator/Link/Core.hs` opens a session before it paces,
so the connection and the read of 522 go out right after the answer that
ended the last session, against the promise that a link "paces requests
by the time of the last answer". Pace before opening too.
