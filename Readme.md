# idm-modbus

A Haskell library and command-line tools for iDM heat pumps with the
Navigator 10 controller. They talk to the controller over Modbus TCP and
over the backend of its web interface.

Most projects for these heat pumps guess the register layout, and say so
(`doc/sources.md` goes through them). This one transcribes its register
table from the manufacturer's parameter list, fills the gaps from the list
of registers the controller reports itself, and checks every entry against
a running machine.

The parameter list is in the Navigator 10's Modbus manual, document 812663
("Modbus TCP Navigator 10"), which iDM wrote for an older software, 20.23.
The machine serves that register map, with a few additions and differences
that we measured and that the table records. The manual of the previous
controller, the Navigator 2.0 (document 812170), prints the same list, with
three more rooms per zone module, and the Navigator 10's firmware,
`T_NAV10_20.24-…`, continues its version numbers. However, nobody has tried
the library on a Navigator 2.0 yet.

## Status

The project is at an early stage. The table describes the controller
software 20.24-2614 and has 612 registers: 582 from revision 0 of 812663,
and 30 from the controller's register page `N2_GLTMON`. We have read every
address in it on the machine. Reading works, both over Modbus and over the
web backend. Writing works for three targets, each tried on the machine:

- `PvSurplus` (74): The controller reads the value in kW and adds the heat
  pump's own draw on top. That is, writing 0 keeps a running charge going,
  and a negative value ends it. Once the start program is over, the
  controller adjusts the compressor's speed so that the value stays at
  +0.25 kW. A value between 0 and +0.25 therefore keeps a charge going at
  the lowest speed (about 0.7 kW) until the store is full. A charge of the
  hot water tank (where the controller is set to make one on PV) draws what
  it needs, whatever the value, and ends ten minutes after the value falls
  below +0.25. The value stays until it is written again, and the
  controller keeps acting on it: it starts a charge again 60 minutes after
  each stop at the store's maximum. So, a program that stops writing has to
  write a negative value first.
- `PvTarget` (88): The controller accepts a write and reads it back.
  However, none of the values we tried had any effect on a PV run, also not
  while the controller was adjusting the speed.
- `HeatPumpPowerLimit` (4108): A limit from 1.0 to 2.75 kW sets the draw
  of a PV run after its start program, and holds it steady for at least
  15 minutes. When the limit is lowered or raised during the run, the
  draw follows within a minute. Above 1.0 kW the draw stays below the
  limit, at about 1.8 kW for 2.0 and 2.5 kW for 2.75. A limit
  below 1.0 kW ends the run. A limit of 1.0 kW holds a run only while the
  store is cooler than about 38 °C: both runs capped at it that got there
  ended at 37.9 °C, before the store reached its PV maximum. This is likely
  because the draw the controller forecasts rises with the store's
  temperature. The controller forgets the value when it restarts.

`doc/pv-control.md` collects what we know about the controller's PV control
and what is still open.

## Getting started

