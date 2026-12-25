<!-- docs/dev/recipes.md -->
# Recipes: the files to touch

For each kind of change, the files in order, the checks to run after, and the trap most likely to bite. Notes for whoever works on the code, people and
Claude sessions alike: what is stable and not obvious from one file. No
line numbers, on purpose. If the code and a line here disagree, the code is
right: fix the line in the same change.

## Every change

- New file: line 1 is a comment with its repo-relative path (`// modules/x/Y.qml`, `# tools/x.py`, `-- hypr/x.lua`); static check `check_settings.check_first_line_path_comments`. QML under `services/`, `components/`, `modules/` needs a comment right over its root object: its first sentence is the file's line in `docs/map.md`.
- Three generated outputs, never hand-edited. `tools/check-settings.py --write` makes `assets/shell.default.json` and the key tables in `docs/config.md`. `tools/check-ipc.py --write` makes the COMMANDS list in `docs/crit-shell.txt`. `tools/check-map.py --write` makes `docs/map.md`, stale after any file is added, removed or re-described, or an IPC target added. Without `--write` each only checks.
- Checks: `tools/rig/run static` (no rig: those three scripts, qmllint, sound names); `tools/rig/run --changed` while working (always adds every static check, and `check_load` whenever a file of the shell itself changed; a docs-only or check-only diff starts no rig for it); `tools/rig/run -j 2` before a merge. Feature commits carry `docs/manual.md` and the README's feature list in the same change.

## 1. Config key

- `config/Config.qml`: `property <type> <name>: <default>` in its `JsonObject` inside the `JsonAdapter`, with `//` lines right over it (no blank line). That comment, in Markdown, is the key's row in `docs/config.md`. The default must be a JSON literal.
- `modules/settings/Schema.qml`: one field (`sw`, `ck`, `sp`, `sl`, `tx`, `ls` or `f("kind", ...)`), of a kind that fits the type (`KINDS` in `tools/check-settings.py`). A field holds no default.
- `tools/check-settings.py --write`. A new section also needs `readonly property alias <s>: adapter.<s>` at the top of Config.qml, and in `docs/config.md` a heading with `<!-- keys <s> -->` and `<!-- /keys -->`.
- Trap: a key with no comment over it, or no Schema field, fails the static check. A comment at the end of the key's own line is not its doc.

## 2. IPC function, IPC target

- Function: in the owning service's `IpcHandler` (most panel targets are in `services/ShellState.qml`), `function name(arg: type): type {` with `//` lines right over it. The comment is its line on the page and the parameter names are the placeholders shown. Then `tools/check-ipc.py --write`.
- Target: also its name in `GROUPS` in `tools/check-ipc.py`, then `tools/check-map.py --write`. A plain toggle/open/close target for an app window is not a handler: put `ipc: "name"` on its `ShellApp` entry, with the doc comment right over that line.
- Traps: QML makes a singleton on first use, so a handler in a service nothing reads at startup is never registered: touch it in `shell.qml`'s `Component.onCompleted` (as `ChargeLimit.available`) or `check_load.check_ipc_targets` fails. Quickshell keeps `show`, `wait`, `listen`, `prop`, `call` for itself. Too few arguments are refused, so an optional one is `""`. `assistant` and `assistant-window` lines are hand-kept (`HAND_KEPT`): edit `docs/crit-shell.txt` yourself.

## 3. Sound for an element

- File: `assets/sounds/<name>.wav`, read by name on first play (no list to add it to). A synthesised one is instead a `@sound("name", "use")` function in `tools/gen-sounds.py`.
- Element: `Sounds.play("name")`; `Sounds.move("name")` for a stroke (silent with animations off). A `components/Drive.qml` takes `soundOut`/`soundIn`, or `sound: "x"` for an optional `x-out`/`x-in` pair.
- `services/Sounds.qml`: add the name's prefix to `unremarkable` if it is a routine click or stroke (left out of `sounds recent`, dropped rather than played late). Then the manual's sounds section.
- Traps: `tools/gen-sounds.py` run with no argument rewrites every sound it knows over the recorded WAVs (`git restore assets/sounds`). A name written literally in `Sounds.play/move/over/loop(...)` must have a bundled file (`check_static.check_sounds_named_exist`); a sound only the user may supply goes through `Sounds.pick("x", "fallback")`. The rig has no sound.

