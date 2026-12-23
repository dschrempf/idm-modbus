# Which limit at 4108 ends a run, and what 4108 does outside a PV run

What is left of
`set-the-draw-through-4108-above-1-0-kw-and-74-below-4108-outside-a-pv-run-next`,
closed on 2026-12-22, and of
`what-ended-the-run-capped-at-1-0-before-pv006`, dropped on 2026-12-16 and
taken up again since a second run ended the same way. What is known is in
`doc/pv-control.md`, "The power limit at 4108". Three questions, each a run
of its own.

## 1. Whether the forecast ends a capped run

Both runs held at 1.0 until the store reached 37.9 °C ended there. The
forecast for heating on the PV page, 10263, rises with the store and
stands near 0.90 kW at that temperature, so the likely rule is that a
limit within about 0.1 kW of the forecast, or a forecast at 0.90 of the
limit, ends the run
(`doc/verification/2026-12-22-a-run-capped-at-1-0-ends-again-at-37-9-c-and-1-0-kw-gives-4-0-against-3-1-to-3-3-at-2-0.md`,
"What ended it"). What it predicts:

| 4108 | Ends the run with the store at | How to try it                                        |
| ---- | ------------------------------ | ---------------------------------------------------- |
| 0.9  | about 32 °C                    | `idm-write` under a PV run, the store below 28 °C    |
| 1.05 | about 40.5 °C                  | a schedule, `PV006` at 45                            |
| 1.1  | about 43 °C                    | the same run, 1.1 instead, if 1.05 ended as foretold |

0.9 is the cheapest: a write under a cool store answers within 10 s, but
may end the run, so it wants a short run of its own. The phase it is
written in names no `limit`, since one that does writes 4108 again every
round, and the finals set it back to -1.0. If 0.9 holds, the lowest draw 4108 gives lies below 1.0 kW with a cool store, and
two things follow that are the user's to decide: whether a schedule may
write it, which `isLimit` in `IDM.Navigator.Schedule` refuses, and whether
4108 takes over a part of the clamp's range, 0.75 to 1.0 kW, from 74.

Each run beside `idm-web --watch 10 --reason --installer 4768 6245 10263`.

## 2. 4108 outside a PV run

What 4108 does in a heating or hot water run the controller requests
itself: does it cap, does the draw follow a raise, and does a value too low
end that run too? `idm-write HOST 4108 …` during an ordinary heating run,
with a pair of watches beside it, as run 0 of
`the-cop-against-the-draw-in-pv-runs-at-stepped-levels` had, would
tell; it needs a request of the controller's own, in the heating's hours.
This is interface: what a consumer then sets, idm-manager decides.

An exception to the guard of `idm-drive` waits for the answer: a PV run
that takes over ordinary operation, to raise or lower the draw of a
heating run the controller requested, which the user can imagine.
`idm-drive` gives way to such a run now; a schedule key would let the
schedule in.

## 3. Whether the draw's shortfall is `IV002`

Above 1.0 the draw falls short of the limit, on
`draw ≈ 1.0 + 0.8 × (4108 − 1.0)` up to 2.0 and at 0.90 of the limit from
2.0 up. Whether that is `IV002`'s 80 %: a run of
`schedules/pv-limit-levels-2614.toml` with `IV002` at 100 %, set at the
display and back after. If the factor follows `IV002`, the line holds only
at the setting a run reads. The user wants it tested at some point.

Open beside the three, for whichever run meets it: a level through a
defrost, and a limit lowered to from 2.75.
