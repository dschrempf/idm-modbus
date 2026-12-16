# `-0.0` encodes as `0x8000` and spends an EEPROM cycle

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M4). Checked in the
code on 2026-12-16: it holds.

`"-0"` parses, and `max 0 (-0.0)` is `-0.0`, so a consumer's clamp makes
one; it encodes as `0x8000` (`lib/core/IDM/Navigator/Register.hs`,
`lib/core/IDM/Navigator/Write/Core.hs`). On an EEPROM `FLOAT` target
holding `00000000`, every write of the clamped 0 then differs from what
is held and spends a cycle. It differs from
`eeprom-guard-needs-exact-round-trip`: this is the client's encoding, not
the controller's rounding. Map `-0.0` to `0.0` in `represent`.

The review's agent confirmed it in `ghc -e`.
