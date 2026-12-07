# `webprobe.answers` has no Python test

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (B1, B8).

The matching of an answer to its request in `tools/webprobe.py` was
checked by replaying every capture in a scratch directory, not by a test.
A case or two on `tools/fixtures/` fits beside `tools/test_webprobe.py`.
