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
