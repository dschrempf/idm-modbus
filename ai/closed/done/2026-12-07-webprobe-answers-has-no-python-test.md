# `webprobe.answers` has no Python test

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (B1, B8).

The matching of an answer to its request in `tools/webprobe.py` was
checked by replaying every capture in a scratch directory, not by a test.
A case or two on `tools/fixtures/` fits beside `tools/test_webprobe.py`.

Step 1 of
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`
ports the walk into `idm-web`, where the matching is `naming` and the suite
gets these cases: close this with it.

## Outcome (2026-12-16)

Done with step 1 of
`the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`: the
probe is gone, and its matching is `naming` and `replyTo` in
`IDM.Navigator.Web`, which the suite checks for a heating circuit by its
`id`, a statistic by its `type` and a graph by its span with `toSecs`
(`WebProtocol`).
