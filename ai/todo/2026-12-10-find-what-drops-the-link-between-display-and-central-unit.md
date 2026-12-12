# Find what drops the link between display and central unit

A todo since 2026-12-10. The display loses the central unit, notice 20101,
about four times a day for 270 s since the display's software `1.0-4103`
of 2026-11-05, against 0.38 a day for half a minute before; both channels
serve frozen values meanwhile
(`doc/verification/2026-12-10-in-a-20101-the-display-serves-its-last-values-for-270-s.md`,
`doc/controller.md`). Setting the display's address static on 2026-12-09
did not help. Most steps need Dominik at the machine; the house's side is
in the iDM note of `~/shared/haus`.

The measure of each step is the rate, read afterwards from the display's
log, the `history` of `notification` `overview` in a webapi walk: it keeps
100 entries, about ten days at the present rate, so walk at least weekly.

1. **Ask iDM** whether 20101 is known on `1.0-4103` and whether a newer
   display software exists, with the rates and durations above, the
   `BE Version`, `ZE Version` and `uPC` lines of `N2_SERVICE_INFO`, and
   the frozen answers. Most likely to settle it. Asked on 2026-12-10, by
   email to info@idm-energie.com, with the rates and durations, the
   `BE Version` and `ZE Version`, the 20103 at the update's restart and
   the static address, but neither the frozen answers nor the uPC; also
   asked what to check next if no newer software exists. No answer yet.
2. **At the next 20101**, the LEDs at the display's `LAN2`, "LAN intern":
   the yellow one lit is a link, the green one blinks with traffic. Dark
   yellow points at the cable `XS2`, a socket or the central unit's port;
   both lit at the software. The central unit's LEDs H1 to H7, behind the
   control cabinet's cover, under mains voltage: the installer, or a
   camera; no document explains them.
3. **Reseat, then replace `XS2`**, the 2 m Cat.5e patch cable from the
   display's `LAN2` to `X33` "LAN BE" on the central unit (E1088-03 p.
   10); a week's rate after each.
4. **Unplug the building's network** at the coupler `XBB1` for a day,
   with nothing to read meanwhile, and read the log after: 20101 going on
   rules out anything on the building's network.

## What our sessions and the hour say

Settled from the captures on 2026-12-11
(`doc/verification/2026-12-11-20101-comes-as-often-with-a-session-of-ours-as-without-and-seldom-at-night.md`):
a session of this project's tools neither keeps the link up nor brings an
outage on, against two guesses of Dominik's; the ten hours of 2026-12-11
without one were chance, 0.11. A browser's visit is not settled: no
capture records one. The rate follows the hour, 1.5 a day after midnight
to 6 in the late afternoon. That is a lead for every step: whatever
drops the link varies with the hour, the heat pump's operation, say, or
someone at the display or the app. Lining the outages up against the
operating state (1090, 1100, a defrost) in the graphs of a walk would
test the first, without a visit to the machine.

## A computer is on in every outage

Found on 2026-12-12
(`doc/verification/2026-12-12-20101-comes-only-while-a-computer-on-the-buildings-network-is-on.md`;
the house's note names the computer, this repository does not): since
2026-11-16, where the computer's journal begins, all 98 outages came
while it was on, none in its 4.3 days off, a chance of 10⁻⁶·⁶ within
each hour. With it on, the night brings about the day's rate, so the
hour above is mostly its off-time, and the internet's busy hours no
longer support the guess below by themselves. Weekends bring slightly
more, within chance (0.13). It presumably ran before 2026-11-05 too, so
the display's `1.0-4103` and the computer together, not the computer
alone.

This puts a step before all others. Dominik wants an outage captured first
(`detect-a-20101-outage-in-the-library`); after that:

1. **What the computer does on the network** all day: ask Dominik before
   reading anything there but its boot list, which he allowed.
2. **Its network cable out for a day**, with the captures running: at
   about five a day, a day without one has a chance under 0.01.
3. **The computer on with the local network but without the internet**,
   to tell its local traffic from its internet traffic, if 2 stops them.

## Whether the internet's drops bring it on

Dominik's guess of 2026-12-11, untested: the building's internet
connection drops, more often at busy hours (the house's side: the iDM
note of `~/shared/haus`), and the display, which alone of the two
reaches the internet, for myiDM, loses the central unit when it does.
It fits what is known: only the display's software changed with the
rise, so `1.0-4103` may handle a drop that `1.0-4002` rode out; the
static address did not help, the building's network itself being no
cause; and the rate's hour, lowest after midnight and high from 16:00 to
midnight, is that of a busy network. The web's `status` `overview` has
`network` and `myidmInfo`, which may say whether the display is online;
`idm-web --status` prints neither, and the redaction hides the second, so
no capture dates a drop. Before the steps above, cheapest first:

1. **A log of the connection's drops**, if the router or a host keeps
   one, lined up against the 126 outages since 2026-11-05: nothing to
   read on the machine. Ask Dominik where one is.
2. **The display without the internet** for a day or two: myiDM off at
   the display (setting 4656, `N2_MYIDM`), or its internet blocked at the
   router with the building's network kept, then a walk for the rate.
   Unlike step 4, the reads go on meanwhile.
3. **The display's own view in the status log**: `idm-web --status`
   printing `network`, and whether `myidmInfo` is empty, so the loop
   dates every drop. A change to an executable's output, to raise with
   Dominik first; only if 1 finds no log.

Record what each step shows as a measurement in `doc/verification/` and
what it changes in `doc/controller.md`; a fix closes this.