First, switch on Modbus TCP in the controller. In the service level, go to
"Gebäudeleittechnik" and set "Modbus TCP" to "Ein" (the service code is
today's day and month). The controller then answers on port 502 with unit
id 1. A write to the PV surplus only takes effect where the PV menu's
`PV008` is "Gebäudeleittechnik/Smartfox".

Then, build the tools and read your heat pump:

    nix develop
    cabal build
    cabal run idm-dump -- HOST

`idm-dump` reads every register that our machine answered for, and prints
the address, the access rights, whether it is stored in the EEPROM, the
value, the unit and the name of each. With `--all`, it reads the whole
parameter list instead, so you can find out what your machine has
installed.

## The programs

Each program prints all its options with `--help`. In short:

- `idm-dump` reads registers over Modbus and prints them as a table, as a
  capture in JSON (`--json`), or repeatedly (`--watch 10 1000 1012`);
- `idm-web` reads the web backend, which shows more than Modbus does (for
  example, the refrigerant side). It needs the PIN of the web interface in
  `IDM_PIN`. `--status` prints the user level, the clock, the notices and
  why the heat pump runs, `--show 4768` the sensor values, and `--walk`
  records every page, graph and setting. It can also switch to the
  installer level and back, and set the controller's clock, which gains
  about half a second a day;
- `idm-write HOST 74 1.0` writes a value to one of the targets above and
  reads it back. It does not touch a register stored in the EEPROM unless
  you pass `--eeprom`;
- `idm-drive HOST SCHEDULE` runs a schedule from `schedules/`, for example
  a PV run in phases, and writes the schedule's final values on every exit
  after a write. If a run is already going, or a value above 0 at 74 or a
  power limit still stands, it writes nothing and exits.
  You can change a running schedule through a socket (`--control` and
  `--steer`), and
- `idm-runtable` lines up what `idm-drive` wrote with what the controller
  did, a row per round.

Every program reads the controller's software version first. It only
writes, or changes the user level, if the version is the one the table
describes (`data/navigator-10-software.tsv`). It reads on any version, but
warns if the version differs. A capture records the version, and goes on
past a read that fails, so that it outlasts a restart of the controller.

## The library

Every read and write goes through a link, which holds one session to the
controller and sends one request at a time, from any thread. Like so, you
can read the outdoor temperature:

```haskell
import IDM.Modbus.TCP (Host (..))
import IDM.Navigator.Client (Answer (..), Sample (..), openAt)
import IDM.Navigator.Link (Exchange (..), Reply (..), readAt, withLink)
import IDM.Navigator.Table (readableAt)

printOutdoorTemperature :: String -> IO ()
printOutdoorTemperature host = do
  outdoor <- either (fail . show) pure (readableAt 1000)
  withLink (openAt (Host host)) $ \link -> do
    reply <- readAt link outdoor
    case replyResult reply of
      Left skipped -> putStrLn ("not sent: " <> show skipped)
      Right exchange -> case sampleResult (exchangeResult exchange) of
        Left failure -> putStrLn ("no answer: " <> show failure)
        Right answer -> print (answerReading answer)
```

<!--
```haskell
main :: IO ()
main = pure ()
```
-->

The answer is `Measured (Real 4.5)`, for example. Since an unfitted sensor
answers -1, and -1 °C is also a temperature, it may also be
`NoValueOr (Real (-1.0))`. The test suite compiles this example, so that it does not
drift from the library.

Some registers are stored in an EEPROM, which wears out with every write
(`Persistence` in `IDM.Navigator.Register`). For that reason, a write goes
to a `Target`, whose type states what the write costs, and only the
registers of `data/navigator-10-targets.tsv` are targets at all. A write
that the controller confirms only means that the register holds the new
value; whether the controller acts on it is up to you to check.

The library is an interface to the controller. It reads, it writes, and it
changes the user level. When the heat pump should run (from a PV surplus, a
tariff, or the household's appliances) is up to the program that uses it.
The Haddock header of each module says what the module does.

## Protocol quirks

- 32-bit floats arrive with the low word first. This is the opposite of the
  usual Modbus convention, and the most common bug in community
  configurations.
- A sensor that is not installed does not return an error, but a
  placeholder: `-1.0` for a `FLOAT`, `-1` for a `UCHAR` (which arrives as a
  full, signed register), and `65535` for a `WORD`. The library returns
  `NoValue` for these, so that a -1 does not end up in your temperature
  data.
- The Navigator stalls if you poll it too often, and it closes a connection
  that is idle for 12 seconds. The library spaces its requests and opens a
  new connection when it needs one.

`doc/modbus.md` has the rest.

## Where things are

The register table is data. `tools/transcribe.py` generates
`data/navigator-10-registers.tsv`, `data/navigator-10-enums.tsv` and
`lib/internal/IDM/Navigator/Target.hs` from the manual's PDF, and the
library parses the TSVs at compile time. Please do not edit these three
files by hand; otherwise, the next revision of the manual cannot be applied
cleanly. To correct the table, put a newer revision of the manual in
`manual/` and run the script again. Git ignores `manual/`, since the
document belongs to the manufacturer. The other files in `data/` are
written by hand, and each entry cites the measurement it comes from.

`doc/` holds what we know about the controller, by topic, and
`doc/README.md` lists the documents. Each measurement is in
`doc/verification/`, dated, with its result in the title. `captures/` holds
what the machine answered, which git ignores, and `captures/README.md`
explains the files.

## No warranty

This software comes with **no warranty of any kind**. The authors take no
responsibility for what it does to your heat pump, your house, or anything
else; you use it at your own risk. It talks to the controller through
interfaces that the manufacturer documents only partly or not at all, it
writes registers that start and stop the compressor, and it can change the
controller's user level, which unlocks settings not meant for owners. If your
heat pump stops heating, breaks, or loses its warranty, that is your
responsibility, not ours.

## License

BSD-3-Clause.

Not affiliated with, endorsed by, or connected to iDM Energiesysteme GmbH. The
manufacturer's documents belong to them and are not redistributed here.
