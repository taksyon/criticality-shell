<!-- docs/dev/native.md -->
# Everything that is not QML

The design rules, the C++ plugin, the crit-shell command, Hyprland, the Hyprland plugin, Nix and packaging. Notes for whoever works on the code, people and
Claude sessions alike: what is stable and not obvious from one file. No
line numbers, on purpose. If the code and a line here disagree, the code is
right: fix the line in the same change.

## Design rules

- QML draws, C++ computes: parsing, sorting, diffing, file and process I/O, and anything over a few hundred items go in `plugin/src`, exposed as properties, signals and models. JS in QML is glue only.
- Nothing ticks unseen: a Timer, FrameAnimation or polling Process runs only while something visible consumes it. Plugin pollers follow this with a gate property (`ProcessMonitor.running`, `AudioMeter.active`).
- Anything that changes faster than about 1 Hz goes in a small overlay surface (`components/Lift.qml`, `components/AmbientWindow.qml`), not the frame window.
- Lists over about 50 rows: `ListView` over a model; streamed or large: a C++ `QAbstractListModel` updated row by row (`plugin/src/dirmodel.h` is the existing example).
- Nothing heavy on the GUI thread (writes or JSON over a few KB, process-output parsing).
- State goes through `services/StateFile.qml`, one writer per file. Layer surfaces stay in the core process.
- Keep files under about 800 lines; inline components move to their own file. A change that could cost CPU comes with a measurement.

## plugin/ (C++ QML module `Criticality`)

- To add a type: `plugin/src/<name>.h` and `.cpp`; `Q_OBJECT` plus `QML_ELEMENT` (add `QML_SINGLETON` for a singleton, as `Logger`, `KeyInfo`, `CodeFiles`); list both files under `SOURCES` in `plugin/CMakeLists.txt` and add a line to the type list in that file's top comment. There is no registration code anywhere: `qt_add_qml_module` makes `qmldir` and `criticality.qmltypes`. QML uses it with `import Criticality`.
- Header conventions: line 1 is the path comment, line 2 the SPDX line, and the comment over the class documents its properties (its first sentence becomes the `docs/map.md` line; a `.cpp` beside a header gets none).
- Painted items derive `LazyPaintedItem` (`plugin/src/lazypainted.h`) and call `refresh()`, never `update()`, so a hidden item does not repaint. `Retouch` is the one exception.
- Off the GUI thread today means `QThreadPool` for short jobs (`fileutil.cpp`'s `pool()`, used by DirModel and FileOps; the global pool in `snapshot.cpp`), a `std::thread` for a long-lived worker (FileOps' jobs, Logger's watchdog) and PipeWire's thread loop for audio. QtConcurrent is not linked: using it means adding the Qt component to both CMake files.
- A new library: `pkg_check_modules`/`find_package` in `plugin/CMakeLists.txt`, `buildInputs` in `nix/package.nix`, `depends` in both PKGBUILDs.
- What QML leans on: `Logger` (singleton: `Logger.warn/info/debug(category, message)`), `SevenSegment`, `StripChart`, `ArcGauge`. Most data types have exactly one QML owner, so go through the service, not the type: `PlantMonitor` in `services/Plant.qml`, `ProcessMonitor` in `services/Channels.qml`, `PowerMeter` in `services/Generator.qml`, `SoundBoard` in `services/Sounds.qml`, `LanguagePool` in `services/Procedures.qml`.
- `docs/manual.md` ("The plugin") has a hand-kept table of types; nothing checks it and it lags (no DirModel, FileOps, AudioMeter, Retouch).
- Dev loop without Nix packaging: `nix develop`, `cmake -B build -G Ninja && cmake --build build`; to run the built plugin, prefix both paths (`QML2_IMPORT_PATH=$PWD/build/qml:$QML2_IMPORT_PATH QML_IMPORT_PATH=$PWD/build/qml quickshell -p .`), or an installed copy of the plugin wins (Qt 6 reads QML2 first; `nix/package.nix` prefixes both for the same reason). That command starts a second shell on the real session: it is for a person, not for a Claude session, which tests through the rig (it rebuilds the package itself). Only `plugin/` changes need a rebuild. `build/` is gitignored.

## helper/

- `helper/crit-gpu-sampler.c` is built by the root `CMakeLists.txt` (not `plugin/`), installed to libexec. `nix/nixos-module.nix` wraps it with `cap_perfmon`; `plugin/src/telemetry.cpp` looks for `/run/wrappers/bin/crit-gpu-sampler` first, then PATH.

## The crit-shell command and IPC

- `crit-shell` is not a file in the repo. It is written in `postInstall` of `nix/package.nix`: `bin/crit-shell` is a small script (`help`, `--help`, `-h` print `docs/crit-shell.txt`) that execs `libexec/crit-shell`, a makeWrapper round `quickshell -p $out/share/criticality-shell` with the QML import paths, the runtime PATH and the `CRITICALITY_*` defaults (fonts, `CRITICALITY_PYTHON`). The same script is repeated by hand in `packaging/arch/PKGBUILD` and `packaging/arch/release/PKGBUILD`: change all three.
- `crit-shell ipc call <target> <fn> args` is Quickshell's own `ipc call` on that config path; it lands on the function `<fn>` of the `IpcHandler { target: "<target>" }` in QML (targets to files: end of `docs/map.md`). The comment right over the function is its line in `docs/crit-shell.txt`, made by `tools/check-ipc.py` (rules in its docstring; a function named show, wait, listen, prop or call needs `ipc call --`).
- Trap: Quickshell finds the running instance by config path, not by `ShellId`, so a `crit-shell` from a new build cannot reach a shell started from an older one. That is why keys use global shortcuts and why kill/restart go by pid list and `pgrep` (`hypr/criticality.lua` `M.pids`, `hypr/restart.sh`).
- A program the shell runs at runtime must be in the wrapper's `makeBinPath` list in `nix/package.nix` (and the PKGBUILDs' depends or optdepends). Python helpers are run as `$CRITICALITY_PYTHON <script>`, not executed directly.

