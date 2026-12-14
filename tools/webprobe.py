#!/usr/bin/env python3
"""Capture what the Navigator's own web pages are showing, over its websocket.

The controller's web interface is a single-page application; the pages carry no
values, they arrive over a websocket on port 61220 and the local PIN travels in
the URL. The PIN is read from IDM_PIN, as idm-web reads it, so that it stays
out of the shell history and the process list:

    IDM_PIN=... tools/webprobe.py HOST > captures/navigator-10-webapi-SOFTWARE-YYYY-MM-DD-HHMM.json

Every request this sends is a read: `overview`, `detail` or `traverse`, which is
the whole read side of the protocol -- the controller's own JavaScript names
these three and nothing else. It also has `save` and `execute`; this script must
never learn to send them. Nothing it writes is interpreted either -- the
response goes into the capture verbatim -- so a correction to the register
table cannot leave a capture asserting something else. The PIN stays out of the
capture.

A response is filed under the request it answers, as IDM.Navigator.Web matches
them: by the key it arrives under, which the request's controller and command
name, and, for a setting or a graph, by the setting or graph and span it names;
a heating circuit's page by the circuit's `id`, a statistic by its `type`. A
graph's answer names its graph by the id its own list gives the name, and
where the list leaves the name out, as for graph 2 at customer level, it is
taken by its span for the request in flight. An answer that comes after the next
request went out is filed under its own all the same, and a walk goes on only
from the answer it waited for. A message that answers no request still waiting
is filed under the request in flight, or on its own after the last one.

Three kinds of request. The pages of the web interface answer with whatever they
display, keyed by their own names. The settings tree answers with the
manufacturer's parameter identifier -- `param`, the manual's `FW030`, `BV002`
-- next to the live value, which is the one place the web interface and the
register table speak the same vocabulary. The tree is walked: `overview` on a
`sub` yields its children, `detail` on an item that holds a value yields the
value. What the tree shows depends on the user level of the controller; this
reads whatever the level it is left at exposes, and never raises it. Above the
user's own level the tree also holds controls -- the relay test, a reboot, a
reset. The web interface acts only on a `save` or `execute`, but of the
controls only `N2_PING` has been asked its `detail`, so an item is asked only
when its type is known to hold a value, and the menus that exist to act on the
machine are not opened.

The third is the graph, and it is the only source here that carries time: the
controller keeps a sampled history of the sensors it plots, and of whether it
was heating, making hot water or defrosting. A register says what is true now
and a page says what has accumulated; the graph is what says when the machine
ran, which is what a rise in a counter has to be attributed to. It reaches back
about a week, and is exact only back to the controller's last restart, which
lays out anew the history before it, a state's points some 20 s late
(doc/web-backend.md, "Graphs"); at installer level the walk reads the log,
N2_LOG_HISTORY, that dates a restart, and a capture with graphs but not the
log draws a warning. `traverse` lists every channel that could be plotted, which is
more than any graph holds -- but reading a channel no graph holds would mean
creating one, and that is a `save`.

Two of the controller's reads are deliberately not sent. `relaytest`/`overview`
opens the relay test, and `authentication`/`overview` asks with `userlevel` 4.

The capture records the software it was read on: the first request asks
N2_SYSTEM_INFO, and the version it prints is the capture's `software`, beside
its `entries`. Where it is not the software the register table describes, a
warning names it. The walk goes on all the same: it only reads.

A walk that an error or an interrupt, SIGINT or SIGTERM, stops is written all
the same, as far as it went; its `incomplete` names the request in flight,
null between two, and the error, and the script exits 1. A finished walk has
`incomplete` null.

One thing is not verbatim: the settings tree hands out the code that opens the
controller, and the pages name the machine. Those are redacted, in the open.

The Navigator stalls when polled hard, hence one connection for the whole run
and a pause between requests. For scale: the manufacturer's own client polls a
settings page every 500 ms and a status page every 5 s.
"""

