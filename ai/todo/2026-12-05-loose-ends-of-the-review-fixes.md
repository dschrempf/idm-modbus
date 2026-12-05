# Loose ends of the review fixes of 2026-12-05

A handoff. On 2026-12-05 sub-agents fixed the defects of
`review-for-idm-manager-design-and-defects` and wrote the measurements of
`record-the-hot-water-stop-and-circuit-d-of-2026-11-24`, now closed, in
34 commits from a1c1e8a to f07adf5. The review's `defects.md` gives each
defect its commit. What follows was left open. Each item says whether it
needs the machine or a decision.

## On the machine

1. **The branch `unit-id-check`** (a22f43a, branched from `main` at 2338835) makes
   an answer from another unit than the one asked an `UnexpectedUnit`, the
   last part of M8. Nothing shows which unit id the Navigator answers
   with. Build the branch and run `idm-dump HOST` once: if it reads,
   merge; if every read fails with `UnexpectedUnit`, drop the branch and
   note the unit the controller answers with in `doc/modbus.md`.
2. **The first PV run tries the fixes.** None ran on the machine. Watch
   for:
   - `idm-drive`: a version read that ended the connection is now an
     `unopened` line with "the connection ended while the software was
     read", and the finals go on to their next try; after a session they
     lost, the finals wait 10 s before they open again.
   - `idm-web --watch --fachmann`: on exit it leaves only a Fachmann level
     it entered (a `Claim`), and after an entry it did not see take it
     reads the level again a second later. A period of 300 s or more is
     refused.
   - `idm-dump`'s summary line now counts absent, refused and failed
     apart.

## Decisions for you

The agents made these choices without asking; each is in its commit, and
each is easy to undo before a release.

- **M1, aa4e3c8**: `Client.open` throws an `IOException` where the
  version read ended the connection, rather than returning an `Either`, so
  every caller handles it as a failed connect. `sessionSoftware` keeps its
  type `Either Failure ModbusVersion`, though it can no longer hold
  `Ended` or `Unsent`; the narrowing is documented, not typed, because it
  would ripple into the capture fields, `Schedule.Log` and `Mismatch`.
- **W2, f66cc9b**: the change is in the library, not only the watch.
  `leaveFachmann` acts from Fachmann only, returns `ExitDeclined` at other
  levels, and `NoNotice` lost its field. `--leave-fachmann` refuses at a
  level neither Kunde nor Fachmann. During the rounds, `decide` still
  renews a Fachmann level the watch did not enter; only the exit leaves it
  alone.
- **W3, 54a13d0**: an entry that answered at Kunde or failed still counts
  as a `Pending` claim, since it may take late, so the exit leaves a
  Fachmann level it finds then.
- **M3, 812d216**: `IDM.Navigator.Capture` now exports `quote`, `number`
  and `value`, and `Schedule.Log` no longer has its own; a capture line
  keeps `"status": "ok"` with `"value": null` for a NaN.
- **E7, 24f80e8**: a repeated `--reason` or `--fachmann` is refused with
  "not a setting id", which names the wrong cause.
- **W8, 4f7c4f4**: `webprobe.py` names 500 as `MYIDM_ADDRESS` and points
  at `myIdmAddress`, rather than derive it: the probe's capture is what
  the table's row comes from.

## Without the machine

- **W1 and W4 have no checks.** `IDM.Navigator.Web.Connection` hard-codes
  port 61220 and is hidden from the suite. A port parameter on an internal
  open, or the module in a private sublibrary, would let a fake websocket
  server on the loopback interface test both. A choice of shape; D2 of the
  review's `design.md` proposes a web link with a requests record, which
  would settle it.
- **M4 and the design, D1 to D10**: untouched. D1, the link, is decided
  and removes M4; the review's README gives the order.
- **M8, a follow-up**: a read's byte count could be checked against twice
  the quantity asked; that changes `parseResponse` again. Decoding in
  `IDM.Navigator.Register` catches a wrong length today.
- **The suite's diagnostics** of the review's `tests-and-packaging.md`, an
  `expect` that prints both values and a name filter, are not done: they
  touch every check, so they wait until no other branch changes
  `test/Main.hs`.
- **Invariants still unchecked**, of the same file's list: the EEPROM
  consent and `parseValue` of `idm-write`; the webwatch and level lines and
  the scan and widths captures against `tools/` (D6); that `phaseKeys`
  parses again; a `Drive` step slower than the idle limit (M4). Checked
  now: NaN in a read line, the finals after an ended version read, an
  exception in `Client.open`'s version read, and the frames of M8.

## Leads from the captures

Found while writing the circuit D measurements, not written; each in the
outcome of `record-the-hot-water-stop-and-circuit-d-of-2026-11-24`:

- The walk of 2026-12-03 has D on 2026-11-29 at a room target mean of
  exactly 10.1 °C for six hours, its pump running at a set flow near
  13.1 °C, which would put Eco's cutoff between 10 and 10.1 °C; and M34
  stopping about nine minutes every two hours. No capture reads `HKD05`
  that day.
- A hot water charge from rest on 2026-11-21 started M1 2 min 20 s after
  it began, against the 50 s `doc/heat-pump.md` documents for a heating
  start.

## Named by the house

The house archive's note on the installation names a controller question for a
session here: what ends the lock of the quick setback, `HSx42`. A watch
across the change to Eco with 1364, 1368, 1378, 1382, 1498, 1500 and the
pumps would show it. It has no note here yet.
