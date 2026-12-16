# An integer argument wraps, and a long duration overflows

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M2, M7). Checked in
the code on 2026-12-16: it holds.

- `parseValue` reads `Count` and `Code` as `Int`
  (`lib/core/IDM/Navigator/Register.hs`), and `readMaybe
  "18446744073709551619" :: Maybe Int` is `Just 3`. Once a `UCHAR` or
  `WORD` target exists, a mistyped digit can wrap into range, `idm-write`
  writes it, and with `--eeprom` spends a cycle. Read as `Integer`, as
  `represent` checks on `Integer` already.
- `periodArg` (`lib/cli/IDM/Navigator/Cli.hs`) wraps the same way.
- `microseconds` (`lib/core/IDM/Navigator/Duration.hs`) overflows at about
  1e13 s, after which `delayFor` waits not at all and `timeoutAfter`
  forever. Clamp there.

The review's agent confirmed the wrap in `ghc -e`.
