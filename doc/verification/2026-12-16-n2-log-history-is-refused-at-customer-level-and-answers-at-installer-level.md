# `N2_LOG_HISTORY` is refused at customer level and answers at installer level

2026-12-16, on 20.24-2608. Whether the controller's log, setting 4831
`N2_LOG_HISTORY`, which dates a restart, can be asked outside a walk of the
settings tree, and what it answers at customer level, where the tree does
not list it. Times are the host's.

At customer level its `detail` is refused at once, "setting item [4831] is
not accessible!", in 9 ms; at installer level it answers with the log, 796
rows, in 38 ms. Neither stalls.

## What was done

Three requests of the `detail` of 4831, each by `idm-web` through a session
of its own. No other program of ours ran.

| Time     | Level     | How                                                 | Capture                                                           |
| -------- | --------- | --------------------------------------------------- | ----------------------------------------------------------------- |
| 12:25    | customer  | `idm-web HOST --show 4831`                          | none: it printed `4831 not accessible at user level Customer (0)` |
| 12:30:48 | customer  | `idm-web HOST --graphs 102 --span 7200`             | `captures/navigator-10-webgraph-20.24-2608-2026-12-16-1230`       |
| 12:31:15 | installer | `idm-web HOST --graphs --installer 102 --span 7200` | `captures/navigator-10-webgraph-20.24-2608-2026-12-16-1231`       |

each capture a `.json` and the `.stderr` beside it. The two `--graphs` ask
the graphs' overview, the channels, graph 102 over two hours, and then the
log. The level was customer before each; the one at installer level
entered the level before its first request and left it after its last.

## What they read

The refusal, at 12:30:48.274, arrives under `setting`, as a refused page
does, with a `note` of type `danger` and a `redirect` to an `overview`. The
answer at installer level, at 12:31:14.974, is a `settingDetail` of type
`info`, `redirectId` 4747, as in every walk at installer level since
2026-12-08, and its first rows are the 20999 and 20101 of 2026-12-15
09:37:29.

The capture at customer level drew the warning that it cannot date the
last restart; the one at installer level drew none.