import base64
import csv
import json
import os
import re
import signal
import socket
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
# the software the register table describes
SOFTWARE = HERE / "data" / "navigator-10-software.tsv"
# N2_SYSTEM_INFO, which customer level shows
SYSTEM_INFO = "4754"
# the controller's log, which dates a restart and only installer level shows
LOG_HISTORY = "N2_LOG_HISTORY"

PORT = 61220
# the least time from a request to the next: the Navigator answers in well
# under a second
REQUEST_INTERVAL_SECONDS = 2.0
# how long to wait for an answer before the walk goes on without it, the
# patience of IDM.Navigator.Web.Connection's defaultPace
REQUEST_PATIENCE_SECONDS = 5.0
# how long to keep listening after the last request
DRAIN_SECONDS = 5.0
# the root of the settings tree
SETTINGS_ROOT = "-1"

# The system overview, which lists the heating circuits the controller has
# configured, each by the letter the manual gives it.
SYSTEM_OVERVIEW = {"controller": "system", "command": "overview"}

# The pages of the web interface, in the order a reader would walk them. Each
# circuit the system overview lists is asked its page right after it.
REQUESTS = [
    {"controller": "status", "command": "overview"},
    {"controller": "home", "command": "overview"},
    {"controller": "home", "command": "detail"},
    SYSTEM_OVERVIEW,
    {"controller": "system.freshwater", "command": "detail"},
    {"controller": "system.heatpump.performance", "command": "detail"},
    {"controller": "energyflow", "command": "overview"},
    {"controller": "statistic", "command": "overview"},
    # a statistic is addressed by the `type` its overview gives it, and period
    # 0 answers with every period at once, the cumulative `total` among them
    *(
        {
            "controller": "statistic",
            "command": "detail",
            "data": {
                "statisticType": statistic,
                "periodType": 0,
                "statisticSubType": None,
            },
        }
        for statistic in (6, 0, 3)  # heat quantities, runtimes, energy management
    ),
    {"controller": "notification", "command": "overview"},
    {"controller": "weather", "command": "detail"},
]

READ_COMMANDS = ("overview", "detail", "traverse")
# reads all the same, and none of this script's business
FORBIDDEN_CONTROLLERS = ("relaytest", "authentication")

# The settings items that hold a value. Every other type is a control -- a
# button, the relay test, a recovery -- or unknown, and is left unasked until
# someone has seen what its `detail` does: at installer level the tree carries
# `action`, `execute`, `relaytest`, `treeview`, `vparam` and `frwaparam` items.
VALUE_ITEMS = ("iparam", "hparam", "info")
# menus whose purpose is to act on the machine, not to show it
CLOSED_MENUS = ("N2_RELAY_TEST", "N2_RESET_DATA")

# The spans of the graph, as the web interface's own tabs ask for them:
# `fromSecs` reaches back from now, `stepSecs` 0 lets the controller choose the
# resolution. Eight days is the furthest the interface looks.
GRAPH_SPANS = (
    {"fromSecs": 60 * 60 * 30, "stepSecs": 0},
    {"fromSecs": 60 * 60 * 24 * 8, "stepSecs": 15},
)

REDACTED = "<redacted>"
# The capture is otherwise verbatim. These carry the code that opens the
# controller, or name the machine, and are evidence for nothing here; the
# marker stays so a reader can tell a removal from an absence. Two settings hold
# one as their value, the code and the mainboard's serial number, and each
# appears twice: as `param` on its own detail, and under its translation key in
# the menu that lists it, where it carries no `param`.
REDACTED_PARAMS = {"SSYSLPIN", "SSYSHSERIAL"}
REDACTED_NAMES = {"N2_NETWORK_LOCAL_CODE", "N2_MAINBOARD_SERIAL_NUMBER"}
REDACTED_VALUE_KEYS = ("value", "displayValue")
# The serial's detail is a chooselist whose one entry in `types` spells the
# value as its `key` and `name`; the entry and its `idx` stay.
REDACTED_CHOICE_KEYS = ("key", "name")
REDACTED_KEYS = {"myidmInfo"}
# the session identifier the controller stamps on every message, dropped
DROPPED_KEYS = {"remoteSessionId"}
# matched in keys and values alike, after the JSON is decoded, so an escape
# cannot hide them
IDENTIFIERS = [
    re.compile(r"m[0-9]+@[0-9A-Fa-f]+"),  # the myIDM identifier
    re.compile(r"(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}"),  # the MAC address
]
# The register of the myIDM identifier: `myIdmAddress` of IDM.Navigator.Table,
# the one statement of it, which this repeats. The register table's TSV holds
# it only as a row taken from N2_GLTMON, whose capture this script makes, so it
# cannot be read from there before the probe redacts it.
MYIDM_ADDRESS = 500
# N2_GLTMON prints the myIDM identifier as a number, in the value cell of the
# row of its register: address, name, access, value
GLTMON_MYIDM = re.compile(
    rf"(<tr><td>{MYIDM_ADDRESS}</td><td>[^<]*</td><td>[^<]*</td><td[^>]*>)[^<]*(</td>)"
)


