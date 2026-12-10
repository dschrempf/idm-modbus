# `idm-dump` reads named addresses once, as a table

A todo since 2026-12-09, from a session in the house archive that wanted
five registers (1090, 1100, 1756, 1790, 1950) to check whether a defrost
had run.

`idm-dump` reads either every register the reference machine answered for,
or, with `--watch SECONDS ADDRESS...`, the named addresses round after round
until interrupted, as JSON lines without names or units. A quick look at a
few registers therefore takes a full dump (about 190 reads, then a grep), or
`timeout 10 idm-dump HOST --watch 60 ADDRESS...`, which a kill ends with exit
124 and whose output a person cannot read at a glance.

Wanted: `idm-dump HOST ADDRESS...` reads the named addresses once and prints
them in the table format of the full dump (address, access, value, unit,
name), with its summary line, and exits 0. An address the parameter list
does not name is handled as `--watch` handles it. Add the case to the `Cli`
group and the command to `CLAUDE.md`'s list.

## Outcome

Built on 2026-12-10: `Scope` gains `Named`, which `idm-dump HOST
ADDRESS...` asks for when the first argument after the host is no flag. It
reads the addresses once, in the order given, prints the table and its
summary, and exits 0; an address it cannot read is refused as `--watch`
refuses it. The `Cli` group checks both, and `CLAUDE.md`, `Readme.md` and
`Changelog.md` name the form. On the machine, the five registers read in
one go: `idm-dump HOST 1090 1100 1756 1790 1950`.
