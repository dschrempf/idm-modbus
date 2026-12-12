# Whether a write during a 20101 reaches the central unit

A todo since 2026-12-12, step 3 of `detect-a-20101-outage-in-the-library`.
While the display has lost the central unit, notice 20101, both channels
serve its last values
(`doc/verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md`),
so a write's read-back confirms only the display's copy. Whether the
central unit gets the value, at once, after the outage, or never, is open.

The PV run of 2026-12-12 wrote 74 28 times during the outage at 18:30
and ran at 79 rps when the reads moved again
(`doc/verification/2026-12-12-in-a-20101-1952-reads-20101-and-the-web-lists-the-notice.md`),
which does not tell whether the writes reached it.

## The run

A write of 4108, volatile, while 1952 (or another of 1950 to 1958) reads
20101, and reads of 4108 and of what it limits after the outage ends.
1952 tells an outage only from about 20 s after its start, which leaves
about four minutes to write in. It waits for an outage, about one every
six hours with the computer of
`find-what-drops-the-link-between-display-and-central-unit` on, so a
watch of 1952 that writes when it reads 20101 is the practical form;
`flag-a-round-read-during-a-20101` may make that a round's flag.

Record the result as a measurement in `doc/verification/`, and in
`doc/controller.md` "Open".
