<!-- docs/dev/native.md -->
# Everything that is not QML

The design rules, the C++ plugin, the compiled QML, the crit-shell command, Hyprland, the Hyprland plugin, Nix and packaging. Notes for whoever works on the code, people and
Claude sessions alike: what is stable and not obvious from one file. No
line numbers, on purpose. If the code and a line here disagree, the code is
right: fix the line in the same change.

## Design rules

- QML draws, C++ computes: parsing, sorting, diffing, file and process I/O, and anything over a few hundred items go in `plugin/src`, exposed as properties, signals and models. JS in QML is glue only.
- Nothing ticks unseen: a Timer, FrameAnimation or polling Process runs only while something visible consumes it. Plugin pollers follow this with a gate property (`ProcessMonitor.running`, `AudioMeter.active`).
- Anything that changes faster than about 1 Hz goes in a small overlay surface (`components/Lift.qml`, `components/AmbientWindow.qml`), not the frame window.
- Lists over about 50 rows: `ListView` over a model; streamed or large: a C++ `QAbstractListModel` updated row by row (`plugin/src/dirmodel.h`; `plugin/src/launchermodel.h` diffs the new rows against the old by a key, moving, putting in and taking out). Trap: a binding over `DesktopEntries.applications.values` runs once for every entry a scan brings in (1,500 entries froze the shell for 40 s when two such bindings sorted all of them each time): read `Apps.entries`, which `AppCatalogue` puts in order once a scan.
- Nothing heavy on the GUI thread (writes or JSON over a few KB, process-output parsing).
- State goes through `services/StateFile.qml`, one writer per file. Layer surfaces stay in the core process.
- Keep files under about 800 lines; inline components move to their own file. A change that could cost CPU comes with a measurement.

## plugin/ (C++ QML module `Criticality`)