## 4. App window on the apparatus rack

- `services/ShellApps.qml`: a `ShellApp { key; name; icon; words; about; lamp; window: "qs.modules.<dir>.<Type>"; title }` at its place in rack order (all fields: `services/ShellApp.qml`). `command:` with `detail:` gives the launcher's `:command`, `ipc:` a toggle/open/close target, `on:` ties it to its enabling setting.
- `modules/<dir>/<Type>.qml`: root `AppWindow { app: "<key>"; minimumSize: ... }` around a Pane. No `title`, colour, `implicitWidth`/`implicitHeight` (use `firstWidth`/`firstHeight`) or `onClosed`.
- `shell.qml`: `import qs.modules.<dir>`. Windows are created by name from `ShellApps.windowed`; without the import the module does not exist.
- More than toggle: a service holding the flag (`holder:`, `flag:`, `opens:`), whose `show()` and `IpcHandler` call `Windows.summon(key, toggle)`.
- `tools/rig/checks/check_windows.py`: a `_window(...)` and an `_escape_leaves(...)` line. Run `tools/rig/run apps load windows`.
- `tools/rig/checks/check_cpu.py`: the key in `WINDOWS`, and a budget `window_<key>` in `checks/cpu_baseline.json` (a static check fails without). `tools/rig/run --cpu 'cpu.window_<key>'` measures it.
- Traps: never set the open flag by hand (static check); use `ShellApps.find(key).open()` or `.toggle()`. Titles are unique and fixed (Hyprland, the keeper and the rig find the window by title). Escape must not close or hide it. A service may name `Windows` only inside a function, never in a binding. An entry with no `window`, `opens` or `holder` opens nothing unless it is in `tools` and `run()` of `modules/tools/Toolbox.qml`.

## 5. Plate or drawer out of the frame

- `services/ShellPlates.qml`: a `ShellPlate` entry, at its place in the order plates are put away (fields: `services/ShellPlate.qml`).
- `modules/<dir>/<Plate>.qml`: an Item with `isOpen`, `hitbox`, `reveal` run by a `Drive`, `close()`, and `open()` calling `Stacking.raise("<key>")`.
- `modules/drawers/ContentWindow.qml`: the item with `z: win.layer("<key>")` and a `Raise { name }`; its id in `plateItems` (same keys, same order as the registry); a `Region` for its hitbox and each tray in `mask`; its hitbox in `Frame { openings }`; `Flipped` twins on the tool edge; handlers in `Connections { target: ShellState }` that call `win.surface(key, toggle)` first.
- `services/ShellState.qml`: `<x>Requested(bool toggle)` and `<x>CloseRequested` signals, the `IpcHandler`, the `GlobalShortcut` (recipes 2 and 10). A tool-edge slot also needs a key on the bay rail: `modules/bay/ServiceBay.qml` (`tools` list and its switches).
- Rig: a `_plate(...)` line in `check_windows.py`; a row in each of `OPEN`, `KEYS`, `CLICK`, `FULLSCREEN` and `LOCKED` in `check_plates.py`, in the registry's order (all five are required for every plate). Run `tools/rig/run check_plates check_close_key 'check_windows.check_panel_*' load`.
- Traps: registry functions get the item `p`; a misspelt property is `undefined`, not an error, and the plate silently never counts. `mirror` and `ipc` only name things, they create nothing. Size the hitbox by `reveal` so it is empty when shut: a mask `Region` ignores `visible`.

## 6. Bar entry with a popout

