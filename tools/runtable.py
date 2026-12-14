#!/usr/bin/env python3
"""Line up a run's captures by time: what was written, what the controller read, what it did.

One row per round of an `idm-dump --watch`: every address the watch reads,
the mean of 74 over the window the controller averages it over (`PV011`, 2
minutes by default), and, given a webwatch of 6245 and 10263, the
compressor's speed and motor power and the PV page's forecast. A webwatch
with `--reason` adds the heat pump's `operationMode` and the bits of its
`info`, joined by `+`, whose names per mode `IDM.Navigator.Web` states. A
webwatch with level lines, from `idm-web --watch --installer`, adds the user
level each round was read at, `-` after an entry that failed with an
error; in a round not known to be at installer level, 6245 has no answer, and its
speed and power are `-` rather than the last ones read. A request of the
webwatch that failed shows `error` for what it asks, as a failed read
does, until the next answer.

WATCH is a watch or the drive file of `idm-drive`, which holds the same
read lines and an event line wherever the drive did something. A drive
file's writes of 74 are its `write` events that went out, and the export
of a `pv` phase, the PV less 4122, goes in an `export` column beside the
`written` value, which the bounds may have clamped; both are in the row of
the round whose 4122 they were computed from. A read that failed shows its status, `exception` where the
controller refused the address and `error` where the read went wrong,
rather than the last value read. The mean is of what 74 held: from each
read of 74 that answered, and from each write, of a drive file or of the
`drivepv.py` log `--writes` names, at the time it went out, until the next
read; a write that did not stick at the value its read-back found. Where
the run does not read 74, it is the mean of the writes alone. It is `-`
over a window that holds a write that failed after it went out, until the
next read or write, since that write may have taken effect:

    tools/runtable.py WATCH [--web WEBWATCH] [--writes LOG] [--mean SECONDS]
                            [--from HH:MM:SS] [--to HH:MM:SS] [--last]

`--from` and `--to` keep the rows from and to a time of day, each the first
the run reaches, so a run may pass midnight. `--last` prints the newest row
only, as a status line while a run goes on.
It reproduces the table of `doc/verification/2026-11-06-pv-surplus-loop.md`
to within one round of the watch.
"""

import argparse
import json
import re
import struct
from bisect import bisect_right
from datetime import datetime, timedelta
from itertools import takewhile

# The outcomes of a drive's `write` event that went out and were answered.
ACKNOWLEDGED = ("confirmed", "did-not-stick", "unconfirmed", "read-back-failed")


def json_lines(path):
    with open(path) as f:
        for line in f:
            try:
                yield json.loads(line)
            except ValueError:
                continue


class Failed(str):
    """The value of a read that returned none: its `status`, `exception` or `error`."""


def read_watch(path):
    """The reads of a watch or a drive file, as (time, address, value), and a drive file's events, as (time, event).

    A read that failed has its status, a `Failed`, for its value.
    """
    reads, events = [], []
    for r in json_lines(path):
        if "event" in r:
            events.append((datetime.fromisoformat(r["time"]), r))
        elif "status" in r:
            value = r["value"] if r["status"] == "ok" else Failed(r["status"])
            reads.append((datetime.fromisoformat(r["time"]), r["address"], value))
    return reads, events


def wire_float(raw):
    """A `FLOAT` from its bytes in wire order, as hex: low word first."""
    b = bytes.fromhex(raw)
    return struct.unpack(">f", b[2:4] + b[0:2])[0]


def drive_writes(events):
    """The writes of 74 that a drive file records, as (time, what 74 held after it).

    That is the value sent where the controller acknowledged it, the value
    read back where it did not stick, and `None`, unknown, where the write
    failed after it went out, so it may have taken effect. A refused write
    and one that was not sent are left out.
    """
    out = []
    for t, e in events:
        if e["event"] != "write" or e["address"] != 74:
            continue
        if e["outcome"] == "did-not-stick":
            out.append((t, wire_float(e["detail"])))
        elif e["outcome"] in ACKNOWLEDGED:
            out.append((t, e["value"]))
        elif e["outcome"] == "failed" and not e["detail"].endswith("nothing was sent"):
            out.append((t, None))
    return out


def html_cells(html):
    return [c.strip() for c in re.sub(r"<[^>]+>", "|", html).split("|") if c.strip()]


def bits(n):
    return "+".join(str(1 << i) for i in range(n.bit_length()) if n >> i & 1) or "0"


def failed_fields(request):
    """The fields a request answers for, which its failure leaves unknown."""
    if request["controller"] == "system":
        return ("mode", "info")
    setting = (request.get("data") or {}).get("settingId")
    return {"6245": ("rps", "motor"), "10263": ("forecast",)}.get(setting, ())


def read_web(path):
    """(time, field, value) from 6245's speed and motor power, 10263's forecast, the heat pump's request and the level lines.

    A request that failed, a line with an `error`, gives its fields a `Failed` `error`.
    """
    out = []
    for r in json_lines(path):
        if "level" in r and "request" not in r:
            out.append((datetime.fromisoformat(r["captured"]), "level", r["userLevel"]))
            continue
        t = datetime.fromisoformat(r["captured"])
        if r.get("error"):
            for field in failed_fields(r["request"]):
                out.append((t, field, Failed("error")))
            continue
        if not r.get("responses"):
            continue
        if r["request"]["controller"] == "system":
            for m in r["responses"]:
                pump = m.get("system", {}).get("heatpump")
                if pump:
                    out.append((t, "mode", pump["operationMode"]))
                    out.append((t, "info", bits(pump.get("info", 0))))
            continue
        setting = r["request"]["data"]["settingId"]
        if setting not in ("6245", "10263"):
            continue
        html = r["responses"][0].get("settingDetail", {}).get("value", "")
        cells = html_cells(html)
        if setting == "6245":
            for name, field in (("motor speed", "rps"), ("motor power", "motor")):
                if name in cells:
                    out.append((t, field, cells[cells.index(name) + 1]))
        elif setting == "10263" and "mom./prog. Leistung Heizen" in cells:
            out.append((t, "forecast", cells[cells.index("mom./prog. Leistung Heizen") + 1]))
    return out


