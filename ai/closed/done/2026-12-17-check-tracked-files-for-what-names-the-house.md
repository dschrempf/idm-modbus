# Check tracked files for what names the house

Done on 2026-12-17, broadened with Dominik from what names the house to
what must not reach a public repository at all. gitleaks does the
matching, so its maintained rules for secrets come along: `.gitleaks.toml`
holds the generic list, `tools/leaks-words.toml` the words, and
`tools/check-leaks.py` adds the private terms of `.git/info/private-terms`
(derived through `nix eval` from a private repository's data, never
allowable), a tracked file an ignore rule covers, and an author or
committer email but the maintainer's of `idm-modbus.cabal`. Decided: a word
fails the commit, in what it adds and its message only, and passes with an
allowlist line or `LEAKS_ACCEPT_WORDS=1`; the suite `leaks` reads the
untracked terms; the dev shell sets `core.hooksPath`; no pre-push hook.
`history` with the private terms finds nothing on the rewritten history
but the scratchpad's tilde path, allowed in `.gitleaksignore`. Below, the
plan as it stood.

A todo since 2026-12-17. Twice now, on 2026-11-28 and 2026-12-17, notes
and documents written in sessions here carried what `CLAUDE.md` keeps out
of this public repository: the installation's network and a computer on
it, the household's settings and opinions, paths of private neighboring
repositories, a host name and the heat pump's LAN address. Each was
found by reading, after it was pushed, and the second cost a rewrite of
the history. A check that fails before a commit catches most of it; a
heuristic is enough, since a person reads what it flags.

## What it looks for

Two lists, since the exact terms are themselves what must not be
published:

1. **Generic, tracked** with the check: a path into a home directory
   (`~/`, `/home/`); an address of a private network (RFC 1918) or a MAC
   address, but for the placeholders of the test fixtures and the
   documentation ranges, listed beside the check; an email address but
   the author's in the copyright lines; and words that point at the house
   rather than the controller, flagged in `doc/`, `ai/`,
   `captures/README.md` and commit messages only: computer, router,
   bridge, household, the house's, a first name outside the copyright
   lines.
2. **Private, untracked**: the house's host names, addresses and MACs, its
   street, the computer's name and the like. Derived where a neighbor
   owns them, so that they are not copied: the NixOS configuration's
   address data holds the hosts. What no neighbor holds goes in an
   untracked file beside `CLAUDE.local.md`. A clone without them runs the
   generic list alone.

A hit that is no leak (a heating circuit "family", the controller's own
"house consumption") is allowed by a line in an allowlist beside the
check, which names the file and the phrase, so that an allowance is
reviewed like code.

## Where it runs

Recommended: a script in `tools/`, Python like `tools/transcribe.py`,
that reads `git ls-files` or the staged files, and a commit message;
installed as the `pre-commit` and `commit-msg` hooks by the dev shell's
hook, and run by `cabal test` beside the suite `readme`, so that a clone
without the hooks still fails. A `--history` mode reads every blob and
message of the history, the scan of 2026-12-17 made repeatable.

To decide with Dominik before building: whether the words of list 1
fail the commit or only warn, and whether `cabal test` may read
untracked files of the clone.

## Done when

A commit that adds a home path, a private address, a MAC outside the
allowlist or a term of list 2 to a tracked file or a commit message is
refused, and `--history` on the rewritten history finds nothing but
allowed hits.
