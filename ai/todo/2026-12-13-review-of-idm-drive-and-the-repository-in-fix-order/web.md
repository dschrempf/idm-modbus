# The web backend

W1 and W2 are checked in the code; the rest is unchecked.

The agent found nothing serious in:

- the fence on `save` and `execute`;
- the entry code near the turn of the hour;
- the clock write's bounds;
- the parsers;
- the one inbox under the lock;
- the leave on exit.

## W1. The installer hold polls with no pause (checked)

`nextDue` (`lib/internal/IDM/Navigator/Web/Installer/Core.hs:134-139`)
returns `t + renewAfter` or `t + entryGap` even where that instant has
passed, and `holdLoop` (`lib/idm-modbus/IDM/Navigator/Web/Installer.hs:309`)
then starts the next round at once. Every round that hands the state back
unchanged repeats it: no session, the level unread, `(Installer, Paused)`,
`RenewalNotSent`, a skipped entry.

- **Scenario A.** The hold has paused. Someone enters the installer level
  within 30 s, at the display or with `idm-web --enter-installer`. Every
  round is `(Installer, Paused)` → `Hold`, so the hold reads the status
  about twice a second, at the session's pace, for up to 60 minutes.
- **Scenario B.** In a restart the websocket refuses connections. The hold
  opens a session on every pass and prints `SessionNotOpened` each time.
- No check covers `nextDue`, or the cadence of a round past due.

**Fix.** Where the instant has passed, `nextDue` gives `latest`. A check on
the fake clock: a hold past due, whose rounds change nothing, rounds once a
period.

## W2. A failed handshake kills `idm-web --watch` (checked)

`WS.newClientConnection` throws `HandshakeException` on a reply other than
101, or on an end of stream before the reply. It is neither a
`ConnectionException` nor an `IOException`, so `caught`
(`lib/idm-modbus/IDM/Navigator/Web/Connection.hs:256-263`) rethrows it.
Per the agent, nothing above catches it: `Web/Link.hs:125`,
`Link/Core.hs:277-279` and `app/web/Main.hs:294-300` let it through.

- **Scenario.** In a restart the controller's web server accepts the
  connection and closes it, or answers 503. The watch exits with an
  uncaught exception instead of opening again a round later.
- In the hold's thread it reaches the action through `Async.link`; in the
  leave on exit it ends the second try.

**Fix.** `caught` maps `HandshakeException` to `Ended (Lost …)`, with a
check on a fake backend that answers the upgrade with 503.

## W3. A late entry can be disowned (unchecked)

`Installer.hs:340-349`, with `claimAfter Preempted = Unclaimed`
(`Installer/Core.hs:236`).

- **Scenario.** An entry answers at customer level, so the claim is
  `Pending` and the state `Tried t`. 30 s later a round reads Customer and
  decides `Try`. The earlier entry takes between that read and
  `enterOnce`'s own status read, so the new entry sees `AlreadyInstaller`
  and reports `Preempted`.
- **Effect.** The claim becomes `Unclaimed` and the state `Unentered`, so
  the hold's own entry is never renewed and is not left on exit.
- `(Installer, Tried)` read by the round itself gives `Renew`
  (`Installer/Core.hs:121`), which treats the same case as the hold's own
  entry.

**Fix.** On `Preempted` with a `Pending` claim, keep the claim, and the
state `Tried`.

## W4 to W7. Nits (unchecked)

- **W4.** The clock write's hour check (`Web/Clock.hs:168-170`, `204-210`)
  gives `hourMargin` (10.5 s) at the status answer. The write itself lands
  up to about 6.5 s later. With the controller behind the host, a code
  another program spelled up to 10.5 s before may arrive after the hour the
  write moved. So the claim of `doc/web-backend.md` holds only for a
  controller ahead of the host.
- **W5.** The controller's close frame reaches a webwatch line and stderr
  unredacted, as `Lost (show e)` (`Web/Connection.hs:128`, `:261`).
- **W6.** `hourCall` (`Web/Link.hs:228-231`) keeps the first call's
  `replyBefore` but drops its `exchangeEnded`, so a loss right after the
  status answer reaches no event.
- **W7.** `Unwritable` overwrites `Entered t` with `Barred`
  (`Installer.hs:330`). Once the next session is writable again,
  `(Installer, Barred)` holds without renewing, and the level lapses at
  60 minutes.
