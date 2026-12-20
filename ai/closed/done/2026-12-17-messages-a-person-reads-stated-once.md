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

## Done on 2026-12-20

Three commits, each building and passing:

- The marker `redacted` moved from `IDM.Navigator.Web.Redact` to
  `IDM.Navigator.Table`, beside `myIdmAddress` and `readsMyIdm`, and
  `IDM.Navigator.Web` no longer re-exports it. `Capture`, `Capture.Fields`
  and idm-dump take it from there, and import nothing of the web for it.
  The redaction itself stays in `Web.Redact`.
- The texts. `Capture.Fields` gained `unreadText` (a Modbus `Unread`,
  spelled as `failureText` spells a `BadAnswer`), `mismatchLine` (both
  versions, for a Modbus session), `unwritableLine` (a refused session's
  mismatch by the channel's `mismatchLine`, with the one fallback text
  that both channels had copied), `Delivery`, `delivery` and
  `deliveryText` (moved from `Schedule.Log`, which re-exports
  `Delivery`), and `endedBeforeText`, the prefix of a request not sent.
  `Capture.Web` gained its own `mismatchLine`, and its `failureText` uses
  `endedBeforeText`. `Cli.warn`/`warnWeb` take the channel's
  `mismatchLine`. idm-web's `Texts.mismatch` went. idm-write's
  `refusal` and `sentText` went, and with them its dependency on `text`.
  `Capture.modbusViewText` uses `unreadText`. `eepromCycles` sits beside
  `Persistence` in `IDM.Navigator.Register`, and the usage and refusal of
  `Cli.Write` show it, while the Haddocks of `Cost` and
  `IDM.Navigator.Write` link to it.
- The two names a capture stated twice: `statusName` spells the
  `status`, and `parseStatus` looks it up by `parseSpelled` among the
  statuses its `exception` allows (`Status` now derives `Traversable`).
  `untilEnds`, `untilText` and `untilOf` in `IDM.Navigator.Schedule`
  spell a phase's `until`, for `Schedule.Log`'s `phaseKeys`/`parsePhase`
  and for `Schedule.Parse`, the third copy, whose messages build the
  spellings from them.

Choices:

- The marker's home is `IDM.Navigator.Table`, not `IDM.Navigator.Register`.
  The table is where the package states what names the machine for both
  channels (`myIdmAddress`, documented as "No capture holds it, from
  either channel"). `Web.Redact` imported it already, and every Modbus
  module that uses the marker imports the table already, so no dependency
  edge was added. `Register` holds the manual's vocabulary as types, and a
  capture's marker is not part of that.
- The Modbus `unreadText` keeps Haskell's syntax, as `failureText` spells
  a `BadAnswer`, rather than words like the web's. A Modbus answer then
  reads the same in a drive file, in idm-write and in a warning, and no
  Modbus text changed. Putting Modbus failures into words would change the
  drive file's `detail`, which the fixtures pin; that is left as a choice
  of its own, still open.
- `mismatchLine` lives in each channel's capture module, where its
  `unreadText` is, not in the CLI. idm-write depends on `capture` but not
  on `cli`'s internals, and idm-web's `Texts` already imports
  `Capture.Web`.
- An unsent request reads "not sent, the session had ended: …" on both
  channels. The fixture files pin neither wording, and no capture in the
  main checkout's `captures/` holds either. The web's wording also
  matches Tenacity's `SessionHadEnded` and the link's vocabulary, and only
  one check (`test/Capture/Tenacity.hs`) had to change, against two for
  the other wording.
- `phaseKeys` writes the `until` through a catch-all,
  `e -> ("until", maybe E.null_ E.string (untilText e))`, after the two
  ends that take seconds. A total split would have needed a type of its
  own for the three keys of a phase's end.
- `parseStatus`'s error on a status and an exception that do not go
  together now reads `"ok": not a status with the exception Just 2`. No
  check or capture depends on it.

Texts that changed (Changelog under "Unreleased"):

- The warning on opening a web session on other software (idm-web) names
  a version not read in words, as `unreadText` does, where it showed
  Haskell's `show` (`UnreadAnswer (Refused …)`).
- A scan's or widths capture's `incomplete` says "not sent, the session
  had ended: …" where it said "…the connection had ended: …". No capture
  holds it.
- `eepromCycles` and `redacted` in the Changelog's entries for
  `Register` and `Table`.

Unchanged: every drive, watch, webwatch and notices line, idm-write's
output, and the Modbus warning (`unreadText` spells as `show` did).

Checked: `cabal test`, 355 checks, all pass, on main 06a3484. There are
two new checks: both channels' `mismatchLine`, and every status
round-tripping, with the two mismatched status/exception pairs refused.

Left: idm-web's `notHeldText` still says "refused, nothing sent" with no
text in the impossible case where the view shows no mismatch, a third
shape of the fallback that `unwritableLine` covers. That fallback exists
only because `NotWritableOn` carries the view rather than its
`Mismatch`. A `SkipReason` carrying the `Mismatch` would remove all three.

Net: the library and executables gained 53 lines (160 added, 107
removed), 56 of them in `Capture.Fields` and 21 in `Schedule`, while
`Schedule.Log` lost 19 and idm-write 10. The tests gained 20 (23, 3).