def redact(node):
    """The response, stripped of the machine's identity at any depth."""
    if isinstance(node, dict):
        return {
            redact_text(key): REDACTED if key in REDACTED_KEYS else redact(value)
            for key, value in hide(node).items()
            if key not in DROPPED_KEYS
        }
    if isinstance(node, list):
        return [redact(item) for item in node]
    if isinstance(node, str):
        return redact_text(node)
    return node


def hide(node):
    """The object, its value hidden where it is a setting whose value is redacted."""
    if node.get("param") not in REDACTED_PARAMS and node.get("name") not in REDACTED_NAMES:
        return node
    return {
        key: REDACTED
        if key in REDACTED_VALUE_KEYS
        else [hide_choice(entry) for entry in value]
        if key == "types" and isinstance(value, list)
        else value
        for key, value in node.items()
    }


def hide_choice(entry):
    """An entry of a chooselist's `types`, what spells its value hidden."""
    if not isinstance(entry, dict):
        return entry
    return {key: REDACTED if key in REDACTED_CHOICE_KEYS else value for key, value in entry.items()}


def redact_text(text):
    for identifier in IDENTIFIERS:
        text = identifier.sub(REDACTED, text)
    return GLTMON_MYIDM.sub(rf"\g<1>{REDACTED}\g<2>", text)


# A websocket client small enough to read, so that this file keeps the one
# dependency transcribe.py has: a Python interpreter.
class WebSocket:
    def __init__(self, host, port, path, timeout=10.0):
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        self.buffer = b""
        # the fragments of a message not yet whole
        self.message = b""
        key = base64.b64encode(os.urandom(16)).decode()
        handshake = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n"
            "\r\n"
        )
        self.sock.sendall(handshake.encode())
        while b"\r\n\r\n" not in self.buffer:
            self._fill()
        head, self.buffer = self.buffer.split(b"\r\n\r\n", 1)
        status = head.split(b"\r\n", 1)[0].decode()
        if "101" not in status:
            raise RuntimeError(f"websocket handshake refused: {status}")

    def _fill(self):
        chunk = self.sock.recv(65536)
        if not chunk:
            raise ConnectionError("connection closed by the controller")
        self.buffer += chunk


    def send_text(self, text):
        payload = text.encode()
        header = bytearray([0x81])
        length = len(payload)
        if length < 126:
            header.append(0x80 | length)
        elif length < 1 << 16:
            header.append(0x80 | 126)
            header += length.to_bytes(2, "big")
        else:
            header.append(0x80 | 127)
            header += length.to_bytes(8, "big")
        mask = os.urandom(4)
        header += mask
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        self.sock.sendall(bytes(header) + masked)

    def _frame(self):
        """The next frame. It leaves the buffer only once it is whole, so a
        timeout while it arrives loses nothing."""
        while (frame := self._whole_frame()) is None:
            self._fill()
        return frame

    def _whole_frame(self):
        b = self.buffer
        if len(b) < 2:
            return None
        fin, opcode = b[0] & 0x80, b[0] & 0x0F
        length, at = b[1] & 0x7F, 2
        if length == 126:
            length, at = int.from_bytes(b[2:4], "big"), 4
        elif length == 127:
            length, at = int.from_bytes(b[2:10], "big"), 10
        if len(b) < at + length:
            return None
        # a server frame is never masked
        self.buffer = b[at + length :]
        return fin, opcode, b[at : at + length]

    def recv_text(self, deadline):
        """The next text message, or None once the deadline passes. A message
        still arriving then is kept for the next call."""
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return None
            self.sock.settimeout(remaining)
            try:
                fin, opcode, payload = self._frame()
            except TimeoutError:
                return None
            if opcode == 0x8:  # close
                raise ConnectionError("the controller closed the connection")
            if opcode == 0x9:  # ping
                self.sock.sendall(bytes([0x8A, 0x80]) + os.urandom(4))
                continue
            if opcode == 0xA:  # pong
                continue
            self.message += payload
            if fin:
                message, self.message = self.message, b""
                return message.decode()

    def close(self):
        try:
            self.sock.sendall(bytes([0x88, 0x80]) + os.urandom(4))
        except OSError:
            pass
        self.sock.close()


