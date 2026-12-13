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

Step 1, D1 and D3, built and checked without the machine on 2026-12-13
([idm-drive.md](idm-drive.md) says how); the rest open. Close this todo
once the order below is worked through. A finding left unfixed by then moves to an idea of its own, or to
`closed/dropped` with the reason.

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
