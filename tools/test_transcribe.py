#!/usr/bin/env python3
"""Tests of how `tools/transcribe.py` reads a scan and a widths capture.

    python3 tools/test_transcribe.py

`fixtures/scan.json` and `fixtures/widths.json` are what `idm-dump --json`
and `idm-dump --widths` write for a handful of reads; the test suite checks
that they are, against `scanCapture` and `widthsCapture`. The scan holds a
value, a code, the redacted myiDM identifier, a refusal, a NaN and an error,
on the software it records; the widths capture a value two registers wide,
one one register wide, and the myiDM identifier, whose width a read that
failed leaves unmeasured, on a software that was not read.
"""

import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "fixtures"

sys.path.insert(0, str(HERE))
import transcribe  # noqa: E402


def load(name):
    path = FIXTURES / name
    return path, json.loads(path.read_text())


def recorded(capture):
    """The software the capture records, as data/navigator-10-software.tsv
    states one."""
    s = capture["software"]
    return {"series": 20, "major": s["major"], "minor": s["minor"], "patch": s["patch"]}


class Scan(unittest.TestCase):
    def test_observed(self):
        path, scan = load("scan.json")
        entries = transcribe.modbus_entries(path, scan, recorded(scan))
        self.assertEqual(
            transcribe.observed_of(entries),
            {1000: "present", 1005: "present", 500: "present", 1010: "absent", 1012: "present", 1014: None},
        )

    def test_other_software(self):
        path, scan = load("scan.json")
        other = recorded(scan) | {"patch": scan["software"]["patch"] + 1}
        with self.assertRaises(SystemExit):
            transcribe.modbus_entries(path, scan, other)


class Widths(unittest.TestCase):
    def test_unread_software(self):
        path, widths = load("widths.json")
        with self.assertRaisesRegex(SystemExit, "could not be read"):
            transcribe.modbus_entries(path, widths, {"series": 20, "major": 0, "minor": 0, "patch": 0})

    def test_width(self):
        _, widths = load("widths.json")
        reads = transcribe.reads_of(widths["entries"])
        self.assertEqual({a: transcribe.width(reads, a) for a in (1000, 1074, 500)}, {1000: 2, 1074: 1, 500: None})
        self.assertEqual(transcribe.failed_width_reads(reads, 500), ["1 at 501"])

    def test_failed_read(self):
        """A read that failed neither answers nor refuses, wherever it is."""
        def reads(**status):
            at = {"one": (10, 1), "two": (10, 2), "next": (11, 1)}
            return {at[k]: {"status": v} for k, v in status.items()}

        self.assertEqual(transcribe.width(reads(one="exception", two="ok", next="error"), 10), None)
        self.assertEqual(transcribe.width(reads(one="ok", two="error", next="exception"), 10), None)
        # where the others decide, a failed read does not hide the width
        self.assertEqual(transcribe.width(reads(one="error", two="ok", next="exception"), 10), 2)
        self.assertEqual(transcribe.width(reads(one="ok", two="error", next="ok"), 10), 1)


if __name__ == "__main__":
    unittest.main()
