# `idm-drive` reads the web watch too

An idea since 2026-12-05: no run waits for it, and its library half is D2,
the web link with the installer hold, of
`what-idm-manager-needs-from-the-library`, which makes this a composition
of two links in one process. The test of a renewal without a gap went
there too.

A PV run is two processes today: `idm-drive` over Modbus, and
`idm-web --watch --reason --installer` beside it. Each has its own session
and its own capture, and `idm-runtable` lines the two up by time. The
design of `idm-drive` (2026-11-10) left the web channel out: it is a second
channel, with its own session and the installer level. A need on it is the
same idea as `IDM.Navigator.Rounds`, applied to `IDM.Navigator.Web.Session`.

The goal is one process and one capture per run. The drive's rounds also
read the web watch's settings, and the drive holds the installer level.

## To settle before building

- **Period.** Does the web need share the schedule's `round`, or get a
  period of its own? D4, rates per need, answers it for both channels.
- **Lines.** How do the web watch's read lines and level lines go into the
  drive's stream? `idm-runtable` then reads them there instead of from
  `--web`.
- **The level.** The hold, in the library after D2, runs in the drive, and
  leaving the level joins the finals. What does
  the drive do when it gives up on the level? The web watch keeps reading
  at customer level.
- **Two sessions.** The drive's writes need a Modbus `Writable`, and the
  level needs a web one. Each channel reads the software on its own.
- **`idm-web --watch`.** Does it stay as a standalone command?

## Outside this note

- `idm-drive-replaces-drivepv`, done.
- The runs of `pv-control-of-74-and-88` do not wait for this: they
  run the two processes.

## Dropped 2026-12-16

Two processes serve every run: the lock on the host lets
`idm-web --watch --installer` hold the level beside any other holder, and
`idm-runtable --web`, rewritten in Haskell on 2026-12-16, lines the two
captures up. One process would save a command line and cost a design of
its own.
