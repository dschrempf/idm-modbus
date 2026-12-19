# `Link.Core` reports a reply's events, so callers stop deriving `SessionDropped`

A todo since 2026-12-17, from the design review of that day. After
`one-generic-link-for-both-channels-in-link-core`.

About ten callers handle a reply the same way: report each `replyBefore`
as `LinkDid`, branch on `replyResult`, then report `SessionDropped` from
`exchangeEnded`. In `Rounds.readRound`, `Web.Rounds.readRound`,
`Drive.driveWith`'s `sending` and `Drive.release`'s `final`,
`Installer.hs` (`linked`/`dropped`, used five times), `Capture/Walk.hs`
(122-124), `app/web/Main.hs` (213-214) and `app/dump/Main.hs` (121-122);
`Web/Link.hs:264` builds the "after" event a twelfth way.

Change: the reply carries its after-events too (a `replyAfter` field, or
`replyEvents :: Reply … -> ([before], [after])`), so no caller derives
`SessionDropped`. Check that the order of a capture's lines stays: the
read's line between the before and the after events.

## Done on 2026-12-19

`Link.Core` derives a reply's after-events from `exchangeEnded`, which
stays the one place a loss is recorded: no `replyAfter` field, which would
hold it twice, and no `replyEvents` pair. It adds three functions, which
both channels' links re-export:

- `replyAfter`: the `SessionDropped` of a connection the request ended.
- `replyKept`: the session the request went out on, where it did not end
  its connection, what a round and the drive's writes go on with.
- `aroundReply report reply act`: `replyBefore`, the action, then
  `replyAfter`, so that what the action reports of the request (a round's
  `ReadDone`, the drive's `Wrote`, the hold's `LevelChanged`) comes
  between, as a capture's lines need.

No caller builds a `SessionDropped` any more. Both `readRound`s,
`Drive.driveWith`'s `sending`, `Drive.release`'s `final`, the hold's
five calls (`linked`, now `aroundReply`; `dropped` is gone),
`Capture.Walk.linkAsking`, `idm-web`'s `written` and `askOn`, and
`idm-dump`'s `reported` go through `aroundReply`; `Web.Link.hourCall`
puts the first call's `replyAfter` before the second's events. The
diff is net zero lines: the callers shrank, but kept their branch on
whether the session stands.

Two orders changed, both towards the rule above: the hold's `begin` and
`readLevel` report a loss after what they report of the read, not before
it; and `idm-dump`'s table, `--json` and `--widths` now name a loss on
stderr, as `--watch` did, where they named none. The Changelog says the
latter. Neither `idm-web`'s output nor a capture's lines changed:
`idm-web` prints no `SessionDropped`.
