# A walk of the web backend takes three minutes, and every answer comes within a third of a second

2026-12-16, on 20.24-2608. Two walks of the web backend at installer level
with `idm-web --walk --installer`, which sends a request 0.5 s after the
answer to the one before, to see whether that pace loses or misfiles an
answer, and how long a walk takes. The walks before were made by a script
that listened until 2 s after each request. Times are the host's.

It loses nothing: both walks asked the same 356 requests in the same order
as the last walk of the script, each entry holds exactly one message, the
reply to its own request, none came unasked, and none failed. A walk takes
3 minutes 7 s from the first request sent to the last answer, against
11 minutes 51 s at the script's pace, and the controller answers in 6 ms
to 323 ms, the median 10 to 13 ms.

## What was done

| Walk | Capture                                                   | Note                                             |
| ---- | --------------------------------------------------------- | ------------------------------------------------ |
| 1    | `captures/navigator-10-webapi-20.24-2608-2026-12-16-1115` | the hold entered the level after the walk began  |
| 2    | `captures/navigator-10-webapi-20.24-2608-2026-12-16-1213` | the hold entered the level before the walk began |

each a `.json` and the `.stderr` beside it, compared with the script's walk
`captures/navigator-10-webapi-20.24-2608-2026-12-15-0820.json`. No other
program of ours ran.

## What the walks read

|                                        | 0820 (script) | 1115                 | 1213                 |
| -------------------------------------- | ------------- | -------------------- | -------------------- |
| requests                               | 356           | 356, the same        | 356, the same        |
| messages per entry                     | 1             | 1                    | 1                    |
| a reply filed under another request    | 0             | 0                    | 0                    |
| without a reply                        | 0             | 0                    | 0                    |
| first request sent to last answered    | 11:51         | 3:08.6               | 3:07.0               |
| answer time, min / median / 95 % / max | —             | 6 / 10 / 33 / 122 ms | 7 / 13 / 29 / 323 ms |
| first `status`, `userlevel`            | 2             | 0                    | 2                    |
| exit                                   | —             | 0                    | 0                    |

The script's capture records no time of answer, so its time runs to the
last request sent. The slowest answer of
1213, 323 ms, is the `detail` of setting 7848; no other took more than
45 ms. The command took 199 s for 1115 and 203 s for 1213, the entry and
the leave of the level included. Each capture holds 14 redaction markers,
as 0820 does, and no MAC address.

In 1115 the hold entered the level 3 s after the walk's first request: its
first `status`, at 11:15:36.3, read customer level, and its entry line is
stamped 11:15:39.5. The pages asked before then came at customer level;
the settings tree, which the walk asks after them, came at installer level.
In 1213 the hold's first round ran before the walk, and its first `status`,
at 12:13:40.6, read installer level.

## Across the captures

Of the 40 webapi captures, 39 parse; the one that does not,
`…-2026-11-10-2108`, was cut short. Their 9,755 entries each hold exactly
one message, and none is a message that came unasked, so listening until
2 s after a request, as the script did, never caught a message after the
answer.

## Graphs over a span of one's choosing

`idm-web --graphs --installer 102 --span 7200 86400:0:79200 24000:0:21600`
at 12:17 (`captures/navigator-10-webgraph-20.24-2608-2026-12-16-1217`)
asked the spans of `…-webgraph-20.24-2608-2026-11-09-1836`, which the
script's session asked by hand. Each `graphDetail`'s `navigation` spans
`fromSecs` less `toSecs`, 7,200, 7,200 and 2,400 s, as in 1836, and the
command exited 0.
