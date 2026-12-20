# Order of the open todos

The order the open todos are worked in, and why; what each needs stays in
its own note. The PV control's todos closed on 2026-12-15, with the second
PV hot water run and the first use of `idm-drive`'s steering; what is left
of them is ideas, which idm-manager's first version waits on none of. The
leak check closed on 2026-12-17. Two tracks run beside each other, since
each waits on something different: the write during an outage on an outage,
the writes beyond PV on the machine. The walk and `runtable.py` in
Haskell, which went first, closed on 2026-12-16, as did the data types
of the review of that day and the faster, narrower reads of the web.
The design review of 2026-12-17 adds a third track, the code's own,
which waits on nothing outside.

## 1. A write during a 20101

`whether-a-write-during-a-20101-reaches-the-central-unit`: a write of
4108 in an outage. It waits for an outage; a round's mark, built on
2026-12-14, now tells one while it stands, about 20 s after its start.

## 2. Writes beyond PV

`what-glt-requests-1710-1712-1713-do-unsettled`: write runs, all volatile,
which idm-manager wants after 74; the overnight test of 74, which asked
the same of a consumer that dies, is done. The targets pipeline is built,
so target 1710 can be added without the manual; the two fixes of
section 5 it waited on, the `BOOL` decode and a target's datatype pinned,
are in since 2026-12-16.

## 3. The design review of 2026-12-17

Sixteen todos, one session each, in this order: what removes code before
what merges it, and what reshapes a type before what builds on it; the
small single-source fixes last, since nothing waits on them. The first,
`one-rule-for-the-answer-among-a-web-query-s-messages`, a possible defect,
closed on 2026-12-17 as none, and the second,
`every-program-asks-through-its-link-so-the-session-level-api-goes`, the
same day, leaving the session layer's copies to 6, the third,
`pace-modbus-requests-inside-the-connection-as-the-web-does`, the same
day, shrinking `Sessions`, the fourth,
`one-clocks-record-in-duration-for-every-requests-record-and-fake`, on
2026-12-18, giving every requests record one `Clocks`, the fifth,
`one-private-sublibrary-for-all-modules-and-a-public-library-of-reexports`,
the same day, putting every module in `internal`, the sixth,
`one-generic-link-for-both-channels-in-link-core`, the same day, giving
both channels one `ChannelLink` in `Link.Core`, and the seventh,
`link-core-reports-a-reply-s-events-so-callers-stop-deriving-sessiondropped`,
on 2026-12-19, giving every caller `aroundReply`, and the eighth,
`one-round-for-both-channels-in-rounds-core`, the same day, giving both
channels one `RoundOver`. On 2026-12-20, worked in parallel, closed the
ninth, `the-hold-s-entry-and-renewal-share-one-try`, giving the hold one
`tried`, the tenth,
`period-and-every-by-smart-constructor-save-a-constant-web-writes-a-record`,
making `Period` abstract over one `PositiveNatural`, the eleventh,
`modbus-unread-as-the-bad-answer-of-a-read-s-failure`, splitting each
channel's `Failure` into `Ended`, `Unsent` and `BadAnswer`, the
thirteenth,
`executables-share-their-main-usage-beside-the-parser-opening-and-signals`,
giving every executable `Cli.runMain` and exit status 2 on a usage error,
the fourteenth, `addresses-ranges-and-unit-spellings-stated-once`, and the
fifteenth, `capture-names-stated-once-and-no-derived-show-in-a-capture`;
the numbers stay, since the entries cite each other by them.

12. `one-fake-modbus-link-for-the-tests`: with 11's `failureEnding`, in
    `IDM.Modbus.TCP`.
16. `messages-a-person-reads-stated-once`: builds on 15's name functions
    and `failureText`, and 11's `BadAnswer`.
