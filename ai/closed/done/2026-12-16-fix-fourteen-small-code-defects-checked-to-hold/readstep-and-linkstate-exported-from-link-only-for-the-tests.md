# `readStep` and `LinkState` exported from `Link` only for the tests

An idea from 2026-12-07 to 2026-12-16, found while building
`review-of-modularity-and-types-with-four-defects` (M4). Checked in the
code on 2026-12-16: it holds.

`IDM.Navigator.Link` exports `readStep` and `LinkState`. Since `holding`
moved into the private sublibrary `internal`, a consumer cannot use them;
only the test suite does. Move them to `internal` beside `Link.Core`, or
say in their Haddock that they are for the tests.

## How

`readStep` cannot move to `internal`, which cannot see `LinkRequests` of
`IDM.Navigator.Link`. Drop both exports instead: `test/FakeController.hs`,
the only user, can spell `readStep` with `step` and `LinkState` from
`IDM.Navigator.Link.Core`, which the suite reaches. `Changelog.md` names
`readStep` under `IDM.Navigator.Link`.
