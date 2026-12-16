# A leave seconds after an entry does not take, and the notice is gone

2026-12-16, evening, on 20.24-2608. The first runs of `idm-web --notices`
and `--show` as one-shot reads: each enters the installer level where it
finds customer level and its read was refused, reads once more, and leaves
the level on exit. Times are the host's.

A leave 3.6 s after the entry acknowledged the notice
`N2_USERLEVELACTIVE` and answered, and the level stayed at installer
level. With the notice gone, nothing through the web left the level; a
renewal raised the notice again, and a leave 34 s after the renewal
took. With the leave held back until 30 s after the last code, the
one-shot read of the notices and the show both took 37 s from customer
level, entering and leaving included, and left customer level behind them.
Under an installer level another program held, each took 1.1 s and
changed nothing.

## What was done

| Time       | What                                                                                                  | Capture                                                      |
| ---------- | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| 20:10:44.9 | `--notices`, from customer level: `entered`, installer level                                          | `captures/navigator-10-notices-20.24-2608-2026-12-16-2010`   |
| 20:10:48.5 | its leave, 3.6 s after the entry: `left`, installer level; 7.7 s in all                               | the same                                                     |
| 20:11:06   | `--leave-installer`: installer level, but no `N2_USERLEVELACTIVE` notice to acknowledge; nothing sent | `captures/navigator-10-level-20.24-2608-2026-12-16-2011.log` |
| 20:11:14   | `--status`: installer level, no notice standing                                                       | none                                                         |
| 20:11:41.4 | `--watch 10 --installer 4768 5888` finds the level open: `renewed`, installer level                   | `captures/navigator-10-webwatch-20.24-2608-2026-12-16-2011`  |
| 20:11:45   | `--status`: installer level, `N2_USERLEVELACTIVE` standing again                                      | none                                                         |
| 20:11      | beside the watch, `--notices`: 1.1 s, 100 notices, no level line                                      | `captures/navigator-10-notices-20.24-2608-2026-12-16-2011`   |
| 20:11      | beside the watch, `--show 4831`: 1.1 s, answered, no level line                                       | none                                                         |
| 20:12:11.9 | the watch's SIGTERM                                                                                   |                                                              |
| 20:12:15.5 | the watch's leave, 34 s after its renewal: `left`, customer level; exit 143                           | the watch's                                                  |
| 20:20:16   | `--status`, by the controller's clock: customer level                                                 | none                                                         |
| 20:20:26.5 | `--notices`, from customer level, with the wait: `entered`, installer level                           | `captures/navigator-10-notices-20.24-2608-2026-12-16-2020`   |
| 20:20:59.6 | its leave, 33.1 s after the entry, having said it waits 29 s: `left`, customer level; 37.2 s in all   | the same                                                     |
| 20:21:19.5 | `--show 5888`, from customer level, 19.9 s after that leave: `entered`, installer level               | `captures/navigator-10-show-20.24-2608-2026-12-16-2021.txt`  |
| 20:21:52.6 | its leave, 33.1 s after the entry: `left`, customer level; 37.2 s in all                              | the same                                                     |

A capture without a suffix is a `.jsonl` with a `.stderr` beside it. The
watch's 7 requests between its two level lines were all answered; the
one-shots beside it found installer level, read at it without an entry,
and, having entered nothing, left nothing. Each
notices capture holds the display's 100 notices. Only the installer
level was written: entries, renewals and leaves.

## What it settles

- **The display's log of notices is refused at customer level**: the
  `history` of `notification` `overview`, which both notices runs from
  customer level found missing, and entered the level for, as the webapi
  captures at customer level hold its `current` alone.
- **A leave seconds after an entry answers, takes the notice, and leaves
  the level standing.** The entry at 20:10:44.9 took, the leave 3.6 s
  later acknowledged `N2_USERLEVELACTIVE`, and the level read installer
  level after it and at 20:11:14. Since a leave is the acknowledgment of
  that notice, `--leave-installer` then had nothing to send.
- **A renewal raises the notice again**, and so is the way out of that
  state: the watch's renewal at 20:11:41.4 brought the notice back, and its
  leave 34 s later took.
- **A leave 33 s after the entry takes.** Both one-shots from customer
  level left it at customer level, holding back their leave until 30 s
  after the code (`tryGap` in `IDM.Navigator.Web.Installer.Core`).
- **An entry 20 s after a leave takes**, as on 2026-11-10
  (`captures/navigator-10-level-20.24-2608-2026-11-10-2056.log`): the
  show's entry at 20:21:19.5.
- **A one-shot read from customer level takes 37 s, and under another
  program's installer level 1.1 s**, so the notices, the outage count's
  one read, come in under a minute either way. At customer level the wait
  is 30 of the 37 s.

## What it does not settle

- **The shortest wait a leave needs**: one at 3.6 s did not take and ones
  at 33 s and 34 s did; nothing between was tried. 30 s is a margin over
  the 20 s an entry after a leave needs, not a measured bound.
- **Whether the level left standing ends on its own sixty minutes after
  the entry**: the watch's renewal came first.
- **What the display showed** when the notice was gone and the level
  stood: no one looked.

## Reproducing

    IDM_PIN=... idm-web HOST --status                 # customer level
    IDM_PIN=... idm-web HOST --notices > N.jsonl 2> N.stderr
    IDM_PIN=... idm-web HOST --show 5888 > S.txt 2>&1   # 20 s or more after the leave before it

and, for the run beside a holder, an `idm-web HOST --watch 10 --installer
4768 5888` started first, on the same host and under the same user. The
3.6 s leave of the first run needs a build before the wait, which `tryGap`
now prevents.