def installer(level):
    """Whether a level line's `userLevel`, as `idm-web` spells it, is the installer level.

    It is `null` where an entry failed with an error, and the level is unknown.
    A webwatch from before 2026-12-11 spells it `Fachmann (2)`.
    """
    return level is not None and level.startswith(("Installer", "Fachmann"))


def read_writes(path, day):
    out = []
    with open(path) as f:
        for line in f:
            m = re.match(r"(\d\d:\d\d:\d\d) 74 .*wrote (\S+);", line)
            if m:
                t = datetime.combine(day.date(), datetime.strptime(m.group(1), "%H:%M:%S").time(), day.tzinfo)
                out.append((t, float(m.group(2))))
    return out


def mean(steps, t, window):
    """The mean over (t - window, t] of a step function given as sorted (time, value).

    It is `None` where the window begins before the first step or holds a
    stretch whose value is `None`.
    """
    start = t - timedelta(seconds=window)
    i = bisect_right([s for s, _ in steps], start) - 1
    if i < 0:
        return None
    total, at, value = 0.0, start, steps[i][1]
    for s, v in [*takewhile(lambda step: step[0] <= t, steps[i + 1 :]), (t, None)]:
        if s > at:
            if value is None:
                return None
            total += value * (s - at).total_seconds()
        at, value = s, v
    return total / window


def clock(text):
    """A time of day as `--from` and `--to` take it, `H:MM:SS` or `HH:MM:SS`."""
    try:
        return datetime.strptime(text, "%H:%M:%S").time()
    except ValueError:
        raise argparse.ArgumentTypeError(f"not a time of day HH:MM:SS: {text!r}")


def next_at(t, time_of_day):
    """The first instant at or after t that the clock shows as time_of_day, so that a run may pass midnight."""
    at = datetime.combine(t.date(), time_of_day, t.tzinfo)
    return at if at >= t else at + timedelta(days=1)


def fmt(v):
    if v is None:
        return "-"
    if isinstance(v, float):
        return f"{v:.2f}"
    return str(v)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("watch")
    p.add_argument("--web")
    p.add_argument("--writes")
    p.add_argument("--mean", type=int, default=120)
    p.add_argument("--from", dest="since", type=clock)
    p.add_argument("--to", dest="until", type=clock)
    p.add_argument("--last", action="store_true")
    a = p.parse_args()

    reads, events = read_watch(a.watch)
    if a.writes and events:
        p.error("--writes is for a drivepv.py log; a drive file holds its own writes")
    if not reads:
        return
    addresses = list(dict.fromkeys(addr for _, addr, _ in reads))
    pace = addresses[-1]
    writes = read_writes(a.writes, reads[0][0]) if a.writes else drive_writes(events)
    # at the same time, a read comes after a write, since it says what 74 held
    steps = sorted(writes + [(t, v) for t, addr, v in reads if addr == 74 and not isinstance(v, Failed)], key=lambda s: s[0])
    exports = [(t, float(e["export"]), float(e["written"])) for t, e in events if e["event"] == "export"]
    web = read_web(a.web) if a.web else []
    fields = ["rps", "motor", "forecast"] if web else []
    fields += [f for f in ("mode", "info") if any(field == f for _, field, _ in web)]
    if any(field == "level" for _, field, _ in web):
        fields = ["level"] + fields
    drive = ["export", "written"] if exports else []

    header = ["time"] + [str(x) for x in addresses] + ["mean74"] + drive + fields
    times, rows = [], []
    current, w = {}, 0
    for t, addr, v in reads:
        current[addr] = v
        if addr != pace:
            continue
        while w < len(web) and web[w][0] <= t:
            _, field, value = web[w]
            current[field] = value
            if field == "level" and not installer(value):
                current.pop("rps", None)
                current.pop("motor", None)
            w += 1
        m = mean(steps, t, a.mean) if steps else None
        times.append(t)
        rows.append([t] + [current.get(x) for x in addresses] + [m] + [None for _ in drive] + [current.get(f) for f in fields])
    at = 1 + len(addresses) + 1
    for t, export, written in exports:
        i = bisect_right(times, t) - 1
        if i >= 0:
            rows[i][at : at + 2] = [export, written]
    # to the second, as the table prints a row's time
    for r in rows:
        r[0] = r[0].replace(microsecond=0)
    if rows:
        since = next_at(rows[0][0], a.since) if a.since else rows[0][0]
        until = next_at(since, a.until) if a.until else rows[-1][0]
        rows = [r for r in rows if since <= r[0] <= until]
    rows = [[f"{r[0]:%H:%M:%S}"] + r[1:] for r in rows]
    if a.last:
        rows = rows[-1:]
    print("\t".join(header))
    for r in rows:
        print("\t".join(fmt(v) for v in r))


if __name__ == "__main__":
    main()
