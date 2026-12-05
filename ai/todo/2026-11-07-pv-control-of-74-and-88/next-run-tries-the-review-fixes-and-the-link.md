# The next run tries the review's fixes and the link

The fixes of `review-for-idm-manager-design-and-defects` and the link, D1,
are checked against fakes only; none ran on the machine. Whichever run of
this folder comes next tries them.

## What any run shows

- `idm-drive`, now on the link: its lines keep their order and shape, the
  finals included.
- `idm-web --watch --fachmann`: on exit it leaves the Fachmann level it
  entered; a period of 300 s or more is refused, which a try before the run
  shows.
- `idm-dump --watch`, also on the link: its lines are unchanged.
- `idm-dump`'s summary line counts absent, refused and failed apart.

The last two are no part of a PV run; a dump before it and a short watch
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
  again a second later.

## After the run

A defect found opens a todo of its own, naming the defect of the closed
review it concerns. Delete this file once the first section has been seen
on the machine.
