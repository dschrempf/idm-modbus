# A malformed Modbus frame is printed unredacted

An idea since 2026-12-14, left from
`review-of-idm-drive-and-the-repository-in-fix-order` (M6), not checked in
the code; check it before building a fix.

A `Malformed` frame is printed as hex as it arrived: by `endingText`
(`lib/capture/IDM/Navigator/Capture.hs`) into a drive's `lost` line, and
by `failureText` (`app/dump/Main.hs`) to stdout. Where the frame answers a
read of 500 or 501, it could carry the myiDM identifier. It needs the
controller to answer such a read with a malformed frame, which is
improbable. The web side's counterpart, a close frame, is redacted since
2026-12-14.
