#!/usr/bin/env python3
"""Tests of `tools/runtable.py`, on the hand-written captures in `tools/fixtures/`.

    python3 tools/test_runtable.py

`fixtures/drive.jsonl` is a drive file with an event of every kind
`idm-drive` writes, its `write` events `confirmed`, `did-not-stick`,
`read-back-failed` and `failed`, and `test_acknowledged` takes every outcome;
`watch.jsonl`, `write.log` and `webwatch.jsonl` are a watch, a `drivepv.py`
write log and a webwatch with level lines. Where `captures/` holds write
logs, or the directory `RUNTABLE_CAPTURES` names, a last test runs each with
the watch it belongs to, once as a write log and once recast as a drive
file's `write` events, and asks for the same table.
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "fixtures"
RUNTABLE = HERE / "runtable.py"
CAPTURES = Path(os.environ.get("RUNTABLE_CAPTURES", HERE.parent / "captures"))

sys.path.insert(0, str(HERE))
import runtable  # noqa: E402


def run(*args):
    p = subprocess.run([sys.executable, str(RUNTABLE), *map(str, args)], capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


def table(text):
    """A table written with runs of spaces between cells, as runtable writes it with tabs."""
    return "".join("\t".join(line.split()) + "\n" for line in text.strip().splitlines())


def as_drive(watch, log, out):
    """The watch with the 74 writes of a `drivepv.py` log appended as a drive file's `write` events."""
    reads, _ = runtable.read_watch(watch)
    with open(out, "w") as f:
        begin = {"time": reads[0][0].isoformat(timespec="milliseconds"), "event": "begin", "pid": 4242, "schedule": "schedules/example.toml", "text": ""}
        f.write(json.dumps(begin) + "\n")
        f.write(Path(watch).read_text())
        for t, v in runtable.read_writes(log, reads[0][0]):
            event = {"time": t.isoformat(timespec="milliseconds"), "event": "write", "address": 74, "value": v, "outcome": "confirmed", "detail": None}
            f.write(json.dumps(event) + "\n")


