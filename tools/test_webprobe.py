#!/usr/bin/env python3
"""Tests of `tools/webprobe.py`'s redaction, and of a walk SIGTERM stops.

    python3 tools/test_webprobe.py

`fixtures/redaction.json` holds a `message`, invented, with every kind of
thing that names the machine, and the `redacted` form of it. The test suite
checks the same pair against `redact` of IDM.Navigator.Web, so that the two
redactions stay in step. A refused PIN's greeting is redacted as well, as
IDM.Navigator.Web.Connection redacts it.

A walk that SIGTERM stops is written as far as it went, as one SIGINT stops
is; the controller is a fake that greets, answers nothing, and has the
process sent SIGTERM at the second request.
"""

import contextlib
import io
import json
import os
import signal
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


class Terminating:
    """A controller that sends SIGTERM to this process at the second request."""

    def __init__(self, host, port, path):
        self.greeted = False
        self.sent = 0

    def recv_text(self, deadline):
        if self.greeted:
            return None
        self.greeted = True
        return '{"authorized":true}'

    def send_text(self, text):
        self.sent += 1
        if self.sent == 2:
            os.kill(os.getpid(), signal.SIGTERM)

    def close(self):
        pass


class Sigterm(unittest.TestCase):
    def setUp(self):
        self.disposition = signal.getsignal(signal.SIGTERM)
        self.socket = webprobe.WebSocket
        webprobe.WebSocket = Terminating

    def tearDown(self):
        signal.signal(signal.SIGTERM, self.disposition)
        webprobe.WebSocket = self.socket

    def test_walk_is_written(self):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            with self.assertRaises(SystemExit) as exit:
                webprobe.main("host", "pin")
        self.assertEqual(exit.exception.code, 1)
        capture = json.loads(out.getvalue())
        self.assertEqual(len(capture["entries"]), 1)
        self.assertEqual(capture["incomplete"]["error"], "KeyboardInterrupt: SIGTERM")
        self.assertIsNotNone(capture["incomplete"]["request"])
        self.assertEqual(signal.getsignal(signal.SIGTERM), signal.SIG_IGN)


if __name__ == "__main__":
    unittest.main()