- `modules/popouts/<X>Panel.qml`: root `Panel { title; tag; accent }` (`components/Panel.qml`). `modules/popouts/Popouts.qml`: a `Component` for it and a `case "<name>"` in the loader's `sourceComponent` switch.
- Bar item, as an entry of its own: `modules/bar/<X>.qml` with `required property Item popouts`, `readonly property string popoutName: "<name>"`, hover calling `popouts.hoverOpen(Config.bar.clickToOpen ? "" : popoutName, root)`, click calling `popouts.openPinned(popoutName, root)` (model: `OutputMeter.qml`). Then a `Component` and a `case` in `modules/bar/Bar.qml`, the word in the `opts` of the `bar.entries` field in Schema.qml (the model, `output`, is missing there), a row in the hand-written "Bar entries" table of docs/config.md, and the manual. Add it to the default of `bar.entries` in Config.qml only if it should be on every bar (`output` is not).
- Or as a status lamp in `modules/bar/StatusLamps.qml`: a `bar.status.<x>` key (recipe 1), `<x>On`, its place in `shown` and `fitted`, and its item in the `anchorFor` map.
- The name in the comment over `bar open` in ShellState.qml (then `check-ipc.py --write`), in the manual's list, and in the `for _panel in (...)` tuple of `check_windows.py`.
- Trap: the name is a bare string in a switch, a map and two lists, with no registry. Missing from Popouts it gives an empty drawer; missing from `popoutName`/`anchorFor`, `bar open <name>` comes out centred, not at its item. No error either way. Anything under `modules/bar/` makes `--changed` run the whole suite.

## 7. Launcher `:` command

- Opens an app or tool: no launcher code. `command:`, `detail:` (and `commandIcon:`) on its `ShellApp` entry; `CommandDeck.commands` appends `ShellApps.commands`; Enter goes `tool(key)`, `ShellState.toolRunRequested`, `Toolbox.run(key)`.
- With a view of its own (`:wallpaper`, `:nix`, `:wo`), all in `modules/launcher/CommandDeck.qml`: an object at the head of `commands` (no `tool`), a branch in `results`, a branch in `activate()`, its `title`/`tally`/`keys` legends, the list in the header comment.
- Trap: `check_apps.check_apps_where_the_registry_says` hard-codes the built-ins as `["wallpaper", "scheme", "nix", "pass", "log", "wo"]` with `[:6]` and `[6:]` slices: a seventh fails until that is edited. `command` words must be unique.

## 8. Rig check

- `tools/rig/checks/check_<name>.py`: path comment, docstring (first sentence is the map line), `RIG = {...}` (`"group"` for a rig of its own; `RIG = None` for static checks, whose functions take no argument), then `check_*(rig)` functions that fail by raising. Found by filename; nothing to register.
- Drive with `rig.ipc`, `rig.key`, `rig.type`, `rig.click`, `rig.ctl`; read with `rig.probe("<JS>")`, `rig.wait_probe`, `rig.wait_plate`, `rig.windows()`; bracket with `mark = rig.mark()` and `assert not rig.log_errors(since=mark)`. Full list: `tools/rig/README.md`.
- A `CASES` row in `checks/check_changed.py` if a path must pick the check; `tools/check-map.py --write`. Run `tools/rig/run <name>`.
- Traps: files with the same `RIG` options share one shell, so leave it as found. `--changed` picks a check by the words in its text: name the part as the shell does (IPC target, singleton, window title). Wait with `wait_probe`, never sleep. Flags like `ShellState.launcherOpen` only mirror: open over IPC. sway gives a layer the keyboard only after a click.

## 9. C++ type used from QML

