# Defects

Each carries a mark:

- **read**: the code path checked again after the reviewer, by reading;
- **reported**: one reviewer read the path, not checked again.

Nothing was reproduced; the heat pump was not contacted. The suite passed at
`4afb2e5`.

## Important

**B1 `graph-detail-of-a-graph-missing-from-its-list-never-matches`.** Read, and
the capture checked. `Web.hs:259-265` (`namesGraph`), the same rule in
`tools/webprobe.py:344-355`. An answer to a graph `detail` is recognized only
where its name occurs exactly once in its own `graphs` list, with the id asked
for. At Kunde, graph 2 answers as `Kältewerte`, but the list in the same answer
leaves it out (`captures/navigator-10-webgraph-20.24-2608-2026-11-10-2137.json`;
graph 2 answering at Kunde is in `doc/web-backend.md`). So
`GraphDetail (GraphId 2)` waits out the patience, fails `NoAnswer`, and the link
drops the session for every part of the program. Two graphs of one name fail the
same way: graphs are named by hand. Fix: require the id where the name occurs
once in `graphs`; where it is absent, accept on span and step, as one request is
in flight per session. The same in Python, and a check on the 2137 shape. About
10 lines in each language.

**B2 `level-change-failure-hides-whether-the-save-went-out`.** Read.
`Web/Level.hs:95-127,188-192`; `Web/Fachmann.hs:551-555`. `enterFachmann`,
`enterOnce` and `enterAfterTheHour` return `Left Failure` for a failed status
read before the save (nothing sent), for the save's `drain`, and for the status
read after it. So `claimAfter (Untaken (FailedWith _))` must say `Pending`.
Scenario: a stall times out the status read in `enterOnce`, and nothing is sent.
A technician then enters Fachmann at the display. The hold reads Fachmann on its
next try, takes it for its own, and renews it: a leave and an entry. On exit it
leaves a level it never entered. That is W2 of
`review-for-idm-manager-design-and-defects`, "the exit leave acts on a level the
watch did not enter", again, through a gap in the type. Fix: `Left Failure`
means nothing was sent. Once the save is tried, `change` returns `Sent`, which
also records a failed drain, with `sentAfter :: Either Failure UserLevel`.
`claimAfter` then gives `Unclaimed` for a failure before the save. Moderate:
`Level`, `Fachmann` (`attempt`, `claimAfter`), `app/web`,
`Capture.Web.changeError`, tests. Pairs with T2 of [types.md](types.md).

**B3 `web-close-unbounded-under-the-link-lock`.** Read. Websockets' blocking is
reported, not run. `Web/Connection.hs:161-171`, called under the lock from
`Link/Core.hs:203-207` (`without`) and `:246-250`. `WS.sendClose` runs with no
timeout. A request ends with `Lost SendCut` exactly when `sendTextData` blocked
on a full send buffer. The link then drops the session and `close` sends again
into that buffer. With a live peer that does not read, this can block
indefinitely; with a vanished one, until TCP gives up, about 15 minutes. All
that time the lock is held: web rounds stop, and the hold waits. A `cancel` or
signal that interrupts the blocked `sendClose` skips `N.close` and `killThread`,
which is certain from the code. The session has already left the link, so its
socket and reader thread leak. The premise of D1, the link, that every step
under the lock is bounded by the patience, fails only here. Fix: bound
`sendClose` by the patience, and put `N.close` and `killThread` in a `finally`;
the same in `open`'s use of `hangUp`. About 5 lines.

**B4 `code-entry-setting-id-unchecked-on-a-new-software`.** Read.
`Web.hs:112-150` names 8 setting ids, "nothing says that they hold on another"
software. `Web/Level.hs:139-149` sends `setting`/`save` to `n2CodeEntryExpert`
(12503), guarded only by the software agreeing with
`data/navigator-10-software.tsv`. `doc/software-versions.md` says an update is
re-checked by the settings walk, but nothing compares the walk with these ids.
`check_joins` in `transcribe.py` checks the gltmon joins only. So bumping the
TSV after an update authorizes a `save` to an id nobody checked on the new
software. Two fixes:

- The cheap one: `enterAt` asks `SettingDetail n2CodeEntryExpert` first, and
  saves only on the name `N2_CODE_ENTRY_EXPERT` and the type `actioncode`.
  Whether that detail answers at Kunde is to be checked in a webapi capture.
