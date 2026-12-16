#!/usr/bin/env python3
"""Tests of how `tools/transcribe.py` reads a scan, a widths and a webapi capture,
and how it carries the manual over without the PDF.

    python3 tools/test_transcribe.py

`fixtures/scan.json` and `fixtures/widths.json` are what `idm-dump --json`
and `idm-dump --widths` write for a handful of reads; the test suite checks
that they are, against `scanCapture` and `widthsCapture`. The scan holds a
value, a code, the redacted myiDM identifier, a refusal, a NaN and an error,
on the software it records; the widths capture a value two registers wide,
one one register wide, and the myiDM identifier, whose width a read that
failed leaves unmeasured, on a software that was not read.

`fixtures/webapi.json` is what `idm-web --walk` writes for a walk of a fake
backend, which the test suite checks it is: the software's page, a settings
tree of a menu, a closed menu, a control and a value, and in the menu the
register page, the log, refused, and a value of the parameter list.
"""

import json
import sys
import tempfile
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

    def test_incomplete(self):
        path, scan = load("scan.json")
        stopped = scan | {"incomplete": {"request": 1014, "error": "interrupted by SIGTERM"}}
        with self.assertRaisesRegex(SystemExit, "stopped before its end"):
            transcribe.modbus_entries(path, stopped, recorded(scan))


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


class Webapi(unittest.TestCase):
    software = {"series": 20, "major": 24, "minor": 2608, "patch": None}

    def test_entries(self):
        path, webapi = load("webapi.json")
        frames = transcribe.webapi_entries(path, webapi, self.software)
        self.assertEqual(transcribe.system_info_version(frames), webapi["software"])
        self.assertEqual(
            [d["id"] for d in transcribe.setting_details(frames)], ["4754", "20", "22", "13"]
        )
        self.assertIn("<td>1000</td>", transcribe.gltmon_page(frames))

    def test_other_software(self):
        path, webapi = load("webapi.json")
        with self.assertRaises(SystemExit):
            transcribe.webapi_entries(path, webapi, self.software | {"minor": 2609})

    def test_incomplete(self):
        path, webapi = load("webapi.json")
        stopped = webapi | {"incomplete": {"request": {"command": "overview"}, "error": "interrupted by SIGTERM"}}
        with self.assertRaisesRegex(SystemExit, "stopped before its end"):
            transcribe.webapi_entries(path, stopped, self.software)

    def test_part(self):
        path, webapi = load("webapi.json")
        part = webapi | {"below": ["10256", "10151"]}
        with self.assertRaisesRegex(SystemExit, "below 10256, 10151, not the whole tree"):
            transcribe.webapi_entries(path, part, self.software)

    def test_settings(self):
        path, webapi = load("webapi.json")
        frames = webapi["entries"]
        transcribe.check_settings(path, {"21": "N2_SERVICE_INFO", "13": "N2_LOGFREQ"}, frames)
        with self.assertRaisesRegex(SystemExit, "does not reach 99"):
            transcribe.check_settings(path, {"99": "N2_NOWHERE"}, frames)
        with self.assertRaisesRegex(SystemExit, "names 13"):
            transcribe.check_settings(path, {"13": "N2_OTHER"}, frames)


class WithoutTheManual(unittest.TestCase):
    def test_carried_as_printed(self):
        """A row's range and the codes as the manual prints them, not as
        the measured files changed them, so that those apply anew."""
        row = {
            "address": "1005", "datatype": "UCHAR", "access": "RW",
            "persistence": "eeprom", "name": "Betriebsart System",
            "parameter": "SYSMODE", "min": "-1", "max": "5",
            "printedmin": "0", "printedmax": "5", "default": "1", "unit": "",
            "scale": "enumeration", "source": "manual", "observed": "present",
        }
        with tempfile.TemporaryDirectory() as d:
            enums = Path(d) / "enums.tsv"
            enums.write_text(
                "address\tcode\tlabel\tsource\n"
                "1005\t-1\tAus\tmeasured\n"
                "1005\t0\tStandby\tmanual\n"
            )
            registers, labels = transcribe.carried_manual({1005: row}, enums)
        self.assertEqual((registers[1005]["min"], registers[1005]["max"]), ("0", "5"))
        self.assertEqual(labels, {(1005, 0): "Standby"})


if __name__ == "__main__":
    unittest.main()
