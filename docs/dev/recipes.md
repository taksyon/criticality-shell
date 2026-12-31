<!-- docs/dev/recipes.md -->
# Recipes: the files to touch

For each kind of change, the files in order, the checks to run after, and the trap most likely to bite. Notes for whoever works on the code, people and
Claude sessions alike: what is stable and not obvious from one file. No
line numbers, on purpose. If the code and a line here disagree, the code is
right: fix the line in the same change.

## Every change

- New file: line 1 is a comment with its repo-relative path (`// modules/x/Y.qml`, `# tools/x.py`, `-- hypr/x.lua`); static check `check_settings.check_first_line_path_comments`. QML under `services/`, `components/`, `modules/` needs a comment right over its root object: its first sentence is the file's line in `docs/map.md`.
- Three generated outputs, never hand-edited. `tools/check-settings.py --write` makes `assets/shell.default.json` and the key tables in `docs/config.md`. `tools/check-ipc.py --write` makes the COMMANDS list in `docs/crit-shell.txt` and, from it, `assets/ipc.json` (the cheatsheet's second page). `tools/check-map.py --write` makes `docs/map.md`, stale after any file is added, removed or re-described, or an IPC target added. Without `--write` each only checks.
- Checks: `tools/rig/run static` (no rig: those three scripts, qmllint, sound names); `tools/rig/run --changed` while working (always adds every static check, and `check_load` whenever a file of the shell itself changed; a docs-only or check-only diff starts no rig for it); `tools/rig/run` (the whole suite, rigs side by side) before a merge; `--smoke` for a quick look. Feature commits carry `docs/manual.md` and the README's feature list in the same change.
- Every change the user can see or try adds an entry at the top of `assets/NEWS.md` in the same commit: `## YYYY-MM-DD an-id: Its heading` (the id never used before, the heading at most 80 characters: it is the checklist's heading), a sentence or two, then a `- ` line for each thing to go and try. `services/News.qml` reads it; `check_news.check_news_file_keeps_its_form` (static) holds the form. An entry is never re-identified: the shell remembers the newest it has shown by its id (`news.json`).

## 1. Config key

- `config/Config.qml`: `property <type> <name>: <default>` in its `JsonObject` inside the `JsonAdapter`, with `//` lines right over it (no blank line). That comment, in Markdown, is the key's row in `docs/config.md`. The default must be a JSON literal.
- `modules/settings/Schema.qml`: one field (`sw`, `ck`, `sp`, `sl`, `tx`, `ls` or `f("kind", ...)`), of a kind that fits the type (`KINDS` in `tools/check-settings.py`). A field holds no default.
- `tools/check-settings.py --write`. A new section also needs `readonly property alias <s>: adapter.<s>` at the top of Config.qml, and in `docs/config.md` a heading with `<!-- keys <s> -->` and `<!-- /keys -->`.
- Merged switched off until it has been tried on the real thing (what the rig can't show): one more line, `"<section>.<key>": "<what to try, once it is on>",` in `trials` at the top of `Schema.qml`. Nothing else: the To try page lists it and its field is tagged TRIAL. A key there with no field fails `check_settings_window.check_the_trials_have_one_page`. Take the line out when the setting has been tried.
- Trap: a key with no comment over it, or no Schema field, fails the static check. A comment at the end of the key's own line is not its doc.

## 2. IPC function, IPC target

- Function: in the owning service's `IpcHandler` (most panel targets are in `services/ShellState.qml`), `function name(arg: type): type {` with `//` lines right over it. The comment is its line on the page and the parameter names are the placeholders shown. Then `tools/check-ipc.py --write`.
- Target: also its name in `GROUPS` in `tools/check-ipc.py`, then `tools/check-map.py --write`. A plain toggle/open/close target for an app window is not a handler: put `ipc: "name"` on its `ShellApp` entry, with the doc comment right over that line.
- Traps: QML makes a singleton on first use, so a handler in a service nothing reads at startup is never registered: touch it in `shell.qml`'s `Component.onCompleted` (as `ChargeLimit.available`) or `check_load.check_ipc_targets` fails. Quickshell keeps `show`, `wait`, `listen`, `prop`, `call` for itself. Too few arguments are refused, so an optional one is `""`. `assistant` and `assistant-window` lines are hand-kept (`HAND_KEPT`): edit `docs/crit-shell.txt` yourself.

## 3. Sound for an element

- Every new animation that travels, opens, closes, folds or swaps has one (the rule and what stays silent: `CLAUDE.md`). With no sound of its own yet, a placeholder that suits it: `Sounds.move(Sounds.pick("<name>-out", "servo"))`, and `<name>-out` in `Sounds.optional`. Two things that move in one action: `Sounds.leadMove`, one sound (`components/SideTray.qml`).
- File: `assets/sounds/<name>.wav`, read by name on first play, and its name in `Sounds.played` (services/Sounds.qml), which the settings list (`check_static.check_the_sounds_listed_are_those_played`). A synthesised one is instead a `@sound("name", "use")` function in `tools/gen-sounds.py`.
- Element: `Sounds.play("name")`; `Sounds.move("name")` for a stroke (silent with animations off). A `components/Drive.qml` takes `soundOut`/`soundIn`, or `sound: "x"` for an optional `x-out`/`x-in` pair.
- `services/Sounds.qml`: add the name's prefix to `unremarkable` if it is a routine click or stroke (left out of `sounds recent`, dropped rather than played late). Then the manual's sounds section.
- Traps: `tools/gen-sounds.py` run with no argument rewrites every sound it knows over the recorded WAVs (`git restore assets/sounds`). A name written literally in `Sounds.play/move/over/loop(...)` must have a bundled file (`check_static.check_sounds_named_exist`); a sound only the user may supply goes through `Sounds.pick("x", "fallback")` and into `Sounds.optional` (`check_static.check_sounds_only_a_user_has`). If the same press or motion already sounds, do not add a second: `Sounds.lead` (docs/dev/components.md). The rig has no sound: check the names that reach `Sounds.asked`, as `checks/check_sounds.py` does.

## 4. App window on the apparatus rack

- `services/ShellApps.qml`: a `ShellApp { key; name; icon; words; about; lamp; window: "qs.modules.<dir>.<Type>"; title }` after the last entry, so that no key moves in RACK ORDER (all fields: `services/ShellApp.qml`). `command:` with `detail:` gives the launcher's `:command`, `ipc:` a toggle/open/close target, `on:` ties it to its enabling setting.
- `modules/<dir>/<Type>.qml`: root `AppWindow { app: "<key>"; minimumSize: ... }` around a Pane. No `title`, colour, `implicitWidth`/`implicitHeight` (use `firstWidth`/`firstHeight`) or `onClosed`.
- `shell.qml`: `import qs.modules.<dir>`. Windows are created by name from `ShellApps.windowed`; without the import the module does not exist.
- More than toggle: a service holding the flag (`holder:`, `flag:`, `opens:`), whose `show()` and `IpcHandler` call `Windows.summon(key, toggle)`.
- `tools/rig/checks/check_windows.py`: a `_window(...)` and an `_escape_leaves(...)` line. Run `tools/rig/run apps load windows`.
- `tools/rig/checks/check_cpu.py`: the key in `WINDOWS`, and a budget `window_<key>` in `checks/cpu_baseline.json` (a static check fails without). `tools/rig/run --cpu 'cpu.window_<key>'` measures it.
- It comes back after a restart of the shell by itself (`windows.comeBack`), where it was; what it showed is yours to carry. State of the window goes through `shows:` on the `AppWindow`, an item (the pane, mostly) with `leaves()`, a plain object of what is there, and `takes(c)`, which puts that back; state of its service through the entry's `carries:` and `resumes:`. Read every part from a property in `leaves()`: it is kept as that changes. Leave out what is gone, do nothing again (no scan, no sending), and never carry a secret. How far down a view is: `ScrollBack`. `comesBack: false` for a window that should not come back.
- `tools/rig/checks/check_windows_back.py`: the key in `BACK` (a static check holds the list to the entries), what it shows in `_show`, and a row in the manual's table ("Windows after a restart").
- A window in a process of its own: `process`, and a root in `apps/` (docs/dev/app-processes.md). For the big apps alone.
- Traps: never set the open flag by hand (static check); use `ShellApps.find(key).open()` or `.toggle()`. Titles are unique and fixed (Hyprland, the keeper and the rig find the window by title). Escape must not close or hide it. A service may name `Windows` only inside a function, never in a binding. An entry with no `window`, `opens` or `holder` opens nothing unless it is in `tools` and `run()` of `modules/tools/Toolbox.qml`.

## 5. Plate or drawer out of the frame

- `services/ShellPlates.qml`: a `ShellPlate` entry, at its place in the order plates are put away (fields: `services/ShellPlate.qml`).
- `modules/<dir>/<Plate>.qml`: an Item with `isOpen`, `hitbox`, `reveal` run by a `Drive`, `close()`, and `open()` calling `Stacking.raise("<key>")`.
- `modules/drawers/ContentWindow.qml`: the item with `z: win.layer("<key>")` and a `Raise { name }`; its id in `plateItems` (same keys, same order as the registry); a `Region` for its hitbox and each tray in `mask`; its hitbox in `Frame { openings }`; `Flipped` twins on the tool edge; handlers in `Connections { target: ShellState }` that call `win.surface(key, toggle)` first.
- `services/ShellState.qml`: `<x>Requested(bool toggle)` and `<x>CloseRequested` signals, the `IpcHandler`, the `GlobalShortcut` (recipes 2 and 10). A tool-edge slot also needs a key on the bay rail: its name in `FrameTools.all` (services/FrameTools.qml), in the default of `border.toolsOrder` and the `opts` of both `border.tools*` lists in Schema.qml, the switches of `modules/bay/ServiceBay.qml` (`has`, `legend`, `icon`, `readout`, `pick`), and `FrameTools.has("<name>")` in its slot's `on`.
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
