# idm-modbus

A Haskell library and command-line tools for iDM heat pumps with the
Navigator 10 controller, over Modbus TCP and over the controller's web
interface.

Most existing projects for these heat pumps guess at the register layout, and
say so; `doc/sources.md` goes through them. This one takes its register table
from the manufacturer's parameter list, fills the gaps from the list of
registers the controller itself reports, and has checked every entry against a
running machine.

iDM printed that parameter list in the Navigator 10's Modbus manual,
document 812663 ("Modbus TCP Navigator 10"), for an older software, 20.23.
The machine serves that register map, with some additions and differences
that we measured and that the table records. The manual of the previous
controller, the Navigator 2.0, document 812170, prints the same list, with
three more rooms per zone module. The Navigator 10's firmware string,
`T_NAV10_20.24-…`, continues the Navigator 2.0's `20.x` version numbers.
Nobody has tried the library on a Navigator 2.0 yet.

Some registers are stored in an EEPROM, which wears out with every write.
`Persistence` in `IDM.Navigator.Register` tells you which ones. For that
reason a write goes to a `Target` whose type includes the cost of the write,
and only the few registers listed in `data/navigator-10-targets.tsv` can be
written at all.

## Status

The project is at an early stage. The table describes controller software
20.24-2608 and has 612 registers: 582 from revision 0 of 812663 and 30 from
the controller's register page `N2_GLTMON`. Every address in it has been read
on the machine. Reading works, both over Modbus and over the web backend.
Writing is supported for three targets, each tried on the machine:

- `PvSurplus` (74): the controller reads the value in kW and adds the heat
  pump's own draw back on top. Writing 0 therefore keeps a running charge
  going, and a negative value ends it. Once the start program is over, the
  controller adjusts the compressor's speed to hold the value at +0.25 kW.
  So a value between 0 and +0.25 keeps a charge at the lowest speed, about
  0.7 kW, until the store is full. A charge of the hot water tank, where
  the controller is set to make one on PV, draws what it needs, whatever
  the value, and ends ten minutes after the value falls below +0.25.
  The value stays until it is written again, and the controller keeps
  acting on it: it starts a charge again 60 minutes after each stop at the
  store's maximum. A consumer that stops writing therefore has to write a
  negative value first.
- `PvTarget` (88): writes are accepted and read back, but none of the values
  tried so far had any effect on a PV run, also not while the controller was
  adjusting the speed.
- `HeatPumpPowerLimit` (4108): a limit from 1.0 to 1.5 kW caps a PV run
  after its start program, also when it is lowered while the run goes on; a
  limit below 1.0 kW ends the run. A run capped at 1.0 kW held 30 minutes
  and then ended before the store reached its PV maximum, for a reason not
  yet known. The value is lost when the controller restarts.

`doc/pv-control.md` collects what we know about the controller's PV control
and what is still open.

## Usage

    nix develop
    cabal build
    cabal run idm-dump -- HOST

`idm-dump` reads every register that the reference machine answered for, and
prints the address, access rights, EEPROM marking, value, unit and name of
each. Options:

- `--all` scans the whole parameter list instead. Use it to find out what
  your machine has installed.
- `ADDRESS...` reads only the given addresses, once, in the same format.
- `--json` scans every address, including write-only ones, and prints the
  capture format of `captures/navigator-10-scan-*.json`: address, status,
  exception code, raw bytes, and the number those bytes encode, without
  further interpretation.
- `--watch SECONDS ADDRESS...` reads the given addresses every `SECONDS`
  seconds until you stop it, and prints one line per read in the same format,
  with a local timestamp. Each round reads the alarm codes 1950 to 1958
  first, which say whether the display has lost the central unit and
  serves stale values (`doc/controller.md`).
- `--widths ADDRESS...` measures how many registers the value at each address
  takes up.

Every mode but `--watch` reads once, and goes on past a read that fails: one
that got no reply is recorded and not sent again, one that found no
connection is asked again, and after either it waits 10 s. It gives up once
nothing has replied for 5 minutes, so that it outlasts a restart of the
controller, and `--give-up-after SECONDS` and `--pause-after-failure SECONDS`,
right after `HOST`, change the two. A host down from the start is not
waited for: where the first read finds no connection, it stops at once. However it ends, Ctrl-C, SIGTERM and
SIGHUP included, it prints what it read, and it exits with 0 where it got to
its end, also with reads that got no reply, which it counts on stderr.

