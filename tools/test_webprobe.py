#!/usr/bin/env python3
"""Tests of `tools/webprobe.py`'s redaction.

    python3 tools/test_webprobe.py

`fixtures/redaction.json` holds a `message`, invented, with every kind of
thing that names the machine, and the `redacted` form of it. The test suite
checks the same pair against `redact` of IDM.Navigator.Web, so that the two
redactions stay in step.
"""

import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent

sys.path.insert(0, str(HERE))
import webprobe  # noqa: E402


class Redaction(unittest.TestCase):
    def test_fixture(self):
        pair = json.loads((HERE / "fixtures" / "redaction.json").read_text())
        self.assertEqual(webprobe.redact(pair["message"]), pair["redacted"])


if __name__ == "__main__":
    unittest.main()