- `plugin/src/<name>.h` and `.cpp`: path comment, SPDX line, a comment over the class (its map line), `#include <QtQml/qqmlregistration.h>`, `Q_OBJECT`, `QML_ELEMENT` (plus `QML_SINGLETON` for one instance, as `keyinfo.h`). The class name is the QML type.
- `plugin/CMakeLists.txt`: both files in `SOURCES`, a line in the list at its top. A new library: `pkg_check_modules` and `target_link_libraries` there, `buildInputs` in `nix/package.nix`, `depends` in both `packaging/arch/PKGBUILD` and `packaging/arch/release/PKGBUILD` (then `makepkg --printsrcinfo > .SRCINFO` in each).
- QML: `import Criticality`. Docs: the table under "The plugin" in the manual.
- Trap: the type exists only in a build made after the change; QML naming it fails to load on an older plugin. A rig run rebuilds the package when `plugin/`, `helper/`, `nix/` or `CMakeLists.txt` changed (`PACKAGE_INPUTS` in `tools/rig/rig.py`) and `--changed` then runs everything. By hand: `cmake -B build -G Ninja && cmake --build build`, then both `QML2_IMPORT_PATH=$PWD/build/qml:$QML2_IMPORT_PATH` and `QML_IMPORT_PATH=$PWD/build/qml` (QML2 comes first in Qt 6, and an installed plugin on it would win).

## 10. Global shortcut

- QML: `GlobalShortcut { appid: "criticality"; name: "<camelName>"; description: "..."; onPressed: ... }` beside the handler it mirrors (`services/ShellState.qml` for panels, else the feature's service, as `services/Procedures.qml`).
- `hypr/criticality.lua`: the same name in `M.keys`, a key string or `false` for no default; `M.flags` for `locked`, `repeating`, `release`. Docs: the default-keys table in the manual. Run `tools/rig/run apps`.
- Traps: `check_apps.check_shortcuts_agree_with_the_lua` wants every shortcut in `M.keys` and every `M.keys` name a shortcut (exceptions hard-coded there: `switcherCommit`; `kill`, `restart`, `restoreLock`), and `name:` a plain string literal. A release bind sends only a release, so handle `onReleased` as the `launcher` shortcut does. The rig has no real Hyprland: the key itself goes untested.

## 11. Add a widget

A desk widget is one file, `modules/widgets/<Type>.qml`, whose root is `WidgetWindow` (`components/WidgetWindow.qml`): a see-through window of one fixed size with a body of polygons drawn on it and the same outline given to Hyprland as the window's shape. Its checks are one file, `tools/rig/checks/check_widget_<key>.py` (a placeholder has a small one already). The model for both is the fuel lattice: `modules/widgets/FuelLattice.qml` and `checks/check_widget_lattice.py`. A widget whose drawing grows past what one file should hold may split it into part files of its own beside it (`modules/widgets/LatticeGlass.qml`, `LatticePellet.qml`): each is used by that widget alone, the readings, the hand and the probe properties stay in the widget's own file, and `tools/check-map.py --write` gives each its line. Structure: `docs/dev/skeleton.md`, "Desk widgets".

Filling in a widget that is listed already (a placeholder) touches those two files and nothing else: its key, size, pieces, launcher command, settings switch, IPC, window rule and manual entry are there. Keep the first sentence of the comment over the root object and of the check file's docstring as they are (each is the file's line in `docs/map.md`), and say what you would change in a shared file (the registry, the manual, a setting) instead of changing it.

