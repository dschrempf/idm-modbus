#!/usr/bin/env python3
"""Whether an entry sent while the level is Fachmann restarts its sixty minutes.

A one-off probe, kept beside its todo rather than in tools/: it sends the one
request IDM.Navigator.Web.Level refuses, the code of the hour at Fachmann.

    IDM_PIN=... python3 probe.py HOST > captures/navigator-10-levelprobe-SOFTWARE-YYYY-MM-DD-HHMM.jsonl

From Kunde only, on the software the table describes only:

1. enter Fachmann with the code of the controller's clock, as enterFachmann
   does, waiting for the hour to turn where it is that close;
2. --second minutes later, send the code again, at Fachmann;
3. read the level and the notices every --every seconds until the level falls
   back to Kunde, or --limit minutes after the second entry, where it leaves
   the level by acknowledging N2_USERLEVELACTIVE, as leaveFachmann does.

SIGINT, SIGTERM and SIGHUP leave the level too, where the probe's entry may
stand; the first of them ignores all three from then on.

Every line is JSON: `captured`, the local time to the millisecond, `event`,
`elapsed`, seconds since the first entry was sent, and the requests and their
responses, redacted as tools/webprobe.py redacts a webapi capture. Each read
also carries `userLevel` and `clock`, the controller's.

The websocket, the redaction and the matching of an answer to its request are
tools/webprobe.py's, imported rather than copied.
"""

import argparse
import json
import os
import re
import signal
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

# the repository, wherever under ai/ the note lies
REPO = next(p for p in Path(__file__).resolve().parents if (p / "tools" / "webprobe.py").exists())
sys.path.insert(0, str(REPO / "tools"))

import webprobe  # noqa: E402

# N2_CODE_ENTRY_EXPERT, codeEntrySetting of IDM.Navigator.Web.Level
CODE_ENTRY = "12503"
# userLevelNotice of IDM.Navigator.Web
LEVEL_NOTICE = "N2_USERLEVELACTIVE"
KUNDE, FACHMANN = 0, 2
# settleMicroseconds of IDM.Navigator.Web.Level
SETTLE_SECONDS = 1.0
# the pause between requests, paceIntervalMicroseconds of defaultPace
PAUSE_SECONDS = 0.5
# an answer's patience, pacePatienceMicroseconds of defaultPace
PATIENCE_SECONDS = 5.0
# statusForCode's margin: the pause and twice the patience
HOUR_MARGIN_SECONDS = PAUSE_SECONDS + 2 * PATIENCE_SECONDS

STATUS = {"controller": "status", "command": "overview"}
NOTIFICATIONS = {"controller": "notification", "command": "overview"}
SYSTEM_INFO = {"controller": "setting", "command": "detail", "data": {"settingId": webprobe.SYSTEM_INFO}}


class Interrupted(Exception):
    pass


def stamp():
    return datetime.now().astimezone().isoformat(timespec="milliseconds")


