<!-- README.md -->
# Criticality Shell

**A Hyprland desktop shell styled as a nuclear reactor control room.**

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)
[![Built with Quickshell](https://img.shields.io/badge/built%20with-Quickshell-teal)](https://quickshell.org)
[![Qt 6](https://img.shields.io/badge/Qt-6.5%2B-41cd52)](https://www.qt.io)
[![Hyprland](https://img.shields.io/badge/for-Hyprland-58e1ff)](https://hyprland.org)

![The desktop, with the auxiliary console lowered over the live reactor-core wallpaper, in each of the eighteen bundled colour schemes: the nine dark ones on top, the nine light ones below](docs/screenshots/hero-schemes.png)

A complete desktop shell for [Hyprland](https://hyprland.org), written in
QML on [Quickshell](https://quickshell.org) with a C++/Qt plugin: bar,
panels, launcher, notifications, lock screen, polkit agent, on-screen
keyboard and some thirty apps, all built in and all in the same costume.
CPU load is thermal power, the battery is a fuel rod, workspaces are fuel
assemblies, and every gauge reads something real
([the reactor metaphor](docs/manual.md#the-reactor-metaphor)). It is the
desktop half of the
[Criticality boot theme](https://github.com/taksyon/criticality-boot-theme),
with a layout after [Caelestia's shell](https://github.com/caelestia-dots/shell).

- **[Manual](docs/manual.md)**: every feature, install and keybinds
- **[Configuration](docs/config.md)**: every `shell.json` key
- **[Command line](docs/crit-shell.txt)**: every IPC call (`crit-shell help`)

## Gallery

<table>
<tr>
<td width="50%"><img src="docs/screenshots/core-monitor.png" alt="Core Monitor: k-eff, gauges, neutron flux and the radiation monitor"><br><sub>Core Monitor</sub></td>
<td width="50%"><img src="docs/screenshots/annunciator-alarms.png" alt="Annunciator board with COOLANT FLOW LO tripped first-out"><br><sub>Annunciator board (ISA 18.1)</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/dashboard-overview.png" alt="Auxiliary console overview: shift clock, month, core, audio feed"><br><sub>Auxiliary console</sub></td>
<td><img src="docs/screenshots/dashboard-performance.png" alt="Performance board: gauges, per-core fuel assemblies, flux, network, storage, GPU"><br><sub>Performance instrumentation</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/shift-clock.png" alt="Shift clock panel with the month and wake alarms"><br><sub>Shift clock and calendar</sub></td>
<td><img src="docs/screenshots/plant-power-control.png" alt="Plant power control: days without an unplanned shutdown, SCRAM, restart, standby, lock, log out"><br><sub>Plant power control</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/control-panel.png" alt="Control panel: levers for Wi-Fi, VPN, Bluetooth, mic and airplane mode, recording, keep-awake, night light"><br><sub>Control panel</sub></td>
<td><img src="docs/screenshots/power-supply.png" alt="Power supply: gross output in MWe, a wattmeter and load dispatch"><br><sub>Power supply</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/assistant.png" alt="Assistant plate: the CLAUDE and CLAUDE CODE tabs between the editor, past and new keys, over a short conversation with a code block"><br><sub>Assistant (Claude)</sub></td>
<td><img src="docs/screenshots/notifications.png" alt="Event log with three notifications"><br><sub>Event log</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/apparatus-rack.png" alt="Apparatus rack as a list of the shell's apps"><br><sub>Apparatus rack (Super+A)</sub></td>
<td><img src="docs/screenshots/launcher-colour-schemes.png" alt="Launcher command deck listing colour schemes"><br><sub>Launcher: <code>:scheme</code></sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/tool-rack.png" alt="Tool rack: screenshot, text grab, colour pick, emoji, clipboard, QR, ruler, magnifier and more"><br><sub>Tool rack (Super+G)</sub></td>
<td><img src="docs/screenshots/training-simulator.png" alt="Reactor training simulator"><br><sub>Reactor training simulator</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/shift-log-work-orders.png" alt="Shift log on its WORK ORDERS tab: the lines that hang a new order, and four danger-tag orders in groups by urgency"><br><sub>Shift log: work orders</sub></td>
<td><img src="docs/screenshots/shift-log-log.png" alt="Shift log on its LOG tab: the day's notes beside a 24 hour strip of its notes, orders and trips, and the journal"><br><sub>Shift log: the day's page</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/fuel-handling-file-manager.png" alt="Dual-pane file manager on a demo folder"><br><sub>Fuel handling (file manager)</sub></td>
<td><img src="docs/screenshots/procedures-editor.png" alt="Procedures text editor with a file tree and a Python file"><br><sub>Procedures (text editor)</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/graphing-calculator.png" alt="Graphing calculator with typeset equations plotted"><br><sub>Graphing calculator</sub></td>
<td><img src="docs/screenshots/plant-room.png" alt="Plant room: NixOS generations, flake inputs and garbage collection"><br><sub>Plant room (NixOS generations)</sub></td>
</tr>
<tr>
<td><img src="docs/screenshots/settings-window.png" alt="Settings window, a tablet with the Common page and both panels out"><br><sub>Settings window</sub></td>
<td><img src="docs/screenshots/lock-screen.png" alt="Seal-containment lock screen with the core monitor and operator console"><br><sub>Lock screen</sub></td>
</tr>
</table>

All in GitHub Dark, taken in the [test rig](docs/manual.md#the-test-rig)
with demo data (so no weather or media there).

## Features

Each area links to its section of the [manual](docs/manual.md).

### The bar

- **Control-room bar** on any edge, one column or two, with the entries
  you pick; a right click on it opens its menu, with its settings and
  EDIT BAR: its size, edge, lamps, tray and entries changed on the spot,
  the entries dragged along the bar itself, a list, an edge and a size
  of their own for one screen; UNDO (Ctrl+Z) for each change, RESET to how it was, DEFAULTS.
  Named profiles of it (docked, travel), picked there or put on by
  themselves as screens are plugged in and out.
  Tucked into the frame, it takes turns with the drawer on its edge.
  ([manual](docs/manual.md#whats-on-the-bar))
- **A frame that stays dark** until a tool in it wants looking at; which
  tools stand in it and in what order is yours (a right click on the
  service bay's rail edits it in place).
  ([manual](docs/manual.md#frame-tools))
- **Plates stack in the order you reach for them.**
  ([manual](docs/manual.md#which-plate-is-on-top))
- **Drag a plate's edges to size it** (the assistant, the event log, the
  launcher, the emoji picker), kept across restarts; a double click puts
  an edge back.
  ([manual](docs/manual.md#sizing-a-plate))
- **Drag a plate along the frame to where you need it** (the launcher, the
  emoji picker, the dashboard, the assistant, the calculator, the
  chronometer, the checklist) by what braces it into the frame; a double click puts it back.
  ([manual](docs/manual.md#moving-a-plate))
- **Live reactor core logo** that spins up with CPU load, and SCRAMs when
  the machine runs hot.
- **Workspaces as fuel assemblies**: hex cells that glow, count windows and
  flash when something wants you; the rail, one hex side long, runs round
  the hexes' sides to the new one.
- **Active window legend**, with a panel to float, pin or close it.
- **Seven-segment shift clock**, with world clocks and wake alarms.
- **Annunciator lamps**, dark while all is normal.
- **Battery fuel rod**, and a wattmeter of the machine's draw in MWe.
- **System tray** in the shell's own menus.
- **Guarded SCRAM button**: lift the guard, hold the button, and the doors
  shut.

### Bar panels

Panels slide out of the bar as plates braced into the frame, with a
flicker of bad signal before they lock on.

- **Core Monitor**: k<sub>eff</sub>, thermal power, pressure, neutron flux
  and a radiation monitor.
- **Active window**: float, pin, move or close it, or hold to kill its
  process; a window of the shell's own is only shut.
  ([manual](docs/manual.md#the-window-panel))
- **Annunciator alarm board (ISA 18.1)**: first-out flashing for failed
  units, full disks and worse, with an ACK key on each alarm's toast.
  ([manual](docs/manual.md#annunciator))
- **Plant power control**, under a "days since last unplanned shutdown"
  sign. ([manual](docs/manual.md#safety-record))
- **Audio**: rod tracks with live peak meters, a per-app mixer and devices.
- **Network and VPN**: Wi-Fi by signal, every saved network to change or
  forget, in range or not, and a lamp that flashes red when the VPN drops.
  ([manual](docs/manual.md#network-settings))
- **Bluetooth**: scan and connect; a connected device's battery on its
  row. ([manual](docs/manual.md#bluetooth))
- **Power supply**: charge, health, USB-C wattage, profiles, a charge
  limit, and switches for always-on USB, turbo and an auto power saver.
  ([manual](docs/manual.md#power-supply))
- **Fuel channels**: the heaviest processes, held down to stop them.
  ([manual](docs/manual.md#fuel-channels))
- **NixOS update status**: how far behind its flake the system is, with
  the files changed and a submodule's new commits by their titles, and an
  EDIT key for the flake file.
  ([manual](docs/manual.md#update-status))
- **Cask handling**: removable and encrypted drives, with an EJECT that
  frees the drive first and names whatever is in the way.
  ([manual](docs/manual.md#removable-drives))
- **Notifications glance**, **keyboard layout** and **script lamps**.

### Panels from the frame

- **Auxiliary console**, run down from the top on a servo rail that locks
  home: overview, a tape deck with
  reels, VU meters, the volume and the track's lyrics followed line by
  line, a performance board, weather, the operator's record
  and the simulator; a second click on the lit page key puts the console
  away.
  ([manual](docs/manual.md#dashboard))
- **Terminal tray**: a real terminal that ejects from under the console and
  keeps its session. ([manual](docs/manual.md#terminal-tray))
- **Control panel**: levers and rods, out of a hot corner.
  ([manual](docs/manual.md#control-panel))
- **Apparatus rack** (Super+A): every app in the shell by what it is (text
  editor, PDF viewer, git console), searchable, as a list or a grid.
  ([manual](docs/manual.md#apparatus-rack))
- **Windows of the apps**: one of each, it follows you between workspaces
  and keeps the size you gave it; each goes down to a quarter of the
  screen at large text, scrolling what does not fit, and zooms like a
  browser: a touchpad pinch magnifies it about the pointer (the
  assistant's plate too; over a graph or a map it zooms that alone), and
  Ctrl+plus, minus and 0 lay it out larger, kept by window.
  The heavy ones (the editor, the assistant, the shift log, the grapher)
  can hold their text while you resize them and fade into it re-wrapped
  once you stop.
  ([manual](docs/manual.md#windows-of-the-apps))
- **Launch control**, run up on the same rail: apps (most used, counting those started by
  keys too, last used or by name), sums, units and currencies, files, the web, and a `:`
  command deck for the rest; it comes back with what was typed when it went away. Ranked
  in C++, a keystroke costs about a millisecond over 1,500 apps.
  ([manual](docs/manual.md#launcher))
- **Calculator** and **chronometer**.
  ([manual](docs/manual.md#calculator), [timer](docs/manual.md#timer-and-stopwatch))
- **Checklist** on a plate out of the frame: things to try, in groups,
  ticked off by a click, filled by you or by a script or the assistant
  over IPC; a discrepancy written on an item says what went wrong when
  it was tried. ([manual](docs/manual.md#checklist))
- **Shift handover**: one plate, once as you log in if you turn it on
  (`handover.atLogin`), of what was left: the work orders open, the
  checklist's items left, the alarms since the login before. Each line
  leads to its place. ([manual](docs/manual.md#shift-handover))
- **What is new after a rebuild**: the same plate lists what changed in
  the shell since the build before, from a NEWS file kept with every
  change, and a key puts an entry on the checklist as things to try.
  ([manual](docs/manual.md#what-is-new-since-the-last-build))
- **Assistant**: Claude on a plate or in a window, through the Claude Code
  CLI; or, picked for all tabs in the settings or for one in its model
  menu, OpenAI's Codex, or an open model on a server of your own
  (llama-server, Ollama, LM Studio, vLLM). One tab talks; up to five Claude Code tabs work on your files at
  once, each in its own session and folder (from a list with a key that sorts
  it by name), under a name of your own if you give it one (the
  conversation keeps it on your other machines), and ask first; a reply can
  be passed on from one tab
  to another, and the words you select in one answered on their own, as
  a quote. `/btw` asks something on the side, in the middle of a turn or
  not: the answer comes on a card and the conversation never hears of it.
  A session started in a terminal or on another machine can be
  taken up on a tab by its id. Replies are coloured by Markdown element (headings, lists,
  links, code), each colour a setting. Paths in a reply (absolute, `~/`,
  or from the tab's folder, `src/foo.cpp:42` too) are links once found
  there: the desktop's app for the file, or the shell's editor at the
  line; a right click on a link opens it with something else, shows the
  file in its folder or copies the path. Model, effort, mode and commands
  are menus rising from their keys, and the agents a plate over the
  conversation; beside the tabs, a large key each for the editor, the
  past conversations and a new one, and the header keeps the lock in
  sight and the rest behind a small arrow. Its window,
  made wide, is laid out as a desk: tabs, past conversations by day with
  a search and the plan's use in a column at the left, a box of one piece
  under the conversation, the workflows, agents and changed files at the
  right. Tiled low, its keys go behind one chevron, so most of the
  height is for reading. Under the last
  reply, COPY and RETRY keys. Pictures you send show over your
  message, a click holding one up larger. A focus mode folds each
  stretch of tool calls into one summary row that opens to the calls.
  A lit END rule closes the conversation (LIVE while a reply comes). At
  the end the view follows each message; scrolled up it stays put, and a
  key takes you back down. Only the rows in sight are laid
  out, so a long conversation opens, scrolls and follows the plate's edge
  as you drag it at once, and a reply being written changes only its last
  paragraph. Past conversations come back from a list, kept in a file
  of their own that a turn never rewrites, beside the ones Claude Code
  keeps itself: a terminal's, or the other laptop's through a synced
  `~/.claude`, opened with what was said and carried on in their folder;
  a tab carried on elsewhere is filled in with what was said there. Its turns carry on through a
  restart of the shell. A reply not yet read can be read from its orange
  flag on the service bay, under a resting pointer, and stays new.
  `crit-remote` has the assistant of another machine
  in a terminal, over ssh: read it, write to it, give it leave. The header reads how much of the plan's week
  (and five hours) is used, coloured by whether it will last at your pace.
  ([manual](docs/manual.md#assistant))
- **Level gauges**: volume and brightness (a backlight, or a desktop's monitors over DDC/CI) as rod tracks.
  ([manual](docs/manual.md#level-gauges))
- **Notifications**: cards, an event log, and toasts for the shell's own
  news; a click on a toast opens the app or panel it came from.
  ([manual](docs/manual.md#notifications))
- **Frame** with cut corners, and a sign for an empty special workspace.

### Apps

- **A restart leaves them as they were**: every app window open when the
  shell restarts comes back where it was, showing what it showed.
  ([manual](docs/manual.md#windows-after-a-restart))
- **Graphing calculator**: typeset equations, implicit curves, sliders,
  derivatives and integrals. ([manual](docs/manual.md#graphing-calculator))
- **Reactor training simulator**: hold k<sub>eff</sub> at 1 while faults
  come in.
- **Shift calendar** in its own window, with notes, files and as many
  reminders as wanted on its entries, ICS and webcal feeds, and its
  month turned by two fingers across the touchpad.
  ([manual](docs/manual.md#calendar))
- **Shift log and work orders**: tag-out cards for what needs doing
  (the tab it opens on, a list that stays quick with hundreds), their
  descriptions laid out as Markdown, with pictures and files attached, an
  overview of them in groups by what their titles start with and on a
  cleared card a report of what was done, how long it hung and how long
  the work took (a timer on the card counts it), with what is left to
  try by hand put on the checklist under the order's title (`shiftlog
  toTry`), and a key that hands an order with its pictures to the
  assistant on a new tab; a page a day, over a 24 hour strip of its notes, orders and
  alarms and the system journal live
  ([manual](docs/manual.md#the-day-at-a-glance)), and a notes page rendered
  as Markdown. Ctrl+Z takes back what you did there, a scrap too
  ([manual](docs/manual.md#shift-log-undo)). Scrapped orders are kept as
  an archive to read and search
  ([manual](docs/manual.md#shift-log-archive)). Pictures are
  kept as WebP, most screenshots in less than half the room and nothing lost
  ([manual](docs/manual.md#shift-log-pictures)). The orders stay the same
  on all your machines, by themselves and with their pictures through a
  folder Syncthing shares, or on a SYNC key through a file in a git repo
  you keep ([manual](docs/manual.md#shift-log-sync)).
- **Fuel handling**: a dual-pane file manager with vim keys, files dragged
  into the folder they are dropped on (a folder of the path along the top
  too), a box drawn round several, undo, the
  trash, a question that names what would go before Shift+Delete deletes
  for good, a menu bar, a terminal docked below (Open VTY here, in the menu,
  puts it in that folder), a preview of the picture,
  video or PDF (page by page) under the cursor, a search inside files that opens each
  match in the editor at its line, places of your own choice, dragged into
  the order you want, in a side bar you can drag wider, two fingers across the touchpad for back and forward,
  the keys in the pane or the column of places the pointer is in, its settings a key away, a deck
  that plays the sound under it or opens it in a trimmer, and a name cut short shown whole as the pointer
  rests on it.
  ([manual](docs/manual.md#fuel-handling))
- **Link window**: web links clicked in the shell open in the default
  browser, or in a small portrait Firefox with a profile of its own, not
  logged in anywhere, that forgets all it saw when it closes; Ctrl goes the
  other way. ([manual](docs/manual.md#web-links-and-the-link-window))
- **File picker**: opening and saving in a window made of the file
  manager's own parts, for the shell's editor, darkroom, trimmers, readers,
  settings and assistant: kinds of file to list, several at once, a new
  folder, a question before anything is replaced, the trash (and back),
  the last folder kept for each purpose, and among the places your home
  folders and the files each application opened last, its own. Other applications can have it as their dialog, through
  xdg-desktop-portal (off by default).
  ([manual](docs/manual.md#file-picker))
- **Procedures**: a text editor with your language servers (started only in
  a folder you have trusted), a card with the docs of the word under the
  pointer or the cursor (functions, types, constants, the names of the
  libraries a project imports, a Python virtualenv's too, and the keywords of
  a dozen languages, QML and its JavaScript included, with or without a
  server) and cards over it for the words in its own code, a Markdown
  file laid out in place of its text or beside it, pictures shown in tabs of
  their own (an SVG as text or drawn), Vim's keys or
  your own nvim, in a window, on a bench beside the assistant plate or
  beside the conversation in the assistant's window, right-click menus
  on the text and the file tree (which folds away, and whose folder icon picks another folder), F12 or Ctrl+click to a definition and
  Alt+Left back, a search across the folder's files, a git tab (stage,
  commit, and a sync that only ever fast-forwards), workspaces of several
  folders and a
  split showing two files side by side, or one file twice with a cursor in
  each; the keys go with the pointer, to the tree, the text or the terminal
  it is in, which is lit; a drag over the line numbers selects whole lines;
  it can hold its text while you resize it and re-wrap once you stop,
  and run in a process of its own, so it can't hold the bar up (off by default).
  ([manual](docs/manual.md#procedures-text-editor))
- **Document control**: a Markdown file laid out as the assistant lays
  out replies, with an EDIT toggle to a plain text box, SAVE and REVERT;
  what you typed is kept until one of the two. A box of a task list is
  ticked by a press on it, here, in the shift log's notes and in replies.
  A README's inline HTML (bold, links, centred headings, tables, details,
  local pictures) is laid out, never run, and it can be the default app
  for Markdown.
  ([manual](docs/manual.md#document-control-markdown-reader))
- **Heat balance**: a basic spreadsheet kept as CSV: some fifty functions,
  references that follow their cells, fill, undo, and the sums of what is
  picked at the foot; a file keeps its separator and encoding. Excel files
  open read only, to copy from; a sheet exports to a new one.
  ([manual](docs/manual.md#heat-balance-spreadsheet))
- **Site survey**: OpenStreetMap in the scheme's colours: drag, pinch, find
  a place by name, keep your own list; what was seen is there offline.
  ([manual](docs/manual.md#site-survey-maps))
- **Mimic panel** (Super+Tab): every workspace, live; drag windows between
  them.
- **Window switcher** (Alt+Tab) with live pictures.
  ([manual](docs/manual.md#window-switcher))
- **SCRAM window close**: a closing window cuts out like a monitor losing
  its feed. ([manual](docs/manual.md#scram-close))
- **Shell windows tile** in Hyprland's layout as they open, like any
  other window, or float at the size they ask for or you last gave them
  (`windows.tile`). ([manual](docs/manual.md#hyprland))
- **Floating windows let go** when the pointer leaves them.
  ([manual](docs/manual.md#hyprland))
- **Vim keys in text fields**: normal, insert and visual modes, motions,
  `dd cw yy p u` and counts in every text box of the shell's own but the
  passwords, off until you turn it on. ([manual](docs/manual.md#vim-keys-in-text-fields))
- **Shaped windows**: a window in any shape, with its border on the
  outline; the shell's cut-corner windows (the archive, the tools) are
  their plate's shape, and the darkroom can have its border traced along
  its plates and trays. Drawn by the
  [hyprshapes](https://github.com/taksyon/hyprshapes) Hyprland plugin.
  ([manual](docs/manual.md#window-shapes))
- **Fuel map**: four fingers up to see every workspace at once.
  ([manual](docs/manual.md#fuel-map))
- **Units**, **processes** and **spent fuel pool** (disk usage).
  ([manual](docs/manual.md#units-storage-and-processes))
- **Channel check**: two files, or a file and its git past, side by side
  with the changed words lit, change to change, unified at a key; also
  from the file manager's menu.
  ([manual](docs/manual.md#channel-check-the-diff-window))
- **Records room**: a PDF reader that draws only the pages in view,
  with zoom, fit, search, and dark, sepia and high-contrast reading modes.
  ([manual](docs/manual.md#records-room-the-pdf-reader))
- **Radiography**: a picture viewer that opens fitted, zooms at the
  pointer with the wheel or a pinch and moves by a plain drag, steps
  through the folder's pictures, plays GIFs, and can be the desktop's
  default for pictures.
  ([manual](docs/manual.md#radiography-the-picture-viewer))
- **Penetrations**: every port and adapter of the machine (USB, USB-C,
  displays, audio, PCI, power, firmware) and what it can do. Its port map
  draws the laptop, or the desktop's back and front, with a line to each
  socket and what is in it, on any model: a short calibration finds where
  they are, on a desktop with nothing it needs unplugged.
  ([manual](docs/manual.md#port-map-where-the-ports-are))
- **Parameter display**: a system monitor with a tab each for CPU, memory,
  GPU, disks, network, power and sensors: every figure the kernel gives, with
  its history. A sleeping GPU is left asleep.
  ([manual](docs/manual.md#parameter-display-the-system-monitor))
- **Sequence of events**: the system journal live, filtered by unit,
  priority or text, with a hold.
  ([manual](docs/manual.md#sequence-of-events-the-journal))
- **Configuration control**: a git console for one repository: status,
  staging, diffs, commits, branches and history, with nothing that pushes
  and every destructive step held to confirm; a repository that names
  programs of its own (filters, hooks) is held until you trust it.
  ([manual](docs/manual.md#configuration-control-the-git-console))
- **Effluent monitor**: every connection on the network, with marks on what
  looks wrong, and Suricata's alerts if you run it.
  ([manual](docs/manual.md#effluent-monitor))
- **Plant room**: NixOS generations, flake inputs and garbage collection.
  ([manual](docs/manual.md#plant-room))
- **Displays**: arrange, scale and rotate screens; a change reverts unless
  you keep it. ([manual](docs/manual.md#displays))
- **Network and Bluetooth** windows.
- **Settings window**: the common ones on one page, and every key, with
  help beside it (a click on a setting holds it there) and Ctrl+Z, on a
  floating steel tablet whose hand grips slide out with a panel behind
  each.
  ([manual](docs/manual.md#settings))
- **Going back**: copies of `shell.json` as it stood before each run of
  changes, made by the shell or by hand, and a list in the settings window
  that shows what going back will change before it does.
  ([manual](docs/manual.md#going-back-to-an-earlier-shelljson))
- **To try**: the features that are switched off until you have tried
  them, on one page of the settings window, each with its switch and what
  to try. ([manual](docs/manual.md#settings))
- **Per-machine settings**: one `shell.json` shared by several machines,
  each with keys of its own. In the settings window a HOST key beside a
  setting makes it this machine's alone or shared again (asking first
  where the two differ), and a tab lists what this machine overrides.
  ([manual](docs/manual.md#one-file-several-machines))
- **Alarm history**: the annunciator's past and the journal behind it.
- **Operating procedures cheatsheet** (Super+/): keys as keycaps, and
  on its second page (Tab) every IPC call the shell takes.
  ([manual](docs/manual.md#cheatsheet))
- **Pick mode**: point at anything the shell draws and read what it is
  called in the code (its QML type, file and line, id, and what it lies
  in), copy that, or hang a work order with it written in.
  ([manual](docs/manual.md#the-pick-mode))

### Tools

- **Tool rack** (Super+G): screenshots, OCR, colour pick, clipboard, QR,
  ruler, magnifier, a picture viewer for ~/Pictures, checksums, a regex
  tester, a unit and time zone converter, TRIM VIDEO (cut the ends and
  spans out of the middle of a video, join clips, crop, change the speed, turn the sound down,
  and save it smaller or in so many MB, with undo and a preview of it all) and TRIM SOUND
  (cut the ends off a sound file, searched for by name; it can LOOP what is
  kept while you set the handles, CUT spans marked in the middle and pull
  the two sides together, with undo, turn the sound down, and be what sound files open in) and more.
  ([manual](docs/manual.md#tool-rack))
- **Freeze-frame screenshots**, with a darkroom to retouch them, fullscreen or in a window (a zoom tool to mark small things, a line that says its length and a stick ruler to lay on the shot, text boxes that wrap and stay editable, an eraser for whole marks and one that rubs out only what it passes over, a colour picker with a lens round the pointer, colours typed as hex or RGB, a right-click menu to duplicate, copy, paste and straighten marks, save to a folder and name of your choosing).
  ([manual](docs/manual.md#screenshots))
- **Screen recorder**, with desktop audio and the mic: the screen, a region,
  or one window picked in the switcher (through the screen-share portal).
  ([manual](docs/manual.md#recording-a-window))
- **Screen sharing**, if you like: what a call or a browser may see is
  picked on a plate of the shell's, a screen, a window or a region.
  ([manual](docs/manual.md#sharing-the-screen))
- **Glyph register**: emoji, symbols and Nerd Font glyphs.
  ([manual](docs/manual.md#emoji-picker))

### Lock, session and system

- **Seal containment lock screen**: blast doors slide shut.
  ([manual](docs/manual.md#lock-screen))
- **Shutdown containment doors** over every screen, with an alarm.
- **Two-key authorisation**: the shell's own polkit agent.
  ([manual](docs/manual.md#two-key-authorisation))
- **Vigilance device**: dim, lock, screen off and sleep, with a countdown
  before the lock. ([manual](docs/manual.md#vigilance-device))
- **Night light** on the sun's real timetable.
  ([manual](docs/manual.md#night-light))
- **Tablet mode and touch**: rotation, edge swipes and an on-screen
  keyboard with swipe typing, which comes up for a tap in a text field and
  not for a stray finger on the screen.
  ([manual](docs/manual.md#tablet), [keyboard](docs/manual.md#on-screen-keyboard))
- **Palm rejection**: a resting hand never reaches an app.
  ([manual](docs/manual.md#palm-rejection))
- **Touch test**: a page that shows each finger on the screen, the
  gesture daemon's last gestures, the frame's touch zones lit, and what
  the on-screen keyboard goes by. ([manual](docs/manual.md#touch-test))
- **Pointer speed** set from the settings window, live in Hyprland.
  ([manual](docs/manual.md#pointer-speed))
- **Touchpad scrolling** that coasts, and speeds up under fast fingers and flick after flick. ([manual](docs/manual.md#scrolling))
- **Every ✕ glows red** under the pointer, on tabs, lines, cards and keys
  alike. ([manual](docs/manual.md#keys-that-shut-or-remove))

### Look and sound

- **Live reactor-core wallpaper**: a fuel assembly per CPU core, glowing
  Cherenkov blue. ([manual](docs/manual.md#wallpaper))
- **Eighteen colour schemes**, or one drawn from your wallpaper.
  ([manual](docs/manual.md#colours))
- **Other programs in the same colours**: GTK, Qt and Hyprland's borders
  follow the scheme, light or dark. Off until you turn it on.
  ([manual](docs/manual.md#the-colours-of-other-programs))
- **A second look**, plain and modern, by a setting. Unfinished: the control
  panel only, so far. ([manual](docs/manual.md#the-plain-look))
- **Transparency** with Hyprland blur.
- **UI scale** from the text size up.
- **Panel sound board**: switches, drawers, the frame's own strokes, the
  horn and Geiger clicks, recorded or synthesised, with a switch for them in the audio panel,
  and any one of them swapped for a file of your own in a table of them all.
  ([manual](docs/manual.md#sounds), [your own](docs/manual.md#your-own-sounds-sound-by-sound))

### For scripts

- **A large IPC surface**: `crit-shell ipc call` reaches nearly everything.
- **Scriptable annunciator and lamps** for your own alarms.
  ([manual](docs/manual.md#windows-for-your-scripts))
- **Crash-proof logging** with a watchdog.
  ([manual](docs/manual.md#logs))
- **Compiled ahead**: the QML is built to bytecode with the package, which
  takes about 0.8 s off a start. ([manual](docs/manual.md#hacking-on-it))
- **C++ plugin instruments**: gauges, readouts, strip charts and a real
  terminal. ([manual](docs/manual.md#the-plugin))

## Install

The shell needs Hyprland; the bundled Lua module wants 0.57 or newer.

**NixOS and Home Manager:**

```nix
# flake.nix
inputs.criticality-shell = {
  url = "github:taksyon/criticality-shell";
  inputs.nixpkgs.follows = "nixpkgs";
};

# home.nix
imports = [ inputs.criticality-shell.homeManagerModules.default ];
programs.criticality-shell = {
  enable = true;
  hyprland.enable = true;   # links criticality.lua into ~/.config/hypr
};
```

Then `require("criticality").setup({})` in your `hyprland.lua`. The
package brings Quickshell, the fonts and every helper it runs.

**Arch Linux:** `cd packaging/arch && makepkg -si`.

**Elsewhere:** build with CMake against Qt 6.5+ and Quickshell 0.3+.

The manual has the rest: [Home Manager and NixOS options](docs/manual.md#nixos-with-home-manager),
[Hyprland and the default keys](docs/manual.md#hyprland),
[Arch](docs/manual.md#arch-linux),
[other distributions](docs/manual.md#other-distributions),
[first run](docs/manual.md#first-run), [updating](docs/manual.md#updating)
and [hacking on it](docs/manual.md#hacking-on-it) (with the
[test rig](docs/manual.md#the-test-rig) and
[adding an app](docs/manual.md#adding-an-app)).

## Configuration

Every option lives in `~/.config/criticality/shell.json`, reread when the
file is saved; anything left out keeps its default
([assets/shell.default.json](assets/shell.default.json)). The settings
window edits the same file. [docs/config.md](docs/config.md) describes
every key. Its `hosts` gives a machine keys of its own, for one file shared
by several.

## Credits

- The core, ring, trefoil and fuel rod art and the colour scheme are from the
  [Criticality boot theme](https://github.com/taksyon/criticality-boot-theme).
- The layout and drawer design are after
  [Caelestia](https://github.com/caelestia-dots/shell). No code is copied.
- The editor's docs for a word are excerpts of Qt's documentation (GFDL
  1.3), TypeScript's library declarations (Apache 2.0), the Rust
  standard library's (MIT or Apache 2.0) and .NET's reference (MIT): see
  [assets/docs](assets/docs/README.md).
- Built on [Quickshell](https://quickshell.org) and Qt.

## License

GNU General Public License v3.0 only (GPL-3.0-only). See [LICENSE](LICENSE).