**A new one** needs, besides its two files: an entry in `all` in `services/Widgets.qml` (`key`, `type` = the file's name, `name` = the window title after "Widget: ", `legend`, `icon` = a glyph of the icon font, `about`, `spot` = where it first stands, as shares of the room the screen leaves round a window of its size, `[0, 0]` top left to `[1, 1]` bottom right, one no other widget has; the size is not said there, it is the window's own); a `ShellApp` entry `widget-<key>` in `services/ShellApps.qml` (copy a neighbour: `command: "<key>"`, `opens: () => Widgets.flip("<key>")`); the key in the comment over `toggle` in Widgets' `IpcHandler`, then `tools/check-ipc.py --write`; the manual's `## Widgets` (a row of the table that starts with the legend and then the key in backticks, a `###` section, `:key` among the launcher's commands there), `:key` in the widgets' row of the launcher's own table of commands, and the key in the line of the manual's list of IPC calls that names them all (`crit-shell ipc call widgets toggle ...`); a file of checks, `tools/rig/checks/check_widget_<key>.py`; `git add`, then `tools/check-map.py --write`. `tools/rig/run check_widgets.check_registry_holds_together` (static) names what is missing of all that but the `###` section, which nothing reads: write it.

**The file.**

```qml
// modules/widgets/DecayTank.qml
pragma ComponentBehavior: Bound

import QtQuick
import qs.config
import qs.services
import qs.components

// DECAY TANK, a desk widget: the timer, as an hourglass in straight lines.
WidgetWindow {
    id: widget

    key: "tank"
    designWidth: 220
    designHeight: 380
    tone: Colours.displayBlue
    pieces: [
        {
            material: "glass",
            points: [[8, 0], [212, 0], [220, 8], ...]
        }
    ]

    WidgetLegend {
        x: widget.px(20)
        y: widget.px(9)
        text: widget.legend
        glass: true
        tone: widget.tone
    }
    // what it shows: children of the root, drawn over the body
}
```

What the root takes (all of it; say nothing else of the window):

| Property | Type, default | What it is |
|---|---|---|
| `key` | string, `""` | Which widget this is: its key in `Widgets.all`. Once, as a line of the root |
| `designWidth`, `designHeight` | real, 240 | Its size in design px (the px of the default scale). The window is `Tokens.s()` of each and never another size |
| `pieces` | var, `[]` | The body: `[{ points: [[x, y], ...], material: "glass" \| "plate", line }]` in design px, clockwise or not. `line` (optional) is a colour of the piece's own for its edge. May be a binding: when it changes, the body and the window's shape follow at once |
| `tone` | color, `Colours.edgeStrong` | The colour of every piece's hairline and glow: the display colour of what the widget reads (`Colours.displayCoolant`, `displayHazard`, `displaySky`, `displayUranium`, `displayBlue`, ...) |
| `alarm` | bool, `false` | `true` turns every piece's edge the alarm red (`Colours.displayAccent`) |
| `ready` | bool, `true` | `false` holds the window back unseen until the widget knows its outline (the lattice waits for the thread count); set it `true` once, after `designWidth`, `designHeight` and `pieces` are final: the size it has then is the one its first place is worked out from |
| `pulsing` | bool, `false` | `true` while the widget steps on the ambient tick (`Pulse.time`): an ease under way, a lamp flashing. The frame counts it into `Pulse.users` while that holds and it is live, so the tick runs for it with the bar hidden (see the live gate below) |

What it gives (read only):

| Name | What it is |
|---|---|
| `unit`, `unitY` | Window px to one design px, across and down: 1 at the default scale, `Tokens.ui` otherwise but for the rounding of the window's size |
| `px(n: real): real` | `n * unit`, not rounded |
| `dpr` | Device px to a window px |
| `legend` | The widget's name on the plant, from the registry: the text of its `WidgetLegend` |
| `store` | What the widget keeps in `widgets.json`, an object of its own names (`{}` for nothing yet); a binding on it follows a change |
| `keep(name: string, value: var): bool` | Sets one name of `store` to anything JSON holds (`undefined` or `null` takes it out). `false`, and nothing changed, while `widgets.json` can't be read |
| `live` | The window can be seen, as far as Hyprland tells: `false` while the session is locked, the screens are off, its workspace is neither the one shown nor a special workspace that is open, or a fullscreen window covers it (one of its own workspace unless Hyprland says the widget is over it, `allowedOverFullscreen`; or one of an open special workspace over the workspace behind). A pinned widget is on every workspace and over a fullscreen window: live |
| `pointed`, `pointedPiece`, `pointer` | The pointer is over a piece; which (index into `pieces`, -1 for none); where, in design px (a `point`) |
| `signal tapped(point at, int piece)` | A left click on the bare body that was no drag: where in design px, and the piece |
| `pieceAt(x: real, y: real): int`, `contains(x: real, y: real): bool` | The piece at a point in window px (-1 for none); whether any |
| `putAway(): void` | Puts the widget away (what a middle click on the body does) |

Never set on the root: `title`, `color`, `visible` (use `ready`), `implicitWidth`, `implicitHeight`, `minimumSize`, `maximumSize` (the static check refuses them). `keeper`, `toplevel`, `scaled`, `spec`, `shapeRequest`, `shape()` and `outline()` are the frame's own and the rig's.

**The body.** A piece is drawn filled (`glass`: the dark of a display, for readings in the `Colours.display*` colours; `plate`: the shell's plate, for engraved legends and keys) with a hairline along its outline in `tone`, a faint glow inside that and a quiet second line `Tokens.s(5)` in. Nothing else is drawn for you. The limits are the plugin's and the body's: straight lines only (no rounded corners anywhere), 3 to 64 points a piece, 8 pieces at most, about 270 points in all (the shape's text may be 4096 characters, some 15 a point), every point within the design box, and the boxes round two pieces may touch but never overlap, so two pieces that interlock must be one piece. Draw nothing outside the pieces: the window is see-through there and the pointer may pass through it.

**Placing what it shows.** The root's children lie over the body in window px, so a design position is `x: 120 * widget.unit` (or `widget.px(120)`) and `y: 40 * widget.unitY`, and a length that must meet the outline is `widget.px(n)`. A small length of its own (a gap, an inset, a line's width) is `Tokens.s(n)`, whole px, or `Tokens.sf(n)` for drawing maths. Text is `Txt` (`label: true` for the wide capitals) in `Tokens.font.tiny | small | body | large`; between text scales of 0.85 and 1.1 only the text grows, so leave a tenth of room round every text or give it a `width` with `fontSizeMode: Text.HorizontalFit`. Glyphs are `Icon`. A polygon of your own is a `Shape` (it needs `import QtQuick.Shapes`, which the file above does not have) with `preferredRendererType: Shape.CurveRenderer` and `PathSvg { path: Geom.closed(points) }`. `Geom.closed` and `Geom.inset(points, d)`, which sets a polygon in by `d` px, take `Qt.point`s in the px of the `Shape`, not the `[x, y]` pairs of design px that `pieces` takes: for a `Shape` at the root's 0, 0 a design point is `Qt.point(x * widget.unit, y * widget.unitY)`. Colours are `Colours.*` names: on glass `displayText`, `displayLabel`, `displayEdge`, `displayGrid` and the display hues; on plate `text`, `label`, `engraving`, `edge`. The name goes on once, with `WidgetLegend` (`text`, `glass`, `tone`), at the top left of the main piece or where there is room.

