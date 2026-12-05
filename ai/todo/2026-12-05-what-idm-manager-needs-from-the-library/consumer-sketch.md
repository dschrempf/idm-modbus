# A consumer written against the public library

A throwaway consumer, written on 2026-12-05 to find where the public library
falls short of idm-manager's first version. It uses only the public library,
not `core`, `fachmann` or `schedule`, and is not kept: it lived in
`/tmp/idm-consumer/`.

It holds:

- a Modbus loop that reads at several rates on `readRound`;
- a writer of 74 under leases, beside the loop, in one thread that owns the
  session;
- a web recorder on a thread of its own;
- the same lease writer on `drive`, for comparison;
- a replay test that runs the whole loop on a fake controller and a fake
  clock.

The test checks that a lease is renewed, that the release value goes out
exactly once after expiry, and that a new session opens after a forced drop.

It built and passed its tests.

## What it had to work around

Each item names the proposal of [design.md](design.md) it feeds.

- **Several rates.** It wrote its own tick on `readRound` (D4).
- **A dead session after a failed write.** It copied the private
  `Drive.ending` and dropped the session itself (D1).
- **A writer beside `rounds`.** The held session is private, and sharing it
  is unsafe, so reads and writes went into one hand-written loop (D1).
- **`drive` as a lease writer.** It works, but the step does not see its
  outcomes, so they came back through an `IORef` that the report callback
  wrote. The finals and their reopening policy are fixed (D5). Its exit
  handling is the best piece of the library for a service. The hand-written
  loop could only manage a one-shot release on exception.
- **The web channel.** It copied `connected` and `dropEnded` from
  `app/web/Main.hs`, and wrote its setting ids as literals (D2, D8).
- **Recording.** It wrote its own format, applied `readsMyIdm` by hand,
  copied `exceptionCode`, and imported aeson qualified because of the clashes
  with `Value` and `encode` (D6, D7, D8).
- **Fixtures for read-only registers.** It needed a copy of the register
  marked `ReadWrite` to encode them (D8, `toWire`).
- **Time.** It stored UTC, because `ZonedTime` has no `Ord` (D8).

## What it could not do

- **Write 1710, 1712 or 1713.** They are not targets, and that is right until
  each is measured: `what-glt-requests-1710-1712-1713-do-unsettled`.
- **Make the controller end a lease when the manager dies.** 74 holds its
  last value until a restart (`doc/pv-control.md`, "A value no one renews").
  SIGKILL, an OOM kill or the host losing power leaves it standing. So the
  manager's leases that expire need a small value or a watchdog outside the
  process. That is a fact about the controller, not about the API, and it
  belongs in idm-manager's `outputs.md`, which assumes otherwise.
- **Test the web recorder, or the real `write`, without a socket.** `Writable`
  comes only from a real session, and `writeWith` is private.
- **Read a setting only when it changes.** The controller sends nothing on a
  change, so it must be polled.
