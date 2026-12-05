# Design: separation of concerns

What holds: the wire, the register vocabulary, the table and the write
decision stand apart, each behind a module that knows nothing of the next.
`readRound` and `writeWith` take their requests as a record over any monad,
which is what makes a fake controller possible, and a consumer reuses it (the
throwaway consumer ran its whole loop on a fake). The cost in the type of a
target and an outcome is right. Nothing below argues against that layering.
It argues that the layer above the session is missing, so each loop builds its
own.

## D1. One owner per connection: a link

**Now.** A Modbus `Connection` takes no lock (`Internal.hs:278`, `transact`).
Two threads asking at once interleave on the socket, and the first wrong
transaction id ends the connection. Nothing documents it. The session that a
loop holds lives in a private `IORef`, twice: `Rounds.hs:219` and
`Drive.hs:161`. Each keeps its own `track` of `Opened`, `Dropped` and
`Retired`, and its own reopening (`Rounds.readRound`'s `fresh`/`opening`,
`Drive`'s `reopen`). Pacing belongs to a session (`Poll`), so a second loop is a
second client with its own pacing, which is what "stalls when polled hard"
warns against.

**Consequence for the manager.** A recorder and a writer cannot run as two
loops. The consumer had to fuse them into one hand-written loop. It also
copied `Drive.ending` (private, `Drive.hs:259`), because without it the round
after a failed write reuses a dead session and loses every read: `readRound`
checks only how long a held session has been idle, never whether it has
ended.

**Decided (2026-12-05): a lock, grafted carefully.** `IDM.Navigator.Link`
holds one session behind an `MVar`, and is the only way to that session. A
thread that owns the connection and takes requests from a queue would give the
same guarantee, with more machinery.

    withLink :: IO Session -> Poll -> (LinkEvent -> IO ()) -> (Link -> IO a) -> IO a
    readAt   :: Link -> Register -> IO (Either NoSession Sample)
    writeTo  :: Link -> Target c -> Value -> IO (Either NoSession (Outcome c))

The link is parametric in its session, `LinkOn s`, with a requests record,
as `readRound` is, so that the test suite runs it on a fake.

Under the lock, each call does the following in turn:

1. retire a session idle past its limit;
2. open one where none is held;
3. wait out the pause since the last request, whichever thread sent it;
4. send;
5. drop the session if its connection ended (`Client` exports
   `ended :: Session -> IO (Maybe Ending)`).

`Rounds` and `Drive` become clients of a link, and their two copies of the
tracking go. So does M4 of [defects.md](defects.md), a write after a step
that took too long, because the idle check now comes before every request.

### What "carefully" means

- **No arbitrary action under the lock.** The link takes reads and writes,
  not a `Session -> IO a`. An action could block the link indefinitely, an
  HTTP call or a report into a full pipe, or call the link again, which
  deadlocks on an `MVar`. The session never leaves the link, so no caller
  can hold one that has since been replaced.
- **Lock per request, a write whole.**
  - A read takes the lock for one register, so a long sweep does not hold
    off a write for its whole length.
  - A write holds it for all its requests: the check of an EEPROM write, the
    write and the read-back. Then no other request comes between the check
    and what it guards.
  - A round's reads are then no longer contiguous. That changes nothing a
    capture records, since each read carries its own time.
- **Pacing in the link, not the session.** The link keeps the monotonic time
  of the last answer and waits before the next request only as long as the
  interval still requires. A lone request does not wait needlessly, and two
  threads together still pace like one client.
- **Events outside the lock.** An opening, a loss and a retirement come back
  with the call's result, and are reported after the lock is released. A
  report that blocks, or that uses the link, then holds no one up.
- **Exceptions.** `modifyMVar` puts the session back when an exception ends
  the call. `transact` already marks a connection `Abandoned` when an
  exception interrupts a request, so the next call drops it (step 5). Opening
  inside the lock is bounded by the patience. So is every request, which
  bounds how long another thread waits.
- **Shutdown order.** The finals take the lock like any write. A program
  stops its other users of the link before it runs them, so that they queue
  behind nothing. A waiting thread is still bounded by a request's patience,
  so the finals are delayed at worst, never blocked.

### Order of the graft

Each step keeps the executables' arguments and capture lines unchanged, and
the test suite passing.

1. M2 and D3 first, since the link opens sessions through `open`.
2. The link, beside the code that exists, with its own checks on a fake
   controller:
   - requests from two threads never overlap at the fake;
   - the pause holds across threads;
   - a session that a write ended is dropped before the next read;
   - an exception in one thread leaves the link usable by the other;
   - a report that blocks holds up no request.
3. `Rounds` on the link. Its existing checks pass unchanged, and a watch
   capture on the fixture keeps its shape.
4. `Drive` on the link, the finals included. A new check: the finals while
   another thread is in a request.
5. The web channel, after the same pattern (D2).

## D2. The web channel to the same shape

**Now.** The library has a web session and the two level writes, and nothing
above them. The loop of the web watch, its reconnection (`connected` and
`dropEnded`, `app/web/Main.hs:313-323`), the Fachmann hold (`begin`,
`levelRound`) and the exit leave (`leaveAtExit`, `:405-427`) are about 250
lines in the executable. Only `decide` is in a sublibrary, and that one is
private. The consumer copied `connected` and `dropEnded`. A web
`exchange` (`Web/Connection.hs:166`) flushes a shared inbox before each send,
so the web session is single-threaded too, and that is not documented either.
A web session's end is a `Maybe String`, where Modbus has a typed `Ending`.

**Proposed.** A web link as in D1, a `WebRequests` record like
`RoundRequests` so that a web round can run on a fake, and the hold of the
Fachmann level as a library function that takes the link. `CLAUDE.md`
already counts setting the user level as interface, so the hold is no
strategy, and the `fachmann` sublibrary can become public or fold into
`IDM.Navigator.Web.Level`. `idm-drive-reads-the-web-watch-too` then
becomes two links in one process.

**Goes with it.**

- **The session leaves the Modbus link; decided 2026-12-05: fix it with
  D2.** D1 makes the link the only way to its session, but `Reply`,
  `LinkEvent`, `AskedOn` and `RoundEvent` carry the `Session`, so that a
  capture records each read's software. A consumer can call `readOne`,
  `close` or `writable` on it and bypass the lock. The link's author
  proposes a view type in its place: the software, and whether the session
  is writable. It changes `Asked`, `RoundEvent`, `DriveEvent`, `Capture`
  and `Log`. `sessionConnection` goes with it (D7), which `idm-dump
  --widths` uses. The same change should let the link hand back when it
  sent a read: a read's `askedAt` is taken before the link's pause, up to
  150 ms early alone, more behind another thread's request.
- **A check of W1** of [defects.md](defects.md), the exit leave giving up
  on an unread software. D2 moves the exit leave into the library; W4's
  check (5a41df3) runs a fake backend on the loopback interface that the
  check can reuse.

## D3. "Not read" is not "other software"

**Now.** `Client.open` (`Client.hs:91`) and `Web.Session.open` return a
session whose version read failed, and that is deliberate: reads still work
on 20.24-1574. But a version read that failed because the connection ended
leaves a dead session that reports itself as other software. Both channels
then act on the mismatch as if it were final:

- M1: the finals of `Drive` skip every remaining command as
  `SoftwareDiffers`, with tries left unused.
- W1: the exit leave of `idm-web` gives up, and the controller stays at
  Fachmann for up to 60 minutes.

**Proposed.** `open` treats an `Ended`/`Unsent` version read as a failed
opening (close, report, count a try). `Mismatch` keeps `NotRead` only for
a version read that was answered with a refusal (such as 20.24-1574's
`IllegalDataAddress`). Every caller that tests `writable` then tells "retry"
from "stop" by its constructor.

**And the reads.** `sampleOf` decodes with the table whatever the session's
software is (`Client.hs:157`). After an update a moved register, such as
4112 on 20.24-2608, decodes wrongly without a sign. A capture keeps the
software, so replay can tell. A consumer acting on the reading cannot. An
`Agreement` on `Sample`, or on `AskedOn`, makes that visible at the point of
use.

## D4. Rates per need

`rounds` and `drive` take one `Period`, and a `Need` is a fixed register list
(`Rounds.hs:194`). The manager's first requirement is several rates: power
and modes every few seconds, temperatures every 30 to 60. The consumer built
a tick with groups every N ticks on `readRound`. The proposal: a cadence on
`Need`, as a multiple of the round's period, so that a round reads the union
of the needs due. `idm-drive-reads-the-web-watch-too` already leaves a period
per need open.

## D5. `Drive` for a service, not only for a measurement

`Drive` is exposed as interface, but its choices are a measurement's:

- the finals are a fixed `[Command]`;
- reopening for them is fixed at 3 tries, 10 s apart (`Drive.hs:255`);
- the step does not see what its commands came to: `Wrote` goes to the
  report only, so a lease writer has to feed it back through an `IORef`.

**Proposed.**

- Hand the step the outcomes of the last round's commands.
- Make the finals and the reopening policy fields of `DriveOn`.
- Export the finals as a function on a link, with the same exception
  discipline, so that a consumer can call it from its own `bracket`:
  `release :: Link -> [Command] -> IO [Outcome 'Free]`, or the events.

The strategy stays out: the step is still the consumer's.

`idm-drive-takes-a-new-value-without-ending-the-run` asks whether a driver
that takes values while it runs is still a measurement. With this split it
need not be decided per tool. The steerable driver (link, commands, finals)
is interface. The schedule, which decides what is sent, stays the private
measurement it is.

## D6. Captures are the executables' evidence, not the library's interface

**Now.** `IDM.Navigator.Capture` is public. It builds JSON as `String`s by
hand: `quote` (`Capture.hs:137`) does not escape, and `number` prints a NaN as
`NaN` (M3). It has no parser and no version. Other capture formats live only
in executables:

- the scan and widths captures of `idm-dump` (`app/dump/Main.hs:177-209`),
  which `transcribe.py` reads;
- the webwatch and level lines of `idm-web` (`app/web/Main.hs:485-516`),
  which `runtable.py` reads.

Because these live in executables, nothing tests them against the
fixtures, and E2 is the result. `Value` has three renderers: `Capture.number`,
`Schedule.Log`'s, which maps NaN to null, and `app/write`'s, which differs on
`Flag`. `hex` and `stamp` are duplicated in two executables. Redaction
(`redact`, `redacted`) sits in `IDM.Navigator.Web`, the protocol vocabulary.

**Proposed.** A private sublibrary `capture` that holds every capture line of
every executable and its redaction, written with aeson. The test suite checks
the fixtures of `tools/` against it, as it already does for the drive log.
A consumer then does not start a season of recordings in a format that has no
parser (decision 1 of the README).

## D7. What the public surface exposes that it should not

- `sessionConnection` (`Client.hs:18`) together with the re-exported
  `readRegisters` and `parseResponse`. A consumer can read on the session's
  connection, skipping pacing and the software tag, which contradicts "a
  connection only through a session". Drop them, or replace them with a paced
  `readAt`.
- `sessionLink` (`Web/Session.hs:21`): its type lives in a hidden module, so
  it is unusable. Drop it.
- Name clashes across the re-exports:
  - `Register.Drive`, the pump's drive signal, and the `Drive` of
    `IDM.Navigator.Drive`;
  - `Session`, `open`, `close`, `Writable` and `Failure`, in both channels;
  - `Value` and `encode`, which clash with aeson's.

  Rename `Register.Drive` to `DriveSignal`, its constructor's name already.
  The rest are fine qualified; say so in each module's header.

## D8. What a consumer needs and cannot get

- **`exceptionCode`**, the inverse of the exported `exceptionByte`: a record
  of a refusal must round-trip.
- **`toWire :: Register -> Value -> Maybe ByteString`**, an encoding with no
  access check. `encode` refuses read-only registers, so a fixture of what
  the controller sends for a value cannot be built.
- **`navigatorPort` and `navigatorUnit`**: `Port 502` and `UnitId 1` are
  stated in three executables.
- **Named settings.** The web settings a recorder reads, such as 6245
  `N2_MODULATION_OVERVIEW` and 4768, are text literals in every consumer. The
  library names only its private `systemInfo` and `codeEntrySetting`.
- **A `UTCTime` on `AskedOn`.** `askedAt` is a `ZonedTime`, which has no
  `Eq` or `Ord`. `askedMonotonic` means nothing outside the process.
  Recordings compare times across processes.

## D9. Signal handling a writer needs

`interruptOnSignals` and `ignoreSignals` are near-identical in
`app/drive/Main.hs:182-205` and `app/web/Main.hs:434-454`. `Drive` rightly
installs no handler. But every consumer that writes needs exactly this
policy to get its finals on SIGHUP: the first of SIGINT, SIGTERM and SIGHUP
interrupts the main thread, and all three are ignored from then on. Export it
as a helper the program calls, with no handler installed implicitly.

## D10. Layering, proposed

    core (private)       wire, Register, Write.Core                as now
    idm-modbus (public)  Table, Software, Client, Link, Rounds,    + Link, web link,
                         Write, Target, Drive (service shape),       hold, signals
                         Web, Web.Session, web link, Web.Level
                         with the Fachmann hold, Signals
    capture (private)    every executable's capture lines,         new; from Capture
                         redaction, aeson                            and app/*
    schedule (private)   the measurement schedule                  as now

`fachmann` goes into the public library (D2). The executables are then
argument parsing and printing, which is what a consumer would replace.
