# `RoundEventOn` derives nothing

An idea since 2026-12-07, found while building
`review-of-modularity-and-types-with-four-defects` (T9).

A read and a round derive `Show` and `Eq` on both channels, but
`RoundEventOn` in `IDM.Navigator.Rounds` and `IDM.Navigator.Web.Rounds`
derives neither, so a consumer's test cannot compare or print an event.
Derive both where the link's event allows it.
