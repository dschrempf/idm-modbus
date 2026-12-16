# Fix fourteen small code defects, checked to hold

A todo since 2026-12-16: the ideas that were defects of the code, each
left from a review or from the runtable work, gathered when the ideas
were gone through. Each was checked in the code that day and holds; each
file states its defect and the fix it proposes. None needs the machine.
Each fix is a commit of its own, with a check in its layer's group where
one can fail, and goes into `Changelog.md` where a consumer can see it.

## Outcome

Done on 2026-12-16: all fourteen fixed, one commit each, the commits saying
what changed.

The first nine, in commit order:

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

## The last five

Each file states the defect and, where it needed one, Dominik's decision.

- [readstep-and-linkstate-exported-from-link-only-for-the-tests](readstep-and-linkstate-exported-from-link-only-for-the-tests.md),
  b315497: both exports dropped; the fake spells the read with `step`.
- [roundeventon-derives-nothing](roundeventon-derives-nothing.md), e366dc3.
- [a-malformed-modbus-frame-is-printed-unredacted](a-malformed-modbus-frame-is-printed-unredacted.md),
  7b98906: `endingText` and `idm-dump`'s line of a failed read say "a
  malformed frame of N bytes". A write's failure is still printed by
  `show`, in `idm-write` and a drive's `write` line, frame bytes and all;
  it never reads 500 or 501, so it was left.
- [a-webwatch-records-no-failed-read-of-the-user-level](a-webwatch-records-no-failed-read-of-the-user-level.md),
  2e82185: `unread` on every failed read and `read` on the first answered
  after one. The two are `Change` constructors, `LevelUnread` and
  `LevelReadAgain`, reported through `LevelChanged`, which carries the
  session's view a line needs, rather than a `HoldEvent` constructor of
  their own; the decision is `afterRead` in `Installer.Core`. A round
  that finds no session, and a renewal whose read fails, still write no
  line, so `level` stays at the last level read there.
- [without-the-pdf-measured-ranges-pass-for-the-manuals](without-the-pdf-measured-ranges-pass-for-the-manuals.md),
  5f0c863: columns `printedmin` and `printedmax`, and `source` in the
  enumerations. With and without the PDF the output was byte-identical,
  also with 4122's measured range deleted or widened to -2 and 1005's
  measured -1 deleted.
