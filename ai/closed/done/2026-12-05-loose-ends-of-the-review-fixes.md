# Loose ends of the review fixes of 2026-12-05

A handoff. On 2026-12-05 sub-agents fixed the defects of
`review-for-idm-manager-design-and-defects` and wrote the measurements of
`record-the-hot-water-stop-and-circuit-d-of-2026-11-24`, now closed, in
34 commits from 214d0e4 to 9c820b0. A second session the same day took up
what they left: it merged the unit id check after a read on the machine,
made the suite say why a check failed, built the link (one owner per
connection, D1; c06ee29 to 1dd868a), and closed the smaller items; the review's files give each its
commit. What follows is left. Each item says whether it needs the machine
or a decision.

## On the machine

**The first PV run tries the fixes and the link.** None ran on the
machine. Watch for:

- `idm-drive`, now on the link:
  - its lines keep their order and shape;
  - a version read that ended the connection is an `unopened` line with
    "the connection ended while the software was read", and the finals go
    on to their next try;
  - after a session they lost, the finals wait 10 s before they open
    again.
- `idm-dump --watch`, also on the link: its lines are unchanged.
- `idm-web --watch --fachmann`:
  - on exit it leaves only a Fachmann level it entered (a `Claim`);
  - in the rounds it reads at a Fachmann level it did not enter, and
    enters its own once that one falls back;
  - after an entry it did not see take, it reads the level again a second
    later;
  - a period of 300 s or more is refused.
- `idm-dump`'s summary line counts absent, refused and failed apart.

## Decisions for you

- **The session leaves the link; decided 2026-12-05: fix it later**, with
  the web link (D2). design.md's one owner per connection (D1) says it
  never does, but
  `Reply`, `LinkEvent`, `AskedOn` and `RoundEvent` carry the `Session`, so
  that a capture records each read's software. A consumer can call
  `readOne`, `close` or `writable` on it and bypass the lock. The link's
  author proposes a view type, the software and whether the session is
  writable, in its place. It changes `Asked`, `RoundEvent`, `DriveEvent`,
  `Capture` and `Log`. `sessionConnection` goes with it (what the public
  surface should not expose, D7), which `idm-dump --widths` uses.
  The same change should let the link hand back when it sent a read: a
  read's `askedAt` is now taken before the link's pause, up to 150 ms
  early alone, more behind another thread's request.
- **Choices of the first fixes, not challenged when shown on 2026-12-05**;
  each is easy to undo before a release:
  - finals skip every command after a version read ended the connection
    (M1), 6770cb5: `Client.open` throws an `IOException` where the version
    read ended the connection. `sessionSoftware` keeps its type, though it
    can no longer hold `Ended` or `Unsent`; the narrowing is documented,
    not typed.
  - an entry in flight lost to a signal (W3), c828647: an entry that answered at Kunde or failed counts as a
    `Pending` claim, since it may take late.
  - a NaN makes a capture line invalid JSON (M3), acecab2: `IDM.Navigator.Capture` exports `quote`, `number` and
    `value`; a capture line keeps `"status": "ok"` with `"value": null`
    for a NaN.
  - `webprobe.py` hard-codes 500 (W8), 3ba6039: `webprobe.py` names 500 rather than derive it.

## Without the machine

- **The exit leave giving up on an unread software (W1) has no check.** It
  waits for the web link (D2), which moves the exit leave into the library;
  the check that an exception ends the web session (W4, 5a41df3) runs a fake backend on the loopback
  interface that D2's checks can reuse.
- **The rest of the design, D2 to D10**: untouched; the review's README
  gives the order, the web link (D2) next.
- **Invariants still unchecked**, in the review's `tests-and-packaging.md`:
  the lines of `idm-web` and `idm-dump` against `tools/`, which waits for
  the captures' private sublibrary (D6).

## Leads from the captures

Found while writing the circuit D measurements, not written; each in the
outcome of `record-the-hot-water-stop-and-circuit-d-of-2026-11-24`:

- The walk of 2026-12-03 has D on 2026-11-29 at a room target mean of
  exactly 10.1 °C for six hours, its pump running at a set flow near
  13.1 °C, which would put Eco's cutoff between 10 and 10.1 °C; and M34
  stopping about nine minutes every two hours. No capture reads `HKD05`
  that day.
- A hot water charge from rest on 2026-11-21 started M1 2 min 20 s after
  it began, against the 50 s `doc/heat-pump.md` documents for a heating
  start.

## Outcome

Closed 2026-12-05, every item handed on; nothing here could be done
without the machine or D2 but the leads.

- **On the machine**: the checks of the first PV run moved into
  `pv-control-of-74-and-88`, for whichever of its runs comes next.
- **The session leaves the link** and **the check of W1**: into D2 of the
  review's `design.md`, which the next session takes up.
- **The choices of the first fixes** stand; each defect's status in the
  review's `defects.md` records that it was not challenged.
- **D2 to D10** stay in the review's README, and **the invariants still
  unchecked** in its `tests-and-packaging.md`, where they were.
- **The leads**, checked against the captures:
  - the charge from rest of 2026-11-21 started M1 2 min 20 s after the
    charge, against 51 to 54 s in nine heating starts from rest in the same
    walks: `does-a-hot-water-charge-from-rest-start-the-compressor-late`;
  - the Eco cutoff below 10.1 °C stays a lead, as no capture reads
    `HKD05` that day: `whether-eco-cuts-off-below-a-room-target-of-10-1-c`;
  - checking them showed that the walk of 2026-12-03 disagrees with the
    two before it on 2026-11-26:
    `two-walks-disagree-on-the-graph-history-of-2026-11-26`.
