# `idm-web --show` of a menu id times out: it asks a detail, not an overview

A todo since 2026-12-20. `idm-web HOST --show 7638` at customer level, on
20.24-2614, prints the software line and `no answer in time`, and exits 1
about 6 s after it starts; twice that morning, the second time at 09:49. Given beside a
setting, `--show 7834 7638`, it prints 7834 (`HKC59`) and exits 1 all the
same. It did not enter installer level and ask again.

7638 is a menu, the settings of heating circuit C: the walk of 2026-12-17
asked it as an `overview`, and it answered with its items, 7834 among them
(`captures/navigator-10-webapi-20.24-2614-2026-12-17-2005.json`). `--show`
asks every id as a `detail` (`SettingDetail`, `IDM.Navigator.Cli.Web`), and
a `detail` of a menu id evidently gets no answer. Not yet tried: whether a
menu's `detail` stalls at installer level too, and whether that holds for
every menu.

At customer level a `detail` of a page shown at installer level only also
stalls rather than being refused (`doc/web-backend.md`, "The user level").
So `--show` cannot tell a menu from such a page by the stall, and it does
not count a stall as refused, so it does not ask again at installer level
either. The help text promises that it "says where the user level does not
reach one"; for 7638 it said neither that nor what 7638 is.

## To decide

- Whether `--show` should take a menu id at all: ask its `overview` and
  print the items, as the walk does, or refuse it with a message that
  names `--walk`. Telling a menu from a setting before asking needs the
  settings tree, which `--show` does not read now.
- Whether a stall should fail the whole call, or only its id, with a line
  saying which id got no answer.

Record what is measured in `doc/verification/`, and the outcome in
`doc/web-backend.md`.

## Outcome

Done on 2026-12-20. Measured on 20.24-2614
(`doc/verification/2026-12-20-a-detail-of-a-menu-or-of-an-id-the-tree-lacks-gets-no-answer-at-either-level.md`):
a `detail` of each of four menus, 7638, 6735, 4761 and 10256, stalls at
customer and at installer level alike, and so does one of 99999, an id
the tree lacks; 5888, a page shown at installer level only, is refused at
once at customer level, as since 20.24-2608, so the stall of installer-only
pages was 20.24-1574's. A stall already failed only its id: the next id
went out on a new session, and the exit status was 1. What was wrong was
the line, which named no id.

Decided: `--show` reads no settings tree. Its line for a
stall names the id, says that a menu and an id the tree lacks get no
answer, and names `--walk ID` for a menu (`unansweredText` in `idm-web`'s
`Texts`); every other failure's line names its id too. Searching the tree
on a stall, `settingsBelow`'s search, to tell a menu from an unknown id,
was set aside: up to about 40 overviews, and it could not see a menu shown
at installer level only from customer level. Printing a menu's items
would repeat `--walk ID`.
