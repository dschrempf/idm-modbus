# The next run tries the review's fixes and the link

The fixes of `review-for-idm-manager-design-and-defects`, the link, D1, the
library that `what-idm-manager-needs-from-the-library` built on it, and the
fixes and refactors of `review-of-modularity-and-types-with-four-defects`
are checked against fakes only. The run of 2026-12-10, 74 written once by
`idm-write` with an `idm-dump --watch` and an
`idm-web --watch --reason --fachmann` beside it for three hours
(`doc/verification/2026-12-10-a-74-no-one-renews-starts-a-charge-an-hour-after-each-stop.md`),
tried what needs no `idm-drive`:

- `idm-web --watch --reason --fachmann` on the web link and
  `withFachmann`: entered at 17:36:37, renewed at 18:31:37, 19:26:37 and
  20:21:37, each 55 minutes from the last, and left on SIGTERM at 20:40:20.
- `idm-dump --watch` on the link, 14 339 reads, none failed, its rounds
  10 s apart, two connections at once with `idm-write`.
- The watch, webwatch and level lines; `tools/runtable.py` reads the run.
- `idm-dump`'s summary line, one-shot reads before and after.

The clamp run of 2026-12-11, `idm-drive` on `schedules/pv-clamp-0-25.toml`
for 55 minutes with `idm-web --watch --reason --fachmann` beside it
(`doc/verification/2026-12-11-a-clamp-around-0-25-bounds-the-swing-of-a-meter-fed-74-but-does-not-damp-it.md`),
tried most of `idm-drive`:

- On the link: 4290 reads, none failed, 334 writes, each confirmed, with
  the Modbus watch of `detect-a-20101-outage-in-the-library` as a second
  connection throughout.
- Its lines kept their order and shape: `begin` with the pid, `session`,
  `phase`, `write`, `export`, and on SIGTERM `signal`, `final`, the finals
  88, 4108 and 74 in that order, each confirmed, and `end` with
  `"why": "signal"`. `tools/runtable.py` reads the drive line and the
  webwatch.
- The rounds kept their 10 s, the phases changed on time, and phase 0's
  88 went out with the first round.
- The web hold renewed at 55 minutes and left on SIGTERM.

## What a run with `idm-drive` still shows

- The exit status on SIGTERM, 143: the drive of 2026-12-11 ran detached,
  so no shell read it. Run it from a shell that waits for it.
- A scan or widths capture of `idm-dump` is unchanged; a dump before the
  run tries it.
- 4122 decodes a restart's -1.0 to no value (M6): a drive's 74 in a
  restart, if one comes, is computed without it.

## What shows only if it happens

Checked against fakes; note it if a run meets it, and do not wait for it:

- `idm-drive`: a version read that ended the connection is an `unopened`
  line with "the connection ended while the software was read", and the
  finals go on to their next try; after a session they lost, the finals
  wait 10 s before they open again.
- `idm-web --watch --fachmann`: at a Fachmann level it did not enter, it
  reads on, enters its own once that one falls back, and leaves that level
  alone on exit; after an entry it did not see take, it reads the level
  again a second later. A lost web session ends a line with an `error` in
  words, such as "no answer in time" (T2, B10; it was `show`, such as
  `Lost Unanswered`, before).
- `idm-web --watch --fachmann`: an entry that failed before its `save` is
  "nothing sent: …", and the hold neither renews nor leaves a Fachmann level
  read after it; one sent but unread after is "sent, but the level was not
  read after it: …" (B2).
- `idm-web`: a session closed on a send that was cut closes within the
  patience (B3); a web round stops at a query that found no session, rather
  than open one per query (B11); a graph's `detail` whose name its own list
  leaves out, graph 2 at Kunde, is answered rather than end the session
  (B1).
- `idm-drive` on other software warns on stderr at each opening and reads
  on (B7); `idm-dump` and `idm-write` print why no session opened and exit
  with 1 (T1).

## After the run

A defect found opens a todo of its own, naming the closed note it
concerns. Delete this file once the first two items of the section on
`idm-drive` have been seen on the machine; the third, as the section on what
shows only if it happens, is noted if a run meets it.
