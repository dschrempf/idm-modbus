# Messages a person reads, stated once

A todo since 2026-12-17, from the design review of that day. After
`capture-names-stated-once-and-no-derived-show-in-a-capture`.

- The software mismatch is told three times, differently: `Cli.warn`/
  `warnWeb` (`Cli.hs` 150-155) prints the web `Unread` by `T.pack . show`,
  `app/web/Texts.hs` (57-58) by `unreadText`, and idm-write's `refusal`
  (`app/write/Main.hs` 68-70) is a third, for Modbus. One `mismatchLine`
  per channel.
- Modbus has no `failureText`, `refusalText` or `unreadText` beside
  `endingText` in `Capture.Fields`; add them.
- The delivery suffixes "; nothing was sent" and "; the request went out
  and may have taken effect" are in `Schedule/Log.hs` (469-471) and
  `app/write/Main.hs` (95-96): one.
- The two `endingText`s (`Capture/Fields.hs` 205-214, `Capture/Web.hs`
  322-329) say "not sent, the connection had ended" and "not sent, the
  session had ended" for the same case; one wording, shared where the
  constructors are.
- The EEPROM's 300000 cycles are in two strings (`app/write/Main.hs:45`,
  `Cli/Write.hs:80`): an `eepromCycles` constant, beside `Persistence`.
- Modbus capture code imports `IDM.Navigator.Web` for `redacted` only
  (`Fields.hs:66`, `Capture.hs:70`, `app/dump/Main.hs:26`): move the
  marker somewhere channel-neutral.

A changed capture text is a changed format: keep capture strings, or say
in `Changelog.md` what changed.

## Since 2026-12-20

`capture-names-stated-once-and-no-derived-show-in-a-capture` added the
Modbus `failureText` and `refusalText` to `Capture.Fields`, spelled as the
derived `Show` did; the Modbus `unreadText` is still missing.
`modbus-unread-as-the-bad-answer-of-a-read-s-failure` made a Modbus
`Unread` a `BadAnswer 'Reading`, so `Capture.modbusViewText` now shows it
as `DeviceException …` and idm-web's mismatch warning the web one as
`UnreadAnswer (Refused …)`, both by `show`: the `mismatchLine` above
replaces them. The first also left two names a capture states twice: the
`ok`/`exception`/`error` status (`statusOf`, `parseStatus`) and a phase's
`until` (`phaseKeys`, `parsePhase`).
