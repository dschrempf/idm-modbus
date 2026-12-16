# Split the large modules, and cut CLAUDE.md's architecture to a module list

Goal: fewer tokens per session. The plan as first written is
[plan.md](plan.md); decided with the user on 2026-12-16: `IDM.Navigator.Web`
stays a facade that re-exports its parts; CLAUDE.md's architecture is cut
to a module list, its detail in the Haddock headers, and `ai/doc` may take
what fits neither.

## Done (2026-12-16, each a commit, `cabal test` passing)

- CLAUDE.md 29.6 KB → 15.3 KB: the per-module prose gone, the facts only
  it held moved into the headers of `Write.Core`, `Cli` and `Capture`; the
  test layering moved into `test/Main.hs`'s header.
- `IDM.Navigator.Web` → `Web.Query`, `.Status`, `.Operation`, `.Setting`,
  `.Redact`; importers inside the package import the narrow modules.
- `app/web/Texts.hs`: idm-web's pure texts for a person.
- `IDM.Navigator.Capture.Fields`: the fields and JSON every capture shares.
- Tests: `test/Web.hs` → `Web/{Fake,Backend,Link,Hold}.hs`;
  `test/Capture.hs` → `Capture/{Lines,Fixtures,Walk,Tenacity,Log}.hs`;
  `test/WebProtocol.hs` → `WebProtocol/Session.hs` apart.

## Left

- CLAUDE.md is above the 12 KB aimed at: the Commands section (6 KB) is the
  rest; cutting it is a choice for the user (which commands a session needs).
- Large still, one concern each, left on purpose (plan.md, section 4):
  `test/Web/Hold.hs` 597, `Web/Installer.hs` 601, `Register.hs` 544,
  `Schedule/Log.hs` 510, `test/Drive.hs` 510, `test/Schedule.hs` 462.
  `protocolChecks` in `test/WebProtocol.hs` is one 330-line list.
- Propose to the user, then close this todo: no further split, or which.

## Files

- [plan.md](plan.md): the plan and its sizes as first measured.
- [split.py](split.py): splits a module by top-level names (or line
  ranges) into submodules, export lists and sibling imports computed.
  `python3 split.py test/X.hs spec.json`; see its docstring.
- [prune.py](prune.py): removes the imports GHC reports redundant, from a
  saved `cabal build` output. It misses an operator and a constructor in a
  sublist; fix those by hand.
