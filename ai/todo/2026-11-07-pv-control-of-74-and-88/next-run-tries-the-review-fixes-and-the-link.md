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

Whichever run comes next with `idm-drive` tries the rest.

## What a run with `idm-drive` shows

- `idm-drive`, on the link, its finals as `release` writes them and its
  signals on `IDM.Navigator.Signals`: its lines keep their order and shape,
  the finals included; SIGTERM still writes the finals and ends it with
  status 143.
- The drive line, now written by the private sublibrary `capture` with
  aeson, as before byte for byte; `tools/runtable.py` reads it.
- The rounds, now on the shared `IDM.Navigator.Rounds.Core` (M1), and
  `idm-drive`'s stepping, now `scheduleDrive` in the `schedule` sublibrary
  (M3): a run's lines keep their cadence and order, and a phase's 88 still
  waits for a round that can write.
- 4122 decodes a restart's -1.0 to no value (M6): a drive's 74 in a
  restart, if one comes, is computed without it.
- A scan or widths capture of `idm-dump` is unchanged; a dump before the
  run tries it.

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
concerns. Delete this file once the section on `idm-drive` has been seen on
the machine.
