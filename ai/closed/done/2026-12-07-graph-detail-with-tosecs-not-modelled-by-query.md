# A graph `detail` with `toSecs` is not modelled by `Query`

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (B1).

`captures/navigator-10-webgraph-20.24-2608-2026-11-09-1836.json` holds two
graph `detail` requests with `toSecs`. Neither `Query` in
`IDM.Navigator.Web` nor the probe's matching of an answer models them. By
the decision on `Query`'s coverage, a read becomes a constructor when a
consumer needs it; due then.

Due with step 1 of
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`:
deleting the probe deletes the `Session` the webgraph captures were made
with, and the `--graphs` it builds gives `Span` its `toSecs`. Close this
with it.

## Outcome (2026-12-16)

Done with step 1 of
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`:
`Span` holds `toSecs`, `spanToSeconds` gives it, `naming` takes a graph's
answer on it, and `idm-web --graphs --span FROM[:STEP[:TO]]` asks it.
`captures/navigator-10-webgraph-20.24-2608-2026-12-16-1217` asked the spans
of 1836, `toSecs` included, and each `navigation` spans them as there.
