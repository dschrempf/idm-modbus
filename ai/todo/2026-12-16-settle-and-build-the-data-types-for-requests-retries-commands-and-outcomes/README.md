# Settle and build the data types for requests, retries, commands and outcomes

A todo since 2026-12-16, from the review
`review-that-requests-retries-and-commands-are-data-types` (closed), which
Dominik asked for: what a program asks, how it persists and what it is
told to do should each be a data type, not a convention spread over
functions, flags or strings.

The review found thirteen places where they are not, at 0426774, each with
the type it would take and a recommendation. Nothing is built yet.

## Where it stands

Next: Dominik settles each finding, to build, to change, or to drop. The
recommended order to build in is R1 with R2, then O1, R5 and C1; T3 goes
against a convention `CLAUDE.md` states, and is his call alone.

Two findings extend ideas rather than stand alone: O2 belongs with
`web-query-failure-could-exclude-notauthorized`, and C2's kW values with
`target-values-typed-per-register`. Where a finding is built, its idea
says so or closes.

- [findings.md](findings.md) — the thirteen places, by requests (R),
  retries (T), commands (C) and outcomes (O): where each is, the type it
  would take, and what is recommended.
