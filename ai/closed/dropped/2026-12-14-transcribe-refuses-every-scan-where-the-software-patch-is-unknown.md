# `transcribe.py` would refuse every scan where the software's patch is unknown

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T10), not checked in
the code; check it before building a fix.

`tools/transcribe.py` compares a scan's `read["patch"]` with `None` where
`data/navigator-10-software.tsv` says `unknown`, which that file allows, so
with such a row every scan would be refused. The file holds a patch today,
so nothing is refused yet.

## Dropped 2026-12-16

`data/navigator-10-software.tsv` holds patch 0, and only a hand edit to
`unknown` would trigger it; the refusal then names both versions, so it
cannot pass unseen. Fixed when a software's patch is first unknown.
