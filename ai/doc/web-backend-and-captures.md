# The web backend: its two sources, the probe's fence, and the user level

Read before changing the walk of `idm-web --walk`
(`IDM.Navigator.Capture.Walk`), `idm-web` or the `IDM.Navigator.Web` modules, or before reading a web capture or
`doc/verification/2026-09-20-display.tsv` as evidence.

## Two web sources

`doc/verification/2026-09-20-display.tsv` is written by hand: what the
controller's own web pages showed, at the minute they were read. It carries
no addresses, so the mapping it tests is stated only in the register table;
the join is on the sensor designator a register name already holds.

`captures/navigator-10-webapi-*.json` is what the controller's web interface
answered, captured rather than transcribed. It is the stronger witness of the
two, because the settings it walks name their value with the manufacturer's
own parameter identifier, the `FW030` and `BV002` of the parameter list, so
the join to the register table is on the identifier the table already
carries. It is also the only source that carries time: the graph it captures
says when the machine ran, which is what a rise in a counter has to be
attributed to. The controller records every channel `graph`/`traverse`
lists whether or not a graph holds it, about eight days back; a graph only
chooses what a read returns, and creating one is a `save`, done by hand in
the web interface. Since 2026-11-09 seven graphs hold all 37 channels of the
customer level; the 17 more of the installer level, the refrigerant circuit's,
are in 106 and 107 since 2026-11-10. B33, the flow, is no channel at either
level (`doc/verification/2026-11-09-graphs-record-every-channel.md`). A graph
answers those of its channels that belong to the level the controller is at
when it is read: at customer level 106 answers none and 107 only 53, and the
built-in graph 2, of level 2, is left out of `graph`/`overview` but answers
`detail` with its customer-level channels
(`doc/verification/2026-11-10-a-graph-answers-the-channels-of-the-current-level.md`). The
web interface's JavaScript (`main-7UP7UE6I.js`, served by the controller,
read 2026-11-10) asks history only as `graph`/`detail {id, fromSecs,
toSecs, stepSecs}`, of a saved graph, never of a list of channels: a channel
no graph holds has no read of its history. A run reads the refrigerant
circuit live instead, from the settings pages 4768 `N2_SENSORS` and 5888
`N2_EVR_OVERVIEW` in its web watch. The capture is verbatim but for the code that opens the
controller and the strings that name the machine, which are replaced by a
visible marker.

## A graph from before a restart

A graph is exact only back to the controller's last restart; the history
before it comes laid out anew, with no mark where
(`doc/verification/2026-12-05-after-a-restart-the-state-points-before-it-come-about-20-s-late.md`, and `doc/web-backend.md`, "Graphs"). Before citing a graph's point
to the minute, date the last restart before the capture: the log
`N2_LOG_HISTORY`, which only a walk or a `--graphs` at installer level holds,
or a watch that lost the controller. At customer level the log is refused,
so take the graphs at installer level where they are to be read.

The display's log of notices, the `history` of `notification` `overview`,
whose 20101 and 20999 entries date each outage of the link to the central
unit, comes at installer level only too: every webapi capture from
2026-11-11 to 2026-12-10 that holds it was walked at level 2, and the two
at customer level,
`captures/navigator-10-webapi-20.24-2608-2026-12-03-2208.json` and
`…-2026-12-11-2217.json`, hold its `current` alone; the walk at installer
level half an hour after the second, `…-2026-12-11-2245.json`, holds it again.
Since 2026-12-16 `idm-web --notices` reads it alone, entering the level
where it is withheld, to `captures/navigator-10-notices-*.jsonl`; its
`NoticeLog` says `LogWithheld` rather than an empty log.

## What the walk may send

`idm-web --walk` and `--graphs` write the capture over the websocket the web
interface itself uses, through a web link, sending only a `Query`, so only
the three read commands the controller's own JavaScript names, `overview`,
`detail` and `traverse`. The fence is a type: a `Query` renders its command
only through `IDM.Navigator.Web`'s private `Command`, which has a constructor
for each of the three reads and none other, and no `Query` opens the relay
test or asks for user level 4; every `save` is a `Change` of the hidden
`IDM.Navigator.Web.Change`, rendered through its private `Save`, which only
`IDM.Navigator.Web.Level` and `IDM.Navigator.Web.Clock` send. Until
2026-12-16 `tools/webprobe.py` walked, with the same fence as a list.

What the capture contains depends on the user level; without `--installer`
the walk never raises it. At installer level the settings tree also holds
controls — the relay test, a reboot, resets. The web interface acts only on
a `save` or `execute`, but of the controls only `N2_PING` has been asked
its `detail`, so the walk asks `detail` only of the item types in
`valueItems` and never opens the menus in `closedMenus`, by `itemStep` of
`IDM.Navigator.Capture.Walk`, which the suite checks; a new item type stays
unasked until someone has seen what its `detail` does. A walk of a part, `idm-web --walk SETTING...`,
opens a menu given only where its search, breadth-first from the root by the
same `itemStep`, finds it listed as a menu the whole walk opens
(`settingsBelow`), so a typo cannot open the relay test. `idm-web --show`
asks whatever id it is given; a `detail` of a menu gets no answer
(`doc/web-backend.md`, "The protocol").

