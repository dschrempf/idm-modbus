# The tools, the capture format and the data

Unchecked in the session. The agent ran the three Python tests, which pass.
It ran `transcribe.py` only on copies of HEAD made by `git archive`:
without the manual, with 812663, and with the latest scan, webapi and
widths captures. Each gave output identical to HEAD.

It found nothing serious in:

- the capture lines, which `Capture.hs` writes as `runtable.py` and
  `transcribe.py` read them;
- webprobe's fence on the reads;
- the consistency of the TSVs;
- the packaging, which lists every TSV and fixture.

## T1. `width()` reads a failed read as a refusal

`refused(at, q)` in `tools/transcribe.py:715-716` is true for status
`error` too, though `Capture.hs` says an error "says nothing about the
address".

- **Scenario.** `(a, 2)` answers and the connection drops at `(a+1, 1)`.
  A one-register value with a neighbor then measures 2 wide and is
  transcribed as `FLOAT`. The reverse happens where `(a, 2)` fails and
  `(a, 1)` answers.
- The fixtures assert the defect: `tools/fixtures/widths.json` has 501 as
  `error`, `test_transcribe.test_width` expects 500 to be 2 wide, and
  `test/Capture.hs:205` says "two by a read that failed after it".
- No real widths capture holds an error, so the table is unaffected.

**Fix.** An error leaves the width unmeasured, and `transcribe.py` says so
rather than guessing. Correct the fixture's expectation with it.

## T2. `runtable.py` shows stale web values after a failed request

`read_web` skips a line with empty `responses` (`tools/runtable.py:99-100`).
`rps`, `motor`, `forecast`, `mode` and `info` then keep the last value read,
where a failed Modbus read shows `error`. The agent made every 6245 line
of the fixture after 12:00:12 an error: every later row showed 30.0 rps and
1.2 kW. The hold's `LevelUnread` goes to stderr only
(`app/web/Main.hs:327`), so the capture cannot tell either.

## T3. `mean74` averages what was sent, not what 74 read

`tools/runtable.py:44`, `75-81`, `199-204`.

- A `did-not-stick` is averaged at the value sent, though its detail gives
  what the register held.
- A `failed`, which "may have taken effect", is left out.
- A restart that resets 74 is invisible.
- In the fixture, 74 reads -0.50 and then 0.10 from 12:00:31 to 12:01:01,
  while `mean74` stays at -0.03, and `test_table` asserts exactly that.

## T4. Without the PDF, measured ranges pass for the manual's

`carried_manual` (`tools/transcribe.py:454-478`) carries `min` and `max` as
the TSV holds them, already narrowed or widened by the measured files.
Checked by the agent on a copy:

- widening 4122's measured minimum to -2 is refused without the PDF and
  taken with it;
- deleting 4122's row of measured ranges leaves 0 to Infinity in place
  without the PDF, with no evidence cited.

The same holds for a deleted row of `measured-enums.tsv`. So the identity
with and without the PDF that `table-transcription` states holds only while
the hand-written inputs stay as they are.

## T5 to T10. Nits

- **T5.** `test/Capture.hs:310` lists the drive's event kinds by hand and
  leaves out `retired`, which `Log.driveEntry` writes. `test_runtable.py`
  says `drive.jsonl` holds "an event of every kind", and it holds no
  `retired` line.
- **T6.** `--writes` (`runtable.py:132-140`) dates every time on the first
  read's day, so a run past midnight goes out of order, and `mean`'s
  `bisect` errs. `next_at` takes the first row's UTC offset, so `--to` is
  an hour off after a change of DST.
- **T7.** `tools/capture-dump` records the software from the web channel
  only (`:8-17`, `:71-80`). The `idm-dump` part's warning of other software
  goes to stderr, not into the capture, against `doc/software-versions.md:20-23`.
  Where both web parts fail, the capture stays a hidden
  `captures/.capture-dump-*`, though the header says it is kept and named.
- **T8.** On a refused PIN `webprobe.py:568-569` prints the greeting
  unredacted, which `Connection.hs:117` redacts.
- **T9.** `webprobe.py` catches only `KeyboardInterrupt` (`:581`), so on
  SIGTERM the walk so far is lost, though its docstring says an interrupted
  walk is written.
- **T10.** `transcribe.py:550` compares `read["patch"]` with `None` where
  `navigator-10-software.tsv` says `unknown`, which that file allows, so
  every scan would be refused.