## hypr/ and how the shell talks to Hyprland

- Keys reach the shell as global shortcuts: `GlobalShortcut { appid: "criticality"; name }` in QML (most in `services/ShellState.qml`; also `Mimic`, `Recorder`, `Procedures`, `modules/lock/Lock.qml`, `modules/shutter/Shutter.qml`), bound in Lua with `hl.dsp.global("criticality:<name>")`. To add one: the `GlobalShortcut`, plus an entry in `M.keys` of `hypr/criticality.lua` (`false` for no default key). A static check in `tools/rig/checks/check_apps.py` fails if the two sets differ (`kill`, `restart`, `restoreLock` are Lua only; `switcherCommit` is QML only).
- `criticality.lua` `setup()` also loads the Hyprland plugin, sets layer rules by namespace (`criticality-<name>`: fade or no_anim; `check_dashboard.py` reads these lists), floats every `org.quickshell` window, and autostarts `crit-shell -d`. A new layer namespace gets Hyprland's default layer animation unless it is added to one of the two layer rules; nothing checks this (`criticality-lens`, `-mimic`, `-scram-confirm` and `-vigilance` are in neither today; `check_dashboard.py` only holds the core's window to the no_anim rule).
- Shell to Hyprland goes three ways, most of it through `services/Hypr.qml` (other services also call `hyprctl` themselves): Quickshell's `Hyprland` module (state, `Hyprland.dispatch`, raw events); `hyprctl eval '<lua>'` through `execDetached` for runtime rules, colours and plugin options; and files in `$XDG_RUNTIME_DIR`.
- Two dispatch syntaxes: every dispatch is written twice, Lua (`hl.dsp.*`) when `Hyprland.usingLua`, classic otherwise. Follow `Hypr.sendShortcut` or `Hypr.toggleSpecial`.
- Anything set over `hyprctl eval` is lost on a config reload (fresh Lua state), so whoever sends one must send it again on the `configreloaded` raw event. `Hypr.qml`'s own (blur, borders, scram, focus, palm, shape) each have an `apply*()` called in its `Component.onCompleted` and in its `configreloaded` branch: add a new one to both. `Reserved` (the edges), `Sounds` (the bell) and `Displays` send and re-apply their own in their own files. Plugin evals are guarded with `if hl.plugin and hl.plugin.scram` and sent one eval per feature.
- Runtime files: `criticality-edges` (written by `services/Reserved.qml`, read back by `criticality.lua` on reload), `criticality-special-ring` (written by the user's compositor config, read by `Hypr.qml`), `criticality-window-<key>` (`services/WindowKeep.qml`). The plugin's path comes from `$XDG_CONFIG_HOME/hypr/criticality-plugin.lua`, written by the Home Manager module.
- `tools/fake-hyprland.py` serves both Hyprland sockets and is also installed as `hyprctl` on the rig. It applies only the dispatches named in its docstring and refuses `hyprctl eval` except the window come-back rule (and that only with `FAKE_HYPRLAND_LUA=1`). So blur, borders and everything plugin-driven are not exercised by the rig. Every dispatch the shell sends is in `rig.dispatches()` whether the fake knows it or not; a new dispatch needs teaching to the fake only for its effect (the window moved, the event announced) to show.

## The screen-share picker (xdg-desktop-portal-hyprland)

- xdph runs `screencopy:custom_picker_binary` (xdph.conf) for each share request and reads its stdout. `hypr/share-picker.sh` (installed as `crit-share-picker`) asks the shell over `ipc call share pick` and waits on a reply file, because an IPC call cannot wait for a person; with no shell it execs `hyprland-share-picker`.
- What xdph 1.5.0 hands over, read from its binary (the source was not at hand): the env var `XDPH_WINDOW_SHARING_LIST`, entries written `{}[HC>]{}[HT>]{}[HE>]{}[HA>]` (handle, class, title, Hyprland window address in decimal; `Shutter.parseShareList`), also `XDPH_OUTPUT_SHARING_LIST` and `XDPH_WORKSPACE_SHARING_LIST_V2`/`_V3` (unused here), and `--allow-token` when `allow_token_by_default` is on.
- What it reads back (`promptForScreencopySelection`, disassembled): a line containing `[SELECTION]`, then flags up to `/` (`r` allows a restore token; any other flag is logged as unknown), then `screen:<output>`, `window:<handle>` or `region:<output>@<x>,<y>,<w>,<h>` (it splits at `@` and then at three `,`, each part read as a whole number). Its own picker gets a region from `slurp -f "%o %X %Y %W %H"` (output, output-local logical x, y, w, h), and the shell writes the same. Nothing printed, with a failing exit, is a refusal.
- `workspace-id:` exists in the stock picker's strings too; the shell does not offer workspaces.

## hyprland-plugin/ (one .so, `criticality-scram`)

- Features share the one plugin, each under `plugin:crit_<name>:*` (`crit_scram`, `crit_focus`, `crit_palm`, `crit_shape`). `main.cpp` registers every option and calls each feature's `init()`; option handles live in `globals.hpp`; `README.md` documents every option. Lua entry points: `hl.plugin.scram.close`, `hl.plugin.shape.set`. It tells the shell of a close with a socket2 event `scram`, handled in `Hypr.qml`.
- The `Makefile` lists `SOURCES` and `HEADERS` by hand: add a new file there. `nix/hyprland-plugin.nix` takes every `.cpp`/`.hpp` outside `tests/` and runs that Makefile. The plugin loads only into the exact Hyprland it was built against (hash check in `PLUGIN_INIT`).
- Shell settings reach it from `Hypr.qml` (`scramLua`, `focusLua`, `palmLua`, `shapeLua`), not from the Lua config.
- Testing is its own world, described step by step in `hyprland-plugin/tests/README.md`: logic that needs no Hyprland goes in `shape/*.hpp` style headers with `tests/*_test.cpp`; then `tests/tools/` (unit.sh, static.sh, glsl.sh, symcheck.sh, fuzz.sh, mutate.sh), which need `--flake <flake> --host <host>` or `PLUGIN_FLAKE`/`PLUGIN_HOST`; last `tests/vm/run.sh` (QEMU, about 25 minutes). Never load it into the live session. The rig has no Hyprland and cannot test it.

## nix/, flake.nix, packaging/

- `nix/package.nix` is written for nixpkgs (fetches a release tag, `hash = lib.fakeHash`) and is never built as it stands. Everything builds `nix/local.nix`, which overrides `src` with a fileset of this checkout: `flake.nix` `packages.default`, the rig, and the parent repo's overlay.
- Packaging is an allow-list: a new top-level directory or tool script the shell needs at runtime must be added to the fileset in `nix/local.nix` and to the `install(...)` lines in the root `CMakeLists.txt`; a new top-level directory also to `TREE` in `tools/rig/rig.py` (and `RULES` in changed.py, `SECTIONS` in check-map.py). Today only `tools/gen-schemes.py` and `docs/crit-shell.txt` are taken from `tools/` and `docs/` (the second by `postInstall` and the PKGBUILDs, not CMake).
- A green rig says nothing about packaging: it runs a copy of the working tree, `tools/` included, with the real PATH behind its stand-ins, so a file left out of the fileset or `install()`, or a program left out of `makeBinPath`, still passes every check. Check packaging with the Nix build.
- Build check, as `tools/rig/rig.py` does it: `nix build --impure --no-link --expr '(builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem}.callPackage ./nix/local.nix {}'`. The rig rebuilds the package by itself when `plugin/`, `helper/`, `nix/` or `CMakeLists.txt` change; QML edits need no build. `tools/rig/changed.py` runs the whole suite for those paths, and only name-matched checks for `hyprland-plugin/`, `hypr/criticality.lua`, `packaging/`, `docs/`.
- `nix/hm-module.nix` (`programs.criticality-shell`): `settings` to `shell.json`, `hyprland.enable` links `criticality.lua`, `hyprland.plugin.enable` builds the plugin against `pkgs.hyprland` and writes `criticality-plugin.lua`, `systemd.enable` (default true) starts it as a user service. With the service on, `setup()` needs `autostart = false` or the shell starts twice.
- `nix/nixos-module.nix`: `gpuSampler`, `chargeLimit` (udev rule giving a group the battery's sysfs files), `ddc`. `nix/rig.nix`: the rig's tools; `devShells.rig`.
- The version lives in three places: `project(... VERSION ...)` in `CMakeLists.txt` (compiled in as `CRITICALITY_VERSION`, read by the git PKGBUILD), `nix/package.nix`, and `packaging/arch/release/PKGBUILD`. `packaging/arch/README.md` has the release steps; regenerate `.SRCINFO` after any PKGBUILD edit.
