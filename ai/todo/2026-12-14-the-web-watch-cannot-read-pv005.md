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
