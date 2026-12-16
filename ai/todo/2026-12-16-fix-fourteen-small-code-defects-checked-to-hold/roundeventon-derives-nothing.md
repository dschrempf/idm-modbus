# `RoundEventOn` derives nothing

An idea from 2026-12-07 to 2026-12-16, found while building
`review-of-modularity-and-types-with-four-defects` (T9). Checked in the
code on 2026-12-16: it holds.

A read and a round derive `Show` and `Eq` on both channels, but
`RoundEventOn` in `IDM.Navigator.Rounds` and `IDM.Navigator.Web.Rounds`
derives neither, so a consumer's test cannot compare or print an event.
Derive both where the link's event allows it.

## How

`LinkEventOn` derives `Show` and `Eq` already, so `deriving (Show, Eq)`
on `RoundEventOn` in both `IDM.Navigator.Rounds` and
`IDM.Navigator.Web.Rounds` should compile as is; say it in
`Changelog.md`.
