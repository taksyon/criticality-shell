<!-- docs/dev/skeleton.md -->
# How the shell is put together

Start-up, settings, the registries of apps and plates, the frame, the bar and its popouts. Notes for whoever works on the code, people and
Claude sessions alike: what is stable and not obvious from one file. No
line numbers, on purpose. If the code and a line here disagree, the code is
right: fix the line in the same change.

## Start-up and how files find each other

- `shell.qml` is the shell's root. (Others: an app in a process of its own has one in `apps/`, docs/dev/app-processes.md; the windows that hold places over a restart have `hypr/standins/shell.qml`, docs/dev/native.md.) It makes `Drawers` (one frame window per screen), `Shutter`, `InstrumentWindows`, and a `LazyLoader` for everything else (wallpaper, switcher, fuel map, editor depot, on-screen keyboard, vigilance, polkit plate, lock, session doors), plus one `LazyLoader` per entry of `ShellApps.windowed`, active while that entry's `isOpen`.
- There is no qmldir in the tree: a directory is a module by its path (`qs.services`, `qs.config`, `qs.components`, `qs.modules.<dir>`); the C++ plugin is `import Criticality`. An app window is created by name (`Qt.createComponent` from the entry's `window` string), so its module must be imported in `shell.qml` or the type does not exist.
- Singletons are `pragma Singleton` with a `Singleton {}` root: all of `services/` except four plain types (`ShellApp`, `ShellPlate`, `WindowKeep`, `StateFile`), `config/Config`, `config/Tokens`, `config/Assets`, `components/Geom`, `modules/tools/Instruments`. From the plugin: `Logger`, `CodeFiles`, `KeyInfo`.
- A singleton is made on first read. A service that must run from the start (a watcher, an `IpcHandler`, a `GlobalShortcut`) needs a line in `shell.qml`'s `Component.onCompleted` that reads one of its properties (`Alarms.armed;`). Without it the IPC target or shortcut is missing until something else touches the service.
- A service may name `Windows` only inside a function or handler, never in a binding or `Component.onCompleted`: making `Windows` makes `ShellApps`, which reads most services (`services/Windows.qml`).
- Modules do not import each other to talk; they go through singletons. The plates of a screen are ids inside `modules/drawers/ContentWindow.qml` and nowhere else. `root.panel("launcher")`, `root.frame()`, `root.plates()` exist only inside rig probe expressions (`modules/rig/RigProbe.qml`), not in shell code.

## Hubs

- Nearly every file reads `Tokens` (sizes, type, motion; in `config/`), `Colours` (in `services/`, not `config/`), `Config` and `Sounds`.
- `ShellState`: every "bring X out" request signal, most panel IPC targets and most `GlobalShortcut`s. `Hypr`: all compositor state. `ShellApps` + `Windows`: app windows. `ShellPlates` + `Stacking`: the frame's plates. `Toasts` and `Logger` for feedback (the code logs with `Logger.warn("area", text)`).
- What the shell remembers between runs goes through `services/StateFile.qml` (a file under `$XDG_STATE_HOME/criticality`, one writer per file): the manual's "Adding a state file" is the recipe.

## Settings: shell.json to QML to the settings window

- `Config.<section>.<key>` is a live binding to a `JsonAdapter` (`config/Config.qml`). The adapter does not read shell.json: a watched `FileView` does, Config lays this machine's entry of `hosts` over it (`inForce`; host name from `/etc/hostname` or `$CRITICALITY_HOST`) and hands the result to the adapter's own `FileView` (`$XDG_RUNTIME_DIR/criticality/shell.in-force.json`), so a key the machine overrides never passes through the shared value. A key taken out of the file goes back to its default from `assets/shell.default.json` (generated; also what `Config.defaultOf("a.b.c")` reads).
- To add a setting touch two files, then generate: (1) `config/Config.qml`: the property in the adapter, with the comment right over it (no blank line), which becomes its row in `docs/config.md`; a new section also needs `readonly property alias <name>: adapter.<name>` at the top and a `<!-- keys section -->` mark in `docs/config.md`. (2) `modules/settings/Schema.qml`: one field, with no default of its own. (3) `tools/check-settings.py --write` remakes `assets/shell.default.json` and the tables in `docs/config.md`. Never edit those two by hand.
- `check-settings.py` reads both files with regexes, so form matters: a key is one line `property <type> <name>: <JSON literal>` (`({})` for an empty object); a section is `property JsonObject x: JsonObject {`; a field is seen only as a literal `f("kind", "a.b"` or a helper call `sw(` `ck(` `sp(` `sl(` `tx(` `ls(` with the key as a string literal. A computed key is invisible to it.
- Field kind must fit the type: bool: switch, check. int, real: spin, slider, dial, combo. string: text, combo, radio, font. `list<string>`: list. `list<int>`: ints. var: map, records, json.
- Sizes never come straight from Config: use `Tokens.s(n)` (plate lengths), `Tokens.t(n)` (lengths that go with text, for windows of forms), `Tokens.sf(n)` (unrounded), `Tokens.font.tiny..huge` or `Tokens.font.px(n)`. `Tokens.anim.*` durations already carry `appearance.animationSpeed`. `Tokens.bar.width` is the bar's thickness across its edge on any side (`bar.width` upright, `bar.height` lying).
- Writers of shell.json: `modules/settings/Store.qml` (the settings window; reads the raw file, rewrites it with one key changed, keeps unknown keys and order, has undo) `ShellJson.put(key, value)` / `putAll` (`services/ShellJson.qml`), and `services/CalendarSync.qml`, which rewrites `calendar.subscriptions` through a FileView of its own. Use `ShellJson.put` for anything new; Config picks the change up from the watch. A writer goes through `Config.writtenAt(doc, key)`, which sends a key the machine's entry of `hosts` holds into that entry.
- Settings window layout is `Schema.parts` then `pages` then `groups` then `fields`; `Schema.sections` is what has a tab, the parts with Common before them. Common makes no fields: `Schema.common` lists keys whose fields are in the parts (and new labels for some, `as`). A page with `custom:` shows another editor instead of fields: `"scheme"` or a pane of another window, mapped in `panes` in `modules/settings/SettingsWindow.qml` (network, bluetooth, displays, plant).
- The `Set*` controls in `modules/settings` are the widget kit for every app window: the other modules import `qs.modules.settings` for them.

## Apps and their windows (`services/ShellApps.qml`, `ShellApp.qml`)

- One `ShellApp` entry gives an app its rack key, launcher command (`command`), plain IPC target (`ipc`: toggle, open, close, made by a `Variants` in ShellApps) and window (`window: "qs.modules.x.Type"`, `title`). What each field means is in `services/ShellApp.qml`.
- Also needed: the window file rooted at `components/AppWindow.qml` with `app: "<key>"` (it sets no title, colour, size or `onClosed` of its own; first size is `firstWidth`/`firstHeight`), and the module import in `shell.qml`.
- Open a window through its entry: `ShellApps.find(key).open()` or `.toggle()`. Never set the open flag by hand; `check_apps.py` fails on it. `Windows.summon(key, toggle)` skips the entry's `opens` and is only for the app's own service.
- The open flag lives wherever `holder`/`flag` say: often `ShellState.<x>Open`, else the app's service (`Files.windowOpen`, `Storage.open`).
- Not in the entry: an IPC target that does more than toggle/open/close (an `IpcHandler` in the app's service or in `ShellState`; `settings` and `calendar` are in `ShellState`) and the global shortcut.
- A global shortcut is a `GlobalShortcut { appid: "criticality"; name: ... }` (most in `ShellState`) plus the same name in `M.keys` in `hypr/criticality.lua`; `check_apps.py` holds the two together.
- `ipc call tools run <key>` and the rack open any app: `ShellState.toolRunRequested` reaches `Toolbox.run`, which opens a `ShellApps` entry that is not one of its own tools. `plate: true` on an entry only means the rack calls `open()` itself; it does not make a plate.

## The frame and its plates (`modules/drawers`)

- `Drawers.qml` makes, per screen, `Exclusions` and one `ContentWindow`: a full-screen layer surface (namespace `criticality-shell`) that draws the frame, the bar and every plate. Plates are not windows; the compositor never stacks or focuses them separately.
- Edge reservation is not in the frame window: `services/Reserved.qml` asks Hyprland (Lua config), else the invisible windows of `Exclusions.qml` hold the edges.
- `ContentWindow.qml` (about 2,300 lines) in order: geometry and the bar's pocket, the input `mask`, the focus grab, `plateItems` and the stacking helpers, one `Connections { target: ShellState }` with a handler per request, then `Frame`, the bar (`barArea`), each plate, `Flipped` twins, touch zones.
- Request path: IPC or shortcut calls a `ShellState` signal (`launcherRequested(toggle)`); every screen's `ContentWindow` hears it and only the one with `win.focused` acts, the others close theirs. Each handler decides by hand what else it puts away and first asks `win.surface(key, toggle)`.
- A plate is listed three times and they must agree in key and order: `services/ShellPlates.qml` (entry: `stacks`, and `trays`, `wantsKeys`, `dismissable`, `dismiss`, `clickedAway`, `fullscreenAway` as functions of the plate item), `plateItems` in `ContentWindow`, and the plate's own item. A plate that stacks (all but `bench` and `bay`, which say `stacks: false`) has `z: win.layer(key)` and a `Raise { name: key }` for its plate and one more for each of its `trays`; one that does not stack must have neither. `check_plates.py` enforces this.
- Input: the window is click-through except its `mask`. Anything clickable that is new must be added as a `Region { item: ... }` there (plate `hitbox`, trays, triggers, handles), and what cuts the frame goes in `Frame { openings: [...] }`. A plate on the tool edge is mirrored when the bar is on the right, so its mask entries are `Flipped` twins (`logHitbox`, `calcHitbox`), not the plate's own hitbox.
- Keyboard: the frame takes it while any entry's `wantsKeys` is true, and holds a `HyprlandFocusGrab`; a click elsewhere runs every entry's `clickedAway`. So does a wheel beside every plate (`WheelAway`, under them all at z -3, testing the point against the input mask's Regions): Hyprland sends the grab holder every wheel tick wherever the pointer is, and only a press ends a grab. It holds the grab (`grabbing`) through the rest of that stroke, swallowing it, so it closes once a stroke. Fullscreen runs `fullscreenAway`. `ipc call panels dismiss` runs `dismiss`.
- Stacking is by z from `Stacking.raise(key)`, called in the plate's `open()`. Frame, bar and edge strips sit at z -2, plates between -1 and 0, toasts and popups at 0.
- Sizing by edge drag: an entry's `sizing` (the plate's item gives the box, free edges and limits) makes the frame's `Instantiator { id: grips }` hang a `PlateGrips` on that plate's item, inside its hitbox (so no mask entry, and mirrored with it); sizes live in `services/PlateSizes.qml` (plates.json), which the plate reads for its own body size. The assistant, log, launcher and emoji plates give it; a plate whose body sits inside its box past gussets on its sides gives `margins` (the grips stay on the body). A plate that goes when the pointer leaves it reads `PlateSizes.held` (the key of the plate whose edge is held) so it stays out through a drag.
- `mirror` and `ipc` in a `ShellPlate` only name things for the rig and docs; the flag and the `IpcHandler` are still written by hand.
- Traps: a misspelt property in an entry's function is `undefined`, not an error. Small always-moving things are drawn in their own windows over the frame (`components/AmbientWindow.qml`), so anything new drawn over every plate must be added to `coveredAt` in `ContentWindow`.

## Bar and popouts

- The bar is an item inside the frame window (`modules/bar/Bar.qml`), not a window. Its entries come from `Config.bar.entries`; each name maps to a `Component` through a `switch` in `Bar.qml`. A new entry: the item file, a `Component` and a `case` there, and the name in the Config comment and in Schema's `opts` for `bar.entries`. (`launcher` and `dashboard` are legacy names that place the logo or are skipped.)
- An entry takes `required property Item popouts`, and gets `horizontal`, `side`, `wide`, `clicks`, `tight` bound only if it declares them; `shown: false` drops it. It can be instantiated twice (the carried bar's ghost).
- All bar panels share one plate, `modules/popouts/Popouts.qml` (key `popouts`), one panel at a time (`current`). A new panel: a file rooted at `components/Panel.qml` (sized by its implicit size), a `Component` and a `case "<name>"` in the loader's `switch` in `Popouts.qml`.
- The bar item opens it with `popouts.hoverOpen(Config.bar.clickToOpen ? "" : name, item)` on hover and `popouts.openPinned(name, item)` on click, and declares `readonly property string popoutName` so `ipc call bar open <name>` finds its anchor (`Bar.anchorFor`). A lamp inside `StatusLamps.qml` goes in that file's own `anchorFor` map instead.
- Also update: the name list in the comment over `open` in `ShellState`'s `bar` handler (it is the docs line, then `tools/check-ipc.py --write`) and the panel tuple in `tools/rig/checks/check_windows.py`.
- Along the top or bottom a panel keeps to its item's side of the bar's pocket (`beside` in `Popouts.qml`), so the frame's cut does not change. `panelRoom` is the widest content that fits there: a wide panel can take it and draw itself in (`AlarmPanel`'s `room`). One still too wide draws the mouth's end in (`mouthFrom`, `mouthTo` in `ContentWindow`); only one across the middle shuts the pocket (`panelShuts`).
- Optional panel hooks read by `Popouts`: `overhang` (a tray past the plate), `termSlot`, `payloadChanged()`, `lockable`/`locked`/`lockRequested`, and a `go(name)` signal wired to `root.swap`.

## Generated files and their checks

- `tools/check-settings.py`, `tools/check-ipc.py`, `tools/check-map.py`: each fails on stale output without `--write`; all three run from `tools/rig/checks/check_static.py`.
