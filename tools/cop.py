#!/usr/bin/env python3
"""The coefficient of performance at a steady draw, from captures.

    tools/cop.py [--window S] [--after-start S] [--after-defrost S] CAPTURE...
    tools/cop.py --settling CAPTURE...

Takes any mix of captures (`captures/README.md` names them) and merges
them by time:

- a `watch` or `drive` capture: the draw 4122, the heat 4126, the mode
  1090, the outdoor air 1000 and the heat sink's return and flow, 1068 and
  1070;
- a `webwatch` capture with `--reason`: the `system` `overview`'s heat
  pump, its `performance` (`number`, the coefficient, and `production`
  `power`, the heat), `source` `in`, the air entering the evaporator, and
  `temperatures` `flow` and `return`, the heat sink's;
- a `webgraph` or `webapi` capture: the graph channel 1, the outdoor air,
  for a window no Modbus read of 1000 covers.

The heat is 4126 where a capture read it, else the overview's `production`;
the draw is 4122 alone, so a window needs a Modbus capture. Both are the
compressor's: 4122 is the inverter's motor power, without the fan, the
pumps and the controller (`doc/registers.md`).

A window is `--window` seconds (600) of one mode, heating or hot water,
with the draw within 7 % of its mean, the heat above 0.2 kW at every read,
and no defrost; it starts `--after-start` seconds (1200) after the
compressor started and `--after-defrost` (1200) after a defrost ended; a
run whose start no capture saw counts from its first read.
Windows do not overlap. Each line gives the draw, the heat, their ratio,
the temperatures, the Carnot coefficient between the evaporator's air and
the sink's flow and the ratio of the two, `eta`, and how the draw came
there: `up` where the mean of the 10 minutes before was below 90 % of the
window's, `down` above 110 %, else `flat`.

`--settling` prints, for each start and each defrost's end, the draw, the
heat and their ratio in 2-minute bins over the 30 minutes after it.
"""

import argparse
import bisect
import datetime as dt
import json
import statistics as st
import sys
from collections import defaultdict

GRAPH_EPOCH = dt.datetime(2000, 1, 1)  # a graph's seconds, local time
MODBUS = {4122: "P", 4126: "Q", 1090: "mode", 1000: "out", 1068: "ret", 1070: "flow"}
HEATING, HOT_WATER, DEFROST = 1, 4, 8


def stamp(text):
    return dt.datetime.fromisoformat(text).timestamp()


def load(paths):
    """Name -> sorted [(seconds, value)]."""
    s = defaultdict(list)
    for path in paths:
        if path.endswith(".json"):
            load_graphs(path, s)
            continue
        for line in open(path):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if "address" in d:
                name = MODBUS.get(d["address"])
                if name and d.get("status") == "ok" and d.get("value") is not None:
                    s[name].append((stamp(d["time"]), float(d["value"])))
            elif (d.get("request") or {}).get("controller") == "system":
                load_overview(d, s)
    for v in s.values():
        v.sort()
    return s


def load_overview(d, s):
    replies = [d["reply"]] if d.get("reply") else d.get("responses") or []
    if not replies:
        return
    hp = ((replies[-1] or {}).get("system") or {}).get("heatpump")
    if not hp:
        return
    t = stamp(d["captured"])
    s["web_mode"].append((t, float(hp.get("operationMode", 0))))
    perf = hp.get("performance") or {}
    q = (perf.get("production") or {}).get("power")
    if q is not None:
        s["web_Q"].append((t, float(q)))
    for name, value in (
        ("air", (hp.get("source") or {}).get("temperatures", {}).get("in")),
        ("web_flow", (hp.get("temperatures") or {}).get("flow")),
        ("web_ret", (hp.get("temperatures") or {}).get("return")),
    ):
        if value is not None:
            s[name].append((t, float(value)))


def load_graphs(path, s):
    try:
        d = json.load(open(path))
    except ValueError:
        print(f"{path}: not JSON, skipped", file=sys.stderr)
        return
    for e in d["entries"] if isinstance(d, dict) else d:
        replies = [e["reply"]] if e.get("reply") else e.get("responses") or []
        for x in replies:
            if not isinstance(x, dict) or "graphDetail" not in x:
                continue
            for c in x["graphDetail"]["channels"]:
                if c["id"] != 1:
                    continue
                ks = sorted(int(k) for k in c["data"])
                for i, k in enumerate(ks[1:], 1):
                    # a point is the mean over the interval it closes
                    if k - ks[i - 1] <= 3600:
                        t = (GRAPH_EPOCH + dt.timedelta(seconds=k)).timestamp()
                        s["graph_out"].append((t, float(c["data"][str(k)]), k - ks[i - 1]))


class Series:
    def __init__(self, s):
        self.s = s
        self.t = {k: [x[0] for x in v] for k, v in s.items()}

    def at(self, name, t, within=30):
        """The last value read no more than `within` seconds before t."""
        ts = self.t.get(name, [])
        i = bisect.bisect_right(ts, t) - 1
        if i >= 0 and t - ts[i] <= within:
            return self.s[name][i][1]
        return None

    def mean(self, name, a, b):
        ts = self.t.get(name, [])
        v = [x[1] for x in self.s[name][bisect.bisect_left(ts, a) : bisect.bisect_right(ts, b)]] if ts else []
        return st.mean(v) if v else None

    def outdoor(self, a, b):
        m = self.mean("out", a, b)
        if m is not None:
            return m
        mid = (a + b) / 2
        best = [x for x in self.s.get("graph_out", []) if 0 <= x[0] - mid <= x[2]]
        return min(best, key=lambda x: x[2])[1] if best else None


