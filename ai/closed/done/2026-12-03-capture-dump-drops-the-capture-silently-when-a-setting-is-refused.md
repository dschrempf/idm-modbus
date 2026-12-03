# `capture-dump` drops the capture silently when a setting is refused

`IDM_PIN=... tools/capture-dump HOST 6805 7701 7092 7988 4789` exited 1 on
2026-12-03 and printed nothing, and no capture was left. The same with
`6805` alone wrote one.

The cause: `idm-web --show` prints `7092 not accessible at user level Kunde
(0)` to stdout, so into the capture, and exits 1 when any setting is
refused (`Show` in `app/web/Main.hs`). `tools/capture-dump` runs under
`set -e`, so it stops there, and its `EXIT` trap deletes the temporary
file: the `idm-dump` part and the settings that were read go with it. The
refusal never reaches the terminal.

`HSx40`, `AE025` and the other Fachmann settings are refused at Kunde; a
dump that asks for them needs `idm-web HOST --enter-fachmann` first, which
the script does not say.

## To do

- Keep the capture when `--show` refuses a setting, and say on stderr which
  settings were refused and at what level. Whether the script then exits
  non-zero is to decide; it must not exit without a word.
- Say in the script's header, and where `CLAUDE.md` lists it, that a
  setting outside Kunde needs the Fachmann level first.
- Any other failure after the temporary file exists (a lost connection
  during `idm-dump`) leaves nothing and says nothing too; the same fix
  should cover it.

## Outcome

Closed 2026-12-03. `tools/capture-dump` runs each part under `part`, which
records a failure in the capture as `# COMMAND exited N` and goes on; the
capture is kept under its usual name, its path printed, each failure and
each refusal named on stderr with a pointer to `--enter-fachmann`, and the
script exits 1. The script's header, `CLAUDE.md`, `captures/README.md` and
`Changelog.md` say so. Tried against stub binaries, not on the machine: a
refused setting, and `idm-dump` failing as well.