`idm-web` talks to the controller's web backend, the websocket its web
interface uses. It needs the web interface's PIN in `IDM_PIN`. Options:

- `--status` prints the user level, the controller's clock, any active
  notices, and what the heat pump is doing and why: its mode, and the
  reasons for the request, such as `RD_REQ_PV` for the PV control.
- `--show SETTING...` reads settings by their ID in the settings tree. For
  example, 4768 holds the sensor values the web interface lists, including
  the refrigerant side, which Modbus does not expose.
- `--notices` prints the display's log of notices, its last 100, one JSON
  line per notice, newest first. Its 20101 and 20999 date each time the
  display lost the central unit.
- `--show` and `--notices` read at whatever level the controller is at.
  Where the level refuses something, as customer level refuses the log, they
  enter the installer level, read it once more, and leave the level on
  exit, also on Ctrl-C, SIGTERM or SIGHUP; that takes about 37 s, since a
  leave sooner than 30 s after the entry does not take. Under an
  installer level another program holds, they read at it and change
  nothing, in about a second.
- `--watch SECONDS [--reason] [--installer] SETTING...` polls the given
  settings repeatedly and prints one line per request. The answers are
  printed as received, except that anything identifying the machine is
  redacted. `--reason` also asks for the system overview each round, which
  holds the heat pump's mode and request reason; with it, the settings are
  optional. `--installer` holds the installer level for the watch: it enters
  the level before the first request, renews it before the controller's sixty minutes are up by
  sending the code again, which never leaves it, and leaves it when the
  watch ends, also on Ctrl-C, SIGTERM or SIGHUP. An installer level it finds
  open, whoever entered it, it renews at once. Since a leave ends the level
  for everyone, the watches and other holders on one host share a lock in
  `$XDG_RUNTIME_DIR`, and only the last of them leaves the level. Each change
  of level is a line of its own, and so is a read of the level that failed,
  and the first read answered after one. It reads the level
  every 30 s whatever the period of the watch, so the period may be as long
  as you like. The two flags may come in either order.
- `--walk [--installer]` records what the web backend answers, using reads
  only: every page of the web interface, every graph over the last 30 hours
  and the last eight days, and the settings tree, whose controls, the relay
  test or a reboot, it leaves unasked. It prints one JSON object, an entry
  per request on a line of its own. It goes on past a request that fails,
  and takes the same flags, as `idm-dump` does, and stops where a new
  session runs other software than its first; however it ends, it is
  printed, with where it stopped. `--walk [--installer] SETTING...` walks
  only the settings below the menus given, in seconds rather than minutes,
  each found as the whole walk opens it, so that a menu it leaves closed
  stays closed; the capture names them.
  `--graphs [--installer] [GRAPH...] --span FROM[:STEP[:TO]]...` records the graphs given, or all of them, over the
  spans given, in seconds back from now, and the log `N2_LOG_HISTORY`,
  which dates the controller's last restart, before which a graph is not
  exact. With `--installer`, either holds the installer level as
  `--watch --installer` does, so that the pages, the graph channels and the
  log of that level answer.
- `--enter-installer` switches to the installer level, using the
  code derived from the controller's clock. `--leave-installer` switches back,
  from installer level only, and refuses while a holder on this host holds
  the level, unless `--force`.
- `--set-clock` sets the controller's clock, which gains about half a
  second a day, to the host's local time. It writes only where the clock is
  more than 5 s off and less than 35 min, so that a host whose own clock is
  wrong does not set it wrong; `--force` writes whatever the offset. Near
  the turn of the hour it waits for the hour first, since the installer code
  is derived from the controller's clock. It prints the offset before and
  after.

