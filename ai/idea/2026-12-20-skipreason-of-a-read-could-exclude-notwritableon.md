# A read's `SkipReason` could exclude `NotWritableOn`

An idea since 2026-12-20, split from the closed idea
`web-query-failure-could-exclude-notauthorized`, which the review of data
types of 2026-12-16 (O2, in
`settle-and-build-the-data-types-for-requests-retries-commands-and-outcomes`)
added it to.

`Link.Core.SkipReason` has `NotWritableOn` for every request, but only a
write meets it, so `Capture.Tenacity.skipped` matches it as
`Fatal ReadRefused`, "the link refused a read", and `Rounds` as any
`Left`. The core marks a write by a request that is `Nothing` on the
session (`s -> Maybe (m a)`). `SkipReason` indexed by the request's kind, a read's
holding `NoSession` only, and a request that names its gate rather than a
`Maybe`, would rule it out.
