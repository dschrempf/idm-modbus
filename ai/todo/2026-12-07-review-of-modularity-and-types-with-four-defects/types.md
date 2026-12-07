# Types

The vocabulary as a consumer meets it. The reviewers judged it sound where it
matters most: the cost index (`Target c`, `SCost`, `Outcome c`,
`Command (Target 'Free)`, the rank-2 `Writer`), `Writable`, which no consumer
can build on either channel, `Reading` with `NoValue` and `NoValueOr`,
`DriveSignal`, `Refusal`, `Quantity`, and `Software`, `Patch` and `Agreement`.
Every module carries its header. The items below are where a name or a type says
less than it should.

**T1 `opening-failure-erased-to-text`.** Three reviewers, independently. Read.
`Link/Core.hs:63` has `SessionNotOpened Text`, from
`openSession :: m (Either Text s)`. Modbus `open` flattens a typed `Ending` into
an `IOError` message (`Client.hs:103`), and the link shows it. The web link
shows its `Failure` (`Web/Link.hs:116-118`). So a wrong or changed PIN,
`NotAuthorized`, which is permanent, looks like `NoAnswer`, which is not. A
service can stop or alert on it only by matching a string. `withFachmann`
reports it as `HeldNoSession`, the wrong cause. `instance Exception Failure`
(`TCP/Internal.hs:158`) is thrown nowhere. Proposal: the opening's failure is a
type parameter of `Sessions`, `LinkEventOn` and `Reply`, with
`data OpenFailure = CouldNotConnect IOException | VersionReadEnded Ending` for
Modbus and the web `Failure` (or `Either IOException Failure`) for the web;
`NotHeld` gains `HeldNotOpened`. The capture renders it as now. Moderate. After
M1 of [modularity.md](modularity.md).

**T2 `web-failure-and-ending-cross-the-modbus-names`.** Two reviewers. Read.
`Web/Connection.hs:76-107` against `TCP/Internal.hs:135-182`:

| Meaning                         | Modbus                      | Web                                                       |
| ------------------------------- | --------------------------- | --------------------------------------------------------- |
| sent, and the session ended     | `Ended Ending`              | `Lost Ending`, "in this request or before it"             |
| not sent, the session had ended | `Unsent Ending`             | `Lost Ending`                                             |
| no answer in time               | `NoAnswer` (an `Ending`)    | `NoAnswer` (a `Failure`), and `Unanswered` (its `Ending`) |
| the socket failed               | `Lost String` (an `Ending`) | `Disconnected String`                                     |

The web reports the request that ended a session twice over, since `NoAnswer` ≡
`Lost Unanswered` and `Garbled` ≡ `Lost NotJson`. It cannot say whether a
request went out, the root of B2 in [defects.md](defects.md). Qualified imports
avoid the clash at compile time, not the misreading. 961c0ed made the web
`Ending` "as the Modbus channel does" but kept these differences. Proposal: the
Modbus shape on the web,
`Failure = NotAuthorized … | Ended Ending | Unsent Ending | Unrecognized … | Refused …`
and `Ending = NoAnswer | NotJson | SendCut | Abandoned | Lost String`, the
`paced` pre-check being `Unsent`. Mostly renames; a webwatch `error` changes
text. With B2.

**T3 `skip-reason-software-differs-carries-no-view`.** Reported.
`Link/Core.hs:77`: `SoftwareDiffers` also covers a version read the controller
refused, where nothing says the software differs. It carries no view, and a
skipped call has no `Exchange`, so a consumer cannot say what the controller
runs without tracking the last `SessionOpened`. The drive log already says
`"not-writable"` (`Schedule/Log.hs:112`). Proposal:
`SkipReason v = NoSession | NotWritable v`; `viewWritable` gives the `Mismatch`.
Moderate: `Written`, `Skipped`, `NotLeft`, `Schedule.Log`, tests.

**T4 `reply-and-sent-name-two-things-each`.** Reported, the imports seen.
`IDM.Navigator.Web.Reply` (`Answered | Inaccessible`, `Web.hs:216`) and the
link's `Reply`, re-exported by `Web.Link`, are both public, and a web consumer
needs both modules. `test/Web.hs:23,26` works around it with import lists.
`Web.Level.Sent`, a record, clashes with the `Sent` constructor of `Outcome`.
Proposal: rename the protocol's to `Response`, and `Web.Level.Sent` to `Change`
or `LevelSent`. Small.

**T5 `user-level-says-customer-and-bare-int`.** Two reviewers. `Web.hs:270`:
`UserLevel = Customer | Fachmann | OtherLevel Int`, with `AlreadyCustomer`
(`Level.hs:73`). Every Haddock, document and capture line says "Kunde", and one
enumeration mixes English and German. `EntryDeclined`, `ExitDeclined`,
`Declined` and `HeldAt` carry the level as a bare `Int`, so they can hold 0 or 2
against their documentation. `Capture.Web.changeError` wraps it back into
`OtherLevel n`, and `levelText` states the numbers a second time. Proposal:
`Kunde`; a `newtype OtherLevel` that only `userLevel` builds, carried by those
constructors. Small to moderate, a Changelog entry.