**The live gate.** Bind everything that ticks, watches or animates to `widget.live`: a `Timer`'s `running`, a `Connections`' `enabled`, an animation's `running`, a `Behavior`'s `enabled`. Take a reading when it changes while live and once more when `live` comes back (`onLiveChanged: if (live) take()`), as `FuelLattice.qml` does, so nothing is read or drawn unseen. Motion that never ends steps on the shell's ambient tick, `Pulse.time` (seconds; `Pulse.running` is false with `appearance.ambientFps` 0 or animations off), not on a timer or an animation of the widget's own; a transition takes its duration from `Tokens.anim.*` and tests `Tokens.anim.speed > 0`. A value eased on `Pulse.time` never arrives while the tick is stopped: show the new value at once unless `Pulse.running` (and `live`, and a duration above 0), and finish an ease the tick stops half way (`onRunningChanged` of a `Connections` on `Pulse`). The tick itself runs only while something counts itself in (`Pulse.users`), and with the bar hidden nothing else may: set `pulsing` (a property of the frame) true while the widget steps on it, `pulsing: mix < 1` for an ease or `pulsing: flashing` for a lamp, and the frame counts it in while that holds and it is live, and out again. `take()` in `FuelLattice.qml` and the `Connections` under it are the model, and `check_with_the_tick_stopped_a_sample_is_shown_at_once` and `check_with_the_bar_hidden_a_sample_still_eases_in` in its checks are the checks to copy.

