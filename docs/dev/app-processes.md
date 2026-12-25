<!-- docs/dev/app-processes.md -->
# App processes: what the grapher experiment found

Phase 3 stage 1 of the design plan (an app as a Quickshell instance of
its own): `apps/grapher.qml` run beside the core in the rig, by
`tools/rig/checks/check_app_process.py`. Nothing here is shipped: the
package does not install `apps/`, and the shell's own grapher is the
same as before. Measured on the rig (headless sway, software rendering,
fake Hyprland) on 2026-12-25; numbers on a real Hyprland with a GPU will
differ. Stage 2 starts from here.

## How it is started

- The app root is a `ShellRoot` with its own `//@ pragma ShellId
  criticality-grapher` and the core's other pragmas, the rig's probe on
  the core's terms, the fonts the grapher draws in, and `Grapher {}`. Its
  window shut ends the process (`onClosed: Qt.quit()`).
- Started as the core is: the package's wrapper with `-p` pointed at
  `apps/grapher.qml`. The wrapper hard-codes `-p <share>` before `"$@"`,
  so `crit-shell -p apps/grapher.qml` is not possible as it stands: the
  rig writes a second wrapper. Stage 2 needs a way in the wrapper (a
  subcommand or a variable) to name an app root, in `nix/package.nix` and
  both PKGBUILDs.

## What was measured

- **qs.* and the plugin.** Quickshell takes the root file's own directory
  as the root of `qs`: from `apps/grapher.qml`, `qs.modules.grapher` is
  looked for in `apps/modules/` and the load fails ("module ... is not
  installed"). With links `apps/{config,services,components,modules,
  assets,tools}` to `../` every qs module, singleton and
  `Quickshell.shellDir` path resolves, and so does `import Criticality`
  (the wrapper's import path). There is no pragma for the qs root.
  Stage 2 chooses: links shipped in `share/criticality-shell/apps/`, or
  app roots at the top beside `shell.qml` (no links; the QML scanner
  scans the same tree once).
- **Start time.** The grapher in the core: window up 0.14 s after the
  IPC call. As its own process, from the spawn: window 0.39 to 0.40 s,
  IPC answered by 0.36 to 0.38 s (one call takes 0.03 to 0.04 s), so
  IPC is up a little before the window, not after it. A bare Quickshell root with one
  window takes 0.21 s; one with `Config`, `Colours` and a `Txt`, 0.31 s.
- **Memory.** Opening the grapher grows the core by about 105 MB RSS,
  90 MB PSS (given back on close). The app process: 333 MB RSS, 170 to
  195 MB PSS; the core's PSS drops by 30 to 50 MB while it runs (shared
  pages counted half), so both together are 130 to 165 MB PSS over the
  idle core, against 90 MB in the core. A bare root is 257 MB RSS,
  122 MB PSS; with Config and Colours 274 and 141: most of an app's cost
  is Quickshell and Qt themselves, about 45 MB PSS the service graph and
  the grapher.
- **IPC by path.** `quickshell -p <root> ipc ...` reaches the app and not
  the core, and the core's path reaches only the core (each its own
  `Quickshell.processId`): the Path ID differs, the ShellId too. The
  rig's `Rig(attach=DIR)` with `wrapper` and `shell_log` set to the app's
  drives it with the usual `ipc`, `probe` and `wait_probe`.
- **shell.json.** Followed live: a write reaches the app's `Config` in
  about 0.2 s, as it reaches the core. Trap: every process that loads
  `Config` writes `$XDG_RUNTIME_DIR/criticality/shell.in-force.json` on
  each read. The two write the same text today; give an app its own path
  or make it read only.

## What it pulls in, and what breaks

- `AppWindow` reaches `ShellApps` and `Windows`; `ShellApps` reaches most
  services through its entries' holders. The app makes 43 IPC targets
  (the core 71): every one of `ShellState`'s (launcher, bar, dashboard,
  settings, ...), every ShellApps toggle, and those of Files, Procedures,
  GitConsole, ShiftLog, Storage, NetMon, Processes, Reader, PdfReader,
  Units, Wallpapers, Mimic, Osk, Perimeter, Scroll. And 34
  `GlobalShortcut`s (the core 44). Its own `grapher open/close` only sets
  the app's copy of `ShellState.grapherOpen`: the window stays.
  `check_app_holds_no_core_targets` is XFAIL until the role guard.
- Not reached: `Notifs` and the tray (with the core stopped the app took
  no D-Bus name; the core started after it took them all), `Polkit` (no
  `polkit` target: no agent), `Logging` (the app writes nothing to
  shell.log), `Toasts`, `Sounds`, `Idle`, `Lock`, `Session`, `Alarms`.
  The design's fear of a second notification server and polkit agent
  does not hold for the grapher; the global shortcuts do.
- It starts no child process (the core starts `nmcli monitor` and
  `udevadm monitor`), and no error line: one binding-loop warning from
  `MathField` (not compared with the core's log) and the rig's usual missing-protocol warnings.
- State files: none written by either in these checks. The grapher's own
  `grapher.json` would have two writers if the core could also open its
  grapher: once moved, the core must not.

## What the rig cannot say (Hyprland)

- Global shortcuts: sway has no `hyprland_global_shortcuts_v1`. Hyprland
  0.57.2 checks each `appid:name` (`CGlobalShortcutsProtocol::isTaken`,
  "Name already taken" in the binary): an app making the core's
  shortcuts would be refused, likely with a protocol error that ends its
  Wayland connection. The role guard must make none outside the core.
- Window rules: the app's window has class `org.quickshell`, as the
  core's do, so `hypr/criticality.lua`'s float rule, the plate tag rule
  and `Hypr.qml`'s tiling rule match it as they are. Not tested.
- `Hypr.shellToplevel` in the core accepts only its own pid, so the core
  does not see the app's window as its own (switcher, `isOpen`, the
  come-back rule). Inside the app it is the app's own pid, so its
  `WindowKeep` should find its own window. The fake Hyprland does not
  see sway's windows, so neither is tested.
- Kill and restart binds (`hypr/criticality.lua` `M.pids`,
  `hypr/restart.sh`) and the rebuild restart go by the core's pattern and
  ShellId: an app is outside them.
