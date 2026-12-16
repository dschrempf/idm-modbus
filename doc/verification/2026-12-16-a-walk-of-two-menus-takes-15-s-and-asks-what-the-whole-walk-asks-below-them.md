# A walk of two menus takes 15 s, and asks what the whole walk asks below them

2026-12-16, on 20.24-2608. Two walks of a part of the settings tree with
`idm-web --walk [--installer] SETTING...`, which walks the settings below
each menu given, after the status, and finds each menu as the whole walk
would open it: breadth-first from the root, asking only the `overview` of a
menu the whole walk opens. The question: how long a walk of one or two menus
takes against the whole walk's three minutes
([2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second](2026-12-16-a-walk-of-the-web-backend-takes-three-minutes-and-every-answer-comes-within-a-third-of-a-second.md)),
and whether it asks below a menu what the whole walk asks there. Times are
the host's. No other program of ours ran.

A walk of the PV menu and the hot water menu at installer level took 15.4 s
from the first request to the last answer, 29 requests, and 38 s as a
command, most of it the wait before the leave of the level. Below the two
menus it asked the same 27 requests in the same order as the whole walk of
the same day. A walk at customer level of two menus one level down, and of
the relay test menu, which that level does not list, took 18.7 s, 37
requests: it opened every menu of the level in its search for the relay
test menu, and asked nothing of it.

## What was done

| Walk | Command                                       | Capture                                                   |
| ---- | --------------------------------------------- | --------------------------------------------------------- |
| 1    | `idm-web HOST --walk --installer 10256 10151` | `captures/navigator-10-webapi-20.24-2608-2026-12-16-2111` |
| 2    | `idm-web HOST --walk 9941 6742 11824`         | `captures/navigator-10-webapi-20.24-2608-2026-12-16-2112` |

each a `.json` and the `.stderr` beside it. 10256 is `N2_PV`, 10151
`N2_DHW_HEATING`, both listed at the root of the settings tree; 9941
`N2_HOTWATER_CHARGE` is listed in 10151, 6742 `N2_HEATING_CIRCUIT_A` in 6735
`N2_HEATING_CIRCUIT`, and 11824 is `N2_RELAY_TEST`, a menu the walk never
opens, listed at the root at installer level only
(`captures/navigator-10-webapi-20.24-2608-2026-12-16-1213.json`).

## What the walks read

|                                     | 1               | 2              |
| ----------------------------------- | --------------- | -------------- |
| user level, the first `status`      | 2               | 0              |
| requests                            | 29              | 37             |
| of them `overview`s of a menu       | 5               | 21             |
| messages per entry                  | 1               | 1              |
| without a reply                     | 0               | 0              |
| first request sent to last answered | 15.4 s          | 18.7 s         |
| answer time, min / median / max     | 8 / 20 / 409 ms | 9 / 14 / 37 ms |
| the command, through `nix develop`  | 38.3 s          | 20.8 s         |
| exit                                | 0               | 0              |

The slowest answer, 409 ms, is the `detail` of 10396
`N2_PVCONSUMPTIONOFFSET`. Each capture names the menus given in its
`below`.

Walk 1 asked the status, the root's `overview`, and then 27 requests that
are, in the same order, requests 276 to 302 of the whole walk at installer
level at 12:13 (`…-2026-12-16-1213.json`): the `overview` of 10256 and its
settings, then of 10151 and of the two menus in it, 9941 and 10207, with
their settings. Its 38 s as a command are the entry of the level before the
first request, the walk, and the leave, which waited 14 s so as to come no
sooner than 30 s after the entry; its stderr holds the entry and the leave.

Walk 2 found 6742 in the listing of 6735 and 9941 in that of 10151, and
walked each where it found it. The root at customer level does not list
11824, so the search opened every menu of the level, 21 with the root, and
then warned `no menu 11824 in the settings tree at this user level: not
walked`. Of 11824 it asked nothing.

## What it means

A walk of a part answers a question about one menu in about 15 s of
requests, at the half-second pace, against the whole walk's three minutes,
and at installer level in about 40 s with the entry and the leave. An id
the level does not list costs the `overview` of every menu of the level,
about 20 requests at customer level, and walks nothing.
