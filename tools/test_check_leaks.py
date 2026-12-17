#!/usr/bin/env python3
"""Tests of the leak check's rules and of how `tools/check-leaks.py` reads
private terms and a commit message.

    python3 tools/test_check_leaks.py

The rules are run through gitleaks, as the check runs them on a message. A
sample that must hit is built from parts, so that this file passes the check
it tests.
"""

import importlib.util
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("check_leaks", HERE / "check-leaks.py")
cl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cl)

ROOT = HERE.parent


def rules(text, base=cl.BASE, terms=()):
    """The rules that hit the text, as the check runs them on a message."""
    with tempfile.TemporaryDirectory() as directory:
        cfg = cl.config(ROOT, base, list(terms), directory)
        findings = cl.gitleaks(["stdin"], cfg, directory, stdin=text + "\n")
    return sorted({f["RuleID"] for f in cl.kept(findings, cl.maintainer(ROOT))})


class Rules(unittest.TestCase):
    def hits(self, rule, *texts, **kw):
        for text in texts:
            with self.subTest(text=text):
                self.assertIn(rule, rules(text, **kw))

    def clean(self, *texts, **kw):
        for text in texts:
            with self.subTest(text=text):
                self.assertEqual(rules(text, **kw), [])

    def test_home_path(self):
        self.hits("home-path", "see " + "~" + "/notes", "in " + "/ho" + "me/someone/x")
        self.clean("the repository's doc/ and tools/")

    def test_ipv4(self):
        self.hits("ipv4-address", "at 172.16." + "5.4", "at 8.8." + "8.8", "at 10.1." + "2.3:502")
        self.clean(
            "loopback 127.0.0." + "1",
            "documentation 192.0.2." + "7 and 203.0.113." + "9",
            "version 2.0.2." + "0, netmask 255.255.255." + "0",
            "a value 21.5 and a version 20.24.2608",
        )

    def test_ipv6(self):
        self.hits("ipv6-address", "at fd12" + ":abcd:ef01::1", "at fe80" + "::1ff:fe23:4567")
        self.clean("at 2001:db8::" + "1", "a time 21:38:00", "x :: Int")

    def test_mac(self):
        self.hits("mac-address", "MAC 00:11:22:" + "33:44:55", "MAC 00-11-22-" + "33-44-55")
        self.clean("MAC 00:00:5e:00:" + "53:01", "MAC 02:00:5E:10:" + "00:01")

    def test_email(self):
        self.hits("email-address", "write to a.b" + "@" + "provider.de")
        self.clean(
            "write to someone" + "@" + "mail.example.org",
            "the maintainer, " + cl.maintainer(ROOT),
            "the identifier m42" + "@" + "0a1b",
        )

    def test_private_domain(self):
        self.hits("private-domain", "at nas" + ".lan now", "at pump" + ".home.arpa")
        self.clean("CLAUDE" + ".local.md", "`IDM.Modbus.TCP.Internal`")

    def test_secret(self):
        self.hits("github-pat", "token ghp_" + "aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3z5A")

    def test_words(self):
        self.hits("word-house", "the " + "router", "the " + "household's settings", base=cl.WORDS)
        self.clean("the " + "router", base=cl.BASE)
        self.clean("the house consumption", "the heat pump", base=cl.WORDS)

    def test_private_terms(self):
        terms = ["frobhost", "00:11:22:" + "33:44:66", "Main Street 1"]
        self.hits("private-term", "on FrobHost", "MAC 00-11-22-" + "33-44-66", "at main street 1", terms=terms)
        self.clean("frobhosts", "Main Street 12", terms=terms)


class Terms(unittest.TestCase):
    def test_read(self):
        text = "# a comment\n\nfrobhost\n! a command\nfrobhost\n"
        self.assertEqual(
            cl.read_terms(text, run=lambda c: "one\n\ntwo\n"),
            ["frobhost", "one", "two"],
        )

    def test_failed_command(self):
        with self.assertRaises(cl.CheckFailed):
            cl.read_terms("! exit 3")


class Message(unittest.TestCase):
    def test_lines(self):
        text = "fix: x\n\nbody\n# a comment\n# ------------------------ >8 ------------------------\ndiff\n"
        self.assertEqual(cl.message_lines(text, "#"), ["fix: x", "", "body"])


class Hook(unittest.TestCase):
    def test_message_mode(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "COMMIT_EDITMSG"
            path.write_text("docs: x\n\nthe " + "router\n")
            done = subprocess.run(
                ["python3", str(HERE / "check-leaks.py"), "message", str(path)],
                check=False,
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            self.assertEqual(done.returncode, 1, done.stderr)
            accepted = subprocess.run(
                ["python3", str(HERE / "check-leaks.py"), "message", str(path)],
                check=False,
                cwd=ROOT,
                capture_output=True,
                text=True,
                env={**os.environ, cl.ACCEPT_WORDS: "1"},
            )
            self.assertEqual(accepted.returncode, 0, accepted.stderr)


if __name__ == "__main__":
    unittest.main()
