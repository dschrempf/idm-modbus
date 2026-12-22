# Minor: catch the warnings that -Werror misses in an incremental build

The user, on 2026-12-22: activate `-Werror` everywhere, not now.

`cabal.project` has it already, for every component of the package, since
commit 9a304c6 of 2026-12-20 21:46. The warning that prompted this got
past it all the same: commit 1506605, 47 minutes earlier, had made a
`write` in `test/FakeController.hs` shadow an import, and the test suite
failed on a clean build until 2026-12-22, unnoticed. The likely cause: GHC
does not compile a module again because `-Werror` was added, so a module
built with a warning before stays built.

To do:

- Build once from nothing, with the tests, in a build directory of its own,
  which leaves `dist-newstyle` and the watches running from it alone:
  `cabal build all --enable-tests --builddir=DIR`.
- Decide what repeats that, since nothing does now: a check of the flake, a
  hook before a push, or a step before a release. The repository has no CI.
- Ask the user whether "everywhere" means their other Haskell repositories
  too.

## Dropped 2026-12-22

The user's decision: they had asked for `-Werror` without knowing that
`cabal.project` sets it already. Nothing of the list above was done.