## The user level

`IDM.Navigator.Web.Level` enters the installer level with a `setting`/`save` of
item 12503, a code spelled from the controller's clock, as a number, from
customer level only, and leaves it by acknowledging the `N2_USERLEVELACTIVE`
notice. Both work on the machine, and the display switches with them. The
level is the controller's, not the connection's: it holds until it is left or
the controller ends it, sixty minutes from the entry, however often it was
read meanwhile, on both softwares
(`doc/verification/2026-11-09-heating-run-as-on-1574.md`). Anyone else may
change it sooner, a person at the display or a remote session, so a watch that
needs it checks it every round and enters it again. An entry sent seconds
after a leave answered success and left the level at customer level; sent
again 20 s later it took (2026-11-10,
`captures/navigator-10-level-20.24-2608-2026-11-10-2056.log`). The frost
protection wizard's code page is not a way in: it answers "wizard is not
available!" unless a wizard runs.

`withInstaller` in `IDM.Navigator.Web.Installer` holds the level for a program
through the writes of the level, and `idm-web --watch --installer` runs on it.
Through the program's web link, its first round before the action begins, so
that a walk or a watch begins at installer level, and the later ones in a
thread of its own, it reads the level with a `status` `overview` every
`holdPeriod`, and `decide`, in
`IDM.Navigator.Web.Installer.Core` of the private sublibrary `internal`, says
what to do: enter it from customer level; renew it, `renewAfter` from the
last entry or renewal, by sending the code again at installer level, which
never leaves the level and restarts the sixty minutes
(`doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md`);
renew at once an installer level it did not see a try of its own take to,
whoever entered it, so that it knows when the sixty minutes began; enter again
where the level fell back. A try is an entry or a renewal: one that answered
but left the level at customer level, one declined and one that failed are
each a try that did not take. Only one that went out, or may have, leaves a
code that may take late, `CodePending`, which the leave on exit reads the
level again for; whatever code went out last, `CodePending` or
`CodeTaken`, the leave waits until `tryGap` after it (`LeaveWaits`): a leave
3.6 s after an entry acknowledged `N2_USERLEVELACTIVE` and left the level
standing, with no notice to leave it by but a renewal's
(`doc/verification/2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md`). After
`maxTries` of them in a row, `tryGap` apart, the watch reads on at customer level and tries
no more, so that it cannot run into `N2_USERLEVELINPUTBLOCKED`. The module
documents the three constants and the measurement behind each. Without a
`Writable` it tries nothing. The holders on a host share a lock,
`IDM.Navigator.Web.Lock`, one file per controller in `$XDG_RUNTIME_DIR`, held
shared from before the first read of the level, waiting while another holder
leaves. On every exit, with SIGINT, SIGTERM and SIGHUP ignored from the first
of them on, it lets the shared lock go and tries it exclusive without waiting:
where another holder holds it, it leaves nothing; otherwise it leaves the
level, whoever entered it, holding the lock exclusive until done
(`doc/verification/2026-12-16-holds-on-one-host-share-the-installer-level-and-only-the-last-leaves-it.md`). After an
entry or a renewal it did not see take, it reads the level again `settleTime` later before
it gives up the leave.
`readAtInstaller`, which `idm-web --show` and `--notices` run on, is the
one-shot beside the hold: under the same lock it reads at whatever level
it finds, enters the level only where the read says what was refused, by
the hold's own rounds (`entryStep`), reads that once more, and leaves as
the hold does where its own code went out; a level it finds it never
touches. It takes an `IO ()` it runs before its exit, where `idm-web`
ignores its signals.
`leaveInstaller` acts from installer level only, and at customer level it
sends nothing. It exits at once, having sent nothing, on other software, at a
level neither customer nor installer level, or at installer level without the
notice. Each change of level is a line of the webwatch with `level` and
`userLevel`, and no `request`, which `captures/README.md` describes, and with
them what `renewed` meant before 2026-12-10. A 70-minute watch on 2026-11-11
left the level at 55 minutes, and the entry after the 30 s gap took
(`doc/verification/2026-11-11-the-web-watch-renews-the-fachmann-level.md`).

Xerolux/idm-heatpump-hass, `docs/wiki/Navigator-Protocol-Analysis.md` in
`community/`, says the opposite: that a code spelled from the clock opens
the display's service menu only, and the websocket's technician level needs
a per-installation code from iDM's service partners. It tried another route,
`authentication/save` with `{"userlevel": 4, "code": …}`, which the
controller's JavaScript sends and which answers `{"authorized": false}` to a
wrong code. On 12503 it reports a "wrong" entry that answered with notice
20005 `N2_USERLEVELACTIVE` — "Fachmanncode aktiv" in the web interface's
translations, the notice an entry raises here: most likely an entry that
worked, read as a failure. Two of its reports bear on `Level`
and are untested here: repeated wrong entries block the code input for a
while (`N2_USERLEVELINPUTBLOCKED`), so a retry of the entry must stay
bounded; and several websocket sessions at once answered without
interfering.