**The state store.** `widget.store.bank` reads, `widget.keep("bank", 2)` writes: one object per widget under `state` in `widgets.json`, written 300 ms after a change, back after a restart and a new login. Keep what you choose (a bank, a pick, a mode), not what changes by itself every second. From outside a widget, and in the rig: `Widgets.state(key)`, `Widgets.setState(key, name, value)`. A new setting in `shell.json` is not the place for it.

**The hand.** On the bare body a drag moves the window, a middle click puts the widget away and a left click is `onTapped: (at, piece) => { ... }`. A child that takes the pointer itself (a `MouseArea`, a `TapHandler`, a key) keeps it, and a drag begun on it does not move the window: leave bare body to hold the widget by. `pointed`, `pointedPiece` and `pointer` may be stale while the pointer is over such a child. No `SetTip`, no menu and no other popup in a widget: each is drawn inside the window, so it is cut at the window's box and shows on the see-through part outside the outline. What a hover has to say goes into the widget's own readout, a `Txt` on one of its pieces, from `pointedPiece` and `pointer` or from a child's own hover. A widget asks for other parts of the shell as every module does, through singletons: `ShellApps.find("processes")?.open()`, `ShellState.dashboardRequested(ShellState.tabIndex("performance"), false)`. No `IpcHandler` and no `GlobalShortcut` in a widget's file: it exists only while the widget is out.

**Its checks.** `tools/rig/checks/check_widget_<key>.py`:

```python
# tools/rig/checks/check_widget_tank.py
"""DECAY TANK, the desk widget of the timer (modules/widgets/DecayTank.qml): ..."""

import widgets

RIG = dict(widgets.RIG)

KEY = "tank"
WIN = widgets.win(KEY)


def check_the_valve_opens_with_the_timer(rig):
    """One sentence of what must hold."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=(700, 300)) as box:
        rig.probe(WIN + ".running = true")
        rig.wait_for(lambda: widgets.spec(rig, KEY).count("poly:") == 1, 5, what="the valve open")
        assert widgets.spec_problems(widgets.spec(rig, KEY)) == []
        assert not widgets.picture_problems(rig, KEY)
        assert widgets.read(rig, KEY, "left") == "04:59"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
```

