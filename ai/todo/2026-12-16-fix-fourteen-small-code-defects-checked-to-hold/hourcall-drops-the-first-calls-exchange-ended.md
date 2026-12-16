# `hourCall` drops the first call's `exchangeEnded`

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (W6), not checked in
the code; check it before building a fix.

`hourCall` (`lib/idm-modbus/IDM/Navigator/Web/Link.hs`) keeps the first
call's `replyBefore` but drops its `exchangeEnded`, so a loss right after
the status answer reaches no event, and a webwatch does not record it.