- The fuller one, recommended: a `data/navigator-10-settings.tsv` of id and
  name, which `transcribe.py --webapi` checks against the walk and refuses on a
  mismatch, as for the gltmon joins, spliced into `Web.hs`. It covers all 8 ids,
  and it fits "the table is data". About 40 lines.

## Minor

**B5 `drive-skips-every-command-after-a-round-that-read-nothing`.** Read.
`Drive.hs:203`:
`maybe (mapM (skip NoSession) cs) (const (sending cs)) (roundSession r)`.
`readRound` over `[]` gives `roundSession = Nothing`, which means both "the
round lost its session" and "the round asked nothing". A drive with
`driveRegisters = []`, whose needs are not due in a round, skips every command
of that round as `NoSession` while the link may hold a healthy session. Without
needs, it never writes. That is idm-manager's lease writer of 74, fed from
outside. `idm-drive` reads 1100 and 4122 every round, so it is not affected.
Fix: gate on "the round lost its session"; the link opens a session for a write
on its own, and checks its software. Plus one check. Small.

**B6 `modbus-close-leaves-the-session-looking-alive`.** Read.
`TCP/Internal.hs:241-242`: `disconnect = N.close . connectionSocket` leaves
`connectionEnded` at `Nothing`. After `Client.close`, `ended` says `Nothing`,
and a write fails `Ended (Lost "…Bad file descriptor")`. That reads as "went
out, may have taken effect" (`Write/Core.hs:160-162`), though nothing was sent.
The link is not affected, since it lets a session go before closing it. A direct
`Client` consumer is. Fix: `disconnect` sets a new `Ending`, `Closed`, so that
later requests fail `Unsent Closed`. A few lines, its rendering in `capture`,
one check.

**B7 `idm-drive-silent-on-other-software`.** Read. `app/drive/Main.hs:121-129`
steps the schedule only on a writable session, and `driveEvent` warns on
nothing. `idm-dump` and `idm-web` print a warning on stderr (`mismatchText`),
and `Readme.md` says reads "warn if it differs". After an overnight update,
`idm-drive HOST schedules/dry-run.toml > …` prints nothing to the terminal,
never steps, and so never ends; `for = 600` does not help. Fix: the warning, a
few lines; decided 2026-12-07, and the run goes on.

**B8 `webprobe-files-a-circuit-or-statistic-answer-under-another-request`.**
Reported. `tools/webprobe.py:330-356, 397-410`: `answers` names only settings
and graphs, and takes any other answer with the right key. Where circuit A's
page never answers, circuit C's answer is filed under A. W7 of the earlier
review, an answer filed by when it arrives, still open for these pages. The
answers name themselves: `heatingcircuitDetail.id`, `statisticDetail.type`
(checked in `navigator-10-webapi-20.24-2608-2026-12-03-2208.json` by the
reviewer). About 6 lines.

**B9 `web-open-tries-only-the-first-address`.** Read.
`Web/Connection.hs:133-135`: `(a : _) -> pure a`. The fix of M7 of the earlier
review, on name resolution, `openFirst`, went into Modbus only, so a host name
whose first record is AAAA connects over Modbus and fails on the web. Fix:
export `openFirst` from `IDM.Modbus.TCP.Internal`, use it here, with its note
that the patience does not bound `getAddrInfo`. About 5 lines.

**B10 `garbled-message-escapes-redaction`.** Read. `Web/Connection.hs:87,232`:
`Garbled B.ByteString` keeps a non-JSON message raw, and `app/web` writes
`show failure` into a capture's `error` and to stderr.
`NotAuthorized (Just greeting)` is unredacted too, harmless while the greeting
is `{"authorized": …}`. So "the connection redacts every message as it arrives"
does not hold for this path. No capture holds a `Garbled` yet. Fix: `Garbled`
keeps its length, or the redacted text. The same change renders a web error by a
`failureText` in `capture`, as Modbus does with `endingText`, not by `show`. The
capture's error text then no longer depends on aeson's `Show`. Small.

**B11 `web-round-goes-on-after-no-session`.** Read. `Web/Rounds.hs:129`: a web
round goes on after a query that found no session. With the backend unreachable,
each query of the round opens a session again, up to 10 s each (5 s to connect,
5 s for the version), under the link's lock: four queries at `--watch 10` make
rounds of 40 s and more, and as many connection attempts, while the hold waits
for the lock. The old `idm-web` did the same. Fix, decided 2026-12-07: the round
stops on a query that found no session, as a Modbus round does; a query refused
or unrecognized still lets it go on. About one line, and a check.