class Probe:
    def __init__(self, host, pin):
        self.host, self.pin = host, pin
        self.ws = None
        # monotonic time the first entry was sent, if it was
        self.first = None
        # whether an entry of the probe went out, or may have
        self.claimed = False

    def emit(self, event, **fields):
        line = {"captured": stamp(), "event": event}
        if self.first is not None:
            line["elapsed"] = round(time.monotonic() - self.first, 3)
        line.update(fields)
        print(json.dumps(line, ensure_ascii=False), flush=True)

    def connect(self):
        self.close()
        self.ws = webprobe.WebSocket(self.host, webprobe.PORT, f"/?auth_code={self.pin}")
        hello = self.ws.recv_text(time.monotonic() + 10.0)
        if hello is None or not json.loads(hello).get("authorized"):
            raise SystemExit(f"the controller did not authorize us: {hello}")

    def close(self):
        if self.ws is not None:
            self.ws.close()
            self.ws = None

    def collect(self, until, request=None):
        """The messages that arrive until the deadline, or until the answer
        to the request, which is last."""
        messages = []
        while (text := self.ws.recv_text(until)) is not None:
            message = webprobe.redact(json.loads(text))
            messages.append(message)
            if request is not None and webprobe.answers(request, message, True):
                break
        return messages

    def ask(self, request):
        """A read: the messages until its answer, and the answer, or None."""
        assert request["command"] in webprobe.READ_COMMANDS
        earlier = self.collect(time.monotonic())
        self.ws.send_text(json.dumps(request))
        messages = earlier + self.collect(time.monotonic() + PATIENCE_SECONDS, request)
        time.sleep(PAUSE_SECONDS)
        answer = next((m for m in reversed(messages) if webprobe.answers(request, m, True)), None)
        return messages, answer

    def save(self, request):
        """A save, whose answer is not known: what arrives for SETTLE_SECONDS."""
        earlier = self.collect(time.monotonic())
        self.ws.send_text(json.dumps(request))
        messages = earlier + self.collect(time.monotonic() + SETTLE_SECONDS)
        time.sleep(PAUSE_SECONDS)
        return messages

    def status(self, event, **fields):
        """Read the level and the controller's clock, and record them; the
        status payload, or None."""
        messages, answer = self.ask(STATUS)
        payload = (answer or {}).get("status")
        level = clock = None
        if isinstance(payload, dict):
            level = payload.get("userlevel")
            millis = payload.get("timestamp")
            if isinstance(millis, int):
                # milliseconds since 1970 as if local time were UTC
                clock = datetime.fromtimestamp(millis / 1000, timezone.utc).replace(tzinfo=None)
        self.emit(
            event,
            request=STATUS,
            responses=messages,
            userLevel=level,
            clock=clock.isoformat(timespec="seconds") if clock else None,
            **fields,
        )
        return level, clock

    def notices(self, event):
        messages, answer = self.ask(NOTIFICATIONS)
        self.emit(event, request=NOTIFICATIONS, responses=messages)
        current = ((answer or {}).get("notification") or {}).get("current") or []
        return [n for n in current if isinstance(n, dict)]

    def software(self):
        messages, answer = self.ask(SYSTEM_INFO)
        page = (answer or {}).get("settingDetail") or {}
        m = re.search(r"<td>Software Version</td><td>([^<]*)</td>", page.get("value", ""))
        version = m.group(1) if m else None
        self.emit("software", request=SYSTEM_INFO, responses=messages, software=version)
        return version

    def enter(self, event):
        """Send the code of the controller's clock, waiting for the hour to
        turn where it is that close; the level after."""
        level, clock = self.status(event + "-clock")
        if clock is None:
            raise RuntimeError("no clock to spell the code from")
        left = 3600 - (clock.minute * 60 + clock.second)
        if left <= HOUR_MARGIN_SECONDS:
            time.sleep(left)
            level, clock = self.status(event + "-clock")
        request = {
            "controller": "setting",
            "command": "save",
            "data": {"settingId": CODE_ENTRY, "value": fachmann_code(clock)},
        }
        self.claimed = True
        if self.first is None:
            self.first = time.monotonic()
        responses = self.save(request)
        self.emit(event, request=request, responses=responses, levelBefore=level)
        after, _ = self.status(event + "-after")
        self.notices(event + "-notices")
        return after

    def leave(self):
        """Acknowledge the level's notice, from Fachmann only; the level
        before, where it was not Fachmann, otherwise the level after. Only a
        level not read leaves the claim standing."""
        level, _ = self.status("leave-before")
        if level is None:
            return None
        if level != FACHMANN:
            self.claimed = False
            return level
        notice = next((n for n in self.notices("leave-notices") if n.get("textEnum") == LEVEL_NOTICE), None)
        if notice is None:
            self.emit("leave-refused", reason=f"Fachmann, but no {LEVEL_NOTICE} notice")
            self.claimed = False
            return level
        request = {
            "controller": "notification",
            "command": "save",
            "data": {"code": notice.get("code"), "remindMeLater": notice.get("quitType") == 2},
        }
        responses = self.save(request)
        self.emit("leave", request=request, responses=responses)
        after, _ = self.status("leave-after")
        if after is not None:
            self.claimed = False
        return after


