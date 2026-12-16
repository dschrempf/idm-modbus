# A webapi capture of 2026-11-10 is not valid JSON

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (B1).

`captures/navigator-10-webapi-20.24-2608-2026-11-10-2108.json` does not
parse as JSON, so a replay of every capture skips it. Find where it breaks
and whether `tools/webprobe.py` wrote it so, or it was cut off; a
document citing it needs to know before it relies on it.

## Done 2026-12-16

The capture is empty, 0 bytes, closed at 21:08 with the watches of
20:57; the walk of 21:24, `…-2026-11-10-2124.json`, took its place.
Nothing was cut off, and no document relies on it:
`doc/verification/2026-12-11-1682-gives-no-value-while-m125-runs-or-rests.md`
names it empty, and
`doc/verification/2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second.md`,
which said "cut short", now says empty too.
