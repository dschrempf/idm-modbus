# A malformed Modbus frame is printed unredacted

An idea from 2026-12-14 to 2026-12-16, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M6). Checked in the
code on 2026-12-16: it holds.

A `Malformed` frame is printed as hex as it arrived: by `endingText`
(`lib/capture/IDM/Navigator/Capture.hs`) into a drive's `lost` line, and
by `failureText` (`app/dump/Main.hs`) to stdout. Where the frame answers a
read of 500 or 501, it could carry the myiDM identifier. It needs the
controller to answer such a read with a malformed frame, which is
improbable. The web side's counterpart, a close frame, is redacted since
2026-12-14.

## Decided

Dominik, 2026-12-16: print the length only, "a malformed frame of N
bytes", in `endingText` and in `idm-dump`'s `failureText`, which prints
`show e` of the `Failure` and so the frame's bytes too; drop the bytes
everywhere rather than redact by address.