class Drive(unittest.TestCase):
    def test_table(self):
        # The read of 4122 failed at 12:00:31, and every read at 12:00:51,
        # where the session did not open. The round of 12:00:41 came late,
        # so the link retired its idle session for a new one; its export was
        # clamped, and its write failed after it went out, so the mean is
        # unknown from then. The mean of 74 is of what it held: -0.50 read
        # at 12:00:01.0, 2.00 written at 01.6, 0.10 written at 11.6, -0.50
        # read back at 21.6 from a write of -0.03 that did not stick.
        # 12:00:11.4: (0.2 s * -0.5 + 9.8 s * 2.0) / 10 s = 1.95;
        # 12:00:21.4: (0.2 s * 2.0 + 9.8 s * 0.1) / 10 s = 0.14;
        # 12:00:31.4: (0.2 s * 0.1 + 9.8 s * -0.5) / 10 s = -0.49.
        # The round of 12:01:01 was read in an outage, and not stepped.
        code, out, _ = run(FIXTURES / "drive.jsonl", "--mean", "10")
        self.assertEqual(code, 0)
        self.assertEqual(
            out,
            table(
                """
                time      74     1100  4122  mean74  export  written
                12:00:01  -0.50  0     0.00  -       -       -
                12:00:11  2.00   1     1.85  1.95    0.15    0.10
                12:00:21  0.10   1     2.03  0.14    -0.03   -0.03
                12:00:31  -0.50  1     error -0.49   -       -
                12:00:41  -0.50  1     2.20  -0.50   -0.20   -0.10
                12:00:51  error  error error -       -       -
                12:01:01  0.10   0     0.00  -       -       -
                12:01:11  0.10   0     0.00  0.10    -       -
                """
            ),
        )

    def test_acknowledged(self):
        # A write that did not stick holds what it read back, -0.5; one that
        # failed after it went out holds what no one knows.
        t = datetime.fromisoformat("2026-11-10T12:00:00+01:00")
        details = {
            "did-not-stick": "0000bf00",
            "read-back-failed": "DeviceException ServerDeviceFailure",
            "refused": "OutOfRange",
            "failed": "Ended NoAnswer; the request went out and may have taken effect",
            "unsent": "Unsent NoAnswer; nothing was sent",
        }
        events = [
            (t, {"event": "write", "address": 74, "value": float(i), "outcome": o.replace("unsent", "failed"), "detail": details.get(o)})
            for i, o in enumerate(["confirmed", "did-not-stick", "unconfirmed", "read-back-failed", "refused", "failed", "unsent"])
        ]
        events.append((t, {"event": "write", "address": 88, "value": 9.0, "outcome": "confirmed", "detail": None}))
        events.append((t, {"event": "export", "pv": 2.0, "draw": 1.0, "export": 1.0, "written": 0.1}))
        self.assertEqual([v for _, v in runtable.drive_writes(events)], [0.0, -0.5, 2.0, 3.0, None])

    def test_read_without_write(self):
        # Without the failed write, the mean at 12:01:01.4 takes the 0.10
        # that 74 read at 01.0 though no write set it, as after a restart:
        # (9.6 s * -0.5 + 0.4 s * 0.1) / 10 s = -0.48; at 12:01:11.4 it holds
        # 0.10 throughout.
        with tempfile.TemporaryDirectory() as d:
            drive = Path(d) / "drive.jsonl"
            lines = (FIXTURES / "drive.jsonl").read_text().splitlines(keepends=True)
            drive.write_text("".join(line for line in lines if '"outcome": "failed"' not in line))
            _, out, _ = run(drive, "--mean", "10")
        self.assertEqual([r.split("\t")[4] for r in out.splitlines()[5:]], ["-0.50", "-0.50", "-0.48", "0.10"])

    def test_refused(self):
        # A read the controller refused shows `exception`, not the value
        # before it, and the mean of 74 takes only the reads that answered.
        with tempfile.TemporaryDirectory() as d:
            watch = Path(d) / "watch.jsonl"
            lines = (FIXTURES / "watch.jsonl").read_text().splitlines()
            refused = json.loads(lines[2])
            refused.update(status="exception", exception=2, raw=None, value=None)
            lines[2] = json.dumps(refused)
            watch.write_text("\n".join(lines) + "\n")
            _, out, _ = run(watch, "--mean", "20")
        rows = [r.split("\t") for r in out.splitlines()]
        self.assertEqual(rows[2][:2], ["12:00:10", "exception"])
        self.assertEqual(rows[3][3], "-0.46")

    def test_last(self):
        _, out, _ = run(FIXTURES / "drive.jsonl", "--mean", "10", "--last")
        self.assertEqual(out.splitlines()[1:], ["12:01:11\t0.10\t0\t0.00\t0.10\t-\t-"])

    def test_range(self):
        _, out, _ = run(FIXTURES / "drive.jsonl", "--mean", "10", "--from", "12:00:11", "--to", "12:00:21")
        self.assertEqual([r.split("\t")[0] for r in out.splitlines()[1:]], ["12:00:11", "12:00:21"])

    def test_range_past_midnight(self):
        # The watch moved to begin at 23:59:40; a single-digit hour is a time
        # too.
        with tempfile.TemporaryDirectory() as d:
            watch = Path(d) / "watch.jsonl"
            with watch.open("w") as f:
                for line in (FIXTURES / "watch.jsonl").read_text().splitlines():
                    r = json.loads(line)
                    t = datetime.fromisoformat(r["time"]) + timedelta(hours=11, minutes=59, seconds=40)
                    r["time"] = t.isoformat(timespec="milliseconds")
                    f.write(json.dumps(r) + "\n")
            _, out, _ = run(watch, "--from", "23:59:50", "--to", "0:00:10")
            code, _, err = run(watch, "--from", "noon")
        self.assertEqual([r.split("\t")[0] for r in out.splitlines()[1:]], ["23:59:50", "00:00:00", "00:00:10"])
        self.assertEqual(code, 2)
        self.assertIn("--from", err)

    def test_no_writes_log(self):
        code, _, err = run(FIXTURES / "drive.jsonl", "--writes", FIXTURES / "write.log")
        self.assertEqual(code, 2)
        self.assertIn("--writes", err)


