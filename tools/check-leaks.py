#!/usr/bin/env python3
"""Refuse what must not reach this public repository.

    tools/check-leaks.py staged          # the pre-commit hook: what a commit adds
    tools/check-leaks.py message FILE    # the commit-msg hook: its message
    tools/check-leaks.py history         # every commit and message; the suite `leaks`

The hooks are in tools/hooks/, which the development shell makes git's
`core.hooksPath`. The check is a heuristic: a person reads what it flags.

What it refuses, each in every mode but where said:

- What gitleaks finds with .gitleaks.toml: its own rules for secrets, a path
  into a home directory, an IP or MAC address but for loopback and the
  documentation ranges, an email address, a name in a private domain. The one
  email let through is the maintainer's of idm-modbus.cabal.
- The words of tools/leaks-words.toml, which point at the house rather than
  the controller, in what a commit adds and its message only, since the
  history's prose has them. `LEAKS_ACCEPT_WORDS=1` lets a commit through
  whose hits a person has read.
- A private term of the clone, which no allowlist lets through: the house's
  host names, addresses and MACs, its street, its people's names and the
  like, which a tracked file cannot list without publishing them. They are in
  `.git/info/private-terms`, where git cannot track them, one per line; a
  line that starts with `!` is a shell command whose output lines are terms,
  so that a term another private repository owns is derived from it rather
  than copied. Lines that start with `#` are comments. Without the file, the
  other checks run alone.
- A tracked file that an ignore rule covers, as `git add -f` makes one:
  `manual/`, `captures/`, `community/`, `CLAUDE.local.md` and whatever else
  .gitignore and .git/info/exclude name.
- An author or committer email other than the maintainer's.

gitleaks comes from the development shell, or else from nixpkgs through
`nix run`. Exit status: 0 clean, 1 refused, 2 the check itself failed.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

BASE = ".gitleaks.toml"
WORDS = "tools/leaks-words.toml"
CABAL = "idm-modbus.cabal"
ACCEPT_WORDS = "LEAKS_ACCEPT_WORDS"
PRIVATE_RULE = "private-term"
WORD_RULE_PREFIX = "word-"


class CheckFailed(Exception):
    """The check could not run, which is not a hit."""


@dataclass(frozen=True)
class Hit:
    where: str
    rule: str
    match: str

    def show(self):
        shown = "(a term of .git/info/private-terms)" if self.rule == PRIVATE_RULE else repr(self.match)
        return f"{self.where}: {self.rule}: {shown}"

    @property
    def word(self):
        return self.rule.startswith(WORD_RULE_PREFIX)


def git(*args, stdin=None):
    done = subprocess.run(["git", *args], check=False, input=stdin, capture_output=True, text=True)
    if done.returncode != 0:
        raise CheckFailed(f"git {' '.join(args)}: {done.stderr.strip()}")
    return done.stdout


def maintainer(root):
    """The one email address the repository publishes, as idm-modbus.cabal
    states it."""
    for line in (root / CABAL).read_text().splitlines():
        m = re.match(r"maintainer:\s*(\S+@\S+)\s*$", line)
        if m:
            return m.group(1)
    raise CheckFailed(f"{CABAL} states no maintainer")


def private_terms_path():
    return Path(git("rev-parse", "--git-common-dir").strip()).resolve() / "info" / "private-terms"


def read_terms(text, run=None):
    """The terms a private-terms file lists, its commands run by `run`."""
    run = run or run_command
    terms = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("!"):
            terms += [t.strip() for t in run(line[1:].strip()).splitlines()]
        else:
            terms.append(line)
    return [t for t in dict.fromkeys(terms) if t]


def run_command(command):
    done = subprocess.run(command, check=False, shell=True, capture_output=True, text=True)
    if done.returncode != 0:
        raise CheckFailed(f"a command of .git/info/private-terms failed: {done.stderr.strip()}")
    return done.stdout


MAC = re.compile(r"(?i)^[0-9a-f]{2}([:-][0-9a-f]{2}){5}$")


def term_pattern(term):
    """A Go regular expression that matches the term as a word, case aside;
    a MAC address whichever separator it is written with."""
    if MAC.match(term):
        return r"\b" + "[:-]".join(re.split("[:-]", term)) + r"\b"
    body = "".join("\\" + c if c.isascii() and not c.isalnum() else c for c in term)
    before = r"\b" if re.match(r"\w", term[0]) else ""
    after = r"\b" if re.match(r"\w", term[-1]) else ""
    return before + body + after


def config(root, base, terms, directory):
    """A gitleaks config of `base` and a rule for the private terms."""
    path = Path(directory) / "gitleaks.toml"
    lines = ["[extend]", f"path = {json.dumps(str(root / base))}"]
    if terms:
        regex = "(?i)(?:" + "|".join(term_pattern(t) for t in terms) + ")"
        if "'''" in regex:
            raise CheckFailed("a private term holds ''', which the config cannot quote")
        lines += [
            "",
            "[[rules]]",
            f'id = "{PRIVATE_RULE}"',
            'description = "A term of .git/info/private-terms"',
            f"regex = '''{regex}'''",
        ]
    path.write_text("\n".join(lines) + "\n")
    return path


def gitleaks_command():
    found = shutil.which("gitleaks")
    if found:
        return [found]
    if shutil.which("nix"):
        return ["nix", "run", "nixpkgs#gitleaks", "--"]
    raise CheckFailed("no gitleaks: enter the development shell, `nix develop`")


def gitleaks(mode_args, cfg, directory, stdin=None):
    """The findings of gitleaks, as its JSON report lists them."""
    report = Path(directory) / "report.json"
    command = gitleaks_command() + [
        *mode_args,
        "--no-banner",
        "--log-level=error",
        "--exit-code=0",
        f"--config={cfg}",
        "--report-format=json",
        f"--report-path={report}",
    ]
    done = subprocess.run(command, check=False, input=stdin, capture_output=True, text=True)
    if done.returncode != 0 or not report.exists():
        raise CheckFailed(f"gitleaks failed: {done.stderr.strip()}")
    return json.loads(report.read_text() or "[]")


def kept(findings, allowed_email):
    """The findings but the maintainer's address."""
    return [
        f
        for f in findings
        if not (f["RuleID"] == "email-address" and f["Secret"].lower() == allowed_email.lower())
    ]