- `import widgets` is `tools/rig/widgets.py`; `RIG = dict(widgets.RIG)` puts the file on the one rig all the widgets' checks share (group `widgets`): a magenta wallpaper, widget windows floating with no border, a fake Hyprland. Every check puts away what it put out (`with widgets.out(...)` does) and puts back what it set (`Widgets.setState(key, name, null)` in a `finally`, a window it opened closed).
- Read the widget through the probe: `rig.probe(WIN + ".<property>")`, and for an item on it give the item an `objectName` and use `widgets.read(rig, KEY, "<objectName>")` (its `text`; another property as the fourth argument). Give the widget made-up readings by setting a property of the window, which is why the lattice's `usage` is not readonly. Wait with `rig.wait_probe` or `rig.wait_for`, never sleep.
- Act with the pointer: `rig.click(*widgets.spot(rig, KEY, "objectName", "next"))` for an item, `rig.click(*widgets.design(rig, KEY, 110, 15))` and `rig.move(...)` for a point of the design. Park the pointer on bare desktop (`rig.move(1500, 900)`) before reading what depends on it.
- Look at the picture: `widgets.picture_problems(rig, KEY)` is `[]` when the wallpaper shows outside every piece and through none; `rig.pixel(*widgets.design(rig, KEY, x, y))` is one px, `widgets.magenta(p)` whether it is the wallpaper. `widgets.spec_problems(widgets.spec(rig, KEY))` is `[]` when the plugin would take the shape: run both in every state that changes the outline.
- Not live: `rig.ctl("fullscreen", 1)` (and `0` in a `finally`) makes `live` false for a widget the fake Hyprland does not list, which is every one a check has not given to `widgets.listed`. A listed one goes by its own workspace and by what the fake says of it, as on Hyprland: name the window that is fullscreen there, `rig.ctl("fullscreen", 1, "0x5a5a00000002")` for the workspace in front. Show that a reading given then changes nothing, and is shown once it is live again.
- Every widget must also pass `check_widgets.py`, which puts each one out (its window, title, size, spec and picture, with nothing in the log, and all six at once, each at its first place) and uses some of them as its examples: the clock, the trefoil and the tank as windows (listed, moved between workspaces, covered, closed, made again at another UI scale, where each must still be drawn in its outline), two of them for what they keep. So the pendant keeps `bank` (0, 1 or 2, read from `store.bank`, each with an outline of its own), and the tank keeps `running` (a property the probe can set: one piece while true, two while false) and keeps its top flange (the design's first 30 px down) bare of anything that takes the pointer, and its bottom flange (the last 30 px) bare across its middle (x 96 to 124), between its two pairs of preset chips: the check holds, taps and drags it there.

`tools/rig/run static` first (qmllint, the made pages; no rig). Then `tools/rig/run check_widget_<key>` for the one file, and `tools/rig/run check_widgets 'check_widget_*'` for the machinery and every widget's. On a machine where the shell is running, start a rig only as you were told to: one at a time, and with a queue's prefix in front of the whole command if you were given one.

**A picture of the one window.** In a check, `widgets.shot(rig, KEY, "/tmp/shots/tank.png", margin=16)`. By hand, for the dark wallpaper too, a short script (give it the queue's prefix as well):

```python
import sys
sys.path.insert(0, "tools/rig")
import widgets
from rig import Rig

# config=widgets.RIG["config"] for the magenta wallpaper; none for the shell's own dark one
with Rig(sway_config=widgets.RIG["sway_config"]) as rig:
    widgets.put_out(rig, "tank", at=(700, 300))
    rig.probe(widgets.win("tank") + ".running = true")
    rig.settle(0.8)
    widgets.shot(rig, "tank", "/tmp/shots/tank.png", margin=16)
    print(rig.log_errors())
```

Read the picture before calling the widget done: the rig proves the outline and the state, not that it looks right.

- Traps: the window's size is fixed as it is made, so `designWidth`, `designHeight` and the pieces' box must be final before `ready` (a widget whose size depends on the machine is put out again to change it). A piece whose box overlaps another's, or a 65th point, makes the plugin refuse the whole shape: the window stays a see-through rectangle, and what the plugin said is in the shell's log (`widgets.spec_problems` says it first). A property named as a member of the window (`show`, `title`, `screen`, `width`) shadows it: name your own things otherwise. Never put a `HoverHandler` inside a `MouseArea` (use the area's own `hoverEnabled` and `containsMouse`, or put the handler on a plain `Item`): whenever the widget is drawn anew during a press, Qt tells such an area that the pointer has left it, and the press is no click. `key:` at the root's indentation must appear once in the file (the static check reads it). Keep the file `qmlformat`-clean (`qmlformat F | diff - F`) and under about 800 lines: a part that grows goes into a file of its own beside it, named after the widget (`TankGlass.qml`), which the registry check leaves alone as long as its root is not a `WidgetWindow` (a new file is a new line of `docs/map.md`: `git add` it, then `tools/check-map.py --write`). The rig has no Hyprland: the shape given, the pointer passing through and the window rule go untested there, so say so.
