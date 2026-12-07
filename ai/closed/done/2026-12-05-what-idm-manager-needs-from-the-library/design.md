# Design: the layer above the session

What holds: the wire, the register vocabulary, the table and the write
decision stand apart, each behind a module that knows nothing of the next.
`readRound` and `writeWith` take their requests as a record over any monad,
which is what makes a fake controller possible. The cost in the type of a
target and an outcome is right. Since D1, `IDM.Navigator.Link` owns the one
Modbus session of a program behind a lock, and `Rounds` and `Drive` are its
clients (`CLAUDE.md` describes it). What follows is what a consumer still has
to write itself.

## D2. The web channel to the same shape

**Built 2026-12-06**; see the README.

**Now.** The library has a web session and the two level writes, and nothing
above them. The loop of the web watch, its reconnection (`connected` and
`dropEnded`), the Fachmann hold (`begin`, `levelRound`) and the exit leave
(`leaveAtExit`) are in `app/web/Main.hs`. Only `decide` is in a sublibrary,
`fachmann`, and that one is private. The consumer sketch copied `connected`
and `dropEnded`. A web `exchange` (`Web/Connection.hs`) flushes a shared
inbox before each send, so the web session is single-threaded too, which
nothing documents. A web session's end is a `Maybe String`, where Modbus has
a typed `Ending`.

**Proposed.** A web link as `IDM.Navigator.Link` is for Modbus, a
`WebRequests` record like `RoundRequests` so that a web round can run on a
fake, and the hold of the Fachmann level as a library function that takes
the link. `CLAUDE.md` already counts setting the user level as interface, so
the hold is no strategy, and `fachmann` can become public or fold into
`IDM.Navigator.Web.Level`.

**Goes with it.**

- **The session leaves the Modbus link.** The link should be the only way to
  its session, but `Reply`, `LinkEvent`, `AskedOn` and `RoundEvent` carry
  the `Session`, so that a capture records each read's software. A consumer
  can call `readOne`, `close` or `writable` on it and bypass the lock. In
  its place, a view type: the software, and whether the session is
  writable. It changes `Asked`, `RoundEvent`, `DriveEvent`, `Capture` and
  `Log`. `sessionConnection` goes with it (D7), which `idm-dump --widths`
  and `Write` use. The same change should let the link hand back when it
  sent a read: a read's `askedAt` is taken before the link's pause, up to
  150 ms early alone, more behind another thread's request.
- **A check of W1**, the exit leave giving up when the new session could
  not read the software (fixed in 970ee7a, unchecked). D2 moves the exit
  leave into the library; the check of 5a41df3 runs a fake backend on the
  loopback interface that this check can reuse.
- **Renewal without a gap**, on the machine. Whether an entry sent while
  the level is Fachmann restarts the sixty minutes is untested. If it does,
  a renewal needs no leave and no 30 s pause, and the hold has no window in
  which Fachmann-only pages are refused. `enterFachmann` sends nothing at
  Fachmann (`AlreadyFachmann`), so the test means sending the code there,
  which `IDM.Navigator.Web.Level` refuses; a one-off probe, then a
  measurement in `doc/verification/`.
- **The web channel above the connection** gets its checks, which the
  requests record makes possible.

## D3's reads: a sample decoded on other software

**Built 2026-12-06** as `sampleAgreement` on `Sample`.

`sampleOf` decodes with the table whatever the session's software is. After
an update a moved register, such as 4112 on 20.24-2608, decodes wrongly
without a sign. A capture keeps the software, so replay can tell; a
consumer acting on the reading cannot. An `Agreement` on `Sample`, or on
`AskedOn`, makes that visible at the point of use. The rest of D3, an ended
version read counted as a failed opening, is built (6770cb5, 970ee7a).

## D4. Rates per need

**Built 2026-12-07** (7e4c9b0): `needEvery (Every n)`, due in every n-th
round of the `Period`, the first included; `dueAt` says which.

`rounds` and `drive` take one `Period`, and a `Need` is a fixed register
list. The manager's first requirement is several rates: power and modes
every few seconds, temperatures every 30 to 60. The consumer sketch built a
tick with groups every N ticks on `readRound`. The proposal: a cadence on
`Need`, as a multiple of the round's period, so that a round reads the
union of the needs due. The same holds for a web need once D2 has one.

## D5. `Drive` for a service, not only for a measurement

**Built 2026-12-07** (f2892ae), as proposed: the step is handed
`[Written]`, `driveReopening` with `defaultReopening`, and
`release :: DriveRequests s v -> Reopening -> report -> [Command] -> IO Released`.

`Drive` is exposed as interface, but its choices are a measurement's:

- the finals are a field of `Drive`, but they go out only as the end of
  `drive`, so a consumer's own `bracket` cannot call them;
- reopening for them is fixed at 3 tries, 10 s apart;
- the step does not see what its commands came to: `Wrote` goes to the
  report only, so a lease writer has to feed it back through an `IORef`.

**Proposed.**

- Hand the step the outcomes of the last round's commands.
- Make the reopening policy a field.
- Export the finals as a function on a link, with the same exception
  discipline: `release :: Link -> [Command] -> IO [Outcome 'Free]`, or the
  events.

