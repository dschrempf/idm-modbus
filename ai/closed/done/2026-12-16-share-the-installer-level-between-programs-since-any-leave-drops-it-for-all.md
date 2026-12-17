# Share the installer level between programs, since any leave drops it for all

A todo since 2026-12-16, asked by Dominik, and built now: a lock on the
host, since every capture runs from one, with a renewal where a hold now
leaves as it begins. It comes before
`read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`,
whose one-shot and walk hold the level through it.

## Outcome

Done on 2026-12-16. Steps 1 and 2 were built that morning, the suite
green. Step 3 ran on the machine at 09:37 to 09:45: three
`--watch --installer`, two at a time, each begun and ended beside
another, read 5888 every round, none fell back, the two that began
beside another renewed the level, the two that ended beside another left
nothing, the last left it, and `--leave-installer` refused while they held
the lock
(`doc/verification/2026-12-16-holds-on-one-host-share-the-installer-level-and-only-the-last-leaves-it.md`).
Nothing of the hold changed, so `Changelog.md`, the Haddock but for a
citation, and the usage of `idm-web` stayed; `doc/web-backend.md` and
`ai/doc/web-backend-and-captures.md` cite the measurement.

The one-shot of step 3 does not exist yet: it is step 1 of
`read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`,
whose run on the machine now runs one beside a hold. A holder that begins
while another leaves, and two that end at once, did not come about on the
machine; only the suite's fake runs them.

Decided with Dominik while building:

- A hold renews every installer level it did not see a try of its own take
  to, whoever entered it, not only one it finds as it begins: "if I need
  installer, I ensure it". So two holds that both try after a fall-back,
  one `FoundInstaller`, both renew. `Claim` went with it: the last holder
  leaves whatever installer level stands, and `Pending` keeps only
  whether an entry may still take, for the re-read after `settleTime`.
- `XDG_RUNTIME_DIR` unset or empty: `--watch --installer` and
  `--leave-installer` refuse, the latter but with `--force`.
- The lock is `IDM.Navigator.Web.Lock`, its requests the `HoldLock` of
  `HoldRequests`; the one-shot takes it from there. magix's
  `withBuildLock` was not at hand (no clone of magix); its points
  listed below were followed from this note.
- The names were reassessed after it:
  `reassess-the-names-of-the-level-s-actions-renew-enter-leave-and-others`.

## The problem

The level is the controller's, one for every session, and a leave, the
acknowledgement of `N2_USERLEVELACTIVE`, ends it for all of them. Each
holder acts as if it were the only one:

- `withInstaller` leaves an installer level it finds as it begins, to enter
  its own `entryGap`, 30 s, later and know when its sixty minutes began. A
  second hold that begins while a first holds the level drops the first to
  customer level; the first sees it at its next read of the level, within
  `holdPeriod`, 30 s, and enters again. Meanwhile its reads at installer
  level are refused. The second, finding the level open again after its
  pause, reads at it as at a level not its own (`decide`'s `Hold`).
- On exit a hold leaves where an entry of its own may stand (its `Claim`),
  whoever reads at that level now, so each exit drops the other holder the
  same way, until its next read of the level and an entry.
- A one-shot read that enters the level would drop, as it leaves, whoever
  came meanwhile, and so do the hand-run `--enter-installer`, walk,
  `--leave-installer`.

Today only reads suffer, and a refused read says so. A write at installer
level would suffer worse; none exists yet, since the web's writes, the
level's and the clock's, take customer level.

## The plan

1. **Renew instead of leave as a hold begins.** An entry at installer
   level restarts the sixty minutes
   (`doc/verification/2026-12-10-an-entry-at-fachmann-restarts-the-sixty-minutes.md`),
   so a hold that finds the level open sends the code at once and knows
   when its sixty minutes began without leaving it. `decide` does so already
   for an entry that took late (`Tried` at `Installer` is `Renew`); `begin`
   starts the hold there. `LevelLeaving` goes, and `NotHeld`'s
   `HeldNotLeft`, which only that leave gives. A level a person entered
   at the display is then the hold's to leave at exit, as it is today
   after its leave and entry.
2. **A shared lock on the host**, through the `filelock` package
   (`System.FileLock`, `flock` on Linux), on one file per controller under
   `$XDG_RUNTIME_DIR`, named for the host.
   - Every holder, `withInstaller` and the one-shot of
     `read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`
     alike, holds it shared from before its first read of the level to
     its exit, taking it blocking: one that begins while another leaves
     waits until the leave is done, then finds customer level and
     enters.
   - At exit it lets the shared lock go and tries it exclusive without
     waiting: where it gets it, it is the last, and leaves where an entry
     of its own may stand, as now, then lets it go; where not, it leaves
     nothing, and says so as a hold event. Between the two steps a holder
     that begins takes the shared lock and the exclusive try fails, the
     safe side; two that exit at once may both fail, and the controller
     ends the level sixty minutes later.
   - A holder that dies loses its lock to the kernel, and the level it
     opened stands until the controller ends it, or a later holder renews
     it and, being the last, leaves it.
   - The lock is two requests of `HoldRequests`, so that the `Hold`
     group runs two holders on a fake and no check touches the file
     system.
   - `--leave-installer` tries the lock exclusive without waiting and
     refuses where another process holds it, unless `--force`.
     `--enter-installer` takes no lock: the level it opens is no one's
     once it exits. The hand-run walk between the two ends with the port
     of the walk into `idm-web`, step 2 of
     `read-only-what-a-question-needs-from-the-web-not-a-12-minute-walk`.
   - magix locks its cache the same way, builds shared and the cleaning
     exclusive (`withBuildLock` in `Magix.Build`, `withCacheEntries` in
     `Magix.Cache`); take from it: `filelock`'s `withFileLock`, a
     bracket, for the shared hold, so that an exception lets it go; the
     directory created before the lock; a `tryLockFile` first, and where
     it fails a hold event that the holder waits for a leave before
     `lockFile` blocks, as magix logs "Waiting for running builds"; and
     the lock file never removed, since a holder that opens it anew
     after a removal locks another file. Unlike magix's cleaning, the
     exclusive try at exit never blocks: a watch holds the lock for
     hours.
3. **On the machine**: a `--watch --installer` with a second hold, and
   with a one-shot, begun and ended beside it. Done when the watch's reads
   at installer level are never refused and its webwatch shows no
   `LevelFellBack`; recorded in `doc/verification/`, and what changes of
   the hold in `ai/doc/web-backend-and-captures.md`, "The user level",
   the module's Haddock, `Changelog.md` and the usage of `idm-web`.

## What it does not cover

A person at the display, and a program on another host or under another
user, whose `$XDG_RUNTIME_DIR` differs: a read keeps checking its answer
for a refusal, and a write at installer level reads the level right
before it, as `IDM.Navigator.Web.Level` does. Where idm-manager comes to
hold the level as a service under another user, a flag names the lock's
path.

Past one host, Dominik's first proposal: a service alone enters, renews
and leaves the level, and a program takes a lease through a socket, as
`idm-drive --control` takes a change of phases, ending with its
connection. It could carry every web request too, one session per machine
under one pacing. Not now; an idea when this todo closes.
