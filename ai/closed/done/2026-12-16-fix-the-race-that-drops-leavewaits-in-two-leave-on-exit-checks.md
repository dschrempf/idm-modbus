# Fix the race that drops `LeaveWaits` in two leave-on-exit checks

Two checks of `test/Web/Link.hs` fail now and then, in `cabal test` and
with `--test-options='leave'` alike, about one run in five to ten; seen on
2026-12-16, before and after that day's `--help` fix, so not caused by it:

- "the leave on exit tries a new session where the request failed, and
  gives up where that one could not read the software"
  (`exitGivesUpOnUnreadSoftware`);
- "the leave on exit gives up after a second try that found no session"
  (`exitGivesUpWithoutSession`).

A failure lacks the leave's wait:

    expected [LevelChanged 10 LevelEntered (Just Installer),LeaveWaits 30s,ExitNotLeft (LeaveFailed (Ended NoAnswer)),ExitNotLeft (LeaveSkipped (NotWritableOn 20))]
          got [LevelChanged 10 LevelEntered (Just Installer),ExitNotLeft (LeaveFailed (Ended NoAnswer)),ExitNotLeft (LeaveSkipped (NotWritableOn 20))]

## Cause, as read, not yet confirmed

`holdThrough` gives the hold a fake clock, an `IORef` that `holdSleep`
advances without blocking, so that the leave's wait costs nothing. The
hold's own thread sleeps on the same clock. The action returns once the
entry took (`takeMVar entered`); where the hold's thread gets to a sleep
of its round before the exit, the clock passes `tryGap` (30 s) since the
entry, and the leave, sooner than 30 s after the entry no longer, does not
wait. So the events depend on the scheduling of the two threads.

## Fix

Make the events not depend on it: stop the hold's thread from advancing
the clock the exit reads (a sleep of the round that blocks until the
action has returned, or a clock only the leave's wait advances), or
expect the wait only where the clock says it was due. Check by running
`cabal test --test-options='leave'` in a loop, 50 runs without a failure.

## Outcome

Done on 2026-12-16, the cause confirmed: 15 of 50 runs of
`--test-options='leave'` failed before the fix. The first round, with the
entry, runs in the calling thread, so the action returns at once, and the
hold's thread, started after it, may reach a round's sleep before the exit
cancels it. `holdThrough`'s `holdSleep` now advances the clock only in the
calling thread (the first round's sleep and the leave's); in the hold's
thread it blocks until the cancel. 0 of 50 runs failed after it; the full
`cabal test` passes. `test:` commit; no Changelog entry, since only a test
changes.
