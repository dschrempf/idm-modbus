# Reassess the names of the level's actions: renew, enter, leave and others

A todo since 2026-12-16, asked by Dominik while
`share-the-installer-level-between-programs-since-any-leave-drops-it-for-all`
was built.

"Renew" read to Dominik as "leave and enter again", since until that
todo a hold that began at installer level reported `LevelLeaving`, then
`LevelRenewed` for the entry after it. That todo removes the leave, and
"renew" now names one thing only: the code sent at installer level, which
never leaves the level and restarts the sixty minutes (`renewInstaller`,
`Renewal`, the `Decision` `Renew`, `LevelRenewed`, `renewAfter`,
`renewalMargin`, the webwatch's `"renewed"`). What a hold does as a
whole, enter or renew so that the level stands, Dominik calls "ensure".

Kept as it is for now. Reassess:

- whether "renew" is the name for an entry at installer level, or
  another (such as "extend") says better that the level is never left;
- whether "hold" (`withInstaller`, `HoldRequests`, `HoldEvent`, the
  `Hold` group) or "ensure" names what a holder does;
- the other names of the level's actions and the hold's states:
  `Since`'s `Unentered`, `Entered` and `Tried`, `Attempt`'s
  `Preempted`, `Pending`, `Change`, `NotLeft`, `NotHeld`;
- one name per thing, across the library, the webwatch's level lines,
  `idm-web`'s usage and the documents.

A rename of a capture's text, `"renewed"` or another, changes the capture
format: old captures keep the old text, so `tools/` and the test of
`tools/fixtures/` read both or the captures are left as they are.

## Outcome, 2026-12-16

Decided with Dominik, the capture format unchanged:

- "renew" stays, for the code sent again at installer level: a renewal of
  a timed grant starts a new term from now without a gap, as the sixty
  minutes restart, where "extend" would add to the end. Every place that
  defines it says that it never leaves the level, and `captures/README.md`
  says what `renewed` meant before 2026-12-10, after a line `leaving`.
- "hold" stays for the whole: it spans the action, the leave on exit and
  the lock, and gives "holder". "Ensure" would name a one-shot enter or
  renew, which nothing needs yet.
- "entry" is the code from customer level only. What starts the sixty
  minutes is "an entry or a renewal", a "try" either of them, a "code" one
  that may still take: `Since` is `Unknown`, `Taken t`, `Tried t`;
  `Pending`'s `CodePending`; `tryGap`; `Decision`'s `Wait`, `Enter`,
  `Renew`, since "hold" names the whole.
- A result found at the other level is named by its action, as `…Declined`
  and `…Sent` are: `EntryAtInstaller`, `RenewalAtCustomer`,
  `LeaveAtCustomer`; `Attempt`'s `Preempted` is `FoundInstaller`.
- `Exit`, the result of `leaveInstaller`, is `Leave`, since "exit" is the
  hold's end; its two refusals are an `Unleavable`, `UnleavableAt` and
  `NoNotice`, which `NotLeft` carries as `Unleavable` instead of copying
  them; `NotLeft`'s `LeaveUnsent` is `LeaveSkipped`, as `RenewalSkipped`.
- `NotHeld`'s constructors are `Unheld…`, since `HeldAt` read as success.
- Kept: `Change`, `NotLeft`, `NotHeld`, `Bar`, `Tries`, `HoldRequests`,
  `HoldEvent`, the `Hold` group, `withInstaller`, the flags of `idm-web`
  and every text of a webwatch.
