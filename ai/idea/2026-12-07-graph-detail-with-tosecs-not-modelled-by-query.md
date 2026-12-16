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
with, and the `--graphs` it proposes gives `Span` its `toSecs`. Close this
with it.