- To add a type: `plugin/src/<name>.h` and `.cpp`; `Q_OBJECT` plus `QML_ELEMENT` (add `QML_SINGLETON` for a singleton, as `Logger`, `KeyInfo`, `CodeFiles`); list both files under `SOURCES` in `plugin/CMakeLists.txt` and add a line to the type list in that file's top comment. There is no registration code anywhere: `qt_add_qml_module` makes `qmldir` and `criticality.qmltypes`. QML uses it with `import Criticality`.
- Header conventions: line 1 is the path comment, line 2 the SPDX line, and the comment over the class documents its properties (its first sentence becomes the `docs/map.md` line; a `.cpp` beside a header gets none).
- Painted items derive `LazyPaintedItem` (`plugin/src/lazypainted.h`) and call `refresh()`, never `update()`, so a hidden item does not repaint. `Retouch` is the one exception.
- Off the GUI thread today means `QThreadPool` for short jobs (`fileutil.cpp`'s `pool()`, used by DirModel, FileOps and NetSockets; the global pool in `snapshot.cpp`), a `std::thread` for a long-lived worker (FileOps' jobs, Logger's watchdog) and PipeWire's thread loop for audio. QtConcurrent is not linked: using it means adding the Qt component to both CMake files.
- A new library: `pkg_check_modules`/`find_package` in `plugin/CMakeLists.txt`, `buildInputs` in `nix/package.nix`, `depends` in both PKGBUILDs.
- What QML leans on: `Logger` (singleton: `Logger.warn/info/debug(category, message)`), `SevenSegment`, `StripChart`, `ArcGauge`. Most data types have exactly one QML owner, so go through the service, not the type: `PlantMonitor` in `services/Plant.qml`, `ProcessMonitor` in `services/Channels.qml`, `NetSockets` in `services/NetMon.qml`, `PowerMeter` in `services/Generator.qml`, `SoundBoard` in `services/Sounds.qml`, `LanguagePool` in `services/Procedures.qml`.
- `docs/manual.md` ("The plugin") has a hand-kept table of types; nothing checks it and it lags (no DirModel, FileOps, AudioMeter, Retouch).
- Dev loop without Nix packaging: `nix develop`, `cmake -B build -G Ninja && cmake --build build`; to run the built plugin, prefix both paths (`QML2_IMPORT_PATH=$PWD/build/qml:$QML2_IMPORT_PATH QML_IMPORT_PATH=$PWD/build/qml quickshell -p .`), or an installed copy of the plugin wins (Qt 6 reads QML2 first; `nix/package.nix` prefixes both for the same reason). That command starts a second shell on the real session: it is for a person, not for a Claude session, which tests through the rig (it rebuilds the package itself). Only `plugin/` changes need a rebuild. `build/` is gitignored.

## Compiled QML

- The build compiles every QML and JS file of the shell to bytecode (`plugin/compile-qml.cmake`, run by the root `CMakeLists.txt` with `qmlcachegen --only-bytecode`), and the plugin hands it to Qt as the files are asked for (`plugin/src/compiledqml.h`). Nothing to do for a new file: the build globs. `shell.qml`, read before the plugin is loaded, stays source.
- Why not Qt's own two ways: Quickshell loads a config from `qs:` URLs, and Qt reads a `.qmlc` beside a file, or its disk cache, for `file:` and `qrc:` URLs alone (`QQmlFile::isLocalFile`), so with Quickshell neither is ever read or written. nixpkgs' patch (`dont-cache-nix-store-paths.patch`) is not what stops it: it only refuses to save the cache of a store file, since those would pile up with every update. (It is not about time stamps either: in Qt 6.12 the cache goes by the source's MD5.) What does work for any URL is the lookup hook qmlcachegen's own C++ registers, `QQmlPrivate::QmlUnitCacheHookRegistration`.
- Why old code cannot run: a unit's file name is the SHA-256 of the source it was made from, in a directory named after the version of Qt (`Criticality/compiled/6.x.y/`), and the plugin hashes the source on disk at each lookup. An edited file, another shell's file, a unit of another Qt: no such name, so the source is loaded as before. No time stamp, path or package version is trusted.
- So the rig needs no build for a QML edit: it runs the working tree with the package's plugin, the files unchanged since that build compiled and the edited ones from source.
- To see what was used: `QT_LOGGING_RULES=criticality.compiled.debug=true` prints `compiled` or `source` for each file. `QML_DISABLE_DISK_CACHE=1`, Qt's own switch, turns the lookup off (Qt's own modules' compiled code with it). A file with Quickshell's `//@ if` lines is never compiled: Quickshell rewrites it as it loads.
- Measured in the rig on the charger (8 cores, 1800x1125, software rendering; medians of 8 warm and 5 cold starts, before and after taking turns; cold is with the page cache of the package's closure dropped, but for the libraries the live shell holds):

  | | before | after |
  |---|---|---|
  | Warm: configuration loaded | 1.53 s | 0.69 s |
  | Warm: first window (the frame takes its edges) | 1.97 s | 1.13 s |
  | Warm: first IPC answer | 2.06 s | 1.23 s |
  | Cold: configuration loaded | 1.61 s | 0.82 s |
  | Cold: first window | 2.07 s | 1.26 s |
  | Cold: first IPC answer | 2.16 s | 1.34 s |
  | CPU time until loaded (warm) | 1.52 s | 0.67 s |
  | The package | 28.4 MB | 39.0 MB |

  The build does about 8 s more of CPU work (5 s on the clock on a busy machine). The memory of the running shell hardly changes.
- Native code (qmlcachegen without `--only-bytecode`) was not tried: it needs the type information of the `qs.*` modules, which Quickshell makes up only as it runs.

## helper/

- `helper/crit-gpu-sampler.c` is built by the root `CMakeLists.txt` (not `plugin/`), installed to libexec. `nix/nixos-module.nix` wraps it with `cap_perfmon`; `plugin/src/telemetry.cpp` looks for `/run/wrappers/bin/crit-gpu-sampler` first, then PATH.

## The crit-shell command and IPC

- `crit-shell` is not a file in the repo. It is written in `postInstall` of `nix/package.nix`: `bin/crit-shell` is a small script (`help`, `--help`, `-h` print `docs/crit-shell.txt`) that execs `libexec/crit-shell`, a makeWrapper round `quickshell -p $out/share/criticality-shell` with the QML import paths, the runtime PATH and the `CRITICALITY_*` defaults (fonts, `CRITICALITY_PYTHON`). The same script is repeated by hand in `packaging/arch/PKGBUILD` and `packaging/arch/release/PKGBUILD`: change all three. Its `read FILE` makes a relative path the caller's and calls `reader file`; `packaging/criticality-reader.desktop` (installed by the root `CMakeLists.txt`, its `Exec=crit-shell` made the store path in `postInstall`) runs it, so the reader can be the default app for text/markdown (`check_reader.check_reader_opens_from_its_desktop_entry`).
- `crit-shell ipc call <target> <fn> args` is Quickshell's own `ipc call` on that config path; it lands on the function `<fn>` of the `IpcHandler { target: "<target>" }` in QML (targets to files: end of `docs/map.md`). The comment right over the function is its line in `docs/crit-shell.txt`, made by `tools/check-ipc.py` (rules in its docstring; a function named show, wait, listen, prop or call needs `ipc call --`).
- Trap: Quickshell finds the running instance by config path, not by `ShellId`, so a `crit-shell` from a new build cannot reach a shell started from an older one. That is why keys use global shortcuts and why kill/restart go by pid list and `pgrep` (`hypr/criticality.lua` `M.pids`, `hypr/restart.sh`).
- A program the shell runs at runtime must be in the wrapper's `makeBinPath` list in `nix/package.nix` (and the PKGBUILDs' depends or optdepends). Python helpers are run as `$CRITICALITY_PYTHON <script>`, not executed directly.

## hypr/ and how the shell talks to Hyprland

- Keys reach the shell as global shortcuts: `GlobalShortcut { appid: "criticality"; name }` in QML (most in `services/ShellState.qml`; also `Mimic`, `Recorder`, `Procedures`, `modules/lock/Lock.qml`, `modules/shutter/Shutter.qml`), bound in Lua with `hl.dsp.global("criticality:<name>")`. To add one: the `GlobalShortcut`, plus an entry in `M.keys` of `hypr/criticality.lua` (`false` for no default key). A static check in `tools/rig/checks/check_apps.py` fails if the two sets differ (`kill`, `restart`, `restoreLock` are Lua only; `switcherCommit` is QML only).
- `criticality.lua` `setup()` also loads the Hyprland plugin, sets layer rules by namespace (`criticality-<name>`: fade or no_anim; `check_dashboard.py` reads these lists), floats every `org.quickshell` window until the shell says otherwise (the rule is kept in `_G.criticalityFloats`; `Hypr.qml`'s `layoutLua` turns it off and tiles them while `windows.tile` is on), and autostarts `crit-shell -d`. A new layer namespace gets Hyprland's default layer animation unless it is added to one of the two layer rules; nothing checks this (`criticality-lens`, `-mimic`, `-scram-confirm` and `-vigilance` are in neither today; `check_dashboard.py` only holds the core's window to the no_anim rule).
- Shell to Hyprland goes three ways, most of it through `services/Hypr.qml` (other services also call `hyprctl` themselves): Quickshell's `Hyprland` module (state, `Hyprland.dispatch`, raw events); `hyprctl eval '<lua>'` through `execDetached` for runtime rules, colours and plugin options; and files in `$XDG_RUNTIME_DIR`.
- Two dispatch syntaxes: every dispatch is written twice, Lua (`hl.dsp.*`) when `Hyprland.usingLua`, classic otherwise. Follow `Hypr.sendShortcut` or `Hypr.toggleSpecial`.
- Anything set over `hyprctl eval` is lost on a config reload (fresh Lua state), so whoever sends one must send it again on the `configreloaded` raw event. `Hypr.qml`'s own (blur, borders, scram, focus, palm, shape, pointer) each have an `apply*()` called from `applyHeld()`: add a new one there. Trap: `Hyprland.usingLua` is still false in `Component.onCompleted` (Quickshell learns it from Hyprland's answer, and the change is not signalled), so an `apply*()` sends nothing as the shell starts; `applyHeld()` is called again once `Reserved.decided` (its own question to Hyprland is answered, and Quickshell's before it), and after every reload. Test `takesLua()`, not `Hyprland.usingLua`, in a new one. `applyLayout()` alone does not wait (its rule should be there before the shell's first windows). `Reserved` (the edges), `Sounds` (the bell) and `Displays` send and re-apply their own in their own files. Plugin evals are guarded with `if hl.plugin and hl.plugin.scram` and sent one eval per feature.
- Runtime files: `criticality-edges` (written by `services/Reserved.qml`, read back by `criticality.lua` on reload), `criticality-special-ring` (written by the user's compositor config, read by `Hypr.qml`), `criticality-window-<key>` (`services/WindowKeep.qml`). The plugin's path comes from `$XDG_CONFIG_HOME/hypr/criticality-plugin.lua`, written by the Home Manager module.
- `tools/fake-hyprland.py` serves both Hyprland sockets and is also installed as `hyprctl` on the rig. It applies only the dispatches named in its docstring and refuses `hyprctl eval` except the window come-back rule (and that only with `FAKE_HYPRLAND_LUA=1`); every eval it was sent is kept all the same (`rig.ctl("evals")`), so a check can hold that one was sent. So blur, borders and everything plugin-driven are not exercised by the rig. Every dispatch the shell sends is in `rig.dispatches()` whether the fake knows it or not; a new dispatch needs teaching to the fake only for its effect (the window moved, the event announced) to show.

## hyprland-plugin/ (one .so, `criticality-scram`)

- Features share the one plugin, each under `plugin:crit_<name>:*` (`crit_scram`, `crit_focus`, `crit_palm`, `crit_shape`). `main.cpp` registers every option and calls each feature's `init()`; option handles live in `globals.hpp`; `README.md` documents every option. Lua entry points: `hl.plugin.scram.close`, `hl.plugin.shape.set`. It tells the shell of a close with a socket2 event `scram`, handled in `Hypr.qml`.
- The `Makefile` lists `SOURCES` and `HEADERS` by hand: add a new file there. `nix/hyprland-plugin.nix` takes every `.cpp`/`.hpp` outside `tests/` and runs that Makefile. The plugin loads only into the exact Hyprland it was built against (hash check in `PLUGIN_INIT`).
- Shell settings reach it from `Hypr.qml` (`scramLua`, `focusLua`, `palmLua`, `shapeLua`), not from the Lua config. Per-window shapes from the shell: `components/WindowShape.qml` (an AppWindow names its cut-corner plate with `shapePlate`) sends `Hypr.setPlateShape` (the shape, and the tag `criticality-plate`, which a static rule in `hypr/criticality.lua` `setup()` turns into no border colour, shadow or rounding), only once `Hypr.shapeLoaded` (asked with every `applyShape`) and again on each `shapeRound`, since a plugin loaded anew (as a reload may do) knows no shape. The rig's fake Hyprland refuses the probe unless told `ctl shapes on [SECONDS]` (then it answers `ok`, that late); most checks in `check_window_shapes.py` set `Hypr.shapeLoaded` themselves, and one asks the fake.
- Testing is its own world, described step by step in `hyprland-plugin/tests/README.md`: logic that needs no Hyprland goes in `shape/*.hpp` style headers with `tests/*_test.cpp`; then `tests/tools/` (unit.sh, static.sh, glsl.sh, symcheck.sh, fuzz.sh, mutate.sh), which need `--flake <flake> --host <host>` or `PLUGIN_FLAKE`/`PLUGIN_HOST`; last `tests/vm/run.sh` (QEMU, about 25 minutes). Never load it into the live session. The rig has no Hyprland and cannot test it.

## nix/, flake.nix, packaging/

- `nix/package.nix` is written for nixpkgs (fetches a release tag, `hash = lib.fakeHash`) and is never built as it stands. Everything builds `nix/local.nix`, which overrides `src` with a fileset of this checkout: `flake.nix` `packages.default`, the rig, and the parent repo's overlay.
- Packaging is an allow-list: a new top-level directory or tool script the shell needs at runtime must be added to the fileset in `nix/local.nix` and to the `install(...)` lines in the root `CMakeLists.txt`; a new top-level directory also to `TREE` in `tools/rig/rig.py` (and `RULES` in changed.py, `SECTIONS` in check-map.py). Today only `tools/gen-schemes.py` and `docs/crit-shell.txt` are taken from `tools/` and `docs/` (the second by `postInstall` and the PKGBUILDs, not CMake), and only `packaging/criticality-reader.desktop` from `packaging/` (also in `PACKAGE_INPUTS` of `tools/rig/rig.py`).
- A green rig says nothing about packaging: it runs a copy of the working tree, `tools/` included, with the real PATH behind its stand-ins, so a file left out of the fileset or `install()`, or a program left out of `makeBinPath`, still passes every check. Check packaging with the Nix build.
- Build check, as `tools/rig/rig.py` does it: `nix build --impure --no-link --expr '(builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem}.callPackage ./nix/local.nix {}'`. The rig rebuilds the package by itself when `plugin/`, `helper/`, `nix/` or `CMakeLists.txt` change; QML edits need no build. `tools/rig/changed.py` runs the whole suite for those paths, and only name-matched checks for `hyprland-plugin/`, `hypr/criticality.lua`, `packaging/`, `docs/`.
- `nix/hm-module.nix` (`programs.criticality-shell`): `settings` to `shell.json`, `hyprland.enable` links `criticality.lua`, `hyprland.plugin.enable` builds the plugin against `pkgs.hyprland` and writes `criticality-plugin.lua`, `systemd.enable` (default true) starts it as a user service. With the service on, `setup()` needs `autostart = false` or the shell starts twice.
- `nix/nixos-module.nix`: `gpuSampler`, `chargeLimit` (udev rule giving a group the battery's sysfs files), `ddc`. `nix/rig.nix`: the rig's tools; `devShells.rig`.
- The version lives in three places: `project(... VERSION ...)` in `CMakeLists.txt` (compiled in as `CRITICALITY_VERSION`, read by the git PKGBUILD), `nix/package.nix`, and `packaging/arch/release/PKGBUILD`. `packaging/arch/README.md` has the release steps; regenerate `.SRCINFO` after any PKGBUILD edit.