**T6 `parameter-id-two-types`.** Two reviewers. Read.
`Register.registerParameter :: Maybe Text` (`Register.hs:212`) against
`newtype ParameterId` (`Web.hs:478`). The latter's Haddock calls itself the one
vocabulary the settings tree and the table share, yet a join unwraps one side
(`test/Main.hs:333`, `app/web/Main.hs:237`). Proposal: `ParameterId` moves to
`IDM.Navigator.Register`, deriving `Lift`, used by `registerParameter`,
re-exported by `Web`. Small.

**T7 `sample-failure-reuses-short-response`.** Read. `Client.hs:207-211`: a
sample whose bytes do not fit its register's width is
`Left (ShortResponse (B.length bytes))`. A live read cannot reach it, as
`parseResponse` checks the count first, but the public `sampleOf` does on a
replay. A capture made before the table changed a width, as at 4112 or 1072,
gives `ShortResponse 4` for an answer that was long. The intact bytes are
dropped, though they are what a replay wants. `ShortResponse Int` has no
Haddock; the core builds it only as `ShortResponse 0`. Proposal: `Failure` stays
the wire's, and `Sample` gets its own,
`data ReadFailure = ReadFailed Failure | WidthDiffers ByteString`. At least,
document the `Int`. Moderate, or trivial for the doc alone.

**T8 `fields-that-go-together-held-apart`.** Reported, one read.
`Rounds.hs:83-85`: `askedSession :: Maybe v` and `askedSample :: Maybe Sample`
are both `Nothing` or both `Just`, and `askedAt`/`askedMonotonic` restate
`SentAt`; the web `AskedOn` repeats it. `LevelChanged (Maybe v)`
(`Fachmann.hs:112`) is never built with `Nothing` (read). Proposal:
`askedSent :: Maybe (v, Sample)` and `askedTime :: SentAt`; `LevelChanged v`.
Small to moderate: capture lines read these fields. With M1.

**T9 `samples-and-rounds-lack-show-and-eq`.** Reported. `Answer`, `Sample`
(`Client.hs:158,173`) and both channels' `AskedOn` and `RoundOn` derive nothing,
though every field has `Show` and all but `ZonedTime` have `Eq`. The tests
project to `answerRaw` to compare (`test/Main.hs:844, 870, 1320, 2197, 2214`). A
consumer cannot `print` a sample. Trivial.

**T10 `undocumented-core-types`.** Reported. No Haddock on `Value` and its
`Real`, `Count`, `Flag` (`Register.hs:264`); which constructor goes with which
datatype and scale is stated only in `encode`'s doc. None either on the
`Register` record and most of its fields, `Unit`, `Host`, `Port`, `Address`,
`Setting`, `Status` and `RoundOn`. Docs only.

**T11 `schedule-invariants-held-by-the-parser`.** Reported. The parser enforces
four rules the types allow: `AtStop` only on the last phase, min ≤ max, `every`
≥ the round, `Seconds` positive with its constructor exported. `Step.advance`
never ends an `AtStop`, so a mid-list one hides the later phases. Only the
parser builds a `Schedule`, which is private, so the recommendation is a Haddock
on `Schedule` that it is valid as `parseSchedule` makes it. The alternative,
`AtStop` in a `LastPhase` type, costs churn in Step, Log and the tests for
little.

**T12 `durations-in-three-representations`.** Decided 2026-12-07: unify now.
`Int` microseconds (`Patience`, `Poll`, the web's `Pace`, `settleMicroseconds`),
`Int` seconds (`Period`, no unit in its name, no sub-second rounds) and `Double`
seconds (`Reopening`'s pause, the link's idle limit and pause, `SessionRetired`,
`HourTurnsIn`, the hold's constants). A consumer configuring a link, rounds and
a drive writes `150000`, `10` and `10.0`. Build: `NominalDiffTime` throughout,
converted to microseconds only where `threadDelay` and `timeout` take them. Wide
and mechanical: the types and their defaults, the executables' argument parsing,
the capture's numbers (unchanged on the wire), the tests, a Changelog entry.
Before idm-manager builds on the API.

**T13 `unread-version-typed-exactly`.** Decided 2026-12-07, on both channels.
The web's `Unread` holds a `Failed Failure` (`Web/Session/Internal.hs:37`) that
can say `NoAnswer`, `Lost` or `NotAuthorized`, which `open` rules out: only a
refused setting and an unrecognized answer reach it. Modbus `sessionSoftware`
keeps a `Failure` that can no longer hold `Ended` or `Unsent`, since the fix of
M1 of the earlier review, the finals on a session whose version read ended.
Build: a type per channel for what can leave a version unread,
`UnreadRefused SettingId | UnreadUnrecognized Value` on the web, and on Modbus
the exception codes and the answers a read can give without ending the
connection. `open` returns them, and the captures render them. With T2, which
renames the web failures. Moderate.

**T14 `present-names-the-reference-machine`.** Decided 2026-12-07.
`registerPresence` and `Table.present` say what the reference machine answered
(292 present, 320 absent, the `observed` column), which is wrong for another
installation. Build: `present` becomes `presentOnReference`, and its Haddock and
`Presence`'s say whose machine. Small, a Changelog entry.
