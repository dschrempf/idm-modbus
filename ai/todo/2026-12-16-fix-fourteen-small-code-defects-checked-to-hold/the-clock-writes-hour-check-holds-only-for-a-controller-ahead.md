# The clock write's hour check holds only for a controller ahead of the host

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (W4). Checked in the
code on 2026-12-16: it holds.

The clock write's hour check (`lib/idm-modbus/IDM/Navigator/Web/Clock.hs`)
gives `hourMargin`, 10.5 s, at the status answer, but the write itself
lands up to about 6.5 s later. With the controller behind the host, a code
another program spelled up to 10.5 s before may arrive after the hour the
write moved. So the claim of `doc/web-backend.md` that the clock write
never moves the hour under a code on its way holds only for a controller
ahead of the host. Widen the margin by the write's own time, or check
again before the write.
