# P1. The mainboard serial is not redacted

Checked: the serial is in the captures, and in no tracked file and no
commit.

Setting 4866, `N2_MAINBOARD_SERIAL_NUMBER` (param `SSYSHSERIAL`, type
`chooselist`), answers the mainboard's 7-digit serial number in `value`, in
the overview item's `displayValue`, and in `types[].key` and
`types[].name`. Neither redaction covers it:

- `tools/webprobe.py:161-178`;
- `lib/idm-modbus/IDM/Navigator/Web.hs:640-657`, so `idm-web --show 4866`
  prints it, and a webwatch of 4866 records it.

19 captures under `captures/` hold it, from 2026-09 to 2026-12-12. That
breaks the rule of `CLAUDE.md` that no capture holds what names the
machine; the MAC, a hardware identifier of the same kind, is redacted.

**Fix.**

- Redact the setting by its param in both redactions, `types` included.
  A rule modeled on `SSYSLPIN`'s, `value` and `displayValue` only, would
  still leak it through `types`.
- Extend `tools/fixtures/redaction.json`, so that both redactions are
  checked on it.
- Decide whether the 19 captures are redacted in place by the fixed
  redaction.

The agent noted that the network page also shows the LAN address, which
names no machine; it is left as it is.
