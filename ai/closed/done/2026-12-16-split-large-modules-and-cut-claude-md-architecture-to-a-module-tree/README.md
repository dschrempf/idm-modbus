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

## Closed (2026-12-16)

- CLAUDE.md 15.3 KB → 11.2 KB: its Commands keep the build, test,
  formatting and transcription commands, and point to `Readme.md`'s Usage
  and `captures/README.md` for the executables and the captures; the
  wire's surprises point to `doc/modbus.md`, which held them all.
- No further split, decided with the user: `test/Web/Hold.hs` 599,
  `Web/Installer.hs` 601, `Register.hs` 544, `Schedule/Log.hs` 511,
  `test/Drive.hs` 510, `test/Schedule.hs` 462 each hold one concern
  without a clean seam (plan.md, section 4).

## Files

- [plan.md](plan.md): the plan and its sizes as first measured.
- [split.py](split.py): splits a module by top-level names (or line
  ranges) into submodules, export lists and sibling imports computed.
  `python3 split.py test/X.hs spec.json`; see its docstring.
- [prune.py](prune.py): removes the imports GHC reports redundant, from a
  saved `cabal build` output. It misses an operator and a constructor in a
  sublist; fix those by hand.
