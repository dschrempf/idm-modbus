# Defects

Each defect carries one of three marks:

- **reproduced**: run in a scratch copy under `/tmp`;
- **read**: the code path checked by a second reader;
- **reported**: from one review only, not checked again.

The heat pump was not contacted. Each defect's **Status** says where it
stands after the fixes of 2026-12-05.

## Modbus

**M1. The finals skip every command on a session whose version read ended
the connection.** Bug, read. `Drive.hs:221-222`, with `Client.hs:91`.
`open` returns a session whose version read failed. In the finals, `reopen`
reports `Opened`. Then `writerOn` gives `Nothing`, because `writable` is
`Left (NotRead (Ended …))`, so every remaining final is
`Skipped SoftwareDiffers` and the tries left go unused. Scenario: a signal
during a stall or a restart. The connect succeeds, the read of 522 gets
`NoAnswer`, and 74 and 4108 are not reset. `Schedule/Log.hs:22` says
`not-writable` does not occur in the finals; this is how it does. Cause and
fix: D3 of [design.md](design.md).
**Status.** Fixed in 6770cb5: `open` throws where the version read ended the connection, so the finals count a try and go on. Not challenged when shown on
2026-12-05, and easy to undo before a release: `sessionSoftware` keeps its
type, though it can no longer hold `Ended` or `Unsent`; the narrowing is
documented, not typed.

**M2. `open` leaks the socket when an exception lands during the version
read.** Risk, read. `Client.hs:91-93`. Nothing closes the connection between
`connect` and the end of `readSoftware`, three reads with a 150 ms pause after
each. `exchange`'s `onException` covers only the request itself, and
`threadDelay` is interruptible under `bracket`'s mask, so `withSession` leaks
too. Scenario: SIGTERM while a round opens a session. The finals open a second
connection beside the leaked one. Fix: `onException disconnect` around
`readSoftware`.
**Status.** Fixed in 7e852a8.

**M3. A NaN or infinite float makes a capture line invalid JSON.** Risk,
read by two reviews. `Capture.hs:146-148`: `number (Real x) = show x`, and
`decode` passes NaN through as `Measured NaN`. Scenario: a `FLOAT` whose high
word is `7f80`-`7fff` or `ff80`-`ffff`, as after an update moves a register.
The line holds `"value": NaN`, which jq rejects. Python accepts it, so
`transcribe.py` and `runtable.py` hide it. `Schedule/Log.hs:214` already maps
it to `null`. No capture holds one yet.
**Status.** Fixed in acecab2, which also makes `quote` escape. Not
challenged when shown on 2026-12-05: `IDM.Navigator.Capture` exports
`quote`, `number` and `value`, and a capture line keeps `"status": "ok"`
with `"value": null` for a NaN.

**M4. `Drive` writes its commands without an idle check after the step.**
Risk, read. `Drive.hs:176-181`. A step that blocks past the idle limit (an
HTTP meter read in the manager, say) writes onto a connection the controller
has closed. Each write is then `Failed`, which reads as "went out, may have
taken effect". `idm-drive`'s step is pure, so it is not affected today. D1
removes the defect.
**Status.** Removed by D1 in 63981ab: the link checks the idle limit before every request, a write's included.

**M5. A `report` that throws on `Retired` leaks the retired socket.** Nit,
reported. `Rounds.hs:161`. The tracking callback first sets the held session
to `Nothing`. If the report then throws (EPIPE on stdout), the close never
runs.
**Status.** Fixed in a52d5b3, for `Dropped` too.

**M6. The finals reopen without their pause after a lost session.** Nit,
reported. `reopen` runs with `firstTry = True` from `Drive.hs:213`, `:225` and
`:229`, so a controller that just timed out is asked again at once.
**Status.** Fixed in cf9367e: after a session they lost themselves; finals that begin without one still open at once.

**M7. `connect`'s patience does not bound name resolution, and only the
first address is tried.** Nit, reported. `Internal.hs:195-199`.
`getAddrInfo` is a safe FFI call, which `timeout` cannot interrupt. A host
whose first record is AAAA fails where the A record would connect. A numeric
address avoids both.
**Status.** Fixed in 5cb6284 for the addresses; name resolution is documented, not bounded.

**M8. Framing checks less than it could.** Nit, read for the first point.
`Internal.hs:345`:
**Status.** Fixed in 8a3d015; the unit id in 93fbb6f, merged once `idm-dump HOST` read with it on 2026-12-05; the byte count against the quantity asked in a4d725a.

- `frameBody` takes any function code with bit 7 set as an exception, without
  checking that its low bits are the request's;
- the protocol id and the unit id of the answer are never checked;
- the byte count is not compared to the payload, which `withWords` catches
  later.

## Web

**W1. The exit leave gives up when the new session could not read the
software.** Risk, read. `app/web/Main.hs:418`: `leaveOnce` returns `True`
for any `Left` of `writable`, `NotRead (Failed NoAnswer)` included, so the
second try is skipped. Scenario: a stall in the last round, then SIGTERM. The
version read of the new session times out, and the controller stays at
Fachmann for up to 60 minutes. Same cause as M1.
**Status.** Fixed in 970ee7a.

