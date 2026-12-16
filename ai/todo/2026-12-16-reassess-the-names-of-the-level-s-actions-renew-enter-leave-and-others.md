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
