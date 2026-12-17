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