def fachmann_code(clock):
    """fachmannCode of IDM.Navigator.Web.Level: the last digit of the hour,
    its first, and the last digits of the year, the month and the day, as a
    number."""
    h = clock.hour
    digits = [h % 10, h // 10, clock.year % 10, clock.month % 10, clock.day % 10]
    n = 0
    for d in digits:
        n = n * 10 + d
    return n


def run(probe, args):
    probe.connect()
    version = probe.software()
    if version is None or webprobe.web_version(version) != webprobe.described():
        raise SystemExit(f"the controller runs {version}, not the software the table describes; nothing sent")
    level, _ = probe.status("start")
    if level != KUNDE:
        raise SystemExit(
            f"user level {level}: the probe enters from Kunde only, so that it knows when the "
            "sixty minutes began; leave the level first (idm-web HOST --leave-fachmann)"
        )
    probe.notices("start-notices")

    if probe.enter("first-entry") != FACHMANN:
        raise SystemExit("the first entry did not take")

    second_at = probe.first + args.second * 60
    if poll_until(probe, args, second_at):
        probe.emit("ended", why="fell back before the second entry")
        return
    second = time.monotonic()
    after = probe.enter("second-entry")
    if after != FACHMANN:
        probe.emit("ended", why=f"user level {after} after the second entry")
        return

    if poll_until(probe, args, second + args.limit * 60):
        probe.emit("ended", why="fell back")
        return
    probe.emit("limit", why=f"{args.limit} min after the second entry")


def poll_until(probe, args, deadline):
    """Read the level and the notices every --every seconds until the
    deadline; whether it fell back to Kunde."""
    while time.monotonic() < deadline:
        time.sleep(max(0.0, min(args.every, deadline - time.monotonic())))
        try:
            level, _ = probe.status("poll")
            probe.notices("poll-notices")
        except (OSError, ConnectionError) as e:
            probe.emit("reconnect", error=f"{type(e).__name__}: {e}")
            probe.connect()
            continue
        if level == KUNDE:
            return True
    return False


def leave_at_exit(probe):
    """Leave the level where the probe's entry may stand, on a new connection
    where the first fails. Kunde read at once is read again after
    SETTLE_SECONDS: an entry the controller had not applied yet may still
    take."""
    if not probe.claimed:
        return
    for attempt in range(2):
        try:
            if attempt:
                probe.connect()
            if probe.leave() == KUNDE and attempt == 0:
                time.sleep(SETTLE_SECONDS)
                probe.claimed = True
                probe.leave()
            if not probe.claimed:
                return
        except (OSError, ConnectionError) as e:
            probe.emit("leave-failed", error=f"{type(e).__name__}: {e}")
    print("warning: the level was not left; idm-web HOST --leave-fachmann", file=sys.stderr)


def interrupt_on_signals():
    fired = [False]

    def handler(signum, _frame):
        if fired[0]:
            return
        fired[0] = True
        for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(s, signal.SIG_IGN)
        raise Interrupted(signal.Signals(signum).name)

    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("host")
    parser.add_argument("--second", type=float, default=20, help="minutes from the first entry to the second (20)")
    parser.add_argument("--every", type=float, default=30, help="seconds between reads of the level (30)")
    parser.add_argument("--limit", type=float, default=70, help="minutes after the second entry before the probe leaves the level (70)")
    args = parser.parse_args()
    pin = os.environ.get("IDM_PIN")
    if not pin:
        raise SystemExit("IDM_PIN is not set")
    probe = Probe(args.host, pin)
    interrupt_on_signals()
    try:
        run(probe, args)
    except Interrupted as e:
        probe.emit("interrupted", signal=str(e))
    except (Exception, KeyboardInterrupt) as e:
        probe.emit("error", error=f"{type(e).__name__}: {e}")
        raise
    finally:
        for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(s, signal.SIG_IGN)
        try:
            leave_at_exit(probe)
        finally:
            probe.close()


if __name__ == "__main__":
    main()
