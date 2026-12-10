#!/usr/bin/env python3
"""What a web write of the controller's clock, 4537 N2_SETDATETIME, does.

A one-off probe, kept beside its todo rather than in tools/: it sends a
`setting`/`save` of 4537, which nothing in the repository sends.

    IDM_PIN=... python3 probe.py HOST > captures/navigator-10-clockprobe-SOFTWARE-YYYY-MM-DD-HHMM.jsonl

From Kunde only, on the software the table describes only, with nobody at
the display:

1. read the offset of the controller's clock from the host's;
2. at Kunde, write the host's time as the web interface does, the local time
   with a literal `Z` (`yyyy-MM-ddTHH:mm:ss.SSS` + "Z", its
   idm-settings-datetimepicker), sent at the whole second it names; read the
   offset; write again, sent earlier by the offset the first left;
3. enter Fachmann as enterFachmann does, read the log N2_LOG_HISTORY;
4. --after seconds later, write the host's time plus --shift seconds; read
   the log again;
5. read the level every --every seconds until it falls back to Kunde, or
   --limit minutes after the entry, where it leaves the level;
6. write the host's time again, read the offset, and read every graph over
   the last three hours.

Where the first write leaves the controller more than two minutes off, it
writes the correction its offset names and stops.

On every exit the clock is written back where the probe shifted it, and the
level is left where the probe's entry may stand. SIGINT, SIGTERM and SIGHUP
are ignored from the first of them on.

The offset is the controller's clock less the host's local time. The status
`timestamp` counts whole seconds, so each read bounds it to an interval:
between the controller's second less the time the answer arrived and that
second plus one less the time the request was sent. `offset` intersects the
intervals of --reads reads.

Every line is JSON, as the level probe's are; the connection, the reads, the
entry and the leave are that probe's, imported.
"""

import argparse
import importlib.util
import json
import os
import signal
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
AI = next(p for p in HERE.parents if p.name == "ai")
LEVEL_PROBE = AI / "closed" / "done" / "2026-12-06-whether-an-entry-at-fachmann-restarts-the-sixty-minutes" / "probe.py"
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("levelprobe", LEVEL_PROBE)
level = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(level)
FACHMANN, KUNDE, STATUS, webprobe = level.FACHMANN, level.KUNDE, level.STATUS, level.webprobe
PAUSE_SECONDS, PATIENCE_SECONDS = level.PAUSE_SECONDS, level.PATIENCE_SECONDS

CLOCK_SETTING = "4537"
LOG_HISTORY = "4831"
CLOCK_DETAIL = {"controller": "setting", "command": "detail", "data": {"settingId": CLOCK_SETTING}}
LOG_DETAIL = {"controller": "setting", "command": "detail", "data": {"settingId": LOG_HISTORY}}
GRAPHS = {"controller": "graph", "command": "overview"}
# an offset past this after a write is a misread format, not a latency
MISREAD_SECONDS = 120
# a lead past this is no latency either
LEAD_BOUND_SECONDS = 2.0
# an offset within this counts as the clock set back, not shifted
SET_SECONDS = 5


def local_now():
    """The host's local time as seconds since 1970 as if it were UTC, the
    reckoning of the status `timestamp`."""
    t = time.time()
    return t + datetime.fromtimestamp(t).astimezone().utcoffset().total_seconds()


