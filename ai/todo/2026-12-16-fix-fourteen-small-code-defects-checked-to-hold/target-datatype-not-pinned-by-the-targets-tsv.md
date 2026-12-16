# A target's datatype is not pinned by the targets TSV

An idea from 2026-12-07 to 2026-12-16, found while building
`review-of-modularity-and-types-with-four-defects` (M2.3). Checked in the
code on 2026-12-16: it holds.

`data/navigator-10-targets.tsv` pins a target to the register's name, so a
renamed register fails the transcription. A datatype the manual corrects
under the same name goes through, and the target's encoding changes with
no one having tried it on the machine. A `datatype` column, checked by
`tools/transcribe.py` as the name is, would stop it. Due when a revision
of the manual changes a datatype, or with the next target.
