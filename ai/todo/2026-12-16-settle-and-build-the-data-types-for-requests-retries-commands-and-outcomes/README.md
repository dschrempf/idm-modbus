# Settle and build the data types for requests, retries, commands and outcomes

A todo since 2026-12-16, from the review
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

Next: build them, in two waves of worktrees, each wave's branches merged
before the next starts: the web requests (R2, R1, R3), the Modbus
requests (R4, R5) and the commands (C1, C3, C2, the aside) first, then
T1, T2 and O1, which cut across them.

- [findings.md](findings.md) — the thirteen places, by requests (R),
  retries (T), commands (C) and outcomes (O): where each is, the type it
  would take, and what is recommended.