def comment_char():
    try:
        c = git("config", "core.commentChar").strip()
    except CheckFailed:
        return "#"
    return "#" if c in ("", "auto") else c


def message_lines(text, comment):
    """The lines of a commit message that git keeps."""
    lines = []
    for line in text.splitlines():
        if line.startswith(f"{comment} ------------------------ >8"):
            break
        if not line.startswith(comment):
            lines.append(line)
    return lines


def tracked_ignored():
    return [
        Hit(path, "ignored-file", "tracked though an ignore rule covers it")
        for path in git("ls-files", "--cached", "--ignored", "--exclude-standard").splitlines()
    ]


def identity_hits(where, emails, allowed_email):
    return [
        Hit(where, "identity", email) for email in emails if email.lower() != allowed_email.lower()
    ]


def ident_email(ident):
    m = re.search(r"<([^>]*)>", ident)
    return m.group(1) if m else ident


def staged(root, terms, allowed, directory):
    hits = tracked_ignored()
    for var in ("GIT_AUTHOR_IDENT", "GIT_COMMITTER_IDENT"):
        hits += identity_hits(var, [ident_email(git("var", var))], allowed)
    cfg = config(root, WORDS, terms, directory)
    findings = gitleaks(["git", "--pre-commit", "--staged", str(root)], cfg, directory)
    hits += [
        Hit(f"{f['File']}:{f['StartLine']}", f["RuleID"], f["Match"]) for f in kept(findings, allowed)
    ]
    return hits


def message(root, terms, allowed, directory, path):
    lines = message_lines(Path(path).read_text(), comment_char())
    cfg = config(root, WORDS, terms, directory)
    findings = gitleaks(["stdin"], cfg, directory, stdin="\n".join(lines) + "\n")
    return [Hit(f"message:{f['StartLine']}", f["RuleID"], f["Match"]) for f in kept(findings, allowed)]


def history(root, terms, allowed, directory):
    hits = tracked_ignored()
    for line in git("log", "--all", "--format=%h %ae %ce").splitlines():
        commit, *emails = line.split()
        hits += identity_hits(f"commit {commit}", sorted(set(emails)), allowed)
    cfg = config(root, BASE, terms, directory)
    findings = gitleaks(["git", str(root)], cfg, directory)
    hits += [
        Hit(f"{f['Commit'][:7]} {f['File']}:{f['StartLine']}", f["RuleID"], f["Match"])
        for f in kept(findings, allowed)
    ]
    # Every message, a line each, so that a finding's line names its commit.
    origin = []
    text = []
    log = git("log", "--all", "--format=%h%x00%B%x00")
    for commit, body in zip(*[iter(log.split("\0")[:-1])] * 2):
        for n, line in enumerate(body.strip("\n").splitlines(), 1):
            origin.append(f"message of {commit.strip()}:{n}")
            text.append(line)
    findings = gitleaks(["stdin"], cfg, directory, stdin="\n".join(text) + "\n")
    hits += [Hit(origin[f["StartLine"] - 1], f["RuleID"], f["Match"]) for f in kept(findings, allowed)]
    return hits


def main(argv):
    arity = {"staged": 1, "message": 2, "history": 1}
    if not argv or arity.get(argv[0]) != len(argv):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    try:
        root = Path(git("rev-parse", "--show-toplevel").strip())
        os.chdir(root)
        allowed = maintainer(root)
        terms_file = private_terms_path()
        terms = []
        if terms_file.exists():
            terms = [t for t in read_terms(terms_file.read_text()) if t.lower() != allowed.lower()]
        elif argv[0] == "history":
            print(f"check-leaks: no {terms_file}, so no private terms", file=sys.stderr)
        with tempfile.TemporaryDirectory() as directory:
            if argv[0] == "staged":
                hits = staged(root, terms, allowed, directory)
            elif argv[0] == "message":
                hits = message(root, terms, allowed, directory, argv[1])
            else:
                hits = history(root, terms, allowed, directory)
    except CheckFailed as e:
        print(f"check-leaks: {e}", file=sys.stderr)
        return 2
    accept = os.environ.get(ACCEPT_WORDS) == "1"
    refused = [h for h in hits if not (h.word and accept)]
    accepted = [h for h in hits if h.word and accept]
    for h in accepted:
        print(f"check-leaks: accepted by {ACCEPT_WORDS}: {h.show()}", file=sys.stderr)
    if not refused:
        return 0
    print("check-leaks: refused, since this repository is public:", file=sys.stderr)
    for h in refused:
        print(f"  {h.show()}", file=sys.stderr)
    print(
        f"Remove it, or allow a hit that is no leak by its file and phrase in {BASE}"
        f" or {WORDS}; a word a person has read passes with {ACCEPT_WORDS}=1.",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
