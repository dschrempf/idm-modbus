# Modbus `Unread` as the bad answer of a read's failure

A todo since 2026-12-17, from the design review of that day; Dominik
agreed.

`Unread` (`Client/Internal.hs` 68-84, mapped by `unreadOf`, `Client.hs`
168-176) copies `Failure 'Reading` without `Ended`/`Unsent`, and
`UnreadShort` drops the byte count. So `Capture.Fields.versionStatus`
(124-128) restates `failureStatus` (171-174). The web `Unread` mirrors
`Refused`/`Unrecognized` the same way.

Change: split `Failure d` into `Ended | Unsent | BadAnswer (Answer d)`,
so that `Unread` is `BadAnswer 'Reading`'s content and `versionStatus`
goes. `failureEnding :: Failure d -> Maybe Ending` falls out of the split;
put it in `IDM.Modbus.TCP` and replace the copies in `Client.hs`
(168-171) and `Capture.hs` (188-189); the tests' copies go with
`one-fake-modbus-link-for-the-tests`. Do the web side alike, which also
answers the idea `web-query-failure-could-exclude-notauthorized`.

`Failure` is indexed by `Direction` (N1 of
`review-of-modularity-and-types-with-four-defects`): keep the index on the
answer. A capture's text must not change; the fixtures pin it.

## Done on 2026-12-20

`IDM.Modbus.TCP`'s `Failure d` is
`Ended Ending | Unsent Ending | BadAnswer (BadAnswer d)`, a plain type,
and `BadAnswer d` the GADT that
keeps the `Direction` index: `DeviceException`, `ShortResponse`,
`UnexpectedFunctionCode`, `UnexpectedUnit`, and `UnexpectedCount` a
read's only, `UnexpectedEcho` a write's only. The type has the name of
its constructor, since `Answer` is `IDM.Navigator.Client`'s sample answer,
which a consumer imports beside `IDM.Modbus.TCP`. `Client`'s `Unread` is
`type Unread = BadAnswer 'Reading`, so that `UnreadShort` no longer drops
the byte count; `Capture.Fields.versionStatus` went for `answerStatus`,
which `failureStatus` uses too, and its three callers write
`either answerStatus StatusOk`.

`failureEnding :: Failure d -> Maybe Ending` is in
`IDM.Modbus.TCP.Internal`, exported by `IDM.Modbus.TCP`:
`one-fake-modbus-link-for-the-tests` uses it in place of
`test/Link.hs`' and `FakeController.endingOf`'s copies, which this todo
left alone. No library code uses it: `Client.readSoftware` needs the
answer too, so it matches the three constructors, and `Capture.linkTry`
tells `Unsent` from `Ended`, which is not the ending rule; neither was a
copy to replace.

The web alike, in `IDM.Navigator.Web.Connection`, re-exported by
`Web.Session`: `Failure` is `Ended | Unsent | BadAnswer BadAnswer`, the
answer `Unrecognized` or `Refused`, and Connection's `ending` became an
exported `failureEnding`. `NotAuthorized` moved to a new `OpenFailure`,
beside `OpeningEnded Ending`, which `open`, the web link, rounds, hold
(`UnheldNotOpened`) and walk carry for an opening, and
`Capture.Web.openFailureText` says. That settles the first part of the
idea `web-query-failure-could-exclude-notauthorized`, closed with this;
its second part, `SkipReason`, went to the idea
`skipreason-of-a-read-could-exclude-notwritableon`. The web `Unread`'s
`UnreadRefused` and `UnreadUnrecognized` are one
`UnreadAnswer BadAnswer`.

Choices:

- `OpeningEnded` takes an `Ending`, as Modbus's `VersionReadEnded`
  does, rather than a `Failure`, which would have admitted a `BadAnswer`
  no opening meets. A version read that finds the session ended, once
  `Unsent`, now reads as its ending alone, without "not sent, the session
  had ended: "; no capture holds that text.
- No capture's text changed: todo 15's `failureText` spells a
  `BadAnswer` as its answer alone, as the derived `Show` did before the
  split, and `Failure` derives `Show` again. Before the rebase onto 15, a
  hand-written `Show` instance did that; the rebase dropped it.
- `Capture.modbusViewText` still writes a Modbus `Unread` by `show`,
  now `DeviceException IllegalDataAddress` where it was
  `UnreadRefused IllegalDataAddress`, in a scan's or widths capture's "a session runs …"
  only; no capture holds it. `messages-a-person-reads-stated-once` adds a
  Modbus `unreadText`, which should replace it.

Net: the library and executables gained 30 lines (233 added, 203
removed), mostly Haddock of the new types; the tests are even (72, 72).
