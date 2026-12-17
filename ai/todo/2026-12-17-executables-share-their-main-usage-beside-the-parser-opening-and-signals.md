# The executables share their main, usage beside the parser, opening and signals

A todo since 2026-12-17, from the design review of that day. After
`every-program-asks-through-its-link-so-the-session-level-api-goes`,
which changes idm-web's and idm-write's mains.

- The dispatch (`Help` to `usage stdout`, `Usage` to `usage stderr` and
  exit, `Invalid` to `die`), the UTF-8 setup and `die`/`complain`/
  `failWith` are written five times; idm-runtable exits 2 on a usage
  error, the others 1. A `Cli.runMain` and `Cli.die`; settle one status.
- Each `Main`'s usage text lists the flags apart from its parser in
  `Cli.*` (`app/web/Main.hs` 63-143 against `Cli/Web.hs` 93-109), so a
  renamed flag leaves the usage stale, the drift `cli` was split out to
  catch. The usage beside the parser, checked against it.
- `open defaultPatience defaultPoll host navigatorPort navigatorUnit` is
  in idm-dump, idm-drive and idm-write: `Client.openAt :: Host -> IO …`.
- `handle (exitWith . interruptionExitCode)` with
  `myThreadId >>= interruptOnSignals (const (pure ()))` is in idm-dump
  (39, 114) and idm-web three times: `Signals.interruptible`.

A changed exit status or usage text goes into `Changelog.md`.
