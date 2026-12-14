# The web watch cannot read `PV005`

`PV005`, the PV hot water charge's maximum temperature, has no known
setting id: the walk of 2026-12-12 left it out, with `PV002` at No. Set to
60 °C at the display on 2026-12-14 for a PV hot water charge, whose web
watch could not record it. A run that changes a setting of the PV menu
watches it (`pv-control-of-74-and-88`).

1. With `PV002` at Yes, walk at installer level: `tools/webprobe.py` into
   `captures/`, and read `PV005`'s id from it.
2. Watch it in the next run, and list it in `doc/pv-control.md`'s table of
   the PV menu beside `PV002` and `PV001`.

## Outcome

Done 2026-12-14. A walk at installer level with `PV002` at Yes
(`captures/navigator-10-webapi-20.24-2608-2026-12-14-1825.json`) holds
`PV005` as setting 10319 `N2_DHW_HEATER_MAX_TEMP`, 60 °C, range 25 to 64,
default 50, and beside it two settings the walk at No left out: `PV030`
13299 `N2_PV_HOT_WATER_HYSTERESIS`, 4 K, and `PV025` 12524
`N2_BIVALENCE_WW`, No. `PV005` and `PV030` are in `doc/pv-control.md`'s
table; watching them in the next run is step 3 of
`pv-hot-water-charge-on-74-untested`.
