# A target's note wrapped to a list marker becomes a Haddock list

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (M2.4).

`tools/transcribe.py` renders a target's `note` from
`data/navigator-10-targets.tsv` into its constructor's Haddock, wrapped. A
note that wraps to a line starting `- ` or `1. ` turns into a Haddock
list. No note does yet. Escape a leading marker, or wrap so no line starts
with one, when a note first does.

## Dropped 2026-12-16

No note wraps so, and one that did would show in the generated Haddock
under review of the commit that lists the target; fixed then.
