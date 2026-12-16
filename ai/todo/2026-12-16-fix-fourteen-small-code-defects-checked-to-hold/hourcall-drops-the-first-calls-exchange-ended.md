# `hourCall` drops the first call's `exchangeEnded`

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (W6). Checked in the
code on 2026-12-16: it holds.

`hourCall` (`lib/idm-modbus/IDM/Navigator/Web/Link.hs`) keeps the first
call's `replyBefore` but drops its `exchangeEnded`, so a loss right after
the status answer reaches no event, and a webwatch does not record it.
