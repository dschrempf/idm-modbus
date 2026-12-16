# Holds on one host share the installer level, and only the last leaves it

2026-12-16, morning, on 20.24-2608. Three web watches at `--installer`
on one host, two of them at a time, each begun and ended beside
another, to see on the machine what the lock the holders on a host share
does: whether a hold that begins or ends beside another leaves the other's
reads at installer level untouched, and whether the last one alone leaves
the level. Times are the host's; the controller's clock ran 3 s ahead.

It does: no read of the first watch was refused from its entry to its end,
none of its level lines says the level fell back, the second and the
third renewed the level they found instead of leaving it, the two that
ended beside another left nothing, and the last left the level. A
`--leave-installer` without `--force` refused while the watches held the
lock and sent nothing.

## What was done

`idm-web --status` read customer level at 09:37
(`captures/navigator-10-status-20.24-2608-2026-12-16-0937.log`). Then three
web watches, each every 10 s of 4768 `N2_SENSORS` and 5888
`N2_EVR_OVERVIEW`, with `--reason` and `--installer`, each ended by a
SIGTERM:

| Watch | Ran           | Capture                                                     |
| ----- | ------------- | ----------------------------------------------------------- |
| A     | 09:37 – 09:43 | `captures/navigator-10-webwatch-20.24-2608-2026-12-16-0937` |
| B     | 09:38 – 09:41 | `captures/navigator-10-webwatch-20.24-2608-2026-12-16-0938` |
| C     | 09:42 – 09:44 | `captures/navigator-10-webwatch-20.24-2608-2026-12-16-0942` |

each a `.jsonl` and the `.stderr` beside it. At 09:39, with A and B
running, `idm-web --leave-installer`
(`captures/navigator-10-level-20.24-2608-2026-12-16-0939.log`). A second
`--status` after C read customer level again, and at 09:45 a show,
`idm-web --show 4768 5888`, at customer level, read which of the two
pages that level reaches (`captures/navigator-10-show-20.24-2608-2026-12-16-0945.txt`). No
other program of ours ran.

## What the watches read

| Time       | What                                                                                                |
| ---------- | --------------------------------------------------------------------------------------------------- |
| 09:37:58.7 | A: `entered`, installer level                                                                       |
| 09:38:37.1 | B: `renewed`, installer level, the level A entered                                                  |
| 09:39:22   | `--leave-installer`: "another program on this host holds the installer level: nothing sent", exit 1 |
| 09:41:08   | B ends: "the level was not left: another program on this host holds the installer level", exit 143  |
| 09:42:31.2 | C: `renewed`, installer level, the level A entered                                                  |
| 09:43:28   | A ends: "the level was not left: …", exit 143                                                       |
| 09:44:40   | C ends, its SIGTERM                                                                                 |
| 09:44:43.9 | C: `left`, customer level, exit 143                                                                 |
| 09:44:59   | `--status`, by the controller's clock: customer level                                               |

Those are all the level lines of the three; none is `fell back`, and no
watch printed a renewal that sent nothing, a wait for another holder's
leave, or a failure. Every read of 5888 answered with its `settingDetail`:

| Watch | Reads of 5888 | First      | Last       | Largest gap |
| ----- | ------------- | ---------- | ---------- | ----------- |
| A     | 34            | 09:37:59.2 | 09:43:26.7 | 10.5 s      |
| B     | 16            | 09:38:37.1 | 09:41:04.6 | 10.5 s      |
| C     | 14            | 09:42:31.2 | 09:44:38.1 | 10.5 s      |

so A read the page every round through B's start and end and through C's
start, and C through A's end, with no round missing. 5888 is the read that
tells the levels apart: at customer level 4768 answers and 5888 answers
"not accessible", as the show at 09:45 read. A read neither page before
its entry: its first round's two `detail`s went out once the entry was
read back, the hold having the link meanwhile.

## What it settles

- **A hold that begins beside another renews the level and leaves the
  other's reads alone.** Until the lock, built the same day, a hold left
  the level it found as it began, which left the first holder at customer
  level until its next read of the level and its entry.
- **A hold that ends beside another leaves nothing**: the exclusive try
  of the lock at exit fails while another holds it shared, and the other
  reads on at installer level.
- **The last holder leaves the level**, whoever entered it: C left the level
  A had entered.
- **`--leave-installer` heeds the lock**, refusing while a holder holds it.

## What it does not settle

- **A hold that begins while another leaves**, which waits for the leave
  (`WaitingForLeave`), and **two that end at once**, which both leave
  nothing: neither came about, and only the suite's fake runs them.
- **Whether a renewal restarts the sixty minutes of a level someone else
  entered**: B and C renewed A's level, but no run lasted sixty minutes
  from A's entry.
- **A holder on another host or under another user**, whose lock is
  another file, and a person at the display, whom no lock holds back.

## Reproducing

    IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 > A.jsonl 2> A.stderr
    IDM_PIN=... idm-web HOST --watch 10 --reason --installer 4768 5888 > B.jsonl 2> B.stderr   # a minute later
    IDM_PIN=... idm-web HOST --leave-installer                                                  # refuses
    kill -TERM PID_OF_B; # a minute later, start C as B; then
    kill -TERM PID_OF_A; # a minute later
    kill -TERM PID_OF_C

with `$XDG_RUNTIME_DIR` set, from customer level, and every watch on the
same host and under the same user.
