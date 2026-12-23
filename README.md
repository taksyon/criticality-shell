<!-- README.md -->
# Criticality Shell

**A Hyprland desktop shell styled as a nuclear reactor control room.**

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)
[![Built with Quickshell](https://img.shields.io/badge/built%20with-Quickshell-teal)](https://quickshell.org)
[![Qt 6](https://img.shields.io/badge/Qt-6.5%2B-41cd52)](https://www.qt.io)
[![Hyprland](https://img.shields.io/badge/for-Hyprland-58e1ff)](https://hyprland.org)

![The control room: a vertical bar on a live reactor-core wallpaper](docs/screenshots/desktop-live-core.png)

## What it is

Criticality is a complete desktop shell for [Hyprland](https://hyprland.org),
written in QML on [Quickshell](https://quickshell.org) with a C++/Qt plugin
for the parts QML is slow at. The bar, panels, launcher, notifications, lock
screen, polkit agent, on-screen keyboard and some thirty apps are all built
in: you don't stitch it together from waybar, rofi, mako, swaylock and
friends.

Everything wears the same costume. CPU load is thermal power, the battery is
a fuel rod, workspaces are fuel assemblies, alarms go up on an ISA 18.1
annunciator board, and shutting down means lifting the glass guard off a
SCRAM button. The metaphor is laid on lightly: every gauge reads something
real, and the [manual](docs/manual.md#the-reactor-metaphor) says what.

It's the desktop half of the
[Criticality boot theme](https://github.com/taksyon/criticality-boot-theme)
(GRUB, Plymouth, SDDM). The layout follows
[Caelestia's shell](https://github.com/caelestia-dots/shell): a vertical bar,
a thin frame round the screen, and panels that slide out of the frame.

## Gallery

<table>
<tr>
<td width="50%"><img src="docs/screenshots/narrow-bar-core-monitor.png" alt="The narrow bar with the Core Monitor open"><br><sub>The narrow bar, with the Core Monitor open</sub></td>
<td width="50%"><img src="docs/screenshots/core-monitor.png" alt="Core Monitor popout: k-eff, gauges, neutron flux, radiation monitor"><br><sub>Core Monitor: system load shown as reactor instruments</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/shift-clock-calendar.png" alt="Seven-segment shift clock with month calendar, world clocks and wake alarms"><br><sub>Shift clock and calendar</sub></td>
<td><img src="docs/screenshots/annunciator-alarms.png" alt="Annunciator alarm board with COOLANT FLOW LO tripped first-out"><br><sub>Annunciator board (ISA 18.1) with an alarm tripped</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/plant-power-control.png" alt="Session panel with days-without-shutdown sign and SCRAM, restart, standby, lock and logout"><br><sub>Plant power control</sub></td>
<td><img src="docs/screenshots/control-panel.png" alt="Control panel with toggle levers, recording, keep-awake and sliders"><br><sub>Control panel</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/dashboard-overview.png" alt="Auxiliary console overview: shift clock, month, core, audio feed"><br><sub>Auxiliary console: overview</sub></td>
<td><img src="docs/screenshots/dashboard-performance.png" alt="Performance board: gauges, per-core fuel channels, network, storage, GPU"><br><sub>Performance instrumentation</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/training-simulator.png" alt="Reactor training simulator with a ROD STUCK fault lit"><br><sub>Reactor training simulator, mid-fault</sub></td>
<td><img src="docs/screenshots/apparatus-rack.png" alt="Apparatus rack app drawer with a search line and app keys"><br><sub>Apparatus rack (Super+A)</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/graphing-calculator.png" alt="Grapher with three typeset equations plotted"><br><sub>Graphing calculator</sub></td>
<td><img src="docs/screenshots/shift-calendar.png" alt="Shift calendar month view with demo events"><br><sub>Shift calendar</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/shift-log-work-orders.png" alt="Shift log with entries and two danger-tag work orders"><br><sub>Shift log and work orders</sub></td>
<td><img src="docs/screenshots/tool-rack.png" alt="Tool rack: screenshot, OCR, colour pick, emoji, clipboard, QR, ruler, magnifier"><br><sub>Tool rack</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/launcher-colour-schemes.png" alt="Launcher command deck listing colour schemes"><br><sub>Launcher command deck: colour schemes</sub></td>
<td><img src="docs/screenshots/fuel-handling-file-manager.png" alt="Dual-pane file manager on a demo folder"><br><sub>Fuel handling (file manager)</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/settings-window.png" alt="Settings window, Appearance page"><br><sub>Settings window</sub></td>
<td><img src="docs/screenshots/lock-screen.png" alt="Seal-containment lock screen with blast-door stripe and operator console"><br><sub>Lock screen</sub></td>
</tr>
</table>

The screenshots were taken in a sandbox with demo data. The weather tile on
the overview reads LOCATION NOT FOUND there for that reason.

## Features

Each area links to its section of the [manual](docs/manual.md).

### The bar

- **Control-room bar** on any edge of the screen (`bar.side`, or drag
  the bar there): up the
  left or right, or along the top or bottom, with its entries set by
  `bar.entries` (it has a pocket cut in it in two angled steps, with a
  lip line along it: up a side a shallow vented channel, along the top
  or bottom reaching the frame, for the dashboard or the launcher to
  come out of). From about
  90 px wide
  (`bar.width`) it goes two columns: lamps sit two abreast, the clock and
  battery lie on their side, and panels open on a click instead of hover
  (`bar.clickToOpen` makes any bar work that way). Moved to another
  edge, it takes the size it last had there (`bar.sideSizes`).
  ([manual](docs/manual.md#whats-on-the-bar))
- **A frame that stays dark** if you want it to (`border.tools`): the
  tools in the frame as lit slots, as slots unlit until the pointer is
  against their edge, or behind one service bay whose rail of labelled
  keys comes out of the middle of the edge. Either way a tool lights up in
  the frame by itself only when it wants looking at.
  ([manual](docs/manual.md#frame-tools))
- **Plates stack in the order you bring them out**: the last one actuated
  (pointer, click, shortcut, IPC, hot corner) comes out on top, and one
  already out comes back up when you reach for it again.
  ([manual](docs/manual.md#which-plate-is-on-top))
- **Live reactor core logo.** Its rings spin faster as CPU load rises; past
  the temperature limit it SCRAMs, dimming and showing a red trefoil.
- **Workspaces as fuel assemblies.** Hex cells: red and glowing when active,
  teal with a pip per window when occupied, flashing amber when urgent. A
  red rail runs to the active cell with a glitchy bad-signal motion. Special
  workspaces get cells of their own.
- **Active window legend.** The focused app's name runs up the bar (on a
  wide bar, stood up in its pocket; along the top or bottom, hanging in
  the pocket like a tab); its
  ACTIVE LOAD panel floats, pins, fullscreens, moves or closes the window
  (hold CLOSE to kill it).
- **Seven-segment shift clock** with seconds in the hazard colour; its panel
  holds the month, world clocks and wake alarms.
- **Annunciator status lamps**, dark when all is normal: master alarm,
  Caps/Num Lock, Hyprland submap, audio and mic mute, network, VPN,
  Bluetooth, NixOS updates, drives, notifications and lamps lit by scripts.
- **Battery fuel rod**, a column of cells coloured by charge, and an
  optional generator wattmeter showing the machine's draw in MWe.
- **System tray** with menus drawn in the panel style; items can be hidden.
- **Guarded SCRAM button.** A click lifts the hinged guard and opens the
  power panel. Holding the red button fills a ring and asks if you're sure;
  YES plays a short alarm, shuts the hazard doors and powers off.

### Bar panels

Panels slide out of the bar as machined plates braced into the frame, with
a flicker of bad signal before they lock on. A lock key in the header keeps
one out.

- **Core Monitor**: k<sub>eff</sub>, thermal power, core outlet temperature,
  primary pressure, a neutron-flux strip chart and a mock radiation monitor.
- **Annunciator alarm board (ISA 18.1)**: first-out fast flash, slow flash
  for later alarms, steady once acknowledged, outline once cleared, dark on
  RESET. Click a window for its report. Failed units, full disks, critical
  journal lines and a stale flake pin all raise alarms.
  ([manual](docs/manual.md#annunciator))
- **Plant power control**: shutdown, restart, standby, hibernate, lock and
  logout, each hold-to-confirm, under a "days since last unplanned
  shutdown" sign worked out from the shell's log.
  ([manual](docs/manual.md#safety-record))
- **Audio**: output and input as rod tracks with live peak meters, a
  per-app mixer, and output and input devices.
- **Network (grid tie) and VPN**: wired link, Wi-Fi by signal with an
  inline password field; a VPN padlocks the network lamp, which flashes
  red when the VPN drops.
  ([manual](docs/manual.md#network-settings))
- **Bluetooth**: power, scan and the device list, click to connect.
  ([manual](docs/manual.md#bluetooth))
- **Power supply**: charge on a seven-segment readout, time left, health,
  USB-C PD wattage, gross output in MWe, power profiles and the charge
  limit. Low-battery warnings count down to hibernate at the critical level.
  ([manual](docs/manual.md#power-supply))
- **Fuel channels**: the heaviest processes; hold a row to SIGTERM it, hold
  again to SIGKILL. ([manual](docs/manual.md#fuel-channels))
- **NixOS update status**: whether the system is behind its flake, and how
  old each input is. ([manual](docs/manual.md#update-status))
- **Cask handling**: removable drives with mount, unmount, open, unlock for
  encrypted volumes and EJECT. ([manual](docs/manual.md#removable-drives))
- **Notifications glance**, **keyboard layout** and **script lamps**.

### Panels from the frame

- **Auxiliary console (dashboard)**, lowered from the top with six pages:
  ([manual](docs/manual.md#dashboard))
  - overview: shift clock, month, core, now playing, weather;
  - tape deck media page: cover art, reels that wind as the track plays,
    real VU meters and spectrum from the audio output, a SOURCE selector and
    the source's playlists;
  - performance board: dials, per-core rods, flux and network recorders,
    storage, battery and GPU bays (a suspended GPU is left asleep);
  - weather monitoring from Open-Meteo, with a wind vane, barometer and a
    24-hour recorder;
  - operator personnel record: badge, clearance, a hardware register, mock
    dosimetry and a keycard per Unix group;
  - reactor training simulator (below).
- **Terminal tray**: a real terminal (pty and libvterm, painted by the
  plugin) that ejects from under the dashboard and keeps its session.
  ([manual](docs/manual.md#terminal-tray))
- **Control panel**: levers for Wi-Fi, Bluetooth, mic and airplane mode, a
  record key, keep-awake, night light, and volume and brightness rods, out
  of an unmarked hot corner away from the bar.
  ([manual](docs/manual.md#control-panel))
- **Apparatus rack** (Super+A): a key for every app in the shell, with
  ranked search and arrow-key navigation, as a list or a grid of keys, with a lock key to keep it out, in
  the order you choose (the rack's, by name, most or last used), out of the
  other hot corner; also the launcher's APPARATUS tab.
  ([manual](docs/manual.md#apparatus-rack))
- **Windows of the apps** behave alike: there is one of each and it
  follows you (asked for while it is open on another workspace, it comes
  to yours, and its key puts it away only once it is there); it opens at
  the size you last gave it; and Escape never closes or hides it, being
  left for what is inside the window.
  ([manual](docs/manual.md#windows-of-the-apps))
- **Launch control (launcher)**: apps ranked by use, sums, unit and currency
  conversion (ECB rates), windows, files and web searches, optional vim
  keys. The `:` command deck browses wallpapers and colour schemes, searches
  nixpkgs, reads the password manager, writes the shift log and opens every
  window. ([manual](docs/manual.md#launcher))
- **Calculator** worked by `bc -l` with an f(x) bank, and a **chronometer**
  (timer with microwave-style entry, stopwatch with laps).
  ([manual](docs/manual.md#calculator), [timer](docs/manual.md#timer-and-stopwatch))
- **Assistant**: Claude on a plate out of the frame, through the Claude Code
  CLI and its sign-in (no API key). One tab only talks; the other is Claude
  Code, reading files and running commands, and asking leave on the plate
  first. Pictures and files attach from a list, the clipboard or a drag
  onto it, and take another name at a click; everything read on it can be
  selected and copied, in faces and sizes of your choosing; it opens on
  the tab you left it on; model,
  effort, ultracode and permission mode are keys on the plate; the agents
  Claude sets going are listed live, and stopping them (or turning
  ultracode off under them) asks "are you sure?" first; a reply you haven't read yet lights
  the frame orange (NEW MESSAGE) and comes as a notification that opens
  the plate on it; a message sent while Claude is at work waits its turn
  (QUEUED) and is read between two steps; the plate comes back as it was
  when the shell restarts, and a turn under way carries on through a
  restart, a crash or a rebuild of the shell (Claude runs apart from it,
  and the shell takes the job up again, with what was unread still
  unread); dictation by whisper.cpp; code in
  replies in syntax colours; past conversations kept. Its EDITOR key
  slides the text editor out beside it, across the rest of the screen.
  The same assistant also stands in a window of its own, which follows
  you from workspace to workspace and is back where it was when the
  shell restarts.
  ([manual](docs/manual.md#assistant))
- **Level gauges**: volume and backlight as rod tracks you can drag.
  ([manual](docs/manual.md#level-gauges))
- **Notifications**: cards from the right edge, a tall event log with
  SILENCE and CLEAR ALL, and small toasts for the shell's own events.
  ([manual](docs/manual.md#notifications))
- **Frame** with 45-degree cut corners; an empty special workspace hangs a
  sign in the middle of the screen.

### Apps

- **Graphing calculator**: lines typed as on paper (fractions, powers,
  roots). Explicit and implicit curves, inequalities, parametric and polar
  curves, domain restrictions, functions with sliders, derivatives,
  integrals, sums and products. ([manual](docs/manual.md#graphing-calculator))
- **Reactor training simulator**: hold k<sub>eff</sub> at 1 with the rod
  bank and coolant pump while faults come in. Your best time in band is kept.
- **Shift calendar** with ICS/webcal feeds and local .ics files, added from
  an import key in the calendar or in settings, shown in local time. ([manual](docs/manual.md#calendar))
- **Shift log and work orders**: a page per day of notes and a free-form
  notes page, with work orders hung as tag-out cards that have a title,
  a description and a priority you can change, carry screenshots (from the
  clipboard, or straight from the screenshot preview) and can be hung,
  description and all, and searched from the launcher (`:wo … -d …`,
  `:wo --search`).
- **Fuel handling**: a dual-pane file manager with a right-click (and
  long-press) menu showing every action's key, drag to copy, F5/F6, the
  freedesktop trash with restore, copies that ask before replacing
  anything and can be cancelled with nothing half-written left, undo,
  vim keys (`files.vimKeys`), a search of the folders below, properties
  with the mode, open with, archives, and the shell's terminal docked at
  the bottom (F4). Folders of tens of thousands of files open without
  the shell stopping. ([manual](docs/manual.md#fuel-handling))
- **Procedures**: a text editor with a file tree, tabs and the shell's
  terminal along the bottom, syntax colours from the scheme, and the
  language servers and formatters you have installed (nil, clangd, qmlls,
  gopls and more): completion, hover, go to definition, faults in the
  gutter and on a card under the pointer, format on save. Unsaved edits survive a restart. In a window of its own, or
  slid out from under the assistant plate as a bench as wide as the
  screen leaves (the same editor, moved: its files, undo and shell go
  with it). Vim's keys if you like (`editor.vim`: modes, counts,
  registers, `.`, text objects, `:s`, macros, in the tree too), or your
  own nvim or Vim with your config in its tabs (`editor.engine`).
  ([manual](docs/manual.md#procedures-text-editor))
- **Mimic panel** (Super+Tab): every workspace with live window thumbnails;
  drag a window to another board to move it.
- **Window switcher** (Alt+Tab) with live pictures, type to filter.
  ([manual](docs/manual.md#window-switcher))
- **SCRAM window close**: a Hyprland plugin of the shell's own plays a
  closing window out like a monitor whose feed is cut (the picture tears
  and snows under a flashing SCRAM plate, folds to a line and a dot that
  cools) while it is still in its tile, and only then closes it.
  ([manual](docs/manual.md#scram-close))
- **Floating windows let go**: the same plugin unfocuses a floating window
  when the pointer leaves it for the bare desktop, so it shows as inactive
  until the pointer comes back. ([manual](docs/manual.md#hyprland))
- **Shaped windows**: for windows drawn in another shape than a rectangle
  (a cross, cut corners, an outline of rectangles, an ellipse), the same
  plugin tells Hyprland the shape from a window rule: the border runs
  along the outline and the pointer goes through the empty parts. A tool
  for windows designed that way, like the darkroom, which is the shape of
  its plates; ordinary apps stay rectangles.
  ([manual](docs/manual.md#window-shapes))
- **Fuel map**: a four-finger swipe up zooms out to the line of
  workspaces, each card with its windows and their programs in colour;
  swipe on sideways and let go to zoom into another.
  ([manual](docs/manual.md#fuel-map))
- **Units**, **processes** and **spent fuel pool** (a disk-usage treemap)
  windows. ([manual](docs/manual.md#units-storage-and-processes))
- **Effluent monitor**: a network monitor of every connection, listening
  port and program on the network, with interface strip charts and amber
  and red marks on suspicious traffic (programs run from `/tmp`, new open
  ports, backdoor and mining-pool ports, scans, a blocklist), each with its
  reason and a trust key; optionally watched in the background, tripping
  an annunciator window. Optional perimeter feeds: Suricata's alerts
  (PERIMETER INTRUSION, and a mark on any connection to the address) and
  the NixOS firewall's refused connections (CONTAINMENT PRESSURE HI on a
  burst from one source), followed as they are written.
  ([manual](docs/manual.md#effluent-monitor))
- **Plant room**: NixOS generations with diff-closures, switch and delete,
  per-input flake updates and garbage collection. ([manual](docs/manual.md#plant-room))
- **Displays**: drag-to-arrange screens, mode, scale, rotation, mirroring,
  VRR and brightness (backlight or DDC/CI); a change reverts unless you press
  KEEP. ([manual](docs/manual.md#displays))
- **Network and Bluetooth** windows.
- **Settings window**: every `shell.json` key in tabs, with a help column,
  live writes and Ctrl+Z; asked for from another workspace, it comes to
  you. ([manual](docs/manual.md#settings))
- **Alarm history**: the annunciator's past, the journal's errors and the
  logs behind them.
- **Operating procedures cheatsheet** (Super+/): keybinds as keycaps and
  gestures as annunciator chips. ([manual](docs/manual.md#cheatsheet))

### Tools

- **Tool rack** (Super+G): screenshot, text grab (OCR), colour pick, emoji,
  clipboard history, cheatsheet, calculator, timer, stopwatch, key trace,
  QR read and make, ruler, magnifier, the archive, checksums (MD5 and
  SHA of a text or a file, compared with the one it should have), a
  scratch pad for base64, URL encoding and JSON, a regex tester and a
  video trimmer that cuts the ends off a recording.
  ([manual](docs/manual.md#tool-rack))
- **Freeze-frame screenshots**: every screen freezes, then drag a region,
  click a window or press Enter. A darkroom preview copies or saves, and a
  retouching desk draws on the shot, and a pen stroke held still snaps to a
  clean line, arrow (straight or curved), rectangle, ellipse, triangle or
  star. ([manual](docs/manual.md#screenshots))
- **Screen recorder** with wf-recorder: screen or region, optionally with
  desktop audio and the mic mixed in, VA-API first.
- **Glyph register**: emoji, Unicode symbols and Nerd Font glyphs, with
  keywords, recents and skin tones; Enter types it into the previous window.
  ([manual](docs/manual.md#emoji-picker))

### Lock, session and system

- **Seal containment lock screen**: hazard-striped blast doors slide shut,
  with an operator console, a fuel-rod passkey and a live core monitor.
  ([manual](docs/manual.md#lock-screen))
- **Shutdown containment doors**: on shutdown or logout the doors shut over
  every screen with an alarm, and the command runs when they meet.
- **Two-key authorisation**: the shell's own polkit agent, a hazard-taped
  plate that shows PAM prompts such as fingerprint.
  ([manual](docs/manual.md#two-key-authorisation))
- **Vigilance device**: the shell's own idle timeouts (dim, lock, screen
  off, sleep), per host, with a draining-rod countdown before the lock.
  Keep-awake holds them off. ([manual](docs/manual.md#vigilance-device))
- **Night light** that follows the sun's real timetable for your location
  through hyprsunset, with evening and morning ramps.
  ([manual](docs/manual.md#night-light))
- **Tablet mode and touch**: hinge switch and accelerometer rotation with a
  lock, edge swipes, and an on-screen keyboard (input-method and
  virtual-keyboard protocols in C++) that rises for a focused field, with
  swipe typing.
  ([manual](docs/manual.md#tablet), [keyboard](docs/manual.md#on-screen-keyboard))
- **Palm rejection** on a touchscreen: while the pen is near and just
  after, and beside a touch already held back, a hand's touches never
  reach an app (the shell's Hyprland plugin); a grip or two
  fingers at once open no drawer; the gesture daemon leaves grips and
  palms out of its finger count. ([manual](docs/manual.md#palm-rejection))
- **Touchpad scroll normalisation**: Hyprland's scroll factor is divided
  back out, and lists coast after you lift. ([manual](docs/manual.md#scrolling))

### Look and sound

- **Live reactor-core wallpaper**: each fuel assembly glows Cherenkov blue
  with one CPU core's load, and coolant streaks speed up with memory use.
  It's cheap by design. Image, flat-colour and hue-wheel wallpapers too.
  ([manual](docs/manual.md#wallpaper))
- **Colour schemes**: dark, light, dark-grey and light-grey with
  reactor-named lamps (Corium, Cherenkov, Yellowcake...), high-contrast and
  sanrio variants, well-known editor themes (Tokyo Night and Day, GitHub
  dark and light, One Dark and Light, Gruvbox dark and light, Catppuccin
  Mocha and Latte), or a scheme drawn from the wallpaper.
  ([manual](docs/manual.md#colours))
- **Transparency** with Hyprland blur that the shell sets itself.
- **UI scale**: `appearance.fontScale` scales the text, and past a point the
  whole shell scales with it.
- **Panel sound board**: synthesised switches, drawers, the annunciator
  horn, the doors and Geiger clicks on one PipeWire stream, with speed,
  volume, a mute list and your own `.wav` overrides.
  ([manual](docs/manual.md#sounds))

### For scripts

- **A large IPC surface**: `crit-shell ipc call <target> <fn>` opens panels,
  drives the timer, VPN, displays, units, storage, drives, polkit and more.
- **Scriptable annunciator and lamps**: trip red or amber annunciator
  windows and light bar lamps from your own scripts.
  ([manual](docs/manual.md#windows-for-your-scripts))
- **Crash-proof logging**: a rotating log with heartbeats and a watchdog
  for main-thread stalls. ([manual](docs/manual.md#logs))
- **C++ plugin instruments**: painted gauges, seven-segment readouts, strip
  charts, a vterm terminal, process and power monitors, the sound board, the
  input method, and a `CAP_PERFMON` sampler for Intel xe GPU load.
  ([manual](docs/manual.md#the-plugin))

## Install

The shell needs Hyprland. The bundled Lua module wants Hyprland 0.57 or
newer; with a `hyprland.conf` you bind the shortcuts yourself.

### NixOS and Home Manager

The flake (`x86_64-linux`, `aarch64-linux`) provides
`packages.<system>.default`, `homeManagerModules.default`,
`nixosModules.default` and `devShells.default`.

```nix
# flake.nix
inputs.criticality-shell = {
  url = "github:taksyon/criticality-shell";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

```nix
# home.nix
imports = [ inputs.criticality-shell.homeManagerModules.default ];

programs.criticality-shell = {
  enable = true;
  hyprland.enable = true;   # links criticality.lua into ~/.config/hypr
  # optional: written to ~/.config/criticality/shell.json
  settings = {
    bar.workspaces.shown = 8;
    plant.unitName = "UNIT 02";
  };
};
```

Home Manager options:

| Option | Default | What it does |
|---|---|---|
| `enable` | `false` | Installs the package. |
| `package` | the flake's | The package to use. |
| `settings` | `{}` | Written to `$XDG_CONFIG_HOME/criticality/shell.json`, only when non-empty. |
| `hyprland.enable` | `false` | Links `share/criticality-shell/hypr/criticality.lua` to `~/.config/hypr/criticality.lua`. |
| `systemd.enable` | `true` | A user service, `criticality-shell`, that starts the shell (`Restart=on-failure`). |
| `systemd.target` | `config.wayland.systemd.target` | The target it's part of and wanted by. |

The NixOS module (in the system configuration) adds what needs root:

```nix
imports = [ inputs.criticality-shell.nixosModules.default ];
programs.criticality-shell = {
  gpuSampler.enable = true;   # Intel GPU engine load and power (CAP_PERFMON)
  chargeLimit.enable = true;  # let the group write the battery's charge limit
  ddc.enable = true;          # external monitor brightness over DDC/CI
};
```

| Option | What it does |
|---|---|
| `gpuSampler.enable`, `.package`, `.group` (default `"users"`) | A `crit-gpu-sampler` security wrapper with `CAP_PERFMON`, run only while the performance page is open. |
| `chargeLimit.enable`, `.group` | Lets that group write the battery's charge sysfs files. |
| `ddc.enable` | Turns on `hardware.i2c`; add your user to the `i2c` group. |

Without Home Manager, `nix run github:taksyon/criticality-shell` or
`nix profile install github:taksyon/criticality-shell` gives you the
`crit-shell` command.

The package brings everything it runs: Quickshell, the fonts (Material
Symbols, Hack Nerd Font, DejaVu, STIX Two, Noto emoji) and the helpers
(`brightnessctl`, `bc`, `wl-clipboard`, `libnotify`, `cliphist`,
`hyprpicker`, `hyprsunset`, `tesseract`, `wf-recorder`, `slurp`, `grim`,
`zbar`, `qrencode`, `curl`, `ddcutil`, `udisks`, `pulseaudio` tools and the
like).

### Hyprland

The shell answers Hyprland's global shortcuts (`criticality:<name>`), and
its layers want their own animations. `hypr/criticality.lua` binds them,
sets the animations, floats the shell's windows and starts the shell. With
`hyprland.enable` it is linked for you; otherwise copy it from the
package's `share/criticality-shell/hypr/`. Then in `hyprland.lua`:

```lua
local crit = require("criticality")
crit.setup({
    -- each overrides a default key; a list for several, false for none
    keys = { dashboard = "SUPER + D" },
    -- false when the systemd service starts the shell
    autostart = true,
    command = "crit-shell -d",
})
```

With a `hyprland.conf`, bind the same `criticality:<name>` shortcuts
yourself; the [manual](docs/manual.md#keybinds-ipc) lists them.

### Arch Linux

```bash
cd packaging/arch && makepkg -si
```

That is the tip of `main` (`criticality-shell-git`);
`packaging/arch/release` builds the tagged release (`criticality-shell`).

A `criticality-shell-git` package with the `crit-shell` command; see the
[manual](docs/manual.md#arch-linux) for what differs from the Nix package.

### Other distributions

Build the plugin and install the shell with CMake (3.21+). You need Qt 6.5+
(Quick, DBus, Wayland client), Quickshell 0.3+, PipeWire, wayland,
libxkbcommon, libvterm 0.3 and KDE's KSyntaxHighlighting 6 (the text
editor's colours) with their headers, wayland-scanner, Ninja and
pkg-config, plus the fonts above. The helpers are optional: each
feature that uses one says so in the [manual](docs/manual.md#other-distributions).

```bash
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
cmake --build build
sudo cmake --install build
quickshell -c criticality
```

That installs the QML plugin to `lib/qt6/qml` (`-DINSTALL_QMLDIR=…` if your
distribution keeps QML modules elsewhere; `qtpaths6 --query
QT_INSTALL_QML` says where), the shell to `etc/xdg/quickshell/criticality`,
and `crit-gpu-sampler` to `libexec` (give it `setcap cap_perfmon+ep` by
hand for Intel GPU load).

### First run

- Start Hyprland. The shell comes up from the systemd service or from
  `criticality.lua`'s autostart (not both).
- Tap Super for the launcher, press Super+/ for the cheatsheet, and Super+A
  for the apparatus rack, where every app is a key.
- Open settings from the rack or with `:settings` in the launcher.
- `crit-shell help` prints the command-line manual.

### Updating

- Flake: `nix flake update criticality-shell`, then rebuild. The service
  restarts with the new build; `criticality.lua` binds Ctrl+Super+Alt+R to
  restart the shell by hand.
- CMake: pull, rebuild and install again, then restart the shell.

### Hacking on it

```bash
nix develop
cmake -B build -G Ninja && cmake --build build
QML_IMPORT_PATH=$PWD/build/qml quickshell -p .
```

Quickshell reloads QML when you save; only changes to `plugin/` need a
rebuild.

`tools/rig/run` runs scripted checks against the shell from the working
tree, on a private headless desktop that cannot touch your session (a
headless sway, the fake Hyprland, its own D-Bus and scratch directories,
no network): see [The test rig](docs/manual.md#the-test-rig) in the
manual and [`tools/rig/README.md`](tools/rig/README.md).

A new app of the shell's own is one entry in `services/ShellApps.qml`
(the rack, the launcher, its window and IPC target) and its window's
file, which starts at the shared frame (`components/AppWindow.qml`) and
so follows you and keeps its size with no code of its own: see
[Adding an app](docs/manual.md#adding-an-app).

## Configuration

Every option lives in `~/.config/criticality/shell.json`, and the shell
rereads it when the file is saved. Anything you leave out keeps its
default ([assets/shell.default.json](assets/shell.default.json)).
[docs/config.md](docs/config.md) describes every key.

The **settings window** edits the same file with tabs built from a schema:
knobs, sliders, list, map and record editors, a colour scheme editor, a
help column and Ctrl+Z. Calendar subscriptions get name, URL and colour
fields.

Some sections take **per-host overrides**, so one `shell.json` can serve
several machines; `idle.hosts`, for example, gives each machine its own
timeouts.

### Default keys

From `M.keys` in [hypr/criticality.lua](hypr/criticality.lua). Override
any in `setup({ keys = { … } })`.

| Key | Does |
|---|---|
| Super (tap) | Launcher |
| Super+A | Apparatus rack |
| Super+K | Dashboard |
| Super+Shift+K | Shift calendar |
| Super+N | Notification log |
| Ctrl+Alt+C | Clear notifications |
| Super+Tab | Mimic panel (workspace overview) |
| Alt+Tab / Alt+Shift+Tab | Window switcher |
| Super+G | Tool rack |
| Super+V | Clipboard history |
| Super+. / Super+Shift+. | Emoji / symbols |
| Super+/ | Cheatsheet |
| XF86Calculator | Calculator |
| Print, Super+Shift+Alt+S | Freeze-frame screenshot |
| Super+Print / Super+Shift+S | Screenshot of the screen / window |
| Ctrl+Alt+R / Super+Alt+R / Super+Shift+Alt+R | Record / with sound / a region |
| Super+L | Lock |
| Super+Alt+L | Restart the shell if it died, then lock |
| Ctrl+Alt+Delete | Plant power control |
| Ctrl+Super+Space, =, -, Backspace (and media keys) | Play/pause, next, previous, stop |
| Brightness keys | Backlight |
| Ctrl+Super+Shift+R / Ctrl+Super+Alt+R | Kill / restart the shell (on release) |

The control panel, settings, timer, stopwatch, terminal and a few others
have shortcuts with no key by default.

### IPC

```bash
crit-shell ipc show                      # every target and function
crit-shell ipc call bar open session     # open a panel
crit-shell ipc call apps toggle          # the apparatus rack
crit-shell ipc call alarms trip backup "BACKUP|OVERDUE" "No snapshot for 3 days"
crit-shell help                          # the full manual page
```

[docs/crit-shell.txt](docs/crit-shell.txt) lists every call, and the
[manual](docs/manual.md#keybinds-ipc) explains them.

### Touch and tablet

On a touchscreen, swipes from the frame edges open the panels, and the
on-screen keyboard rises when a text field takes focus. In tablet mode the
screen follows the accelerometer, with a rotation lock. A hand resting on
the screen, or the pen hand, is told from a finger. See
[Tablet](docs/manual.md#tablet),
[Palm rejection](docs/manual.md#palm-rejection) and
[On-screen keyboard](docs/manual.md#on-screen-keyboard).

### Logs

The shell keeps a rotating log at `~/.local/state/criticality/shell.log`
with heartbeat lines and a watchdog for stalls. `crit-shell ipc call log
tail 40` shows its end. See [Logs](docs/manual.md#logs).

## Credits

- The core, ring, trefoil and fuel rod art and the colour scheme are from the
  [Criticality boot theme](https://github.com/taksyon/criticality-boot-theme).
- The layout and drawer design are after
  [Caelestia](https://github.com/caelestia-dots/shell). No code is copied.
- Built on [Quickshell](https://quickshell.org) and Qt.

## License

GNU General Public License v3.0 only (GPL-3.0-only). See [LICENSE](LICENSE).
