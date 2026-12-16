# Fix fourteen small code defects, checked to hold

A todo since 2026-12-16: the ideas that were defects of the code, each
left from a review or from the runtable work, gathered when the ideas
were gone through. Each was checked in the code that day and holds; each
file states its defect and the fix it proposes. None needs the machine.
Each fix is a commit of its own, with a check in its layer's group where
one can fail.

## Before target 1710

1710, 1712 and 1713, the targets of
`what-glt-requests-1710-1712-1713-do-unsettled`, are each a `BOOL`; these
two go first, so that a target listed for them is read and pinned right.

- [a-bool-read-of-2-to-253-decodes-as-true](a-bool-read-of-2-to-253-decodes-as-true.md):
  a value the manual does not define passes for a flag that is on.
- [target-datatype-not-pinned-by-the-targets-tsv](target-datatype-not-pinned-by-the-targets-tsv.md):
  a manual that corrects a target's datatype changes its encoding
  untried.

## Before an EEPROM target, or a `UCHAR` or `WORD` one

- [negative-zero-encodes-as-0x8000-and-spends-an-eeprom-cycle](negative-zero-encodes-as-0x8000-and-spends-an-eeprom-cycle.md)
- [integer-arguments-wrap-and-long-durations-overflow](integer-arguments-wrap-and-long-durations-overflow.md)
- [encode-refuses-a-bound-single-precision-rounds-outward](encode-refuses-a-bound-single-precision-rounds-outward.md)

## The links and the web's writes

- [a-link-opens-a-session-before-it-paces](a-link-opens-a-session-before-it-paces.md):
  against the promise that a link paces by the last answer.
- [a-closed-link-stays-usable](a-closed-link-stays-usable.md)
- [hourcall-drops-the-first-calls-exchange-ended](hourcall-drops-the-first-calls-exchange-ended.md)
- [the-clock-writes-hour-check-holds-only-for-a-controller-ahead](the-clock-writes-hour-check-holds-only-for-a-controller-ahead.md)

## Captures and the transcription

- [a-webwatch-records-no-failed-read-of-the-user-level](a-webwatch-records-no-failed-read-of-the-user-level.md):
  `idm-runtable`'s `level` column shows a stale level.
- [without-the-pdf-measured-ranges-pass-for-the-manuals](without-the-pdf-measured-ranges-pass-for-the-manuals.md):
  the identity with and without the PDF that the note
  `table-transcription` states holds only while the measured files stay.
- [a-malformed-modbus-frame-is-printed-unredacted](a-malformed-modbus-frame-is-printed-unredacted.md):
  improbable, but against "no capture holds what names the machine".

## Exports

- [readstep-and-linkstate-exported-from-link-only-for-the-tests](readstep-and-linkstate-exported-from-link-only-for-the-tests.md)
- [roundeventon-derives-nothing](roundeventon-derives-nothing.md): its
  `LinkEventOn` derives `Show` only, so `Eq` may not follow.

The last two change a module's exports or instances, so they go into
`Changelog.md`; so does any fix a consumer can see.