def now():
    return datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")


def answer_key(request):
    """The key the answer to a request arrives under: `settingDetail` for a
    `setting` `detail`, `heatingcircuitDetail` for a `system.heatingcircuit`
    one, `graphTraverse` for a `graph` `traverse`."""
    suffix = {"overview": "", "detail": "Detail", "traverse": "Traverse"}[request["command"]]
    return request["controller"].rsplit(".", 1)[-1] + suffix


def answers(request, message, in_flight):
    """Whether the message is the answer to the request, as `replyTo` of
    IDM.Navigator.Web decides it. `in_flight` says whether the request is the
    one in flight, the only one a graph's answer that names no id is taken
    for."""
    if not isinstance(message, dict):
        return False
    payload = message.get(answer_key(request))
    data = request.get("data") or {}
    if request["controller"] == "setting":
        setting = str(data.get("settingId"))
        named = isinstance(payload, dict) and str(payload.get("id")) == setting
        # a setting the user level does not reach answers under `setting`,
        # for a detail as well, and only the note's text names it
        note = ((message.get("setting") or {}).get("note") or {}).get("text")
        return named or note == f"setting item [{setting}] is not accessible!"
    if request["controller"] == "graph" and request["command"] == "detail":
        if not isinstance(payload, dict):
            return False
        # the answer names its graph only by the name `graphs` gives the id,
        # and its span by the instants it reaches from and to. `graphs` may
        # give the name no id, as for graph 2 at customer level, or several.
        navigation = payload.get("navigation") or {}
        ids = [g.get("id") for g in payload.get("graphs") or [] if g.get("name") == payload.get("name")]
        return (
            (data.get("id") in ids or (not ids and in_flight))
            and navigation.get("to", 0) - navigation.get("from", 0) == data.get("fromSecs")
            and navigation.get("step") == data.get("stepSecs")
        )
    # a circuit's page and a statistic name themselves
    if request["controller"] == "system.heatingcircuit" and request["command"] == "detail":
        return isinstance(payload, dict) and payload.get("id") == data.get("hcId")
    if request["controller"] == "statistic" and request["command"] == "detail":
        return isinstance(payload, dict) and payload.get("type") == data.get("statisticType")
    return payload is not None


