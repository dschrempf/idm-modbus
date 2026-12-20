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

## Done on 2026-12-20

`Cli.runMain parse usage run` is every executable's main: UTF-8 on
stdout and stderr, `Help` to the usage on stdout, `Usage` to the usage
on stderr and `Invalid` to its text, both through `Cli.usageError`,
which exits 2. The user chose 2 for a usage error and 1 for a failure
of the run, the getopt convention, which idm-runtable followed already;
the other four exited 1 for both. A failure of the run goes through
base's `System.Exit.die`, which is the `die` the todo asked for, so no
`Cli.die`; the three local copies and idm-runtable's and idm-drive's
`failWith` went. idm-runtable's refusal of `--writes` beside a drive
file stays a usage error, 2; idm-web's unset `IDM_PIN` is 1.

Each usage moved from `app/*/Main.hs` into its `Cli.*` module as
`xUsage :: String -> [String]`, the program's name given, its text
unchanged; idm-web's `pinVariable`, `seconds` and `minutes` moved with
it from `Main` and `Texts`, and idm-runtable's "(120)" is now
`defaultMean`. The check against the parser: each module exports
`xFlags`, the flags it takes, and `Cli.withFlags xFlags`, replacing
`orHelp`, answers `Usage` to an argument `--NAME` or `--NAME=VALUE`
whose `--NAME` is not in it, wherever it stands; so a flag the parser
matches but the list lacks is unreachable. `test/Cli.hs` checks, for
the five, that the `--` words of the usage are the list (a word after
`idm-…` is that program's, as idm-drive's "idm-dump --watch"), that
examples covering every listed flag parse, and that each with `--bogus`
added is `Usage`. Chosen over a `Flag` sum type per executable, which
Runtable has for its valued flags, since it would have rewritten every
parser's matching for the same guarantee; and over taking the flags from
the usage text at run time, which would have made prose the parser's
input. Behavior: a value that begins with `--` and is no flag is now a
usage error, as `idm-web HOST --show --x` was an invalid setting id.

`Client.openAt :: Host -> IO (Either OpenFailure Session)` replaces
the three `open defaultPatience defaultPoll … navigatorPort
navigatorUnit` and the Readme's example. `Signals.interruptible`
replaces idm-dump's `handle (exitWith . interruptionExitCode)` with its
`interruptOnSignals` and idm-web's three; idm-dump's now sits inside the
link around the capture rather than around the whole run, which a
signal could reach only after `ignoreSignals`. idm-drive keeps its own,
since it records the signal.

Net: the mains lost 266 lines and `Texts` 8, the `cli` sublibrary
gained 307 (the usage texts, now a string a line, the flag lists and
`runMain`), `Client` and `Signals` 21, and the tests 69.