class Run:
    def __init__(self, start, seen):
        self.start = self.end = start
        self.seen = seen  # a read of 0 came within a minute before the start


def runs(se):
    """The compressor's runs, by 4122 above 0.05 kW; a gap of a minute splits one."""
    out, run, last = [], None, None
    for t, p in se.s["P"]:
        if p > 0.05:
            if run is None or t - run.end > 60:
                run = Run(t, last is not None and t - last[0] <= 60 and last[1] <= 0.05)
                out.append(run)
            run.end = t
        else:
            run = None
        last = (t, p)
    return out


def mode(se, t):
    m = se.at("mode", t)
    return m if m is not None else se.at("web_mode", t, within=60)


def defrost_ends(se):
    """The ends of the defrosts either channel saw, one per defrost."""
    out = []
    for name in ("mode", "web_mode"):
        prev = None
        for t, m in se.s.get(name, []):
            if prev == DEFROST and m != DEFROST and not any(abs(t - x) < 120 for x in out):
                out.append(t)
            prev = m
    return sorted(out)


def heat(se, t):
    q = se.at("Q", t)
    return q if q is not None else se.at("web_Q", t, within=60)


def windows(se, width, after_start, after_defrost):
    ends = defrost_ends(se)
    for run in runs(se):
        a, end = run.start + after_start, run.end
        while a + width <= end:
            b = a + width
            i = bisect.bisect_right(ends, b) - 1
            if i >= 0 and b - ends[i] < after_defrost + width:
                a = ends[i] + after_defrost
                continue
            reads = [(t, p) for t, p in se.s["P"][bisect.bisect_left(se.t["P"], a) : bisect.bisect_right(se.t["P"], b)]]
            modes = {mode(se, t) for t, _ in reads}
            qs = [heat(se, t) for t, _ in reads]
            ps = [p for _, p in reads]
            ok = (
                len(reads) >= width / 30
                and len(modes) == 1
                and modes <= {HEATING, HOT_WATER}
                and all(q is not None and q > 0.2 for q in qs)
                and max(ps) - min(ps) <= 0.14 * st.mean(ps)
            )
            if not ok:
                a += 60
                continue
            yield window(se, a, b, ps, qs, modes.pop())
            a = b


def window(se, a, b, ps, qs, m):
    p, q = st.mean(ps), st.mean(qs)
    before = se.mean("P", a - 600, a)
    flow = se.mean("flow", a, b) or se.mean("web_flow", a, b)
    ret = se.mean("ret", a, b) or se.mean("web_ret", a, b)
    air = se.mean("air", a, b)
    out = se.outdoor(a, b)
    source = air if air is not None else out
    carnot = (flow + 273.15) / (flow - source) if flow is not None and source is not None else None
    return dict(
        start=dt.datetime.fromtimestamp(a).strftime("%Y-%m-%d %H:%M"),
        mode="heating" if m == HEATING else "hot water",
        P=p, Q=q, cop=q / p,
        air=air, out=out, ret=ret, flow=flow,
        eta=q / p / carnot if carnot else None,
        came="up" if before and before < 0.9 * p else "down" if before and before > 1.1 * p else "flat",
    )


def settling(se):
    events = [("start" if r.seen else "first read", r.start) for r in runs(se)]
    events += [("defrost end", t) for t in defrost_ends(se)]
    for kind, t0 in sorted(events, key=lambda e: e[1]):
        print(f"{kind} {dt.datetime.fromtimestamp(t0):%Y-%m-%d %H:%M:%S}")
        for k in range(15):
            a, b = t0 + 120 * k, t0 + 120 * (k + 1)
            p = se.mean("P", a, b)
            reads = se.s["P"][bisect.bisect_left(se.t["P"], a) : bisect.bisect_right(se.t["P"], b)]
            qs = [heat(se, t) for t, _ in reads]
            qs = [x for x in qs if x is not None]
            if not p or not qs or p < 0.05:
                break
            q = st.mean(qs)
            print(f"  {2 * k:2d}-{2 * k + 2:2d} min  mode {mode(se, a)}  P {p:.2f}  Q {q:.2f}  COP {q / p:.2f}")


def fmt(x, n=1):
    return "-" if x is None else f"{x:.{n}f}"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--window", type=float, default=600)
    ap.add_argument("--after-start", type=float, default=1200)
    ap.add_argument("--after-defrost", type=float, default=1200)
    ap.add_argument("--settling", action="store_true")
    ap.add_argument("captures", nargs="+")
    args = ap.parse_args()
    se = Series(load(args.captures))
    if "P" not in se.s:
        sys.exit("no capture read 4122")
    if args.settling:
        settling(se)
        return
    print("start             mode       P     Q     COP   air   out   ret   flow  eta    came")
    for w in windows(se, args.window, args.after_start, args.after_defrost):
        print(
            f"{w['start']}  {w['mode']:9}  {w['P']:.2f}  {w['Q']:.2f}  {w['cop']:.2f}  "
            f"{fmt(w['air']):>4}  {fmt(w['out']):>4}  {fmt(w['ret']):>4}  {fmt(w['flow']):>4}  "
            f"{fmt(w['eta'], 3):>5}  {w['came']}"
        )


if __name__ == "__main__":
    main()
