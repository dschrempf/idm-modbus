# Left open

What remains of the review after the build of 2026-12-07, and what the build
found. Each item says what to do; the README says in which order.

## Of the review

**C1 with O3, the test suite split by layer.** As
[checks-and-docs.md](checks-and-docs.md) proposes, and CLAUDE.md's test
paragraph rewritten with it. Since then the suite has grown: `test/Main.hs`
holds the read arguments of `idm-dump` and `idm-web` (`readArguments`), the
scan, widths and redaction fixtures, the cadence on a fake clock and the
schedule through the drive. The fakes are still three. Do it last, or alone:
it moves every check, so any branch beside it conflicts.

**O2, CLAUDE.md.** Its three points stand, but for the third, which M5
answered in part: CLAUDE.md now says `Query` is rendered through a private
type of the three reads, and still says "a constructor for each read", which
the decided wording, "each read the library needs", replaces. The second
point: the web stack is "joined to the first only by `Host` and by the
parameter identifier", and it also imports `Address`, `myIdmAddress`,
`Software`, `navigator10Software`, `Link.Core`, `Rounds.Core`, and, since M4,
shares `internal`. The first: `encode` is the inverse of `asWritten`, not of
`decode`.

## Decided while building

**N1 `read-failure-narrowed-so-unread-of-is-total`.** Decided 2026-12-07 by
the owner, as recommended: T13 left the library's one `error`, in
`IDM.Navigator.Client.unreadOf`, for `UnexpectedEcho`, which only a write
builds. `readRegisters` in `IDM.Modbus.TCP.Internal` returns a failure
without it, a type of its own for a read, so that the impossible case cannot
be written. It touches the core, `Client`, the captures and the tests; after
T12.

## Found while building

Each was reported by the agent that built the item named, and is not checked
again.

- **The web close sets no `Ending`** (B3, B6). B6 made a Modbus `disconnect`
  set `Closed`, so a later request fails unsent; the web `close` does not.
  Small, with a check.
- **4124 has no measured range** (M6). `Elektr. Gesamtleist. Wärmepumpe
  (Smartfox)` likely reads -1.0 in a restart as 4122 does. Its rows need the
  captures searched as `doc/verification/2026-12-07-4122-reads-below-0-only-in-a-restart.md`
  did for 4122; a measured range only with that evidence.
- **A target's datatype is not pinned** (M2.3). The `register` column pins
  the name; a datatype corrected under the same name goes through.
- **A note that wraps to a line starting `- ` or `1. `** becomes a Haddock
  list (M2.4). No note does yet.
- **Redaction differs on two keys that both redact** (C5). Python keeps the
  last in insertion order, Haskell one by aeson's `KeyMap` order. The fixture
  avoids it; no capture is known to hold it.
- **`webprobe.answers` has no Python test** (B1, B8): the matching was
  checked by replaying every capture in `/tmp`. It fits beside
  `tools/test_webprobe.py`.
- **A graph `detail` with `toSecs`**, two requests in
  `captures/navigator-10-webgraph-20.24-2608-2026-11-09-1836.json`, is not
  modelled by `Query` or the match, as before (B1).
- **`captures/navigator-10-webapi-20.24-2608-2026-11-10-2108.json` is not
  valid JSON** (B1).
- **`readStep` and `LinkState` stay exported from `IDM.Navigator.Link`**
  (M4), though without `holding` only the test suite can use them.
- **`RoundEventOn` derives nothing** on either channel (T9).
- **`test/Main.hs` warns** `-Wname-shadowing` and `-Wgadt-mono-local-binds`,
  and `test/Web.hs` an incomplete `describe` for `SessionOpeningThrew` (C4,
  T4). With C1.
