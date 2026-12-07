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