The strategy stays out: the step is still the consumer's. With this split,
the steerable driver (link, commands, finals) is interface, and a schedule,
which decides what is sent, stays the private measurement it is; that
answers the question `idm-drive-takes-a-new-value-without-ending-the-run`
raises for the library.

## D6. Captures are the executables' evidence, not the library's interface

**Built 2026-12-07** (9df3402): the private sublibrary `capture`, with
`IDM.Navigator.Capture` and `IDM.Navigator.Capture.Web`, on aeson; no
parsers, the test suite renders every fixture line again from what it
states. Departures: the Modbus lines keep their `", "` spacing through an
`object` of their own, as `pairs` writes compact JSON; `Schedule.Log` stays
in `schedule`, on the capture's primitives; the redaction stays in
`IDM.Navigator.Web`, since the connection redacts every message as it
arrives. A character beyond ASCII is now raw UTF-8 in a Modbus or drive
line; every real watch, drive and webwatch line rendered again byte for
byte.

**Now.** `IDM.Navigator.Capture` is public. It builds JSON as `String`s by
hand, and exports `field`, `quote`, `number`, `value` and `hex`; since
acecab2 `quote` escapes and a NaN is `null`. It has no parser and no
version. Other capture formats live only in executables:

- the scan and widths captures of `idm-dump`, which `transcribe.py` reads;
- the webwatch and level lines of `idm-web`, which `runtable.py` reads.

Because these live in executables, nothing checks them against the
fixtures of `tools/`; a level line `runtable.py` could not read (fixed in
432592c) was the result. `Value` has three renderers: `Capture.number`,
`Schedule.Log`'s, and `app/write`'s, which differs on `Flag`. Redaction
(`redact`, `redacted`) sits in `IDM.Navigator.Web`, the protocol
vocabulary.

**Proposed.** A private sublibrary `capture` that holds every capture line
of every executable and its redaction, written with aeson. The test suite
checks the fixtures of `tools/` against it, as it already does for the
drive log. A consumer then does not start a season of recordings in a
format that has no parser (decision 1 of the README).

## D7. What the public surface exposes that it should not

**Built 2026-12-06.**

- `sessionConnection` (`Client.hs`) together with the re-exported
  `readRegisters` and `parseResponse` of `IDM.Modbus.TCP`. A consumer can
  read on the session's connection, skipping the link and the software tag,
  which contradicts "a connection only through a session". Drop them with
  D2's view type.
- `sessionLink` (`Web/Session.hs`): its type lives in a hidden module, so it
  is unusable. Drop it.
- Name clashes across the re-exports:
  - `Register.Drive`, the pump's drive signal, and the `Drive` of
    `IDM.Navigator.Drive`;
  - `Session`, `open`, `close`, `Writable` and `Failure`, in both channels;
  - `Value` and `encode`, which clash with aeson's.

  Rename `Register.Drive` to `DriveSignal`, its constructor's name already.
  The rest are fine qualified; say so in each module's header.

## D8. What a consumer needs and cannot get

**Built 2026-12-06**; the time stays a `ZonedTime`.

- **`exceptionCode`**, the inverse of the exported `exceptionByte`: it
  exists in `IDM.Modbus.TCP.Internal`, and `IDM.Modbus.TCP` does not
  export it, so a record of a refusal cannot round-trip.
- **`toWire :: Register -> Value -> Maybe ByteString`**, an encoding with no
  access check. `encode` refuses read-only registers, so a fixture of what
  the controller sends for a value cannot be built.
- **`navigatorPort` and `navigatorUnit`**: `Port 502` and `UnitId 1` are
  stated in each executable.
- **Named settings.** The web settings a recorder reads, such as 6245
  `N2_MODULATION_OVERVIEW` and 4768, are text literals in every consumer.
  The library names only its private `systemInfo` and `codeEntrySetting`.
- **A `UTCTime` on `AskedOn`.** `askedAt` is a `ZonedTime`, which has no
  `Eq` or `Ord`, and `askedMonotonic` means nothing outside the process.
  Recordings compare times across processes.

## D9. Signal handling a writer needs

**Built 2026-12-07** (efb56ed): `IDM.Navigator.Signals`, with an
asynchronous `Interruption` and `interruptionExitCode`; the library now
needs `unix`, so a POSIX system.

`interruptOnSignals` and `ignoreSignals` are near-identical in
`app/drive/Main.hs` and `app/web/Main.hs`. `Drive` rightly installs no
handler. But every consumer that writes needs exactly this policy to get
its finals on SIGHUP: the first of SIGINT, SIGTERM and SIGHUP interrupts the
main thread, and all three are ignored from then on. Export it as a helper
the program calls, with no handler installed implicitly.

## D10. Layering, proposed

    core (private)       wire, Register, Write.Core                as now
    idm-modbus (public)  Table, Software, Client, Link, Rounds,    + web link,
                         Write, Target, Drive (service shape),       hold, signals
                         Web, Web.Session, web link, Web.Level
                         with the Fachmann hold, Signals
    capture (private)    every executable's capture lines,         new; from Capture
                         redaction, aeson                            and app/*
    schedule (private)   the measurement schedule                  as now

`fachmann` goes into the public library (D2). The executables are then
argument parsing and printing, which is what a consumer would replace.
