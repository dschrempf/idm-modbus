# Tests and packaging

## The sdist cannot run its own tests

Fixed in 214d0e4. Bug, reproduced. The test suite reads two inputs that the cabal file does not
list in `extra-source-files` (`idm-modbus.cabal:24-27`):

- `schedules/*.toml`, at `test/Main.hs:70`;
- `tools/fixtures/drive.jsonl`, at `test/Main.hs:1214`.

`cabal test` on an unpacked `cabal sdist` dies before the first check, since
`scheduleFiles` throws ahead of `mapM check`. The flake builds from the tree,
so it is not affected.

The Template Haskell splices read only the registers, the enums and the
software, and all three are listed. The other TSVs are read by
`transcribe.py` only.

## The suite says what failed, not how

Done in 470d8bb and d41cb8b: `test/Check.hs`'s `expect` and `that`, and
`cabal test --test-options='WORD'`.

`checks` is about 120 `(String, Bool)` pairs. A failure prints its name and
nothing else: no actual and expected value, and no way to run one check. The
names are good; diagnosis is the cost. Two changes keep the style:

- an `expect :: (Eq a, Show a) => a -> a -> Either String ()` that prints
  both values on failure;
- a name filter from `getArgs`.

## Invariants nothing checks

Checked since: the consent and `parseValue` (c110dd4), NaN in a read line,
`phaseKeys` (32754ec), the finals after an ended version read, an
exception in `Client.open`'s version read, and the frames of M8. Still
unchecked: the lines of `idm-web` and `idm-dump` against `tools/` (D6), a
`Drive` step slower than the idle limit, which the link now rules out by
construction, and the web channel above the connection (D2).

- The EEPROM consent of `idm-write`, and its `parseValue`. `CLAUDE.md` names
  the consent as the guard, and it lives untested in `app/write/Main.hs`.
- That every read line is valid JSON for every `Value`, NaN included (M3 of
  [defects.md](defects.md)).
- The webwatch and level lines of `idm-web`, and the scan and widths captures
  of `idm-dump`, against the fixtures and readers in `tools/` (E2; D6 of
  [design.md](design.md) makes this possible).
- That a phase written back by `phaseKeys` parses again through
  `parseSchedule`.
- Finals on a new session whose version read ended the connection (M1). The
  fake `writerOn` (`test/Main.hs:918`) models only writable or not, so it
  cannot tell the two causes apart.
- An exception during `Client.open`'s version read (M2). The loopback checks
  cover only `transact`'s `Abandoned`.
- A `Drive` step slower than the idle limit (M4).
- A frame whose protocol id or unit id is wrong, and an exception frame for
  another function code (M8).
- The web channel above the connection, which has no requests record to fake
  (D2).

## Bounds

`cabal check` reports missing upper bounds on these packages, which blocks
a Hackage upload but not the flake:

- aeson, bytestring, containers, network, stm, template-haskell;
- text, time, unix, websockets.

`toml-parser >=2.0` may admit versions without the warning on an unknown
key that `Schedule/Parse.hs:112-115` relies on, which came in 2.0.2.0; not
checked against 2.0.0 or 2.0.1.

Fixed in b98dbf7, each bound below the next major version after the flake's;
`cabal check` is clean. The claim on `toml-parser` was wrong: the warning is
the same code in 2.0.0.0, and the suite passes against it, so the bound
stays `>=2.0`; the module comment that named 2.0.2.0 says 2.0 now.
