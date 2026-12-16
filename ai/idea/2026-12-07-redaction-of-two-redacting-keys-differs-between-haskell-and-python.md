# Redaction of two redacting keys differs between Haskell and Python

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (C5).

Where one JSON object holds two keys that both redact, Python's `redact` in
`tools/webprobe.py` keeps the last in insertion order, Haskell's in
`IDM.Navigator.Web` one by aeson's `KeyMap` order. Both redact; the
redacted text may differ. The shared fixture avoids the case, and no
capture is known to hold it. Settle one order in both, and put the case in
the fixture, if a capture ever shows it.

Settled by step 2 of
`read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`, which
ports the walk into `idm-web` and deletes the Python redaction: close this
with it.
