# Without the PDF, measured ranges pass for the manual's

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (T4). Checked in the
code on 2026-12-16: it holds.

`carried_manual` (`tools/transcribe.py`) carries `min` and `max` as the TSV
holds them, already narrowed or widened by the measured files. The
review's agent checked on a copy:

- widening 4122's measured minimum to -2 is refused without the PDF and
  taken with it;
- deleting 4122's row of measured ranges leaves 0 to Infinity in place
  without the PDF, with no evidence cited.

The same holds for a deleted row of `data/navigator-10-measured-enums.tsv`.
So the identity with and without the PDF that the note
`table-transcription` states holds only while the hand-written inputs stay
as they are. Carry the manual's own values, or refuse a measured file that
changed without the PDF.

## Decided

Dominik, 2026-12-16: the TSVs record what the manual itself says, so
that both runs apply the measured files to the same base.
`data/navigator-10-registers.tsv` gets the manual's own range in two new
columns, and `data/navigator-10-enums.tsv` a `source` column, `manual`
or `measured`; `carried_manual` carries those, and drops the `measured`
labels rather than reading `navigator-10-measured-enums.tsv` to find
them. `IDM.Navigator.Table.Parse` reads or skips the new columns. Update
the note `table-transcription`, its "Without the manual", and check that
the output with and without the PDF is still byte-identical.
