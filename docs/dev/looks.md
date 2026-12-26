<!-- docs/dev/looks.md -->
# Two looks

`appearance.look` chooses how the shell is drawn: `"reactor"`, the control
room, or `"plain"`, modern and quiet with no theme. Both have the same
controls, features and colour schemes. This page is the design and the way
there. **The control panel is the only surface done.** If the code and a line
here disagree, the code is right: fix the line in the same change.

## What the reactor look is made of

Counted over `modules/`, `components/` and `shell.qml` (97,000 lines) before
the work began, as uses in files:

| Held in shared parts | | Held in the modules | |
|---|---|---|---|
| `Txt` | 1,119 in 162 | `Colours.*` by name | 4,527 in 211 |
| of them `label: true` (capitals) | 588 in 132 | strings typed in capitals | about 2,200 in 136 |
| `Key` | 273 in 54 | `Rectangle` by hand | 731 in 176 |
| `Set*` buttons, fields, switches | 239 | corner cuts set by the caller | 308 in 78 |
| `Icon` | 143 in 78 | `letterSpacing` by hand | 191 in 86 |
| `CutBox` | 102 in 57 | `toUpperCase()` | 136 in 55 |
| `Panel`, `MachinedPlate` | 43, 21 | `Shape` and `Canvas` | 29 |
| `Display`, `RodBar`, `HoldButton` | 40, 29, 19 | hazard stripes | 16 in 16 |

Type, keys, plates and form controls can change in about twenty shared files.
The words cannot: they are typed where they are used. Most colours can stay,
as both looks follow the scheme.

## What a look changes

| | Reactor | Plain |
|---|---|---|
| Panels | plates braced into the frame | rounded sheets clear of it, with a hairline and a soft shadow |
| Corners | 45 degree cuts | one scale: sheet 22, tile 14, key 10 |
| Colour | a lamp's own for each control | one for "on" (`coolant`); red and amber for trouble only |
| On and off | levers, lit legends | a filled mark, a tinted tile; never hue alone |
| Type | the panel font, wide-tracked capitals | a sans, 16 / 13 / 12 px, sentence case |
| Icons | Material Symbols Sharp | the Rounded cut of the same family |
| Room | keys from 28 px high | nothing to press under 36 px |
| Motion | strokes, knocks, glitches | a short fade and slide, no overshoot |
| Keyboard | Escape | also Tab, Space, Return and arrows, with a focus ring |
| Names | plant names (Fuel handling, Aux bus) | what it is (Files, Controls) |
| Sounds | levers, keys, drawers | the same for now (question 3) |

**The same in both:** what every control does, IPC, shortcuts, settings, state
files, the scheme, `fontScale`, `animationSpeed` and `transparency`; and where
things are, unless a layout only served the theme.

## Where the switch lives

- `services/LookSet.qml` lists what may differ, by names that say what a thing
  is for (`pad`, `touch`, `legend`, `dim`, `joined`, `say()`), with the
  reactor's values.
- `services/Look.qml` holds the two sets and makes the plain colours out of
  `Colours`. Where a scheme's own falls short of the contrast wanted (4.5:1
  for words) it is taken toward the scheme's ink until it does not.
- `Look.of(item)` gives an item its set. It goes up through the parents to a
  root that says `readonly property bool dressed: true`. **Only what is inside
  a dressed root is ever plain**, so an unfinished surface stays whole while
  the shared parts in it are already done for others. With the reactor look
  nothing is walked. What leaves its panel's tree (a Popup) needs its own
  `dressed`.
- The shared parts have both faces. `Txt`, `Icon` and `Tile` change by their
  values. `Key`, `LeverSwitch`, `RodBar` and `MachinedPlate` keep their
  interface and input and load a face that only draws (`PlainKey`,
  `PlainToggle`, `PlainSlider`, `PlainSheet`).

When every surface is dressed, `of()` is one test and `dressed` goes.

## What a module may ask

`readonly property LookSet look: Look.of(root)`, and then:

- a measure or colour by its name: `look.pad`, `look.dim`, `look.note`;
- `look.say("Aux bus", "")` where the words differ. Words that differ only in
  capitals are written once, as a sentence: `label: true` makes the capitals;
- `look.joined`, whether the panel grows out of the frame;
- `look.tabbed`, for a control the module draws itself: `activeFocusOnTab`, a
  `PlainRing`, and `Look.struck(event)` in `Keys.onPressed`, which answers
  once for each press (a held key repeats).

A panel that can be shut lets go of the control the keyboard was on (`letGo()`
in Controls), or Space on the next panel would press it unseen; one that
scrolls brings that control into sight.

Never `look.plain`: that is for `components/`. A module that wants it needs a
shared part (the control panel gave `Tile`, `TileMark`, `FoldTile` and `LevelRow`) or a
new name in `LookSet`.

A surface is done when its rig pictures in the reactor look are the same to
the pixel as before, and `checks/check_look.py` covers it in the plain one.

## The order of the rest

S is a sitting or less, M about three, L ten or so.

1. Shared parts without a plain face: `Panel`, `ListRow`, `KeySwitch`,
   `Divider`, `HoldButton`, `CutBox`, `Display`. **M**
2. The bar's popouts: one plate, 19 files, some 240 strings. **M**
3. Toasts, notifications, level gauges, polkit, the switcher. **M**
4. The `Set*` controls and the settings window, which every app window
   needs. **M**
5. The frame and the bar. **L**
6. The launcher, dashboard, lock screen and tool rack. **L**
7. The app windows, small ones first; the editor, files and assistant
   last. **L**, twice
8. App names in the launcher and manual, and the sounds. **M**

Until step 5 a plain panel stands beside a reactor frame: fit to try, not to
live with.

## Questions for the user

1. **Typeface.** The system's sans is often DejaVu Sans, which is wide. *Ship
   Inter in the package, as Hack is; `appearance.sansFont` still wins.*
2. **Plant names.** *None on show in the plain look. IPC names stay, and the
   launcher finds an app by either name.*
3. **Sounds.** *Silence the machinery (levers, drawers, detents); keep what
   tells you something (notifications, alarms, timer, charger).*
4. **The frame round the screen.** *Keep the bar, drop the other three edges,
   let panels float. The hot corners stay.*
5. **The reactor core** in the bar, dashboard and lock screen. *A plain load
   reading in its place; the live wallpaper keeps its own setting.*