class Level(unittest.TestCase):
    def test_table(self):
        # Fallen back at 12:00:22, renewed at 12:00:52 where someone else
        # entered it; fallen back at 12:01:02, a failed entry at 12:01:12, one that failed with an error
        # at 12:01:32, entered at 12:01:42 and left at 12:01:52. 10263
        # answers at customer level, 6245 does not.
        code, out, _ = run(FIXTURES / "watch.jsonl", "--web", FIXTURES / "webwatch.jsonl", "--writes", FIXTURES / "write.log", "--mean", "20")
        self.assertEqual(code, 0)
        rows = [r.split("\t") for r in out.splitlines()]
        self.assertEqual(rows[0], ["time", "74", "4122", "mean74", "level", "rps", "motor", "forecast"])
        self.assertEqual(
            [(r[0], r[4], r[5], r[6]) for r in rows[1:]],
            [
                ("12:00:00", "-", "-", "-"),
                ("12:00:10", "Installer (2)", "30.0", "1.2"),
                ("12:00:20", "Installer (2)", "32.0", "1.3"),
                ("12:00:30", "Customer (0)", "-", "-"),
                ("12:00:40", "Customer (0)", "-", "-"),
                ("12:00:50", "Customer (0)", "-", "-"),
                ("12:01:00", "Installer (2)", "34.0", "1.4"),
                ("12:01:10", "Customer (0)", "-", "-"),
                ("12:01:20", "Customer (0)", "-", "-"),
                ("12:01:30", "Customer (0)", "-", "-"),
                ("12:01:40", "-", "-", "-"),
                ("12:01:50", "Installer (2)", "36.0", "1.5"),
                ("12:02:00", "Customer (0)", "-", "-"),
            ],
        )
        self.assertEqual({r[7] for r in rows[2:]}, {"1.5"})

    def test_without_level_lines(self):
        # A webwatch from before the level lines: no level column, and 6245's
        # last answer stands, as it always has.
        with tempfile.TemporaryDirectory() as d:
            web = Path(d) / "webwatch.jsonl"
            lines = (FIXTURES / "webwatch.jsonl").read_text().splitlines(keepends=True)
            web.write_text("".join(line for line in lines if '"level"' not in line))
            _, out, _ = run(FIXTURES / "watch.jsonl", "--web", web)
        rows = [r.split("\t") for r in out.splitlines()]
        self.assertEqual(rows[0], ["time", "74", "4122", "mean74", "rps", "motor", "forecast"])
        self.assertEqual(rows[4][4:6], ["32.0", "1.3"])

    def test_failed_request(self):
        # The requests of 6245 and 10263 at 12:00:13 failed, at installer
        # level: the round of 12:00:20 shows `error` for what they ask, not
        # the answers of 12:00:03, and 10263's next answer stands again.
        with tempfile.TemporaryDirectory() as d:
            web = Path(d) / "webwatch.jsonl"
            lines = (FIXTURES / "webwatch.jsonl").read_text().splitlines()
            for i in (3, 4):
                failed = json.loads(lines[i])
                failed.update(error="nothing sent: no answer in time", responses=[])
                lines[i] = json.dumps(failed)
            web.write_text("\n".join(lines) + "\n")
            _, out, _ = run(FIXTURES / "watch.jsonl", "--web", web)
        rows = [r.split("\t") for r in out.splitlines()]
        self.assertEqual(rows[3][:1] + rows[3][4:], ["12:00:20", "Installer (2)", "error", "error", "error"])
        self.assertEqual(rows[4][:1] + rows[4][4:], ["12:00:30", "Customer (0)", "-", "-", "1.5"])

    def test_failed_reason(self):
        # A failed request of the heat pump's state leaves its mode and info
        # unknown.
        with tempfile.TemporaryDirectory() as d:
            web = Path(d) / "webwatch.jsonl"
            line = {"captured": "2026-11-10T12:00:03.000+01:00", "error": "not connected", "request": {"command": "overview", "controller": "system", "data": None}, "responses": [], "software": None}
            web.write_text(json.dumps(line) + "\n")
            self.assertEqual([(f, v) for _, f, v in runtable.read_web(web)], [("mode", "error"), ("info", "error")])

    def test_installer(self):
        self.assertTrue(runtable.installer("Installer (2)"))
        self.assertTrue(runtable.installer("Fachmann (2)"))
        self.assertFalse(runtable.installer("Customer (0)"))
        self.assertFalse(runtable.installer("Kunde (0)"))
        self.assertFalse(runtable.installer("1"))
        self.assertFalse(runtable.installer(None))


class Writes(unittest.TestCase):
    def same_table(self, watch, log, *args):
        with tempfile.TemporaryDirectory() as d:
            drive = Path(d) / "drive.jsonl"
            as_drive(watch, log, drive)
            old = run(watch, "--writes", log, *args)
            new = run(drive, *args)
        self.assertEqual(old[0], 0)
        self.assertEqual(old, new)

    def test_log_and_drive_agree(self):
        self.same_table(FIXTURES / "watch.jsonl", FIXTURES / "write.log", "--mean", "20")

    def test_reads_of_74_without_writes(self):
        _, out, _ = run(FIXTURES / "watch.jsonl", "--mean", "20")
        self.assertEqual([r.split("\t")[3] for r in out.splitlines()[1:6]], ["-", "-", "0.29", "0.99", "0.74"])

    @unittest.skipUnless(any(CAPTURES.glob("navigator-10-write-*.log")), f"no write logs in {CAPTURES}")
    def test_captures(self):
        # Each write log with the watch begun last before it on its day.
        watches = sorted(CAPTURES.glob("navigator-10-watch-*.jsonl"))
        for log in sorted(CAPTURES.glob("navigator-10-write-*.log")):
            stamp = log.stem.removeprefix("navigator-10-write-")
            day = stamp.rsplit("-", 1)[0]
            before = [w for w in watches if w.stem.removeprefix("navigator-10-watch-") <= stamp and day in w.stem]
            if not before or "wrote" not in log.read_text():
                continue
            with self.subTest(log=log.name):
                self.same_table(before[-1], log)


if __name__ == "__main__":
    unittest.main()
