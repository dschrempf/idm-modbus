# Review of idm-drive and the repository, in an order of fixes

A review of 2026-12-13 at 19c4822. idm-drive was read whole: `app/drive`,
`IDM.Navigator.Drive`, `IDM.Navigator.Signals`, the sublibrary `schedule`
and its checks. Three agents read the rest, one each for the Modbus stack,
the web stack and the tools. The build was clean and every check passed.
The review leaves out what `ai/idea/` and the reviews of 2026-12-05 and
2026-12-07 (`closed/done`) hold already.

Each finding says whether it was **checked**, that is, traced in the code
during the review, or rests on an agent's reading alone (**unchecked**).
Check an unchecked one before building its fix.

## Where it stands

Done on 2026-12-14, without the machine; every check and the three Python
tests pass on `main`. Step 1 on 2026-12-13
([idm-drive.md](idm-drive.md) says how), the rest on 2026-12-14, one
commit each:

- **P1**: both redactions hide setting 4866 by its param or its name, its
  `types` entry included. 20 webapi captures held the serial, not 19:
  one, of 2026-09-24 15:33, only in the overview item of 4859, which
  carries no param. All 20 were redacted in place by the fixed redaction,
  which changed those fields alone, and `captures/README.md` says so.
  **T8** held and is fixed.
- **W2**: a failed handshake is `Ended (Lost …)`, so the link opens again;
  its text is built without the request, whose path carries the PIN.
  **W5** held as a code path: every `Lost` text is redacted.
- **D2**: `settle` hands the step what the last commands came to; 88 goes
  again until a write of it is `Sent`, and 74 stays due until one went
  out. A `Sent` that did not stick or whose read-back failed counts as
  gone out.
- **W1**: `nextDue` gives `latest` where the instant was due by the
  round's start. **W3** and **W7** held and are fixed; W7's fix also has
  the hold see its entry fall back without a `Writable`.
- **M1**: `idm-dump` exits 1 where a read failed, other than by a device
  exception; the session is not opened again. **T1** held: an `error`
  leaves a width unmeasured, and `transcribe.py` says so on stderr; the
  table is unchanged. **T5** held: the drive fixture has a `retired`
  line, and the check runs both ways.
- **D4**, **D5** as recommended, and **D6**: the bind refuses any
  existing path, since `network`'s own bind connects to a taken one; the
  signal handlers go in before the socket.

Left as ideas of their own, each dated 2026-12-14 and citing this review:
M2 with M7, M3 to M6, M8, M9, W4, W6, T2 to T4, T6, T7, T9, T10.

## Order of fixes

1. **Built.** **Before the next run with `--control`**, the first use that
   `idm-drive-takes-a-new-value-without-ending-the-run` is waiting for:
   - D1, a steered value has no bound;
   - D3, a stalled stdout leaves a drive that only SIGKILL stops, which
     skips the finals.

   Both put a run's safety at stake: D1 sends a typo to 74 as it stands,
   and D3 can leave the last 74 and 4108 standing.
2. **P1, the mainboard serial unredacted.** It breaks the rule that no
   capture holds what names the machine. No tracked file holds it, so
   nothing is public, but every new webapi capture adds one more copy.
   Decide with the fix whether the 19 captures are redacted in place.
3. **W2, a failed websocket handshake kills `idm-web --watch`.** The watch
   that runs beside every PV run dies in a controller restart instead of
   reconnecting.
4. **D2, a write that failed counts as done**, and **W1, the installer hold
   polls with no pause.** Both are wrong behavior in a run, but neither
   harms the machine: D2 loses an 88 or delays a 74, which the stream shows
   as `skip` lines, and W1 polls the controller hard.
5. **M1, `idm-dump` exits 0 with a partial scan**, and **T1, `width()` reads
   a failed read as a refusal.** Both can corrupt what `transcribe.py`
   takes as evidence. Neither has done so yet: no capture is known to hold
   such an error.
6. **D4 and D5**, the `steer` line's order and what "accepted" promises;
   ideally together with D1, since all three touch the steering.
7. **The rest**, latent defects and nits: fix them where a change touches
   them anyway; move what is left to ideas when this todo closes.

## Files

- [idm-drive.md](idm-drive.md): D1 to D6, all checked; D1 and D3 fixed.
- [mainboard-serial-unredacted.md](mainboard-serial-unredacted.md): P1, checked.
- [web.md](web.md): W1 to W7; W1 and W2 checked.
- [modbus.md](modbus.md): M1 to M9; M1 checked.
- [tools.md](tools.md): T1 to T10, the tools, the capture format and the
  data; unchecked, though the agent ran its claims on copies of HEAD.
