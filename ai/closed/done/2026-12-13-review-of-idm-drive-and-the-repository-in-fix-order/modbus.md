# The Modbus stack

M1 is checked in the code. The rest is unchecked, though the agent
confirmed M2, M3, M4 and M7 in `ghc -e`. It found nothing serious in:

- the framing and the transaction ids;
- the timeouts;
- `Link.Core`'s exception safety;
- `Rounds`, `Write.Core`, `Table`, `Software` and `Client.open`.

## M1. `idm-dump` exits 0 with a partial scan (checked)

The report, `--json` and `--widths` run on a bare session
(`app/dump/Main.hs:70-93`, through `readMany`, `probe` and `widths`), not on
a link.

- **Scenario.** One stall or late answer ends the connection partway
  through the sweep of some 700 registers. Every later read fails `Unsent`
  and is recorded as `"status": "error"`, and the exit code is 0.
- `tools/capture-dump` then records no failure. `transcribe.py --scan`
  reads those entries as no answer, so a partial scan passes for a whole
  one.
- `--watch` runs through a link and opens again; these modes do not.

**Fix.** Run them through a link, which opens again, or at least exit
non-zero once a read has ended the session.

## M2. An integer value wraps when parsed (latent)

`parseValue` reads `Count` and `Code` as `Int` (`lib/core/IDM/Navigator/Register.hs:420-422`).
`readMaybe "18446744073709551619" :: Maybe Int` is `Just 3`. Once a
`UCHAR` or `WORD` target exists, a mistyped digit can wrap into range,
`idm-write` writes it, and with `--eeprom` spends a cycle. Read as
`Integer`; `represent` checks on `Integer` already.

## M3. `encode` refuses a bound that single precision rounds outward (latent)

`Register.hs:440-445` compares `float2Double (double2Float x)` with bounds
held as `Double`. A bound of 0.7 is refused, since `double2Float 0.7` is
below 0.7. No writable `FLOAT` range in the table is affected today.
`test/Register.hs:226` tries only `rangeMaximum`. Compare with the bounds
rounded to single precision too, and check both ends.

## M4. `-0.0` encodes as `0x8000`

`Register.hs:461-465`, `lib/core/IDM/Navigator/Write/Core.hs:76`. `"-0"`
parses, and `max 0 (-0.0)` is `-0.0`, so a consumer's clamp makes one.
On an EEPROM `FLOAT` target holding `00000000`, every write of the clamped
0 spends a cycle. It differs from `eeprom-guard-needs-exact-round-trip`:
this is the client's encoding, not the controller's rounding. Map `-0.0`
to `0.0` in `represent`.

## M5 to M9. Nits

- **M5.** A link opens a session before it paces
  (`lib/internal/IDM/Navigator/Link/Core.hs:187-195`), so the connection
  and the read of 522 go out right after the answer that ended the last
  session, against "paces requests by the time of the last answer".
- **M6.** A `Malformed` frame is printed as hex unredacted: `endingText`
  (`lib/capture/IDM/Navigator/Capture.hs:194`), into a drive's `lost` line,
  and `failureText` (`app/dump/Main.hs:187`) to stdout. It needs 500
  answering a malformed frame, which is improbable.
- **M7.** `periodArg` (`lib/cli/IDM/Navigator/Cli.hs:36-38`) wraps like M2.
  `microseconds` (`lib/core/IDM/Navigator/Duration.hs:29-30`) overflows at
  about 1e13 s, after which `delayFor` waits not at all and `timeoutAfter`
  forever. Clamp there.
- **M8.** `closeLink` leaves the link usable
  (`Link/Core.hs:254-259`). A thread that outlives `withLinkOn` opens
  sessions that nothing closes. A closed state could answer `NoSession`.
- **M9.** A `BOOL` read of 2 to 253 decodes as `Flag True`
  (`Register.hs:373`).
