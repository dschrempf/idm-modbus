# Review that requests, retries and commands are data types

A todo since 2026-12-16, asked by Dominik: go through the package and
check that what a program asks, how it persists and what it is told to do
are each a data type, not a convention spread over functions, flags or
strings. He wants data types used a lot.

What to look at, at least:

- Requests: a web `Query` and a Modbus read or write, and whether any
  request is still built as raw JSON or bare addresses outside the one
  module that renders it.
- Retry and give-up behavior: `Persistence` (built with the walk's
  failure handling of
  `the-web-walk-and-runtable-in-haskell-so-python-only-transcribes`), the
  link's pacing and idle limit, the hold's tries, and any count or delay
  left as a bare number.
- Commands: each executable's `Mode` and arguments, a schedule's phases,
  a drive's `Command`, the steering socket's messages.
- Outcomes: whether a failure, a refusal and a stop are constructors, so
  that a caller cannot treat one as another.

Outcome: a list of the places that are not, each with what its type would
be, to settle with Dominik before changing them.
