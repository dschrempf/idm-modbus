# A link opens a session before it paces

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M5). Checked in the
code on 2026-12-16: it holds.

`lib/internal/IDM/Navigator/Link/Core.hs` opens a session before it paces,
so the connection and the read of 522 go out right after the answer that
ended the last session, against the promise that a link "paces requests
by the time of the last answer". Pace before opening too.
