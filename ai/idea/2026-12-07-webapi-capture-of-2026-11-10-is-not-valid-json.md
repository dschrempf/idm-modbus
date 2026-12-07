# A webapi capture of 2026-11-10 is not valid JSON

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (B1).

`captures/navigator-10-webapi-20.24-2608-2026-11-10-2108.json` does not
parse as JSON, so a replay of every capture skips it. Find where it breaks
and whether `tools/webprobe.py` wrote it so, or it was cut off; a
document citing it needs to know before it relies on it.
