# Fix fourteen small code defects, checked to hold

A todo since 2026-12-16: the ideas that were defects of the code, each
left from a review or from the runtable work, gathered when the ideas
were gone through. Each was checked in the code that day and holds; each
file states its defect and the fix it proposes. None needs the machine.
Each fix is a commit of its own, with a check in its layer's group where
one can fail, and goes into `Changelog.md` where a consumer can see it.

## Where it stands

Nine were fixed on 2026-12-16, one commit each; their files are gone, and
the commits say what changed. Five are left, each with Dominik's decision
where it needed one, written into its file under "Decided".

Fixed, in commit order:

- the `BOOL` decode, 90f8780: 2 to 253 decode to a new `Value`
  constructor, `Undocumented Int`, which `encode` refuses as a
  `Mismatch` (Dominik chose the constructor over `Count`);
- a target's datatype pinned, b8feb0b: a `datatype` column in
  `data/navigator-10-targets.tsv`, checked by `tools/transcribe.py` and by
  a check in `Register`;
- `-0.0` encodes as `0.0`, f4cf87d;
- whole numbers past `Int` neither wrap in `parseValue` nor in the
  executables' arguments, and `microseconds` clamps to `Int`, 1bded36;
- a `FLOAT`'s bounds compared in single precision, ccc2329;
- a link paces before it opens a session, 0a733a3: `LinkState` holds the
  last `Answer` with its session's pause;
- a closed link opens no session and answers `NoSession`, 6f4ce84. The
  hold used `closeLink` to get a new session for its second leave, so
  `IDM.Navigator.Web.Link` exports `dropSession` for that;
- `hourCall` reports the first step's `SessionDropped`, 7e7c0d3;
- the clock write's margin is `clockMargin`, `hourMargin` plus the
  write's own time, 17 s at `defaultPace`, d08d2ef.

Learned on the way: in a test, GHC folds `float2Double (double2Float x)`
of a literal back to `x`, so a check spells the single-precision value
as a literal instead.

## Left

- [readstep-and-linkstate-exported-from-link-only-for-the-tests](readstep-and-linkstate-exported-from-link-only-for-the-tests.md)
- [roundeventon-derives-nothing](roundeventon-derives-nothing.md)
- [a-malformed-modbus-frame-is-printed-unredacted](a-malformed-modbus-frame-is-printed-unredacted.md)
- [a-webwatch-records-no-failed-read-of-the-user-level](a-webwatch-records-no-failed-read-of-the-user-level.md):
  `idm-runtable`'s `level` column shows a stale level.
- [without-the-pdf-measured-ranges-pass-for-the-manuals](without-the-pdf-measured-ranges-pass-for-the-manuals.md):
  the identity with and without the PDF that the note
  `table-transcription` states holds only while the measured files stay.

The first two are small and need no decision; the last two are the
largest.