class Session:
    """One connection, and the capture it fills."""

    def __init__(self, ws):
        self.ws = ws
        self.capture = []
        # the request in flight, if any
        self.asking = None
        # the entries whose answer has not come yet, oldest first
        self.unanswered = []

    def ask(self, request):
        """Send the request and wait for its answer, which this returns, or
        None if it did not come in time."""
        if request["command"] not in READ_COMMANDS:
            raise SystemExit(f"refusing to send a non-read command: {request}")
        if request["controller"] in FORBIDDEN_CONTROLLERS:
            raise SystemExit(f"refusing to send: {request}")
        self.asking = request
        self.ws.send_text(json.dumps(request))
        sent = time.monotonic()
        entry = {"request": request, "captured": now(), "responses": []}
        self.capture.append(entry)
        self.unanswered.append(entry)
        answer = None
        while True:
            wait = REQUEST_INTERVAL_SECONDS if answer else REQUEST_PATIENCE_SECONDS
            text = self.ws.recv_text(sent + wait)
            if text is None:
                break
            message = redact(json.loads(text))
            if self.file(message, entry) is entry:
                answer = message
        if answer is None:
            print(f"warning: no answer in time to {json.dumps(request)}", file=sys.stderr)
        self.asking = None
        return answer

    def file(self, message, current):
        """File the message under the oldest request still waiting that it
        answers, and return that entry; otherwise under the current entry, or
        on its own where there is none."""
        for entry in self.unanswered:
            if answers(entry["request"], message, entry is current):
                self.unanswered.remove(entry)
                entry["responses"].append(message)
                return entry
        if current is None:
            self.capture.append({"request": None, "captured": now(), "responses": [message]})
        else:
            current["responses"].append(message)
        return None

    def drain(self, seconds):
        """File every message that arrives within the seconds."""
        deadline = time.monotonic() + seconds
        while (text := self.ws.recv_text(deadline)) is not None:
            self.file(redact(json.loads(text)), None)


def find_all(node, key):
    """Every value stored under `key`, however deep."""
    if isinstance(node, dict):
        if key in node:
            yield node[key]
        for value in node.values():
            yield from find_all(value, key)
    elif isinstance(node, list):
        for item in node:
            yield from find_all(item, key)


def heating_circuits(answer):
    """The letters of the heating circuits a system overview lists, in its
    order: `system`, `heatingcircuit`, a list of circuits, each with an `id`."""
    return [
        circuit["id"]
        for circuit in ((answer.get("system") or {}).get("heatingcircuit") or [])
        if isinstance(circuit, dict) and isinstance(circuit.get("id"), str)
    ]


def walk_pages(session):
    """The pages of REQUESTS, and the page of every circuit the system
    overview lists."""
    for request in REQUESTS:
        answer = session.ask(request)
        if request is SYSTEM_OVERVIEW:
            circuits = heating_circuits(answer or {})
            if not circuits:
                print("warning: the system overview lists no heating circuit", file=sys.stderr)
            for circuit in circuits:
                session.ask(
                    {
                        "controller": "system.heatingcircuit",
                        "command": "detail",
                        "data": {"hcId": circuit},
                    }
                )


def walk_graphs(session):
    """Every graph the controller offers, over every span the interface plots."""
    overview = session.ask({"controller": "graph", "command": "overview"})
    # the channels that could be plotted, whether or not a graph uses them
    session.ask({"controller": "graph", "command": "traverse"})
    ids = {
        graph["id"]
        for graphs in find_all(overview or {}, "graphs")
        for graph in graphs
    }
    for graph_id in sorted(ids):
        for span in GRAPH_SPANS:
            session.ask(
                {
                    "controller": "graph",
                    "command": "detail",
                    "data": {"id": graph_id, **span},
                }
            )


def walk_settings(session, node_id):
    """Depth-first over the settings tree, reading every value it exposes."""
    answer = session.ask(
        {"controller": "setting", "command": "overview", "data": {"settingId": node_id}}
    )
    for item in ((answer or {}).get("setting") or {}).get("items") or []:
        if item.get("type") == "sub":
            if item.get("name") not in CLOSED_MENUS:
                walk_settings(session, item["id"])
        elif item.get("type") in VALUE_ITEMS:
            session.ask(
                {
                    "controller": "setting",
                    "command": "detail",
                    "data": {"settingId": item["id"]},
                }
            )


def dates_no_restart(capture):
    """Whether the capture holds a graph's history but not the log,
    N2_LOG_HISTORY, that dates the restart before which that history is laid
    out anew; only the installer level shows the log."""
    responses = [r for entry in capture for r in entry["responses"]]
    graphs = any((r.get("graphDetail") or {}).get("channels") for r in responses)
    log = any((r.get("settingDetail") or {}).get("name") == LOG_HISTORY for r in responses)
    return graphs and not log