**W2. The exit leave acts on a level the watch did not enter.** Risk, read.
`leaveFachmann` (`Level.hs:131`) acknowledges the notice at any level but
Kunde, and `leaveAtExit` calls it whatever the watch did. That contradicts
`begin` and `enterFachmann`, which send nothing at another level because
"what the code does there is unknown". Scenario: a technician enters a higher
level at the display during a watch. The watch gives up after three declined
tries, and on SIGTERM ends the technician's level. Fix: leave Fachmann only,
and only if the watch entered it.
**Status.** Fixed in f89c7ad: `leaveFachmann` acts from Fachmann only, and the exit leaves only on a `Claim`.

**W3. An entry in flight is lost when a signal interrupts it.** Risk,
reported, low confidence. Scenario: the save of 12503 has gone out, and the
signal lands before the status read that follows. The exit leave reads Kunde,
because the controller has not applied the code yet, sends nothing, and the
level then turns Fachmann for 60 minutes. Whether the controller applies an
entry before its next `status` answer is unmeasured. Guard: after an
unconfirmed entry, read the level again once `settleMicroseconds` has
passed.
**Status.** Guarded in c828647, as proposed. Not challenged when shown on
2026-12-05: an entry that answered at Kunde or failed counts as a `Pending`
claim, since it may take late.

**W4. An asynchronous exception does not end the web session.** Nit,
reported. `Web/Connection.hs:224-225, 245-252`. `caught` rethrows
`UserInterrupt` and `ExitFailure`, so `paced` never calls `loseWith`. The
exit leave then reuses a session with half a frame on the wire, waits 5 s for
`NoAnswer`, and only then reconnects. The leave is delayed, not lost.
**Status.** Fixed in 64b7ee3, with the web counterpart of M2. Checked in 5a41df3, against a fake backend on the loopback interface.

**W5. The renewal does not fit long periods.** Nit, reported.
`Fachmann.hs:157` with `app/web/Main.hs:80-83`. The renewal margin of
5 minutes assumes a round falls within it, and `--watch 1000 --fachmann` is
accepted. With that period, Fachmann-only pages are refused for about
23 minutes an hour. Reject or warn above about 4 minutes.
**Status.** Fixed in 8ad9b15: a period of 300 s or more is refused.

**W6. `webprobe.py` loses the whole capture on an exception mid-walk.** Risk,
read. `tools/webprobe.py:461`: the `json.dump` comes after the
`try`/`finally`. This is the defect that 27a930a fixed in `capture-dump`.
**Status.** Fixed in 9a2a11e. `captures/navigator-10-webapi-20.24-2608-2026-11-10-2108.json` is empty, most likely this defect.

**W7. `webprobe.py` files an answer by when it arrives, not by its
request.** Risk, reported. `webprobe.py:303-321, 394-396`. An answer later
than 2 s is filed under the next request, and `walk_settings` then walks the
wrong node's children. The library matches replies; the probe's docstring
claims it does too.
**Status.** Fixed in e43086d.

**W8. `webprobe.py` hard-codes 500.** Nit, reported. `webprobe.py:156-159`
repeats `myIdmAddress`.
**Status.** Named and cross-referenced in 3ba6039, not derived: the probe needs 500 before the table has it. Not challenged when shown on
2026-12-05.

## Executables and tools

**E1. The executables die under a non-UTF-8 locale.** Bug, reproduced.
Nothing calls `hSetEncoding stdout utf8`, so German names and units fail to
encode. `env -i LC_ALL=C idm-write …` exits 1 with
`commitBuffer: invalid argument`. The result line comes after the write, so a confirmed write
reports a failure and its line is lost. A systemd unit without `LANG` is the
case for a consumer's NixOS service. The JSON lines are not affected.
**Status.** Fixed in ded7d9c.

**E2. `runtable.py` crashes on a level line with `"userLevel": null`.** Bug,
reproduced. `tools/runtable.py:110-112, 192`. `idm-web` writes that line for
every Fachmann entry that failed with an error (`app/web/Main.hs:377, 383`).
The fixture `tools/fixtures/webwatch.jsonl` is hand-written and checked
against nothing (D6).
**Status.** Fixed in 432592c.

**E3. `transcribe.py` writes before it refuses.** Risk, reproduced.
`tools/transcribe.py:861-893`. It writes `registers.tsv` before checking the
targets, so a refused target leaves the table and `Target.hs` out of step.
Run every refusal first.
**Status.** Fixed in db15f69.

**E4. `runtable.py` shows a failed read as the previous value.** Risk,
reproduced. `tools/runtable.py:184-198`. Error lines are dropped, and
`current` keeps the last value, unmarked. A failed read of the pacing address
loses the round's row.
**Status.** Fixed in c6a5710.

**E5. Three parsers of the web version string disagree.** Risk, reported.
`tools/capture-dump:72` requires the `-g…` suffix, which `webprobe.py`,
`transcribe.py` and `Software.webVersion` treat as optional.
**Status.** Fixed in 78ff718.

**E6. The usage text goes to stdout, with exit code 1.** Nit, read. Seen in
`app/drive/Main.hs:53`; the other three executables do the same. A typo in
`idm-drive … > captures/….jsonl` writes the usage into the capture.
**Status.** Fixed in 6e0db26.

**E7. Smaller.** All fixed, in 9bc4616, 047c69d, da85ca3 and 959973c.

- `app/dump/Main.hs:120` counts every failure as refused.
- `runtable.py:205` compares `--from` and `--to` as strings, so a run past
  midnight, or `9:00:00`, filters wrongly.
- `settingArg` accepts negative ids.
- `--fachmann` must follow `--reason`, and the usage line in `Readme.md`
  omits it.
