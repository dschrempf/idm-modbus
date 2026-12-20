# A web query's failure could exclude `NotAuthorized`

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (N1).

N1 indexed the Modbus `Failure` by its direction, so a read's failure
holds no echo and `IDM.Navigator.Client.unreadOf` is total. The web side
has the same kind of impossible case: `unreadOf` in
`IDM.Navigator.Web.Session` matches `NotAuthorized`, which only opening a
session meets, and passes it through. No `error`, so nothing crashes; the
web `Failure` could be indexed or split the same way, so that a query's
failure has no `NotAuthorized`.

The review of data types of 2026-12-16 (O2, in
`settle-and-build-the-data-types-for-requests-retries-commands-and-outcomes`)
found the same kind of case in the link's core: `Link.Core.SkipReason` has
`NotWritableOn` for every request, but only a write meets it, so
`Walk.linkAsking` matches it as `Fatal "the link refused a read"` and
`Rounds` as any `Left`. The core marks a write by a request that is
`Nothing` on the session (`s -> Maybe (m a)`). `SkipReason` indexed by the
request's kind, a read's holding `NoSession` only, and a request that
names its gate rather than a `Maybe`, would rule it out.

## Done on 2026-12-20

The first part, by `modbus-unread-as-the-bad-answer-of-a-read-s-failure`:
the web `Failure` is `Ended`, `Unsent` or a `BadAnswer`, and
`NotAuthorized` is an `OpenFailure`'s, beside `OpeningEnded`, so a
query's failure has none and `Web.Session.readSoftware` matches no
impossible case. The second, `SkipReason`, still holds and went to the
idea `skipreason-of-a-read-could-exclude-notwritableon`.