`idm-write HOST ADDRESS VALUE` writes a value to one of the targets in
`data/navigator-10-targets.tsv` and reads it back. It refuses a target stored
in the EEPROM unless you pass `--eeprom`, and without that flag does not even
read it. With the flag, it reads the current value first and writes nothing
if it already matches. A confirmed write only means that the register holds
the new value, not that the controller acts on it.

`idm-drive` runs a schedule on the controller, for a measurement or a PV
run, and two of the scripts in `tools/` record and line up what the
controller did:

- `idm-drive HOST SCHEDULE` runs a schedule file from `schedules/` in one
  process and one session: it reads the schedule's
  watch and the compressor's status and draw every round, writes 74, 88 and
  4108 as the current phase says, and writes the schedule's final values to
  88, 4108 and 74 on every exit, SIGINT, SIGTERM and SIGHUP included.
  After a round in which an alarm code, 1950 to 1958, read 20101, the
  display's notice that it has lost the central unit and serves stale
  values, it steps and writes nothing, and its output says so in an
  `unstepped` line. On
  the machine, a SIGTERM ends a run with the finals written and read back,
  and a second one does not cut them short
  (`doc/verification/2026-11-11-idm-drive-writes-its-finals-through-a-second-sigterm.md`).
  Its output is a single JSONL stream, the reads in the format of
  `idm-dump --watch` and the events beside them. `idm-drive --check SCHEDULE`
  prints the phases of a schedule without connecting. Started with
  `--control SOCKET`, a run can be changed while it goes on, when something
  unforeseen happens: `idm-drive --steer SOCKET 'surplus = 1.0, until = "stop"'`
  replaces the current phase and the later ones from the next round,
  unless another change or the end of the run comes first, without ending
  the run, and the stream records the change. A change whose phases would
  all end in that round, such as `until = "start"` once the compressor has
  started, is refused, since it would end the run. The finals stay those
  of the file. A value outside the range `idm-drive` allows a
  register, -1 to 4 kW for 74 and 4108 and -1 to 1 kW for 88, is refused,
  in a file and a change alike. It took the place of
  `tools/drivepv.py`, which wrote such a schedule through `idm-write` beside
  `idm-dump --watch`.
- `idm-runtable` lines up what was written with what the controller
  did, from the output of `idm-drive`, or from a watch and the write log of
  `tools/drivepv.py` for the runs before it, with a webwatch of `idm-web`
  beside either: `idm-runtable DRIVE --web WEBWATCH`, and `--last` for the
  newest row as a status line while a run goes on.

All of these programs read the controller's software version first. Writes
and changes of the user level only go ahead if it matches the version the
table describes, in `data/navigator-10-software.tsv`. Reads work on any
version but warn if it differs, and every capture records the version.

Before you can connect, you need to switch Modbus TCP on in the controller: in
the service level, go to "Gebäudeleittechnik" and set "Modbus TCP" to "Ein".
The service code is today's day and month. The controller then answers on
port 502 with unit id 1, `navigatorPort` and `navigatorUnit`.

## Layout

