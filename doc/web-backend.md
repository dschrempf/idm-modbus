# The web backend

The controller's web interface is a single-page application, and every value
it prints arrives over a websocket. That websocket is the package's second
channel. It carries what Modbus lacks — the refrigerant circuit, the
inverter, the request reason, the history — and the manufacturer's parameter
identifier beside every setting, which is what joins a setting to its
register ([registers.md](registers.md)). Like Modbus, it is served by the
display, which answers from what it last had of the central unit while
the two have lost each other
([controller.md](controller.md#20101-the-display-loses-the-central-unit)).

## The protocol

The websocket is `ws://HOST:61220`; the local PIN travels in the URL as
`auth_code`. Messages are JSON, `{controller, command, data}`. The
controller's JavaScript names five commands: three read, `overview`,
`detail` and `traverse`, and two write, `save` and `execute`
([2026-09-20-webapi](verification/2026-09-20-webapi.md)). `overview` on a
menu yields its children, `detail` on a leaf its value, unit, limits and
`param`. A `detail` of a menu gets no answer, at customer and at installer
level, and neither does one of an id the tree lacks; the request waits out
its patience and ends its session, so that the stall names neither a menu
nor the user level
([2026-12-20-a-detail-of-a-menu-or-of-an-id-the-tree-lacks-gets-no-answer-at-either-level](verification/2026-12-20-a-detail-of-a-menu-or-of-an-id-the-tree-lacks-gets-no-answer-at-either-level.md)).
`idm-web --show` says so for an id whose `detail` stalls, and `--walk` with
the id reads a menu. `IDM.Navigator.Web` has a constructor for each read the library
needs and none for a write; the writes of the private
`IDM.Navigator.Web.Level.Internal` and `IDM.Navigator.Web.Clock.Internal`,
which a program sends through `IDM.Navigator.Web.Link`, are the exception. Nor does it send two reads:
`relaytest`/`overview`, which opens the relay test, and
`authentication`/`overview`, which asks with `userlevel` 4.

Unlike Modbus TCP, the websocket stays open while idle: a watch every 60 s,
with nothing sent between rounds, read every round on one connection
([2026-11-24-modbus-closes-a-connection-idle-for-12-s](verification/2026-11-24-modbus-closes-a-connection-idle-for-12-s.md)).

The controller answers a read in milliseconds, the median 10 to 13 ms and
none slower than a third of a second, one message per request and none
unasked. A walk of every page, the graphs and the settings tree at installer
level, 356 requests each sent half a second after the answer before it,
takes about three minutes
([2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second](verification/2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second.md)).
A walk of the settings below two menus takes about 15 s, and asks below them
what the whole walk asks
([2026-12-16-a-walk-of-two-menus-takes-15-s-and-asks-what-the-whole-walk-asks-below-them](verification/2026-12-16-a-walk-of-two-menus-takes-15-s-and-asks-what-the-whole-walk-asks-below-them.md)).

Timestamps are seconds since 2000-01-01 in the controller's local time; the
status page's `timestamp` is milliseconds since 1970, also local. The
controller's clock runs its own course: 82 s ahead of NTP on 2026-10-01, 28 s
on 2026-11-07, 45 s on 2026-12-10
([2026-10-01-charge](verification/2026-10-01-charge.md),
[2026-11-07-restart](verification/2026-11-07-restart.md)). A `setting`/`save`
of 4537 `N2_SETDATETIME` sets it, at customer level, from the local time with a
literal `Z`, as the web interface sends it, to within half a second. It
leaves no notice, no line in the log and no mark in a graph
([2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone](verification/2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone.md)).
`IDM.Navigator.Web.Clock.Internal` sends that `save`, at the whole second it
names, at customer or installer level, where a status read bounds the offset
past `clockThreshold` and within `clockBound`, unless forced. Since the code
of the installer level is spelled from the controller's clock, it does not
write where either clock is as close to the hour as an entry or a renewal
would not send its code, widened by the time the write itself may take to
land, or where the two stand in different hours, so that a write cannot
move the controller's hour while another program's code is on its way; it
waits for the hour instead.

## What it shows that Modbus does not

No register in the parameter list or on the register page carries
([2026-09-20-display](verification/2026-09-20-display.md)):

- the refrigerant circuit: B71 Heißgastemperatur, B78/B78v
  Verdampfungsdruck and -temperatur, B79 Verdampferaustritt, B86/B86v
  Kondensationsdruck and -temperatur, B87 Flüssigkeitsleitung, superheat,
  subcooling, expansion valve position — 4768 `N2_SENSORS` and 5888
  `N2_EVR_OVERVIEW`;
- the inverter: status, motor speed, current, voltage, power, DC bus voltage
  — 6245 `N2_MODULATION_OVERVIEW`;
- board temperature and the central unit's battery voltage;
- most heating circuit settings: Raumeinflussfaktor, the mixer parameters,
  Estrich Heizen, Zuschaltzeit;
- the PV control's forecast and settings — 10263 `N2_PV_POWER` and the menu
  10256 `N2_PV` ([pv-control.md](pv-control.md#sources));
- the request reason, below;
- history, in the graphs, below.

Some registers have no page either: 1032 `FW030`, the cooling block on a
machine without cooling, 1006, the three demands 1091 to 1093, 1122 and
1123, 1124 and 1048 ([2026-09-20-webapi](verification/2026-09-20-webapi.md)).

## The user level

The controller stands at customer level ("Kundenebene"), user level 0, or at
installer level ("Fachmannebene"), user level 2. Several pages answer only
at installer level: 5888, 6245, 12763 `N2_GLTMON`, 4838 `N2_SERVICE_INFO`,
4831 `N2_LOG_HISTORY`, the PV menu 10256. At customer level a `detail` of
5888, 6245, 12763 and 4831 is refused at once, "not accessible", since
20.24-2608
([2026-11-07-restart](verification/2026-11-07-restart.md),
[2026-12-16-n2-log-history-is-refused-at-customer-level-and-answers-at-installer-level](verification/2026-12-16-n2-log-history-is-refused-at-customer-level-and-answers-at-installer-level.md),
[2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone](verification/2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md),
[2026-12-20-a-detail-of-a-menu-or-of-an-id-the-tree-lacks-gets-no-answer-at-either-level](verification/2026-12-20-a-detail-of-a-menu-or-of-an-id-the-tree-lacks-gets-no-answer-at-either-level.md));
on 20.24-1574 one of 5888 stalled instead
([2026-10-01-charge](verification/2026-10-01-charge.md)). 10256 is a menu,
whose `detail` stalls at either level.

`IDM.Navigator.Web.Level.Internal` enters installer level with a `setting`/`save` of item
12503, a code spelled from the controller's clock, from customer level only, and
leaves it by acknowledging the notice `N2_USERLEVELACTIVE`, from installer level
only. The display
switches with it: the level is the controller's, not the connection's. A
restart returns it to customer level.

The controller ends the level sixty minutes after the entry, however
often it was read meanwhile
([2026-10-01-charge](verification/2026-10-01-charge.md),
[2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)),
60 to 61 minutes on a count of its own: set three minutes ahead, the clock
did not move the end
([2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone](verification/2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone.md)).
The code sent again at installer level, a renewal, never leaves the level
and restarts the sixty minutes: it answers as an entry does, the level stays
at installer level, and the notice `N2_USERLEVELACTIVE` keeps the time of the
entry
([2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes](verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md)).
Anyone else can change the level in the meantime: a person at the display or a
remote session. The fallbacks after 8 and 10 minutes on 2026-11-05
([2026-11-05-software-update](verification/2026-11-05-software-update.md))
were no shorter timeout: a watch on the same software held sixty minutes. An
entry sent seconds after a leave answers success and leaves the level at
customer level; sent again 20 s to 1.5 min later it takes
([2026-10-16-charge-pump](verification/2026-10-16-charge-pump.md)).
The other way round too: a leave 3.6 s after an entry answers and
acknowledges the notice, but the level stays at installer level, and with
the notice gone nothing through the web leaves it but a renewal, which
raises the notice again. A leave 33 s after an entry or a renewal takes
([2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone](verification/2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md)),
so a holder leaves no sooner than 30 s after its last code.

The display's log of notices, the `history` of `notification` `overview`,
its last 100, newest first, answers at installer level only; at customer
level the answer holds the notices standing, `current`, alone. Its 20101
and 20999 date each time the display lost the central unit.

`withInstaller` of `IDM.Navigator.Web.Installer`, and `idm-web --watch
--installer` on it, hold the level beside a program's reads: in a thread of
its own, through the program's web link, the hold reads the level every
30 s, enters it, renews it 55 minutes from each entry or renewal, which
never leaves the level, and enters it again where it fell back. An
installer level it finds open without an entry or a renewal of its own that
took, whoever entered it, it renews at once, so that it knows when the sixty
minutes began: whether a renewal restarts a level someone else entered is
open. Since a leave ends the level for every session, the
holders on a host share a lock, one file per controller in
`$XDG_RUNTIME_DIR`: each holds it shared, and on exit leaves the level only
where it takes the lock exclusive, being the last; one that begins while
another leaves waits for the leave. Three watches on one host, two at a time,
each begun and ended beside another, read 5888 every round, the two that
ended first left nothing, and the last left the level
([2026-12-16-holds-on-one-host-share-the-installer-level-and-only-the-last-leaves-it](verification/2026-12-16-holds-on-one-host-share-the-installer-level-and-only-the-last-leaves-it.md)). A program on another host or under another
user, and a person at the display, are not held back by it. Before 2026-12-10
the hold left the level and entered it again 30 s later in place of a
renewal, which its webwatch captures name as `captures/README.md` says; a
70-minute watch on 2026-11-11 held it so, the entry took, and in
the pause 5888 and 6245 answered "not accessible" at once
([2026-11-11-the-web-watch-renews-the-fachmann-level](verification/2026-11-11-the-web-watch-renews-the-fachmann-level.md)).

`readAtInstaller`, and `idm-web --show` and `--notices` on it, read once
rather than hold: at whatever level the controller is at, and what the
level refused once more after an entry, which they leave on exit as a hold
does, under the same lock; an installer level they find they read at, and
neither renew nor leave. From customer level a read of the log takes 37 s,
30 of them the wait before the leave; under a level another program holds,
1.1 s
([2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone](verification/2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md)).

## The request reason

The `system` overview's `heatpump` carries `operationMode` and, while a
request stands, `info`, a bitmask the web interface's JavaScript names. In
heating: 4 `RD_REQ_EXTERNAL_DI`, 8 `RD_REQ_EXTERNAL_BUS`, 16 `RD_REQ_ISC`,
32 `RD_REQ_PV`, 64 `RD_REQ_FROST_PROT`, 128 to 8192 the circuits
`RD_REQ_HK_A` to `RD_REQ_HK_G`, 16384 `RD_REQ_SYS_OFF`, 32768 `RD_REQ_ION`,
65536 `RD_REQ_HEATING_BOOSTER`; bit 1 is cleared before counting and not
named, and more than one other bit reads `RD_REQ_MORE_DEMANDS`. Hot water
and cooling have tables of their own; `reasonBits` in `IDM.Navigator.Web`
transcribes all three. The `home` controller's `detail` carries the same
`info` per widget ([pv-control.md](pv-control.md#sources)).

At rest and in a defrost `info` is absent. A circuit's request read 513, bits
1 and 512, `RD_REQ_HK_C`, and the interface printed "Anforderung HK C"
([2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md));
a PV run read 33, `RD_REQ_PV`
([2026-11-09-power-limit-floor](verification/2026-11-09-power-limit-floor.md)).
A second circuit whose flow stood below its target for 73 minutes while
the heat pump ran never added its bit
([2026-11-09-heating-run-as-on-1574](verification/2026-11-09-heating-run-as-on-1574.md)).

A circuit's page, `system.heatingcircuit` `detail`, says nothing of a
request. Its `info.demand` read 1 for every circuit in 22 walks, switched
off or not, pump off or on, the heat pump at rest or in a run on another
circuit's request; it is most likely the setting `HSx06` `N2_HC_REQUEST`,
`N2_YES` for all three circuits, which was not changed to test it. Its
`activeMode`, like 1501 for circuit D, read "Heizen" for seven hours with
the circuit's set flow at 0.0 °C and its pump off, in its Eco hours
([2026-11-27-a-circuits-demand-is-no-request](verification/2026-11-27-a-circuits-demand-is-no-request.md)).

## The heat and the coefficient

The `system` overview's `heatpump` carries, while the compressor runs,
`performance`: its `production` `power` is the heat, 4126 to 0.07 kW in
the median, and its `number` the coefficient, that heat over 4122 to 0.05
in the median. Its `temperatures` `flow` and `return` are the heat
sink's, B125 and B124, and `source` `temperatures` `in` is B37
`Ansauglufttemperatur`, the air entering the evaporator
([2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw](verification/2026-12-20-the-coefficient-of-performance-peaks-at-a-draw-of-0-9-to-1-4-kw.md#what-was-read)).

## Graphs

`graph`/`overview` lists the graphs, `traverse` every channel the
controller can plot, and `detail` with a graph's `id` and `fromSecs`, a span
back from now, a graph's history. The interface asks 30 hours and eight
days; eight days is as far as the history reaches.

**The controller records every channel**, whether or not a graph holds it.
A channel put into a new graph answers with its history from before, back as
far as any graph's. A graph chooses what a read returns, not what is
recorded. A graph holds ten channels at most and is created or changed by a
`save`, by hand in the web interface; no read reaches a channel outside a
graph ([2026-11-09-graphs-record-every-channel](verification/2026-11-09-graphs-record-every-channel.md)).

**A graph answers the channels of the current level.** At customer level
`traverse` lists 37 channels, at installer level 54; most of the 17 more are
the refrigerant circuit's. Read at customer level, a graph of installer-level
channels answers none, and a mixed one its customer-level channels. The
built-in graph 2 `Kältewerte`, at level 2, is left out of the customer-level
`overview` but answers a `detail`
([2026-11-10-a-graph-answers-the-channels-of-the-current-level](verification/2026-11-10-a-graph-answers-the-channels-of-the-current-level.md)).
So a run reads the refrigerant circuit live, from 4768 and 5888, not from a
graph. A `detail`'s answer carries no id: it names its graph, and its own list
of graphs gives the name its id, but for graph 2 at customer level, which it
leaves out. A session takes an answer whose name the list leaves out by its
span, as it has one request in flight, and one whose name the list gives two
graphs, named by hand, as the answer of either.

**A temperature's point is the mean over the interval it closes**, stamped
at the interval's end. The controller thins what it keeps: points every 5
minutes for about the last half hour, then by their age, whatever the span
asked: every 0.85 hours up to a day old, every 1.6 hours to three days and
every 3.1 hours beyond
([2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late](verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md#a-temperatures-points)). A state channel
has a point per change, but at most one per five minutes: a change within
five minutes of the channel's last point is stamped five minutes after it,
with the state then. So the compressor's M1 reads 0 for the first five
minutes of every defrost, though the compressor runs from about a minute
in
([2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes](verification/2026-11-26-a-graphs-state-channel-keeps-one-point-per-five-minutes.md)).
A graph says what the machine did while nobody watched; it does not
replace a watch, and flattens a peak
([2026-10-01-charge](verification/2026-10-01-charge.md),
[2026-11-09-graphs-record-every-channel](verification/2026-11-09-graphs-record-every-channel.md)).
On 20.24-1574 before the restart of 2026-09-23 the state channels were
stamped an hour early; since then their edges match the registers', offset
by the controller's clock alone. A point takes the clock's time, and the
five-minute record runs on the clock: after a write set it back three
minutes, the next point came eight minutes after the last
([2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone](verification/2026-12-10-a-web-write-of-the-clock-takes-at-kunde-and-leaves-the-fachmann-level-alone.md)).

**A restart lays the history before it out anew**
([2026-11-07-restart](verification/2026-11-07-restart.md)). A graph read
after it has the state points from before it 16 to 43 s late, 5:08 to
5:15 apart where the native record has 5:00, and gains points: M1 a stop
ten minutes into every defrost, graph 1's channels 10000 to 10004 one
set of timestamps for all four, each repeating its state. A switch-off
lost the half hour before it. A temperature's points are spaced as
before. So a figure to the second from
before a restart is read from a graph read before it
([2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late](verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md)).
The log 4831 `N2_LOG_HISTORY` dates a restart, at installer level only, so
`idm-web --graphs` and `--walk` ask it after the graphs, and warn where it
was refused or got no reply.

## Statistics

The statistics page books heat, runtime and electrical energy per day, month
and in total. Its runtime and electrical energy agree with the registers; its
heat does not, and it books a day without runtime
([registers.md](registers.md#the-wärmemenge-counters-1746-to-1762)).

## Open

- **What held the installer level 73 minutes** on 2026-11-06, from 11:04:38
  to 12:17:36, with `PV006` changed at the display meanwhile, and what
  returned it to customer level after 8 and 10 minutes on 2026-11-05
  ([2026-11-05-software-update](verification/2026-11-05-software-update.md)).
  A renewal restarts the sixty minutes; whether an entry at the display does
  is open.
- **Why a second circuit's request never shows**: either a circuit does not
  request while the heat pump runs, or `info` holds only the request that
  started it.
