# The next run tries the review's fixes and the link

The fixes of `review-for-idm-manager-design-and-defects`, the link, D1, the
library that `what-idm-manager-needs-from-the-library` built on it, and the
fixes and refactors of `review-of-modularity-and-types-with-four-defects`
are checked against fakes only; none ran on the machine. Whichever run of
this folder comes next tries them.

## What any run shows

- `idm-drive`, on the link, its finals as `release` writes them and its
  signals on `IDM.Navigator.Signals`: its lines keep their order and shape,
  the finals included; SIGTERM still writes the finals and ends it with
  status 143.
- `idm-web --watch --reason --fachmann`, on the web link, its rounds and
  `withFachmann`, which holds the level in a thread of its own: it enters
  the level, renews it 55 minutes from the entry, by a leave and an entry
  30 s later, whatever the watch's period, and on exit, SIGTERM included,
  leaves the level it entered. A run of an hour or more shows the renewal.
- The capture lines, now written by the private sublibrary `capture` with
  aeson: a watch, drive and webwatch line, and a level line, as before
  byte for byte; `tools/runtable.py` reads the run.
- `idm-dump --watch`, also on the link: its lines are unchanged.
- `idm-dump`'s summary line counts absent, refused and failed apart, and a
  scan or widths capture is unchanged.
- The rounds, now on the shared `IDM.Navigator.Rounds.Core` (M1), and
  `idm-drive`'s stepping, now `scheduleDrive` in the `schedule` sublibrary
  (M3): a run's lines keep their cadence and order, and a phase's 88 still
  waits for a round that can write.
- 4122 decodes a restart's -1.0 to no value (M6): a drive's 74 in a
  restart, if one comes, is computed without it.

The two of `idm-dump` are no part of a PV run; a dump before it and a short watch
after it try them.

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
concerns. Delete this file once the first section has been seen on the
machine.