|                                               |                                                                                                                                                    |
| --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| `data/navigator-10-registers.tsv`             | the parameter list and the controller's register page, transcribed, each range as printed beside the one measured; the single source of truth      |
| `data/navigator-10-enums.tsv`                 | enumerated values, as printed in the manual, and the codes measured beside them, each marked by its source                                         |
| `data/navigator-10-measured-enums.tsv`        | codes of an enumeration measured on the machine that the manual does not print, each with its evidence; hand-written                               |
| `data/navigator-10-measured-ranges.tsv`       | ranges measured on the machine where the manual prints none, such as 4122's from 0, each with its evidence; hand-written                           |
| `data/navigator-10-gltmon-parameters.tsv`     | manufacturer's parameter IDs for registers the manual does not list, found by changing a setting and watching which register follows; hand-written |
| `data/navigator-10-targets.tsv`               | the registers that may be written, each with an English name, the name and datatype it was tried under, and what the machine showed; hand-written  |
| `data/navigator-10-software.tsv`              | the controller software the table describes, the only one writes are allowed on; hand-written                                                      |
| `data/navigator-10-settings.tsv`              | the web settings the package names, by id and name, checked against a walk of the settings tree; hand-written                                      |
| `captures/`                                   | raw answers from a real machine, apart from what the parameter list already says; not in git; `captures/README.md` explains the files              |
| `tools/transcribe.py`                         | regenerates both TSVs and the targets module from the manual's PDF, or without it from the TSVs it replaces                                        |
| `tools/capture-dump`                          | captures a dump, `idm-dump` and the sensors over the web, under the name `captures/README.md` gives                                                |
| `schedules/`, `lib/runtable/`                 | the schedules `idm-drive` runs, and lining a run up with what the controller did, `idm-runtable`                                                   |
| `lib/core/IDM/Modbus/TCP/Internal.hs`         | Modbus framing; `lib/core/IDM/Modbus/TCP.hs` is the part a consumer can use, which can neither connect nor write                                   |
| `lib/core/IDM/Navigator/Register.hs`          | the types that describe a register, and decoding                                                                                                   |
| `lib/idm-modbus/IDM/Navigator/Table.hs`       | the register table, parsed at compile time                                                                                                         |
| `lib/idm-modbus/IDM/Navigator/Software.hs`    | the controller's software version, as the table states it and as a session reads it                                                                |
| `lib/idm-modbus/IDM/Navigator/Client.hs`      | sessions and paced reads                                                                                                                           |
| `lib/idm-modbus/IDM/Navigator/Target.hs`      | the write targets; generated                                                                                                                       |
| `lib/idm-modbus/IDM/Navigator/Write.hs`       | writing, with the cost in the type                                                                                                                 |
| `lib/core/IDM/Navigator/Write/Core.hs`        | what a write sends and what it results in, for any register; private to the package                                                                |
| `lib/internal/`                               | the core of a link, which both channels share, and what the hold of the installer level decides; private to the package                            |
| `lib/idm-modbus/IDM/Navigator/Web.hs`, `Web/` | the web backend: its protocol, a read-only session, and the user level                                                                             |
| `doc/`                                        | what is known about the controller, by topic, and from where; `doc/README.md` lists the documents                                                  |
| `doc/verification/`                           | one measurement each, dated; the title states the result                                                                                           |
| `doc/verification/2026-09-20-display.tsv`     | what the controller's web pages showed, copied from the screen by hand                                                                             |

To correct the table, put a newer revision of the manual in `manual/` and
re-run `tools/transcribe.py`. Git ignores `manual/`, since the document
belongs to the manufacturer. The script generates the two TSVs and
`lib/idm-modbus/IDM/Navigator/Target.hs`. Don't edit those by hand, or the
next revision of the manual can no longer be applied cleanly.

## Protocol quirks

- **32-bit floats arrive low word first.** This is the opposite of the usual
  Modbus convention, and the most common bug in community configurations.
- **A sensor that is not installed returns a placeholder instead of an
  error**: `-1.0` for a `FLOAT`, `-1` for a `UCHAR` (which arrives as a full,
  signed register), and `65535` for a `WORD`. The library returns `NoValue`
  for these, so a -1 does not end up in your temperature data. Where the
  placeholder could also be a real reading, such as -1 °C outdoors, it returns
  `NoValueOr` instead.
- **The Navigator stalls if you poll it too often.** Requests are spaced out
  by default.

`doc/modbus.md` has the rest.

## Home automation

Nothing uses this library yet. There are two options: a standalone daemon
built on the library, which is more likely, or an MQTT bridge to Home
Assistant using its discovery protocol, which is how most non-Python
integrations do it. Either would be a separate consumer of this package, and
the decisions about what the heat pump should do would be made there, not
here.

## No warranty

This software comes with **no warranty of any kind**. The authors take no
responsibility for what it does to your heat pump, your house, or anything
else; you use it at your own risk. It talks to the controller through
interfaces that the manufacturer documents only partly or not at all, it
writes registers that start and stop the compressor, and it can change the
controller's user level, which unlocks settings not meant for owners. If your
heat pump stops heating, breaks, or loses its warranty, that is your
responsibility, not ours.

## License

BSD-3-Clause.

Not affiliated with, endorsed by, or connected to iDM Energiesysteme GmbH. The
manufacturer's documents belong to them and are not redistributed here.
