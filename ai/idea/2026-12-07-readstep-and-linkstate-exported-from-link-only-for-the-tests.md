# `readStep` and `LinkState` exported from `Link` only for the tests

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (M4).

`IDM.Navigator.Link` exports `readStep` and `LinkState`. Since `holding`
moved into the private sublibrary `internal`, a consumer cannot use them;
only the test suite does. Move them to `internal` beside `Link.Core`, or
say in their Haddock that they are for the tests.
