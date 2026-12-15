# Read only what a question needs from the web, not a 12-minute walk

A todo since 2026-12-15, asked by Dominik: walks at installer level
(Fachmann) must get faster and more specific.

## What a walk costs

`tools/webprobe.py` sends every request and then listens for
`REQUEST_INTERVAL_SECONDS`, 2 s, after the answer, so each request costs
2 s however fast the controller answers ("well under a second", says the
constant's comment). The cost is the number of requests:

| Walk                                    | Level     | Requests | Time    |
| --------------------------------------- | --------- | -------- | ------- |
| `navigator-10-webapi-…-2026-12-12-1804` | installer | 353      | 11:45   |
| `navigator-10-webapi-…-2026-12-15-0816` | customer  | 127      | 4:12    |
| `navigator-10-webapi-…-2026-12-15-0820` | installer | 356      | 11:59   |

At installer level 274 of the 353 are `setting` `detail`, 547 s, and 41
`setting` `overview`, 82 s: the settings tree is nine tenths of the walk.
The pages take 17 requests, the graphs 22.

## What the walks were for

None of the recent ones needed the settings tree:

- **The outage count**: the `history` of `notification` `overview`, the
  display's last 100 notices, which only the installer level returns
  (at customer level the answer holds `current` alone). One request.
  `find-what-drops-the-link-between-display-and-central-unit` asks for it
  weekly, and `the house archive` asks whether a 20101 came during a capture,
  which is this one request too.
- **The controller's last restart**: `N2_LOG_HISTORY`, one `setting`
  `detail`, installer level only, which dates the graphs.
- **The operating state over a week**: the graphs, 22 requests
  (`doc/verification/2026-12-14-20101-comes-in-every-operating-state-at-its-share-of-the-time.md`).
- **A few settings**: `PV005` and the like, which `idm-web --show` reads
  already, by id.

The whole tree stays the right tool for what it was built for, the
register table's `observed` column.

## Steps

1. **The notices in `idm-web`.** `IDM.Navigator.Web.notifications`
   reads `current` and drops `history`; read `history` too, as a list of
   code, `textEnum`, `info` and `dateTime`, and give `idm-web` a mode
   that prints it, a line per notice, oldest last as the answer orders
   them. It needs the installer level, so it should hold it as
   `--watch --installer` does (`withInstaller`): enter it where it is not
   open and leave it on exit, one command where three run now
   (`--enter-installer`, a walk, `--leave-installer`). The test suite gets
   the history from the answer in
   `navigator-10-webapi-20.24-2608-2026-12-15-0820`, redacted as the
   captures are. Done when the outage
   count since a date takes under a minute, entering and leaving included.
2. **A walk of a part.** `webprobe.py` takes what to walk: the pages,
   the graphs, a subtree of the settings by id, or all of it, the default.
   Each part stays a webapi capture, so `transcribe.py` and the readers of
   captures need nothing new; a capture should say which parts it holds,
   so that a missing request is not read as a missing answer. Raise with
   Dominik before building whether 1 makes this unneeded for the pages
   and the log, so that only the graphs and a subtree are left to it.
3. **The 2 s after each answer.** Find from the captures how late an
   answer's second message ever came after its first (the captures stamp
   the request, not the message, so this may need a stamp per message
   first). If none came later than half a second, lower the interval to
   that and compare a full walk at installer level with the one before:
   the same requests answered, no `no answer in time` warning, nothing
   filed under the wrong request. This speeds a full walk too, which
   steps 1 and 2 do not.

Record the timings of each step in `doc/verification/`, and change the
weekly walk in `find-what-drops-the-link-between-display-and-central-unit`
to the command of step 1 once it exists.