def read_software(session):
    """The version N2_SYSTEM_INFO prints, or why it could not be read."""
    answer = session.ask(
        {"controller": "setting", "command": "detail", "data": {"settingId": SYSTEM_INFO}}
    )
    page = (answer or {}).get("settingDetail")
    if page is None:
        return {"error": "no answer"}
    m = re.search(r"<td>Software Version</td><td>([^<]*)</td>", page.get("value", ""))
    return m.group(1) if m else {"error": "no row Software Version"}


def software_described(path=SOFTWARE):
    """The software the table describes, written by hand: series, major and
    minor, and the patch, None where it is unknown."""
    with path.open(newline="") as fh:
        rows = list(csv.DictReader(fh, delimiter="\t"))
    if len(rows) != 1:
        sys.exit(f"{path}: one row expected, found {len(rows)}")
    (r,) = rows
    return {
        "series": int(r["series"]),
        "major": int(r["major"]),
        "minor": int(r["minor"]),
        "patch": None if r["patch"] == "unknown" else int(r["patch"]),
    }


def described():
    """Series, major and minor of the software the table describes."""
    s = software_described()
    return s["series"], s["major"], s["minor"]


def web_version(text):
    """Series, major and minor of T_NAV10_20.24-2608-g0c686ed41, or None."""
    m = re.fullmatch(r"(\d+)\.(\d+)-(\d+)(?:-.*)?", text.rsplit("_", 1)[-1])
    return tuple(int(g) for g in m.groups()) if m else None


def refusal(hello):
    """Why the controller's greeting lets no walk start, the greeting redacted, or None."""
    if hello is None:
        return "the controller did not authorize us: it sent no greeting"
    greeting = json.loads(hello)
    if greeting.get("authorized"):
        return None
    shown = json.dumps(redact(greeting), ensure_ascii=False, separators=(",", ":"))
    return f"the controller did not authorize us: {shown}"


def interrupt_on_sigterm():
    """Have SIGTERM stop the walk as SIGINT does; a second one is ignored, so
    that it does not cut short the writing of the capture."""

    def interrupted(signum, frame):
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        raise KeyboardInterrupt("SIGTERM")

    signal.signal(signal.SIGTERM, interrupted)


def main(host, pin):
    interrupt_on_sigterm()
    ws = WebSocket(host, PORT, f"/?auth_code={pin}")
    session = Session(ws)
    software = None
    incomplete = None
    try:
        refused = refusal(ws.recv_text(time.monotonic() + 10.0))
        if refused:
            raise SystemExit(refused)
        software = read_software(session)
        if not isinstance(software, str) or web_version(software) != described():
            print(
                f"warning: the controller runs {software}; "
                f"{SOFTWARE.relative_to(HERE)} states another software",
                file=sys.stderr,
            )
        walk_pages(session)
        walk_graphs(session)
        walk_settings(session, SETTINGS_ROOT)
        session.drain(DRAIN_SECONDS)
    except (Exception, KeyboardInterrupt) as e:
        # what was walked is kept, with where the walk stopped
        incomplete = {"request": session.asking, "error": f"{type(e).__name__}: {e}"}
    finally:
        ws.close()
    json.dump(
        {"software": software, "entries": session.capture, "incomplete": incomplete},
        sys.stdout,
        indent=1,
        ensure_ascii=False,
    )
    sys.stdout.write("\n")
    if dates_no_restart(session.capture):
        print(
            f"warning: the capture holds graphs but not {LOG_HISTORY}, which only the "
            "installer level shows, so it cannot date the controller's last restart; "
            "a graph is exact only back to it (doc/web-backend.md, \"Graphs\")",
            file=sys.stderr,
        )
    if incomplete:
        print(
            f"{sys.argv[0]}: the walk stopped at {json.dumps(incomplete['request'])}: "
            f"{incomplete['error']}; the capture holds what it read before",
            file=sys.stderr,
        )
        sys.exit(1)


if __name__ == "__main__":
    pin = os.environ.get("IDM_PIN")
    if len(sys.argv) != 2 or not pin:
        raise SystemExit(f"usage: IDM_PIN=... {sys.argv[0]} HOST")
    main(sys.argv[1], pin)
