# Whether an entry at Fachmann restarts the sixty minutes

## Outcome

Done on 2026-12-10. The probe ran: **an entry at Fachmann restarts the
sixty minutes**, and `N2_USERLEVELACTIVE` keeps the time of the entry from
Kunde
(`doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md`).
`IDM.Navigator.Web.Level` gained `renewFachmann`, which sends the code from
Fachmann only, and the hold renews with it: no leave, no pause. It still
leaves a Fachmann level standing as it begins, since whether an entry at
Fachmann restarts a level someone else entered is open
(`doc/web-backend.md`, "Open"). No run on the machine has held the level
through such a renewal yet; the next PV run does.

## The question

The controller ends the Fachmann level sixty minutes after the entry
(`doc/web-backend.md`, "The user level"). Does the code of the hour, sent
again while the level is still Fachmann, restart those sixty minutes?

If it does, D2's hold (`what-idm-manager-needs-from-the-library`, design.md,
"Renewal without a gap") can renew the level with one entry. It would need
no leave and no `gapSeconds` pause, and there would be no window where 5888
and 6245 answer "not accessible", as they did for four rounds on 2026-11-11
(`doc/verification/2026-11-11-the-web-watch-renews-the-fachmann-level.md`).
`enterFachmann` sends nothing at Fachmann (`AlreadyFachmann`), so nothing
has tried it. `fachmann-entry-right-after-leaving-is-ignored` named the
question and left it open.

## The probe

[probe.py](probe.py) sends what `enterFachmann` refuses. It is a one-off and
is kept here rather than in `tools/`, whose `webprobe.py` must never send a
`save`. It imports `tools/webprobe.py` for the websocket, the redaction and
the matching of an answer to its request. Python because
`IDM.Navigator.Web.Connection`, the only Haskell way to send a `save`, is
hidden, and a Haskell probe would mean opening it or copying it.

It runs only from Kunde and only on the software the table describes. It
refuses at any other level: it needs to know when the sixty minutes began.
What it does:

1. Reads the software, the level, the clock and the notices.
2. Enters Fachmann with the code of the controller's clock, the rule of
   `fachmannCode`, waiting for the hour to turn where it is within 10.5 s
   of it, as `statusForCode` does.
3. `--second` minutes later (20 by default), sends the code again at
   Fachmann, then reads the level and the notices.
4. Reads the level and the notices every `--every` seconds (30) until the
   level falls back to Kunde, or `--limit` minutes (70) after the second
   entry. At the limit it leaves the level by acknowledging
   `N2_USERLEVELACTIVE`, as `leaveFachmann` does.

SIGINT, SIGTERM and SIGHUP leave the level too, wherever the probe's entry
may stand; the first of them ignores all three from then on. A connection
that drops while it reads is opened again.

Every line is JSON: `captured`, to the millisecond; `event`; `elapsed`,
seconds since the first entry was sent; the request with its responses,
redacted as a webapi capture; and for a status read, `userLevel` and the
controller's `clock`. The entries keep the code they sent, since it is
spelled from the clock that the capture holds anyway.

## How to run it

`PATH` is this note's directory.

At rest, with nobody at the display and no other session changing the
level: the 73 minutes of 2026-11-06 came with changes at the display, and
the cause of them is still open (`doc/web-backend.md`, "Open"). Leave the
level first if it is Fachmann (`idm-web HOST --leave-fachmann`).

    IDM_PIN=... python3 PATH/probe.py HOST \
      > captures/navigator-10-levelprobe-20.24-2608-YYYY-MM-DD-HHMM.jsonl

`levelprobe` is a new kind of capture: give it a row in
`captures/README.md` with the measurement. It takes up to 90 minutes with
the defaults.

## How to read it

Find the first `poll` line with `userLevel` 0, and compare its `elapsed`
with the two entries' `elapsed`:

- about 3600 s after the first entry (about 40 min after the second): the
  entry at Fachmann does **not** restart the sixty minutes;
- about 3600 s after the second entry (about 80 min after the first): it
  **does**;
- no fall-back before the limit: neither, as with the 73 minutes of
  2026-11-06; something else holds the level;
- level not Fachmann right after the second entry: the entry at Fachmann
  ends the level, or counts as wrong. Read the notices for
  `N2_USERLEVELINPUTBLOCKED`.

Also compare the notice `N2_USERLEVELACTIVE` before and after the second
entry. If its time or code changes, the notice dates the entry, and a hold
could read the start of its sixty minutes off the notice.

## What follows

1. The result as a measurement in `doc/verification/`, titled with its
   finding.
2. `doc/web-backend.md`, "The user level", and the header of
   `IDM.Navigator.Web.Level`, updated to say what the result shows.
3. If it restarts: the hold renews by an entry at Fachmann.
   `enterFachmann` gains a way to send the code at Fachmann, or a
   `renewFachmann` does. `decide`'s `Renew` no longer leaves, and
   `gapSeconds` remains only for a try that did not take. If it does not:
   the leave-and-enter renewal stays, and the design note says so.
