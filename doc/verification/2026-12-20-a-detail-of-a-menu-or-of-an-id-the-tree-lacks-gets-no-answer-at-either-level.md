# A `detail` of a menu, or of an id the tree lacks, gets no answer at either level

2026-12-20, on 20.24-2614. What the controller answers to a `detail` of a
menu of the settings tree, which `idm-web --show` sends for every id it is
given, at customer and at installer level; and what a page that answers at
installer level only answers at customer level. Times are the host's.

A `detail` of each of four menus got no answer within the 5 s a request
waits, at customer level and at installer level alike, and neither did one
of 99999, an id the tree lacks. A `detail` of a setting that holds a value
answered at once, and one of 5888, a page shown at installer level only, was
refused at once at customer level, as it was on 20.24-2608.

## What was done

Each line is a run of `idm-web HOST` through a session of its own, the time
its start, its duration the whole run's: opening the session, reading the
software, the reads, and closing. No other program of ours ran.

| Time       | Level     | Arguments           | What it printed                                                                    | Run    |
| ---------- | --------- | ------------------- | ---------------------------------------------------------------------------------- | ------ |
| 10:15:20   | customer  | `--status`          | `Customer (0)`                                                                     | 2.3 s  |
| 10:15:22.5 | customer  | `--show 7638`       | `no answer in time`                                                                | 6.06 s |
| 10:15:28.6 | customer  | `--show 6735`       | `no answer in time`                                                                | 6.07 s |
| 10:15:34.7 | customer  | `--show 4761`       | `no answer in time`                                                                | 6.06 s |
| 10:15:40.7 | customer  | `--show 7834`       | `HKC59`, 45                                                                        | 1.06 s |
| 10:15:49   | customer  | `--show 5888`       | refused: entered the installer level at 10:15:53.5, read it, left it at 10:16:26.6 | 37.2 s |
| 10:16:44   | customer  | `--enter-installer` | `Customer (0) -> Installer (2)`                                                    |        |
| 10:16:47.7 | installer | `--show 7638`       | `no answer in time`                                                                | 6.07 s |
| 10:16:53.7 | installer | `--show 6735`       | `no answer in time`                                                                | 6.08 s |
| 10:16:59.8 | installer | `--show 4761`       | `no answer in time`                                                                | 6.06 s |
| 10:17:05.9 | installer | `--show 10256`      | `no answer in time`                                                                | 6.06 s |
| 10:17:18   | installer | `--leave-installer` | `Installer (2) -> Customer (0)`                                                    |        |
| 10:17:21   | customer  | `--show 10256`      | `no answer in time`                                                                | 6.07 s |
| 10:17:31   | customer  | `--show 7638 7834`  | `no answer in time`, then 7834 `HKC59`, 45                                         | 6.56 s |
| 10:17:43   | customer  | `--show 99999`      | `no answer in time`                                                                | 6.06 s |

No capture: each printed only the lines quoted, besides its `software`
line, `T_NAV10_20.24-2614-g9d3f130d0`, and every `--show` that did not
print its setting exited 1. The four menus, each a `sub` in the walk of
2026-12-17 (`captures/navigator-10-webapi-20.24-2614-2026-12-17-2005.json`),
are 6735 `N2_HEATING_CIRCUIT` and 10256 `N2_PV`, items of the root;
4761 `N2_INPUTS_OUTPUTS_INFO`, of 4747 `N2_INFORMATIONS`; and 7638
`N2_HEATING_CIRCUIT_C`, of 6735. 7834 `N2_HC_ADD_ON_TIME_HEATING` is an
`hparam` of 7638.

## What they read

A request that gets no answer in time ends its session, and the next id
went out on a new one: `--show 7638 7834` printed 7834 half a second after
the 6 s the stall took. The stall says nothing of the user level: a menu
stalls at both, and so does an id that names nothing. At customer level an
id the level does not reach was refused, not stalled. On 2026-10-01, on
20.24-1574, 5888 stalled at customer level instead
([2026-10-01-charge](2026-10-01-charge.md)); on 20.24-2608 it was refused
([2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone](2026-12-16-a-leave-seconds-after-an-entry-does-not-take-and-the-notice-is-gone.md)),
as were 6245 and 12763 ([2026-11-07-restart](2026-11-07-restart.md)).

Not tried: whether an answer comes later than 5 s, since the session ends
and nothing reads on; and menus beyond these four, none of them a menu the
walk leaves closed.

## Reproducing

    IDM_PIN=... idm-web HOST --show 7638 7834     # at customer level
    IDM_PIN=... idm-web HOST --enter-installer
    IDM_PIN=... idm-web HOST --show 7638
    IDM_PIN=... idm-web HOST --leave-installer    # 30 s or more after the entry
