# Left open

What remained of the review after the first build of 2026-12-07, and what
the build found. All of it was built or moved the same day; each item says
where it went.

## Of the review

**C1 with O3, the test suite split by layer.** As
[checks-and-docs.md](checks-and-docs.md) proposes, and CLAUDE.md's test
paragraph rewritten with it. Since then the suite has grown: `test/Main.hs`
holds the read arguments of `idm-dump` and `idm-web` (`readArguments`), the
scan, widths and redaction fixtures, the cadence on a fake clock and the
schedule through the drive. The fakes are still three. Do it last, or alone:
it moves every check, so any branch beside it conflicts. Built alone:
9f86133 fixed the suite's warnings, da03d31 split it, 204 checks before and
after under the same names, and f0743e6 rewrote the paragraph. Its agent
left three things, none carried forward: `connectionChecks` in
`test/Modbus.hs` checks `Client.open` too, sharing one listener; the
loopback `listener` is copied in `Modbus`, `Rounds` and `WebProtocol`; and
`tableView` lives in `test/Link.hs` though four other groups use it.

**O2, CLAUDE.md.** Its three points stand, but for the third, which M5
answered in part: CLAUDE.md now says `Query` is rendered through a private
type of the three reads, and still says "a constructor for each read", which
the decided wording, "each read the library needs", replaces. The second
point: the web stack is "joined to the first only by `Host` and by the
parameter identifier", and it also imports `Address`, `myIdmAddress`,
`Software`, `navigator10Software`, `Link.Core`, `Rounds.Core`, and, since M4,
shares `internal`. The first: `encode` is the inverse of `asWritten`, not of
`decode`. Built: 1cf2058, which found two more joins, `openFirst` and
`settingIdOf`.

## Decided while building

**N1 `read-failure-narrowed-so-unread-of-is-total`.** Decided 2026-12-07 by
the owner, as recommended: T13 left the library's one `error`, in
`IDM.Navigator.Client.unreadOf`, for `UnexpectedEcho`, which only a write
builds. `readRegisters` in `IDM.Modbus.TCP.Internal` returns a failure
without it, a type of its own for a read, so that the impossible case cannot
be written. It touches the core, `Client`, the captures and the tests; after
T12. Built: 6a4c041, as a `Failure` indexed by its `Direction`; the README
says why.

## Found while building

Each was reported by the agent that built the item named, and is not checked
again. Each moved to an entry of its own, or was built, as its parenthesis
says. N1's agent found one more, moved to the idea
`web-query-failure-could-exclude-notauthorized`.

- (todo `web-close-sets-no-ending-unlike-a-modbus-disconnect`) **The web close sets no `Ending`** (B3, B6). B6 made a Modbus `disconnect`
  set `Closed`, so a later request fails unsent; the web `close` does not.
  Small, with a check.
- (todo `whether-4124-reads-minus-one-in-a-restart-as-4122-does`) **4124 has no measured range** (M6). `Elektr. Gesamtleist. Wärmepumpe
  (Smartfox)` likely reads -1.0 in a restart as 4122 does. Its rows need the
  captures searched as `doc/verification/2026-12-07-4122-reads-below-0-only-in-a-restart.md`
  did for 4122; a measured range only with that evidence.
- (idea `target-datatype-not-pinned-by-the-targets-tsv`) **A target's datatype is not pinned** (M2.3). The `register` column pins
  the name; a datatype corrected under the same name goes through.
- (idea `target-note-wrapped-to-a-list-marker-becomes-a-haddock-list`) **A note that wraps to a line starting `- ` or `1. `** becomes a Haddock
  list (M2.4). No note does yet.
- (idea `redaction-of-two-redacting-keys-differs-between-haskell-and-python`) **Redaction differs on two keys that both redact** (C5). Python keeps the
  last in insertion order, Haskell one by aeson's `KeyMap` order. The fixture
  avoids it; no capture is known to hold it.
- (idea `webprobe-answers-has-no-python-test`) **`webprobe.answers` has no Python test** (B1, B8): the matching was
  checked by replaying every capture in `/tmp`. It fits beside
  `tools/test_webprobe.py`.
- (idea `graph-detail-with-tosecs-not-modelled-by-query`) **A graph `detail` with `toSecs`**, two requests in
  `captures/navigator-10-webgraph-20.24-2608-2026-11-09-1836.json`, is not
  modelled by `Query` or the match, as before (B1).
- (idea `webapi-capture-of-2026-11-10-is-not-valid-json`) **`captures/navigator-10-webapi-20.24-2608-2026-11-10-2108.json` is not
  valid JSON** (B1).
- (idea `readstep-and-linkstate-exported-from-link-only-for-the-tests`) **`readStep` and `LinkState` stay exported from `IDM.Navigator.Link`**
  (M4), though without `holding` only the test suite can use them.
- (idea `roundeventon-derives-nothing`) **`RoundEventOn` derives nothing** on either channel (T9).
- (built with C1, 9f86133) **`test/Main.hs` warns** `-Wname-shadowing` and `-Wgadt-mono-local-binds`,
  and `test/Web.hs` an incomplete `describe` for `SessionOpeningThrew` (C4,
  T4). With C1.
