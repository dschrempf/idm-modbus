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

## Whether our own sessions bear on it

Two guesses of Dominik's, neither measured: an open session keeps the
display connected to the central unit, or accessing the web interface
brings the 20101 on, since outages seemed to come around such visits.
2026-12-11 bears on both, from 08:30 to 18:44 (todo
`detect-a-20101-outage-in-the-library`): a Modbus connection and a web
session open throughout, and a fresh web login every minute, 594 of them,
and no 20101. At four a day, ten hours without one has a chance of about
0.18; at the eight a day of 2026-12-09 to 12-10, about 0.03. That leans
towards the first guess and against a login bringing one on; a browser's
visit may load more than our requests do. Settled from data at hand by
lining up every 20101 since 2026-11-05 in the display's log against the
spans of the captures in `captures/`, a session open or not: the rate
with one against without. Do that before step 2 needs one to come.

Record what each step shows as a measurement in `doc/verification/` and
what it changes in `doc/controller.md`; a fix closes this.
