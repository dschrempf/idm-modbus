#!/usr/bin/env python3
"""Tests of `tools/webprobe.py`'s redaction.

    python3 tools/test_webprobe.py

`fixtures/redaction.json` holds a `message`, invented, with every kind of
thing that names the machine, and the `redacted` form of it. The test suite
checks the same pair against `redact` of IDM.Navigator.Web, so that the two
redactions stay in step. A refused PIN's greeting is redacted as well, as
IDM.Navigator.Web.Connection redacts it.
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

    def test_refused_greeting(self):
        self.assertEqual(
            webprobe.refusal('{"authorized":false,"mac":"02:00:5E:10:00:01"}'),
            'the controller did not authorize us: {"authorized":false,"mac":"<redacted>"}',
        )
        self.assertIsNone(webprobe.refusal('{"authorized":true}'))


if __name__ == "__main__":
    unittest.main()