def as_value(local_seconds):
    """The value the web interface saves: the local time and a literal Z."""
    return datetime.fromtimestamp(local_seconds, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


class ClockProbe(level.Probe):
    def __init__(self, host, pin):
        super().__init__(host, pin)
        # whether a write of the probe may have left the clock off
        self.shifted = False
        # what to send earlier than the second a write names
        self.lead = 0.0
        # what the controller adds to a value it is sent, where it misreads it
        self.misread = 0

    def timed(self, request):
        """A read, and the host's local time it was sent and its answer came."""
        assert request["command"] in webprobe.READ_COMMANDS
        earlier = self.collect(time.monotonic())
        sent = local_now()
        self.ws.send_text(json.dumps(request))
        messages = earlier + self.collect(time.monotonic() + PATIENCE_SECONDS, request)
        received = local_now()
        time.sleep(PAUSE_SECONDS)
        answer = next((m for m in reversed(messages) if webprobe.answers(request, m, True)), None)
        return messages, answer, sent, received

    def read(self, event, request):
        messages, answer = self.ask(request)
        self.emit(event, request=request, responses=messages)
        return answer

    def offset(self, event, reads):
        """The offset of the controller's clock, bounded by the reads: the
        bounds and the level of the last read."""
        lo, hi, level_ = float("-inf"), float("inf"), None
        for _ in range(reads):
            messages, answer, sent, received = self.timed(STATUS)
            payload = (answer or {}).get("status") or {}
            millis = payload.get("timestamp")
            level_ = payload.get("userlevel")
            fields = {"sent": round(sent, 3), "received": round(received, 3), "userLevel": level_}
            if isinstance(millis, int):
                clock = millis / 1000
                lo, hi = max(lo, clock - received), min(hi, clock + 1 - sent)
                fields["timestamp"] = millis
            self.emit(event + "-read", request=STATUS, responses=messages, **fields)
        bounds = {"low": round(lo, 3), "high": round(hi, 3), "middle": round((lo + hi) / 2, 3)}
        self.emit(event, offset=bounds, consistent=lo <= hi)
        return (lo + hi) / 2, level_

    def write_clock(self, event, shift=0):
        """Set the clock to the host's time plus the shift: send the next
        whole second but one, self.lead before it."""
        target = int(local_now()) + 2
        value = as_value(target + shift + self.misread)
        request = {"controller": "setting", "command": "save", "data": {"settingId": CLOCK_SETTING, "value": value}}
        time.sleep(max(0.0, target - self.lead - local_now()))
        self.shifted = True
        sent = local_now()
        responses = self.save(request)
        self.emit(event, request=request, responses=responses, sent=round(sent, 3), lead=round(self.lead, 3), shift=shift)

    def set_and_measure(self, event, reads, shift=0):
        self.write_clock(event, shift)
        self.read(event + "-detail", CLOCK_DETAIL)
        self.notices(event + "-notices")
        offset, _ = self.offset(event + "-offset", reads)
        if abs(offset) < SET_SECONDS:
            self.shifted = False
        return offset - shift


def run(probe, args):
    probe.connect()
    version = probe.software()
    if version is None or webprobe.web_version(version) != webprobe.described():
        raise SystemExit(f"the controller runs {version}, not the software the table describes; nothing sent")
    level_, _ = probe.status("start")
    if level_ != KUNDE:
        raise SystemExit(f"user level {level_}: the probe begins at Kunde only; idm-web HOST --leave-fachmann")
    probe.notices("start-notices")
    probe.read("start-detail", CLOCK_DETAIL)
    probe.offset("start-offset", args.reads)

    # at Kunde: the web interface's format, then the latency
    error = probe.set_and_measure("first-write", args.reads)
    if abs(error) > MISREAD_SECONDS:
        probe.misread = -round(error / 60) * 60
        probe.emit("misread", misread=probe.misread)
        probe.set_and_measure("misread-write", args.reads)
        raise SystemExit(f"the controller misread the value by {error:.0f} s; corrected, and stopped")
    if abs(error) > SET_SECONDS:
        raise SystemExit(f"the clock is {error:.1f} s off after the write: it did not take; stopped")
    probe.lead = max(-LEAD_BOUND_SECONDS, min(LEAD_BOUND_SECONDS, -error))
    error = probe.set_and_measure("second-write", args.reads)
    if abs(error) < 1.0:
        probe.lead -= error

    # at Fachmann: whether a shift moves the end of the level
    if probe.enter("entry") != FACHMANN:
        raise SystemExit("the entry did not take")
    probe.read("entry-log", LOG_DETAIL)
    time.sleep(max(0.0, probe.first + args.after - time.monotonic()))
    probe.set_and_measure("shift-write", args.reads, args.shift)
    probe.read("shift-log", LOG_DETAIL)

    deadline = probe.first + args.limit * 60
    fell_back = level.poll_until(probe, args, deadline)
    probe.emit("fell-back" if fell_back else "limit")
    if not fell_back:
        level.leave_at_exit(probe)

    restore(probe, args)
    overview = probe.read("graphs", GRAPHS)
    ids = sorted({g["id"] for gs in webprobe.find_all(overview or {}, "graphs") for g in gs})
    for graph_id in ids:
        probe.read("graph", {"controller": "graph", "command": "detail", "data": {"id": graph_id, "fromSecs": 3 * 3600, "stepSecs": 0}})


def restore(probe, args):
    probe.set_and_measure("restore-write", args.reads)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("host")
    parser.add_argument("--reads", type=int, default=16, help="status reads that bound an offset (16)")
    parser.add_argument("--after", type=float, default=60, help="seconds from the entry to the shift (60)")
    parser.add_argument("--shift", type=int, default=180, help="seconds the clock is set ahead at Fachmann (180)")
    parser.add_argument("--every", type=float, default=15, help="seconds between reads of the level (15)")
    parser.add_argument("--limit", type=float, default=70, help="minutes after the entry before the probe leaves the level (70)")
    args = parser.parse_args()
    pin = os.environ.get("IDM_PIN")
    if not pin:
        raise SystemExit("IDM_PIN is not set")
    probe = ClockProbe(args.host, pin)
    level.interrupt_on_signals()
    try:
        run(probe, args)
    except level.Interrupted as e:
        probe.emit("interrupted", signal=str(e))
    except (Exception, KeyboardInterrupt) as e:
        probe.emit("error", error=f"{type(e).__name__}: {e}")
        raise
    finally:
        for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(s, signal.SIG_IGN)
        try:
            if probe.shifted:
                for attempt in range(2):
                    try:
                        if attempt:
                            probe.connect()
                        restore(probe, args)
                        break
                    except (OSError, ConnectionError) as e:
                        probe.emit("restore-failed", error=f"{type(e).__name__}: {e}")
                if probe.shifted:
                    print("warning: the clock may stand shifted; set it again", file=sys.stderr)
            level.leave_at_exit(probe)
        finally:
            probe.close()


if __name__ == "__main__":
    main()
