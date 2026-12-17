# Every program asks through its link, so the session-level API goes

A todo since 2026-12-17, from the design review of that day; first of its
todos, since it settles how much of the session layer the others merge.
Dominik chose to follow `CLAUDE.md`'s rule ("every read and write of a
program goes through its one link per channel") rather than relax it.

## What breaks the rule

- `idm-web` `--status`, `--enter-installer`, `--leave-installer` and
  `--set-clock` open a session with `withSession` (`app/web/Main.hs`,
  around 160-180).
- `idm-write` uses `Client.withSession` (`app/write/Main.hs:62`).

## What that keeps alive, and goes with it

- `Level.enterInstaller`/`renewInstaller`, `Clock.setClock` and
  `Hour.waitingForTheHour` at the session level, which
  `Web.Link.hourCall` duplicates; `settingClock` in `app/web/Main.hs`
  (around 303-310) is a third copy of the wait for the hour.
- `Client.readMany` and `Client.probe` (`Client.hs:262-280`): exported, no
  caller, and each paces by itself.
- Probably `withSession` on both channels.

The `Session`/`SessionView`/`Writable`/`writable` layer is copied between
`Client.hs` (85-184) and `Web/Session.hs` (87-146), differing in the
version type only. Once the link is the only user, make `SessionView`
generic over the version (`SessionView u v`, `viewWritable` taking the
agreement function) in one place.

## Done when

No program opens a session but through a link; the session-level waiting
writes, `readMany` and `probe` are gone, and `Changelog.md` says so (they
are exported).

## Outcome

Done on 2026-12-17. `idm-web` `--status`, `--enter-installer`,
`--leave-installer` and `--set-clock` go through `firstLink`, as the
other modes do; `idm-write` writes with `withLink` and `writeTo`. Gone:
`withSession` on both channels, `Level.enterInstaller` and
`renewInstaller`, `Clock.setClock`, `Hour.waitingForTheHour`,
`Client.readMany` and `probe`, and `Session.askOperation`, whose only
caller was `--status`. The wait for the hour is now `Web.Link.hourCall`'s
alone: the link's `enterInstaller`, `renewInstaller` and `setClock` take a
callback it hands the time left before it waits, which `idm-web` prints,
for `--enter-installer` too, and the hold ignores, as before.

On other software a one-shot write no longer warns on opening: its
refusal, `unwritableText`, says the same. The generic `SessionView` moved
to `one-generic-link-for-both-channels-in-link-core`, which merges what
the two channels copy.
