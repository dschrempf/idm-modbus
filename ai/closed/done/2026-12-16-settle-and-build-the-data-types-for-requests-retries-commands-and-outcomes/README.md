# Settle and build the data types for requests, retries, commands and outcomes

A todo from 2026-12-16 to 2026-12-16, from the review
`review-that-requests-retries-and-commands-are-data-types` (closed), which
Dominik asked for: what a program asks, how it persists and what it is
told to do should each be a data type, not a convention spread over
functions, flags or strings.

The review found thirteen places where they are not, at 0426774, each with
the type it would take and a recommendation. Nothing is built yet.

## Where it stands

Settled on 2026-12-16. To build, each its own commit: R1 with R2, R3's
web half, R4, R5, T1, T2, C1, C2's `End` split and checked `Bounds`, C3's
`Flag`, O1, and the aside, `Compressor` in English. Dropped: R3's Modbus
half, whose records of functions stay, and C3's `Watch` change, marginal.
Moved to ideas: T3, as `monotonic-instant-as-a-type-of-its-own`; O2, into
`web-query-failure-could-exclude-notauthorized`; C2's kW values, into
`target-values-typed-per-register`.

Built on 2026-12-16, in two waves of worktrees, each finding its own
commit, merged into `main`; the suite passes. Where the build departed
from the findings:

- R1 and R2: two hidden modules, `Web.Envelope` (the `Controller`, the
  envelope) and `Web.Change`; `AcknowledgeNotice` takes the `QuitType`;
  `Change` stays hidden, the wire pinned through `Level.codeRequest`,
  `Level.leaveRequest` and `Clock.clockRequest`. `parseQuery` keeps
  refusing a request it would not render back.
- R3: `EnterLevel` and `RenewLevel`, since the hold's `Decision` has
  `Enter` and `Renew`.
- R4: `ReadRequest`, not `Read`, which the Prelude's class shadows;
  `Client.readAddress` became `Client.readRaw`.
- R5: `IDM.Navigator.Named`, its splice `readableOf` in
  `Target.Splice`.
- T1: `Try v o e r`, two failure types, the link's opening and request
  failures, rather than one; text by a `Texts` record.
- T2: two types, `PositiveSeconds` and `NonNegativeSeconds`, since a
  span's step and end and both tenacity flags take 0; `Every` built by
  `every @n` or `everyRounds`.
- C2: `Phase` takes its end as a parameter, `Phases` the phases before
  the last and the last.
- O1: `Writability` lives in `Link.Core`, which `internal` reaches,
  re-exported from `IDM.Navigator.Software`; `periodFits` stays a
  `Bool`, a predicate only three checks call.

- [findings.md](findings.md) — the thirteen places, by requests (R),
  retries (T), commands (C) and outcomes (O): where each is, the type it
  would take, and what is recommended.
