<!-- docs/map.md -->
# Map of the tree

Made by `tools/check-map.py --write` from the files' own header comments: do
not edit it by hand. One line a source file, by directory, then the IPC
targets with the file each is handled in. `CLAUDE.md` says how the tree is
laid out; `grep -i <word> docs/map.md` finds the file a thing lives in.

## (top)

The top of the tree.

- `flake.nix`: The shell's package, its two Hyprland plugins, the NixOS and Home Manager modules, and the rig's shell
- `shell.qml`: Criticality shell: a Quickshell status bar in the Criticality palette, after Caelestia's bar and the Criticality boot sequence

## config

Settings as read (Config), the design tokens (Tokens) and the defaults.

- `Assets.qml`: one of the 40 seamless reactor-core frames (rendered by the boot theme)
- `Config.qml`: User settings, read from $XDG_CONFIG_HOME/criticality/shell.json (or the path in $CRITICALITY_CONFIG)
- `Role.qml`: What this process is: the core (the bar, the frame, the servers), or one app of the shell's run as a Quickshell of its own (apps/<name>/shell.qml ...
- `Tokens.qml`: Design tokens: spacing, type sizes, motion

## services

Singletons: state, system access and the IPC, with nothing drawn.

- `Agenda.qml`: The shift calendar's entries, and their reminders
- `Alarms.qml`: The annunciator: alarm windows for what nothing else on the bar watches, run as a control room's are (ISA 18.1, manual reset with first-out)
- `AppProcess.qml`: The keeper of one app that runs as a process of its own (a ShellApp with `process`): started the first time its window is opened, told to show and ...
- `AppProcesses.qml`: The shell's apps that run as processes of their own (the entries of ShellApps with `process`), a keeper each (AppProcess.qml), and the core's end of ...
- `Apps.qml`: The launcher's catalogue: installed applications (desktop entries), how often each has been launched (kept in $XDG_STATE_HOME/criticality), and the ...
- `assistant-attach.sh`: What the assistant plate attaches to a message (services/Assistant.qml)
- `assistant-host.py`: Keeps a `claude` of the assistant panel running while the shell is away
- `assistant-sessions.py`: Claude Code's own record of its past conversations, read for the assistant's history (services/Assistant.qml, lookOutside and openOutside): the ...
- `Assistant.qml`: Claude, for the assistant panel (modules/assistant): conversations (a tab each), each run through the Claude Code CLI (`claude -p`) with whatever ...
- `Audio.qml`: The sound card through PipeWire: the default output and input with their volume and mute, every sink and source, and the apps playing (streams ...
- `BatteryAlarm.qml`: Battery warnings
- `Brightness.qml`: The screen backlight, from /sys/class/backlight
- `calendar-sync.py`: Read-only calendar subscriptions for the shift calendar
- `CalendarSync.qml`: The calendars the shift calendar subscribes to: read-only ICS feeds, from calendar.subscriptions in shell.json: "subscriptions": [ { "name": "Work" ...
- `ChannelCheck.qml`: The channel check: two files compared, as an operator holds two redundant instrument channels side by side to see where they disagree (modules/diff)
- `Channels.qml`: The fuel channels: the processes carrying the load, heaviest first (the plugin's ProcessMonitor, what `top` shows)
- `ChargeLimit.qml`: The battery's charge limit, and its long charge history
- `Charger.qml`: The charger, as the USB-C port reports it (the kernel's UCSI power supplies under /sys/class/power_supply): what kind of supply it is and the ...
- `Chrono.qml`: The timer and the stopwatch (modules/chrono shows them, out of the right frame under the calculator)
- `Clipboard.qml`: The clipboard history, as cliphist keeps it
- `Colours.qml`: The Criticality palette
- `CoreLink.qml`: An app process's end of its line to the core: whether its window is to be on show, what it tells the core and what the core tells it
- `Displays.qml`: The screens as Hyprland has them, and changes to them (the displays window, modules/displays): mode, place, scale, rotation, mirroring, VRR, on or off
- `Drives.qml`: Removable drives ("cask handling"): USB sticks, card readers, external disks, as UDisks sees them, less the system's own disks (UDisks' system hint) ...
- `EditorTrust.qml`: The trust gate for the editor's language servers and formatters: the folders the user held TRUST FOLDER on, kept in editortrust.json and handed to ...
- `Emoji.qml`: The glyph register's three tables: emoji (assets/emoji.tsv, built by tools/gen-emoji.py from Unicode's emoji list and CLDR's keywords) and Unicode ...
- `FilePick.qml`: One request to the file picker (services/FilePicker.qml makes it from what ask() was given, and modules/picker/PickerWindow.qml shows it)
- `FilePicker.qml`: THE FILE PICKER: which file to open, or where to save one
- `FilePortal.qml`: Other applications' open and save dialogs in the shell's file picker (files.portal, off by default): the backend of xdg-desktop-portal's file ...
- `Files.qml`: FUEL HANDLING: the shell's own file manager (modules/files)
- `Finder.qml`: What the launcher finds besides the apps (its providers): open windows, files in your home, the exchange rates for a currency conversion, and the web ...
- `FrameTools.qml`: How the tools in the frame show themselves (border.tools): "slots" a lit slot for each in the frame, shining softly at rest "dark" the same slots ...
- `FuelMap.qml`: The fuel map (modules/fuelmap): the workspaces zoomed out to a line of cards, as the bar's fuel cells are a line of them, to pick one from
- `Generator.qml`: The turbine generator: what the machine draws, in watts, read as the plant's electrical output (1 W to the megawatt, so a laptop idles at 6 MWe and a ...
- `GitConsole.qml`: Configuration control, the git console (modules/gitconsole): status, staging, commits, branches and history of one repository
- `GitTrust.qml`: The trust gate for git: what the git console (services/GitConsole) and the channel check (services/ChannelCheck) ask before any git command that ...
- `hardware-survey.py`: The penetrations survey: every port and adapter of this machine, read without root from sysfs (and lspci for the PCI names), printed once as JSON
- `Hardware.qml`: The penetrations survey: what each port and adapter of this machine is and what it can do (modules/hardware)
- `Hypr.qml`: Hyprland state and dispatchers
- `Idle.qml`: The vigilance device: the shell's own idle timeouts (idle.enabled), in place of hypridle
- `IpcQueue.qml`: Messages to another Quickshell of the shell's (the core to an app, an app to the core), over its IPC, one call at a time: two calls made at once ...
- `Journal.qml`: The sequence of events recorder, the live journal (modules/journal): `journalctl --follow --output=json` read into a bounded buffer (JournalModel ...
- `KeepAwake.qml`: Keep awake: holds off the idle timeouts (dimming, locking, sleeping) for a while or until turned off
- `Lamps.qml`: Lamps scripts light on the bar's status block (bar.status.lamps), below the shell's own: a VPN up, a build running, a backup overdue
- `Logging.qml`: Feeds the shell's log (Criticality's Logger: the file, the heartbeat, the watchdog and every Qt message are its part) with the settings and the ...
- `Login.qml`: Which login session this shell is in, and whether a shell has run in it before this one (a restart of the shell, a rebuild that restarts it, a ...
- `Look.qml`: The shell's two looks (appearance.look): the reactor control room, and the plain one, which is modern and quiet and has no theme
- `LookSet.qml`: What a thing on screen may ask about how it is drawn: the same names for both looks, with the reactor's values here and the plain ones laid over them ...
- `Mimic.qml`: The MIMIC PANEL's state: whether the workspace overview is up
- `NetMon.qml`: THE EFFLUENT MONITOR (modules/netmon): what goes out of the plant and comes in, and what of it looks wrong
- `Network.qml`: Summary of the NetworkManager state for the bar lamp and popout
- `NightLight.qml`: Night light: the screen warms toward nightLight.night in the evening and back to nightLight.day in the morning, on the sun's own timetable where you ...
- `NixStore.qml`: The plant room's readings (modules/plantroom): the system's generations, what changed between two of them, the store's size and what garbage ...
- `Notifs.qml`: The notification daemon (org.freedesktop.Notifications) and its records
- `Osk.qml`: The on-screen keyboard's state: whether it's up, which keys it shows, where it floats
- `PdfReader.qml`: RECORDS ROOM, the PDF reader (modules/pdf): what the open document is, and its pages rendered to PNG by poppler's pdftocairo, one page at the width ...
- `Perimeter.qml`: THE PERIMETER: the two feeds the effluent monitor (services/NetMon, modules/netmon) can't read from sockets, followed as they are written, with ...
- `Plant.qml`: The machine, read as a reactor
- `PlateSizes.qml`: The sizes the operator gave the frame's plates by dragging their edges ($XDG_STATE_HOME/criticality/plates.json): per plate key, a width and a height ...
- `Players.qml`: Media players (MPRIS)
- `playlists.py`: The tape deck's playlists: what a music player offers, and playing one
- `Polkit.qml`: The polkit authentication agent: when a program asks the system for something it needs a password for (mounting a disk, pkexec, a printer ...
- `PowerMode.qml`: The power mode, where two things keep one: the power-profiles daemon (what the power supply panel's keys set), and the laptop's firmware (the ACPI ...
- `PowerSwitches.qml`: The power supply panel's ALWAYS-ON USB and TURBO switches
- `Procedures.qml`: PROCEDURES: the text editor (modules/editor)
- `Processes.qml`: EVERY PROCESS, for the processes window (modules/processes): what the fuel channels (services/Channels.qml) show the top eight of, in full
- `Pulse.qml`: The clock for the shell's ambient motion: the core's rings and glow and the battery's charge sweep
- `RackState.qml`: What the apparatus rack remembers ($XDG_STATE_HOME/criticality/apps.json): how its keys are shown (a grid of keys or a list of rows), the order they ...
- `Radiation.qml`: The area radiation monitor: a mock Geiger-Müller tube in the plant (see Plant.qml)
- `Radios.qml`: Bluetooth's power switch, and Blueman's tools where it is installed
- `Reader.qml`: DOCUMENT CONTROL, the Markdown reader (modules/reader): the file it has open, read and written whole through a FileView, what is being made of it ...
- `Recorder.qml`: Screen recording, with wf-recorder: the focused screen, or a region picked with slurp (one window: gpu-screen-recorder, below), optionally with ...
- `Reserved.qml`: The screen edges the frame and the bar keep clear of windows
- `Safety.qml`: The safety record: days since the last unplanned shutdown, for the sign on the plant power panel
- `Scroll.qml`: How far a two-finger scroll on the touchpad moves a list in the shell
- `Session.qml`: The session's ways out
- `ShellApp.qml`: One of the shell's own apps, as ShellApps lists them: its key on the apparatus rack, how it opens, its window and what the shell keeps of it ...
- `ShellApps.qml`: The shell's own apps, each once: what the apparatus rack shows (in its order), what the launcher's commands open, the windows shell.qml makes, the ...
- `ShellJson.qml`: One setting written to shell.json from outside the settings window (the bar dragged to another edge)
- `ShellPlate.qml`: One of the frame's plates, as ShellPlates lists them: what the frame (modules/drawers/ContentWindow.qml) needs to know of it to go through all of its ...
- `ShellPlates.qml`: The frame's plates, each once: what the frame window (modules/drawers/ContentWindow.qml) needs to know to go through all of them at once
- `ShellState.qml`: Shell-wide state and the IPC surface: qs -c criticality ipc call bar toggle qs -c criticality ipc call bar open session (or core, audio, ...) qs -c ...
- `shiftlog-shots.sh`: Pictures for the shift log's work orders (services/ShiftLog.qml)
- `shiftlog-sync.sh`: The git half of the shift log's SYNC (services/ShiftLog.qml): the work orders carried between machines in a file of a git checkout (the shiftlog.sync ...
- `ShiftLog.qml`: The operator's logbook (modules/shiftlog): notes stamped with the time, a page for each day, and the work orders, to-dos hung as tag-out cards
- `Simulator.qml`: The training simulator behind the dashboard's SIMULATOR page: a toy reactor to hold critical while the instructor throws faults at you
- `Sounds.qml`: The panel sounds (assets/sounds, made by tools/gen-sounds.py): everything that makes a noise calls play() here with a sound's name
- `Stacking.qml`: The order the panels came up in
- `StateFile.qml`: One state file of the shell's, a JSON file (or a plain text one) in its state dir ($XDG_STATE_HOME/criticality), read and written by the rules below
- `Storage.qml`: The spent fuel pool: what fills a filesystem
- `Sysmon.qml`: THE PARAMETER DISPLAY, the system monitor (modules/sysmon): every figure the machine gives of its own work, a tab a kind of hardware
- `Tablet.qml`: A convertible's tablet side (tablet.*): - TABLET MODE from the kernel's SW_TABLET_MODE switch (the hinge folded back), read with `libinput ...
- `Time.qml`: The clock: `now`, to the minute, its hours, minutes and seconds as the bar shows them (bar.clock.twentyFourHour), and durations as text
- `Toasts.qml`: Toasts: short status messages, plates that come up out of the bottom frame edge beside the bar and go back down in a few seconds
- `Units.qml`: The systemd units, for the units window (modules/units): every unit the system's manager and the user's own know of, the one picked, its status and ...
- `Updates.qml`: Update status, for a NixOS system built from a flake: how old the flake's inputs are, and whether the system is behind its own source
- `Vault.qml`: The password manager the launcher's :pass looks in: rbw (Bitwarden), pass, gopass or op (1Password's CLI), as launcher.passwords says, else the first ...
- `WakeAlarms.qml`: Wake alarms: times of day that ring (the timer in services/Chrono.qml only counts down)
- `Wallpapers.qml`: The wallpaper: which image is on, or which one flat colour in its place (kept in $XDG_STATE_HOME/criticality/wallpaper.json), and the images there ...
- `Weather.qml`: Outside conditions, from Open-Meteo (no key needed)
- `WindowKeep.qml`: What the shell keeps of one app's window while the window itself comes and goes: it brings it to you, gives it the keyboard as it comes up if its app ...
- `Windows.qml`: The keepers of the apps' windows (WindowKeep.qml), one for each app of services/ShellApps.qml whose window has a title, and what they share: one ...
- `WorldClocks.qml`: The world clocks on the clock panel (modules/chrono/ClockExtras.qml): clock.zones, each { label, tz } with tz a name from the TZ database ...
- `Zoom.qml`: The zoom of each app window, as a browser zooms a page: a factor the window's whole content is laid out at and drawn by (components/AppWindow.qml ...

## components

Drawn parts shared by the modules: plates, text, keys, motion.

- `Actuate.qml`: A drawer or door stroke: drive, catch on the detent, drive home into the stop (Tokens.anim.actuator)
- `AmbientWindow.qml`: A small window laid over the frame window, for something that never stops moving (the bar's core)
- `Anim.qml`: The default motion: a servo move (Tokens.anim.servo)
- `AppFonts.qml`: The fonts an app process loads (shell.qml loads the core's): the symbols Hack has no glyph for, the mathematics and the icons, from where the package ...
- `AppWindow.qml`: THE FRAME of the shell's own windows: a floating window in the shell's colour
- `CAnim.qml`: The default animation of a colour: Tokens.anim.normal on the smooth curve (no overshoot, which would flash)
- `Coast.qml`: Two-finger touchpad scrolling for a Flickable (a ListView, a GridView, a TableView): put one inside it, `Coast { target: list }`
- `ColourWheel.qml`: A hue and saturation wheel: hue round the rim, 0° at the top and clockwise as on a compass, saturation out from the hub
- `CoreView.qml`: The live reactor core from the boot screens: 40 seamless core frames, the graduated dial and the hazard band spinning in opposite directions, and the ...
- `CornerTicks.qml`: Engraved L-ticks in the bottom (and optionally top) corners of a plate, as on the SDDM control board
- `CornerTrigger.qml`: A hot corner: the corner of the frame a drawer lives in, unmarked
- `CutBox.qml`: A box with its corners cut at 45°, the shape of every plate and key on the board
- `Dial.qml`: A 270° instrument dial with its reading under the hub and an engraved legend at the foot
- `Display.qml`: A display window: the smoked glass a clock's digits, a counter or a chart trace sit behind
- `Divider.qml`: A hairline between two things, lying or `vertical`, in the edge colour
- `Drive.qml`: Drives a drawer out and back: `target.reveal` runs 0 (shut) .
- `FoldTile.qml`: A row that opens: what it is and how it stands, and under it, once it is clicked, the controls that set it (the control panel's keep-awake and night ...
- `FrameSlot.qml`: A lit slot machined into the right frame (or, `across`, lying along the top frame), which brings a drawer out when clicked: a strip lit from its ...
- `Geom.qml`: Polygon geometry for the shell's machined shapes: cut-corner boxes, and the drawer plates that come out of the frame
- `Glide.qml`: A smooth run with no detent or knock (Tokens.anim.strokes.slide): for things that follow your hand, like the dashboard's pages under a swipe
- `GlitchHit.qml`: The bar rail's glitch, turned well down, for a plate on the move: enough to catch the eye, not enough to get in the way
- `HazardStripes.qml`: Diagonal hazard striping, as round the SCRAM guard
- `Highlight.js`: Syntax colours for the code in Markdown the shell lays out (Markdown.qml)
- `HoldButton.qml`: Press and hold to confirm (from the SDDM plant-power panel): a bar fills while held; let go early to cancel
- `Icon.qml`: A Material Symbols glyph by ligature name ("volume_up", "wifi", ...)
- `Key.qml`: A hardware push key: a cut-corner cap on a dark skirt, so it stands proud of the panel
- `KeySwitch.qml`: A two-position panel switch: a lit window when on, dark when off
- `Lamp.qml`: An annunciator window in the bar
- `LevelRow.qml`: A level set by hand on one line: an icon, the track and the reading (the control panel's volume, brightness and night warmth)
- `LeverSwitch.qml`: A console toggle on its own tile: what it controls engraved on the left, and on the right a panel toggle switch as it sits on an old control desk: a ...
- `Lift.qml`: Something on the bar that flashes or ticks, drawn in a small window of its own while it does
- `ListRow.qml`: One selectable line in a popout list (networks, devices, sinks)
- `MachinedPlate.qml`: A drawer plate machined out of the frame: braced into it with angled gussets, its far corners cut (one in two steps), a keyed notch along the outer ...
- `Markdown.qml`: Markdown laid out to be read: the assistant's replies, the document reader's pages and the shift log's notes
- `OperatorBadge.qml`: The operator on shift: a hexagonal photo (or their initial), full name from the passwd entry, and the login name as their ID
- `Panel.qml`: A control-board panel: a cut-corner plate (square at the top left, where the coloured tab sits), a wide-tracked title, a dim tag on the right, a pair ...
- `PinchLens.qml`: The glass an app window's content is seen through (components/AppWindow.qml, whose stage goes on its `pane`): a touchpad pinch magnifies the picture ...
- `PlainKey.qml`: Key in the plain look: a flat rounded button, filled with the active colour while it is lit
- `PlainMark.qml`: The round mark at the left of a control in the plain look: its icon on a disc, filled with the active colour while the control is on
- `PlainRing.qml`: The plain look's focus ring: round the control the keyboard is on, clear of it by a little
- `PlainSheet.qml`: The plain look's panel: a rounded sheet with a hairline and a soft shadow, standing clear of the frame
- `PlainSlider.qml`: RodBar in the plain look: a thin track, filled up to a round knob that grows a little under the pointer
- `PlainSwitch.qml`: The plain look's switch: a knob that slides along a track, which fills with the active colour while it is on
- `PlainToggle.qml`: LeverSwitch in the plain look: a tile with a round mark, the name and the state under it
- `Plate.qml`: A dark instrument plate with a 1px edge and two corners cut
- `PlateMenu.qml`: A menu drawn as a plate that rises from the key it belongs to: cut corners, a lit rim, the row under the pointer or the keys lit, the chosen row ...
- `PowerOn.qml`: A display powering on: `target` strikes, drops out, then holds, like a tube warming up
- `PulseReader.qml`: Keeps the shared ambient tick (services/Pulse.qml) going while `on`: put one in whatever steps on Pulse.time, `on` while it shows
- `RailLock.qml`: The lock of a console run out on a rail (Tokens.anim.rail): as it takes its last step home, its leading edge strobes in the accent, a band of light ...
- `Recoil.qml`: The knock when something hits its end stop: `target`'s `axis` property jumps back by `amount`, springs past zero and settles
- `ReflowHold.qml`: A HEAVY PART of an app window held through a resize of it (AppWindow.resizing, windows.holdTextOnResize): the size it is laid out at (`laidWidth` ...
- `RodBar.qml`: A segmented bar, like the rod-withdrawal track on the boot screens
- `SecondsReader.qml`: Has the shell's clock (services/Time.qml) go by the second while `on`: put one beside whatever shows Time.seconds, `on` while it can be seen
- `SlotTag.qml`: A tiny plate out of the right frame beside a FrameSlot (down out of the top frame under one lying `across` it), with a symbol for what the slot ...
- `Tear.qml`: A display coming on with its scan out of step: for a few frames a band or two of `target` is drawn a few px to one side (a tear), with a thin line of ...
- `TextScroll.qml`: Wheel and touchpad scrolling for a single-line text field: put one inside a TextInput or TextField
- `TextSearch.qml`: A search of the contents of the files under a folder, drawing nothing: the editor's search panel and the file manager's both run theirs here
- `Tile.qml`: The ground a control or a group of them stands on: a cut-corner plate lit by its lamp, or in the plain look a rounded tile, tinted while it is itself ...
- `TileMark.qml`: The icon at the left end of a row on its Tile: lit by the row's lamp, or in the plain look on a round mark (PlainMark)
- `TouchSwipe.qml`: A one-finger stroke on a touchscreen, watched without taking the touch: whatever lies under it (a slot's click, a list's flick, a key) still gets the ...
- `Txt.qml`: Text in the control-room face
- `VimEdit.js`: Basic Vim editing for the shell's text fields (windows.vimFields), over whatever text a host hands it: normal, insert and visual modes, the motions h ...
- `VimField.qml`: Basic Vim editing for a text field, with windows.vimFields on: put one inside a TextInput, TextField or TextEdit, give it an id and give the field ...
- `WindowShape.qml`: A window's outline for Hyprland: the cut-corner plate the window is drawn as (a CutBox, a Panel's `plate`), given to the hyprshapes Hyprland plugin ...
- `ZoomReadout.qml`: The zoom readout of an app window: how far it is zoomed ("125%"), lit on a small display over the window's top right corner while the zoom changes ...

## modules

What is on screen, a directory to a panel, window or part of the frame.

### modules/annunciator

- `AlarmHistory.qml`: ALARM HISTORY: the annunciator's record, and the logs behind it, in a window of its own

### modules/apps

- `Apparatus.qml`: The apparatus rack: every one of the shell's own apps and instruments as a big key on a plate driven out of a corner of the frame
- `AppRack.qml`: The apparatus: every one of the shell's own apps and instruments, as the rack (Apparatus.qml) and the launcher's APPARATUS tab show them, which ones ...
- `RackKeys.qml`: The apparatus keys (an AppRack's), `columns` to a row, as the rack's plate and the launcher's APPARATUS tab show them: a big key each, the picked one ...

### modules/assistant

- `AssistantPane.qml`: The assistant's pane: Claude (services/Assistant.qml, through the Claude Code CLI and its sign-in), as the plate out of the frame shows it ...
- `AssistantPlate.qml`: The assistant: a tall plate driven out of the right side of the frame, with Claude on it (AssistantPane.qml is what it shows: the two tabs, the ...
- `AssistantWindow.qml`: THE ASSISTANT in a window of its own (AssistantPane.qml is what it shows, as the plate out of the frame does): Claude where a window can go, on any ...

### modules/background

- `Core.qml`: The live wallpaper (wallpaper.live): the reactor core seen from above, filling the background
- `Wallpaper.qml`: The wallpaper, on the background layer of every screen, cropped to fill it, or one flat colour in its place

### modules/bar

- `ActiveWindow.qml`: The focused window's app, written up the bar like a panel legend in teal capitals, reading bottom to top
- `Bar.qml`: The bar
- `BatteryRod.qml`: The battery as a fuel rod: a column of cells that empties top-down, with the percentage under it
- `Clock.qml`: The shift clock, stacked to fit the bar: 7-segment hours over minutes in the accent, seconds in the hazard colour, lit behind a dark display window ...
- `CoreLogo.qml`: The reactor, live: rings spin faster as CPU load rises, and the core SCRAMs (dims, red trefoil) if the CPU runs past the temperature limit
- `FitTxt.qml`: A legend that has to fit across the bar
- `OutputMeter.qml`: The generator's wattmeter: what the machine draws, as the plant's output in MWe (a megawatt to the watt; services/Generator.qml)
- `Scram.qml`: The SCRAM button, as on the SDDM board (GuardedScram): a red mushroom button on a hazard-striped plate under a hinged clear guard, sized to the bar
- `ScramConfirm.qml`: The last word before a SCRAM from the bar's guarded button: a small confirm plate over a dimmed screen
- `StatusLamps.qml`: The annunciator: one window per status, dark when normal and lit when something needs a look
- `Tray.qml`: System tray
- `Workspaces.qml`: Workspaces as fuel assemblies: a column of hex cells on a plate

### modules/bay

- `ServiceBay.qml`: The service bay (border.tools "bay"): the tools that otherwise each have a lit slot in the right frame (event log, assistant, level gauges ...

### modules/calculator

- `Calculator.qml`: The calculator: a small plate driven out of the right side of the frame below the gauges, with a display and a keypad

### modules/cheatsheet

- `Cheatsheet.qml`: OPERATING PROCEDURES: the keybind and gesture cheatsheet, as the laminated card of key controls taped up beside a control desk

### modules/chrono

- `Chronometer.qml`: The chronometer: a timer and a stopwatch on a plate driven out of the right side of the frame, from a lit slot below the calculator's
- `ClockExtras.qml`: The lower half of the clock panel: the world clocks (clock.zones, from services/WorldClocks.qml) and the wake alarms (services/WakeAlarms.qml)

### modules/controls

- `Controls.qml`: The control panel: a plate driven out of a corner of the frame, with the quick switches (Wi-Fi, Bluetooth, microphone, airplane mode) as console ...

### modules/dashboard

- `ArtWindow.qml`: Cover art behind a cut-corner monitor bezel, with faint scanlines
- `Board.qml`: The dashboard's face: a selector along the top (a hex-nut rotary switch, latching keys, and a carriage that runs along a rail to the chosen one) ...
- `Dashboard.qml`: The auxiliary console: a machined plate lowered out of the top of the frame, holding six pages behind a selector (dashboard, media, performance ...
- `FitTxt.qml`: A legend for a place of fixed width
- `MediaPage.qml`: MEDIA: the tape deck
- `OperatorPage.qml`: OPERATOR: the person on shift, as a plant's personnel record would have them, and the station they're at
- `OverviewCore.qml`: The dashboard's core, turning in a small window of its own
- `OverviewPage.qml`: DASHBOARD: the shift at a glance
- `PerformancePage.qml`: PERFORMANCE: the instrumentation board
- `SimulatorPage.qml`: SIMULATOR: the training simulator (services/Simulator.qml)
- `TapeReel.qml`: One reel of a tape deck: a hex hub, three spoke windows cut in the flange, and the pack of tape wound on it
- `TerminalTray.qml`: The terminal tray's face: a shell behind glass (the plugin's Terminal: a pty, libvterm's screen, drawn as a grid), under a strip that names it
- `VuMeter.qml`: A VU meter, drawn like the real thing but lit like the rest of the board
- `WeatherPage.qml`: WEATHER: environmental monitoring outside the containment building

### modules/diff

- `DiffPane.qml`: THE CHANNEL CHECK: two files side by side, as two redundant channels are read against each other, the lines that disagree lit and the words that ...
- `DiffRow.qml`: One row of the channel check (DiffPane.qml): a line of each side, or in the unified view one line of either, with its number, its tint (red taken ...
- `DiffWindow.qml`: THE CHANNEL CHECK in a window of its own (DiffPane.qml is what it shows): two files, or a file and a git revision of it, side by side

### modules/displays

- `DisplaysPane.qml`: THE DISPLAYS: the screens Hyprland drives, in a window (services/Displays)
- `DisplaysWindow.qml`: THE DISPLAYS in a window of its own (DisplaysPane.qml is what it shows; the settings window shows the same as a page)

### modules/drawers

- `ContentWindow.qml`: One full-screen, click-through layer per screen
- `Drawers.qml`: One frame + bar per screen
- `Exclusions.qml`: The frame is drawn by a window that ignores exclusive zones (so it can sit over everything), so tiny invisible windows on each edge reserve the space ...
- `Frame.qml`: The screen border: solid black outside an inner rectangle with its corners cut at 45° (border.rounding is the cut), a hairline along the inner edge ...
- `PlateGrips.qml`: The grips along a plate's free edges, for a plate whose entry in services/ShellPlates.qml gives `sizing`: the pointer over one shows a resize cursor ...
- `SpecialSign.qml`: An open special workspace with nothing on it shows the workspace under it, so it's easy to forget you're still in it
- `WheelAway.qml`: The wheel's half of a click away: under every plate of the frame, a wheel beside them all while the frame holds its focus grab (the launcher out, a ...

### modules/editor

- `CodeBuffer.qml`: One open file in the editor (EditorPane makes one per tab): the text on display glass, with the line numbers and fault marks down its gutter
- `CompletionList.qml`: The language server's completions for the word at the cursor, on a plate under it (over it, near the bottom of the view): what kind each is, its name ...
- `EditorBench.qml`: The procedures bench: the editor (EditorPane, the one there is) on a wide plate slid out from under the assistant plate's free edge, the assistant's ...
- `EditorDepot.qml`: Where the one editor lives (shell.qml loads this the first time the editor is wanted, and keeps it)
- `EditorPane.qml`: PROCEDURES: the text editor itself (EditorDepot keeps the one there is; the window and the bench show it)
- `EditorSeat.qml`: Where a host (the window, the bench, the assistant's window) puts the editor
- `EditorWindow.qml`: PROCEDURES, the text editor, in a window of its own (EditorPane.qml is what it shows; it sits here while the window holds it)
- `FaultList.qml`: The faults the language server finds in the file shown, in a list under the text (Ctrl+Shift+M, or Faults in the VIEW menu): errors, warnings and ...
- `FileTree.qml`: The editor's file tree: the project folder (Procedures.root) down the left, folders opened in place
- `FindBar.qml`: Find (Ctrl+F), find and replace (Ctrl+H) and go to a line (Ctrl+G), over the text shown
- `HoverCard.qml`: What is under the pointer (a rest on it) or the cursor (Ctrl+I, Vim's K, and F8 as it lands on a fault): the faults there first, each with its ...
- `HoverDoc.qml`: What a word is, on the hover card: Markdown laid out to be read in a small place
- `JobStrip.qml`: The file job of the editor's tree, a line under it while the editor is a process of its own: Fuel handling's header, which has the same keys, sees ...
- `PromptStrip.qml`: The editor's questions, along its foot (Fuel handling's prompt strip): rename, newfile, mkdir a name or a path to type delete for good, held close ...
- `python_docs.py`: What Python itself says of a name of its standard library, for the editor's hover card (plugin/src/pythondocs.h)
- `SearchPanel.qml`: The editor's search across the files of the project folder (Ctrl+Shift+F), down the left where the file tree is: a query with Aa, .* and \b as in ...
- `StatusStrip.qml`: The strip under the text: on the left the fault on the cursor's line (or what is wrong with the file: read only, changed on disk, gone; or with its ...
- `TabStrip.qml`: The editor's open files, as tabs along the top of the text: the one shown is lit, an orange dot marks unsaved edits and a struck name a file gone ...
- `TermBuffer.qml`: A tab with an editor of the user's own in it (editor.engine: "nvim", "vim" or a command): the plugin's Terminal running it on the file, in the ...
- `TrustLine.qml`: The slim line over the text while the file's folder is not trusted (services/EditorTrust), or is but files its tools would read lie in an untrusted ...
- `VimKeys.js`: Vim's keys for the editor's text (editor.vim): the modes, counts, registers, motions, operators, text objects, searches, marks, the dot and the  ...
- `VimLine.qml`: Vim's command line (editor.vim), under the text: the : line and the / and ? searches as they are typed, with the caret where the keys put it, and for ...

### modules/emoji

- `EmojiPicker.qml`: The glyph register: an emoji and Unicode symbol picker on a plate driven up out of the bottom frame, where the launcher comes out

### modules/files

- `ClashPrompt.qml`: The question a copy, a move or a restore asks when the name it is about to use is taken (FileOps.question): both sides shown, and what to do
- `FileActions.qml`: Everything the file manager can do, in one table: the keys, the right- click menu, the header's buttons and the key legend all read it, so a menu row ...
- `FileHits.qml`: A pane's search inside files (Ctrl+Alt+F), over its listing: the pane's search field is the query, and the lines of the files here and under that ...
- `FilePane.qml`: One directory in the fuel handling window (FilesPane.qml has two): the path along the top (PathBar.qml), and what is in the directory as a list ...
- `FileProps.qml`: PROPERTIES of what is picked (Alt+Enter, i with vim keys): for one thing its kind, where a link points, its size (a folder's is counted in the ...
- `FilesDeck.qml`: The sample deck, at the foot of the places while the file under the cursor of the pane the keys are in is a sound or a video: its name, and for a ...
- `FilesJobs.qml`: The file manager's jobs that ended (the JOBS key), newest first, each with the items it could not do and why
- `FilesLegend.qml`: The key legend (F1): every key FileActions' table has, by group, with the vim one beside the plain one when those are on
- `FilesMenu.qml`: The file manager's menu: on a right click, a long press, the Menu key or Shift+F10 (m with vim keys), on a file, a folder, several picked, the ...
- `FilesMenuBar.qml`: The file manager's menu bar, as the editor's: it slides out to the right of the header's menu key (FilesPane.qml)
- `FilesPane.qml`: FUEL HANDLING: the shell's file manager (services/Files)
- `FilesPlaces.qml`: The PLACES down the left of the file manager (FilesPane.qml) and of the file picker (modules/picker/PickerPane.qml): the station (home, the trash ...
- `FilesPreview.qml`: The preview, at the foot of the places over the sample deck, of the file under the cursor of the pane the keys are in: an image scaled down as it is ...
- `FilesSettings.qml`: The file manager's own settings (Settings… in its EDIT menu, Ctrl+comma): every `files.` key the settings window has, with that window's controls ...
- `FilesSheet.qml`: A sheet laid over the directories of the file manager or the file picker (the station's places, the settings): a plate with a name, a key to put it ...
- `FilesStorage.qml`: The disks, under the places while the terminal is docked (the room beside it is otherwise bare): first the disk the folder shown is on, read out ...
- `FilesTerminal.qml`: The terminal docked under the directories, Dolphin's way: F4 (or Ctrl+`, VS Code's key, or Ctrl+T) slides it up, started in the folder the active ...
- `FilesWindow.qml`: FUEL HANDLING in a window of its own (FilesPane.qml is what it shows)
- `MenuAct.qml`: One row of the file manager's menu (FilesMenu.qml): an Action that carries the key it is written with, its icon and what it does
- `OpenWith.qml`: OPEN WITH (Shift+Enter, o with vim keys): the shell's own PDF reader (for a PDF), its own editor (when it is on) and, for a Markdown file, its reader ...
- `PathBar.qml`: The bar along the top of a directory (FilePane.qml): back and forward, the path as crumbs to click or a field to type into, and the search field
- `SideEdge.qml`: The edge between the places and what is beside them (the file manager's and the file picker's): dragged, it makes the places wider or narrower, and a ...
- `StationEditor.qml`: THE STATION's places (the plus beside its name in FilesPlaces.qml): which folders are there, what each is called and in what order
- `SwipeNav.qml`: Two fingers across the touchpad, over a directory (FilePane.qml): to the right goes back, to the left forward, one step a swipe however long it runs

### modules/fuelmap

- `FuelMapWindow.qml`: FUEL MAP: the workspaces zoomed out to a line of cards on the screen it was opened on, as the bar's fuel cells are a line of them

### modules/gitconsole

- `GitConsolePane.qml`: CONFIGURATION CONTROL: one repository's changes, branches and history, as a plant keeps every change to its design under control (services/GitConsole)
- `GitConsoleWindow.qml`: CONFIGURATION CONTROL, the git console, in a window of its own (GitConsolePane.qml is what it shows): one repository's changes, branches and history
- `TrustPlacard.qml`: The hold placard over CONFIGURATION CONTROL while a repository is held (services/GitTrust): it names programs of its own, git would run them on a ...

### modules/grapher

- `Editor.js`: A line of mathematics as it is typed: kept as it is written on paper, not as a string
- `Grapher.qml`: GRAPHING CALCULATOR: the calculator's graph paper, in a window of its own (the graph key in the calculator's header, or `criticality-shell ipc call ...
- `MathField.qml`: A line of mathematics, typed where it is set: the cursor moves through the fraction, the power and the root themselves (Editor.js)
- `Maths.js`: The graphing calculator's mathematics: reading a line and working it out
- `Plot.qml`: The graph paper: a grid that picks its own steps, the axes, and every line of the sheet that draws

### modules/hardware

- `HardwarePane.qml`: THE PENETRATIONS: each port and adapter of the machine, as the lines through a containment wall are listed, and what it can do (services/Hardware)
- `HardwareWindow.qml`: THE PENETRATIONS in a window of their own (HardwarePane.qml is what it shows): each port of the machine and what it can do

### modules/idle

- `Vigilance.qml`: The vigilance device (services/Idle.qml): nobody has touched the console for a while, so a plate comes down on every screen and counts to the lock

### modules/journal

- `JournalPane.qml`: THE SEQUENCE OF EVENTS: the journal, live (services/Journal), a line a row: its time, its unit, its priority as the colour of the band down its left ...
- `JournalWindow.qml`: THE SEQUENCE OF EVENTS in a window of its own (JournalPane.qml is what it shows): the journal, live

### modules/launcher

- `ColourChooser.qml`: The colour selector behind `:wallpaper colour`: a hue and saturation wheel, a level rod beside it, and what they come to: the colour next to the one ...
- `CommandDeck.qml`: The launcher's commands: a line starting with ":" lists them, and a command's name opens its own view
- `Convert.js`: The launcher's quick answers: a sum worked out (by the graphing calculator's mathematics), and a conversion between units or currencies
- `Launcher.qml`: Launch control: a plate driven up out of the bottom of the frame with a search line and the installed applications

### modules/lock

- `Auth.qml`: The passkey and its check against PAM
- `BlastDoors.qml`: Containment doors: two plates that slide in from the top and bottom and meet across the middle of the screen, hazard-striped along the seam
- `Console.qml`: OPERATOR CONSOLE: the shift clock, who's on shift, the passkey field and an annunciator row, as on the greeter
- `CorePanel.qml`: CORE MONITOR beside the console: the plant keeps running while the operator is away
- `Lock.qml`: SEAL CONTAINMENT: the lock screen
- `LockSurface.qml`: One screen of the lock
- `Passkey.qml`: The passkey field from the greeter: every character loads one fuel rod
- `SessionDoors.qml`: The containment doors on the way out: shutting down or logging out (Session.depart), they shut over every screen, and the command runs once they have ...

### modules/mimic

- `MimicPanel.qml`: MIMIC PANEL: every workspace as a board, the way a plant's mimic diagram shows every line at once

### modules/netmon

- `NetMonPane.qml`: THE EFFLUENT MONITOR (services/NetMon): the machine's network traffic, and the marks on what looks suspicious
- `NetMonWindow.qml`: THE EFFLUENT MONITOR in a window of its own (NetMonPane.qml is what it shows)

### modules/notifications

- `Card.qml`: One notification as an annunciator card: a lamp strip down the left in the urgency's colour (critical: red, under a band of hazard striping), the app ...
- `Log.qml`: The event log: a tall plate driven out of the top right corner of the frame, joined to the top edge as well as the side, with every notification on ...
- `Popups.qml`: Notification popups: cards that slide out of the right frame edge at the top right of the focused screen, newest on top, and slide back into it when ...

### modules/osd

- `Osd.qml`: The level gauges: a plate driven out of the right side of the frame with the output volume and the screen backlight as vertical rod tracks, like the ...

### modules/osk

- `Keyboard.qml`: MANUAL INPUT: the on-screen keyboard, a key panel floating over the windows (nothing is pushed out of its way)
- `Swipe.js`: Swipe typing: which word a finger's path over the letter keys spells

### modules/pdf

- `PdfPane.qml`: RECORDS ROOM: a PDF on a light table, its pages one under another (services/PdfReader)
- `PdfWindow.qml`: RECORDS ROOM in a window of its own (PdfPane.qml is what it shows): the PDF reader

### modules/picker

- `PickerPane.qml`: What the file picker shows for a request (services/FilePick.qml): the file manager's own places, preview and directory (modules/files), and under ...
- `PickerTrash.qml`: The trash, from the file picker: what is picked goes there as in the file manager, can be fetched back while that was the last job, and is never what ...
- `PickerWindow.qml`: THE FILE PICKER's window, one for each request out (services/ FilePicker.qml; PickerPane.qml is what it shows)

### modules/planner

- `PlannerPane.qml`: THE SHIFT CALENDAR, what its window shows (PlannerWindow.qml): the month on the left, each day showing what is logged on it, and the picked day's ...
- `PlannerWindow.qml`: THE SHIFT CALENDAR in a window of its own (PlannerPane.qml is what it shows): the month, the picked day's entries and the subscribed calendars

### modules/plantroom

- `PlantPane.qml`: THE PLANT ROOM: the NixOS system behind the update lamp, in a window (services/NixStore.qml, services/Updates.qml)
- `PlantRoom.qml`: THE PLANT ROOM in a window of its own (PlantPane.qml is what it shows; the settings window shows the same as a page)

### modules/polkit

- `AuthPlate.qml`: TWO-KEY AUTHORISATION: the polkit agent's plate (services/Polkit.qml)

### modules/popouts

- `AlarmPanel.qml`: ANNUNCIATOR: the alarm board (services/Alarms.qml)
- `AudioPanel.qml`: AUDIO: output and input levels as rod tracks (drag, click or scroll), live peak meters, mute switches, a switch for the shell's own sounds, a mixer ...
- `BarMenu.qml`: The bar's own menu: a right click on the bar, anywhere but on a tray item or a status lamp, opens it at the pointer
- `BatteryPanel.qml`: POWER SUPPLY: the battery and the generator on one panel
- `BluetoothPanel.qml`: BLUETOOTH: adapter power, a scan switch, and devices (connected first, then paired, then the rest)
- `CalendarPanel.qml`: SHIFT CALENDAR: the full shift clock on top (as on the SDDM console), then a month grid
- `ChannelsList.qml`: The fuel channels' list: the processes carrying the load (services/Channels.qml), heaviest first, each with its power (CPU, 100% a whole core, as top ...
- `ChannelsPanel.qml`: FUEL CHANNELS on a panel of its own (`ipc call bar open channels`); the dashboard's performance page shows the same list on its tray
- `CoreMonitor.qml`: CORE MONITOR: the machine read as a reactor (see services/Plant.qml)
- `DrivesPanel.qml`: CASK HANDLING: the removable drives (services/Drives.qml)
- `KbLayoutPanel.qml`: KEYBOARD: the active layout
- `LampsPanel.qml`: AUXILIARY LAMPS: the lamps scripts have lit on the bar (services/Lamps.qml), each with what it says and since when
- `NetworkPanel.qml`: NETWORK ("grid tie"): wired link, the Wi-Fi switch, and nearby networks by signal
- `NotifPanel.qml`: EVENTS: the notification lamp's glance
- `Popouts.qml`: The popout drawer
- `SessionPanel.qml`: PLANT POWER CONTROL: every action is hold-to-confirm, as on the SDDM board, so a stray click can't shut the plant down
- `TrayMenu.qml`: A tray item's menu, drawn in the panel style
- `UpdatePanel.qml`: UPDATES: whether the running NixOS system is behind its flake, and how old the flake's inputs are (services/Updates.qml)
- `WindowPanel.qml`: ACTIVE LOAD: what's on the focused window, and keys to act on it: float, pin, fullscreen, move to a workspace, close

### modules/processes

- `ProcessesPane.qml`: EVERY PROCESS (services/Processes): the fuel channels' list in full
- `ProcessesWindow.qml`: EVERY PROCESS in a window of its own (ProcessesPane.qml is what it shows)

### modules/radios

- `BluetoothPane.qml`: BLUETOOTH SETTINGS: what the Bluetooth popout leaves out, in a window of its own
- `BluetoothWindow.qml`: BLUETOOTH SETTINGS in a window of its own (BluetoothPane.qml is what it shows; the settings window shows the same as a page)
- `NetworkPane.qml`: NETWORK SETTINGS: what the network popout leaves out, in a window of its own
- `NetworkWindow.qml`: NETWORK SETTINGS in a window of its own (NetworkPane.qml is what it shows; the settings window shows the same as a page)
- `Nm.qml`: NetworkManager as nmcli reports it, for the network window: devices with their addresses, and the saved connection profiles

### modules/reader

- `ReaderPane.qml`: DOCUMENT CONTROL: a Markdown file, laid out as the assistant lays out its replies (components/Markdown.qml), under a header with the file's name and ...
- `ReaderWindow.qml`: DOCUMENT CONTROL, the Markdown reader, in a window of its own (ReaderPane.qml is what it shows)

### modules/rig

- `RigProbe.qml`: A test hook for the rig (tools/rig), not a feature

### modules/settings

- `AllTable.qml`: Every setting in one table view: its key, its value, its default and the page it lives on
- `BrowseKey.qml`: A key beside a field that takes a path: it asks the file picker (services/FilePicker.qml) instead
- `FieldRow.qml`: One setting: its name at the left, the control that sets it at the right (which control is the field's `kind`: see Schema)
- `FocusRing.qml`: The focus indicator: a teal outline round whichever control the keyboard is on
- `ListEditor.qml`: A list of words (or whole numbers): a list view with the picked row highlighted, keys to take it out or move it, and a line to add another
- `MapEditor.qml`: A table of names to words (tools.keyNames): a table view under a header, the picked row highlighted and loaded into the fields below, where it is ...
- `OutlineTree.qml`: shell.json as a tree view: a branch to each object in it, a leaf to each key with its value, the ones off their default in amber
- `PaneHeader.qml`: The header an app window of menus wears (the editor's and the file manager's are this one): the core and the menu key at the top left, the menu bar ...
- `RecordsEditor.qml`: A list of objects edited as rows of fields, one field to a column (calendar.subscriptions: name, URL, colour), so nobody types JSON
- `Schema.qml`: What the settings window shows: a field for every key of config/Config.qml, with the control it is set by and a line on what it does
- `SchemeEditor.qml`: The scheme editor: the settings window's Appearance › Colours page
- `SetButton.qml`: A push button: a cut-corner key with a legend, and an icon if it has one
- `SetCheck.qml`: A checkbox: a square window, ticked when on
- `SetCombo.qml`: A combo box
- `SetField.qml`: A text field
- `SetGroup.qml`: A group box: a frame round related controls, its name engraved in a gap in the top edge
- `SetKnob.qml`: A dial: a knob with a pointer, in a ring of ticks that lights up to where it points
- `SetMenu.qml`: A menu: for the menu bar, and for a context menu (popup())
- `SetMenuBar.qml`: The menu bar: a row of SetMenus, opened by a click (or Alt and the arrows once one is open)
- `SetMenuSeparator.qml`: The rule between two groups of rows in a SetMenu
- `SetProgress.qml`: A progress bar: a row of cells, lit as far as it has got
- `SetRadio.qml`: A radio button: a round lamp, one lit to a group
- `SetScrollBar.qml`: A scroll bar: a slim rail, its slider lit while it is held
- `SetSlider.qml`: A slider: a block on a slotted rail, the part behind it lit
- `SetSpin.qml`: A spin box: a number on glass with up and down keys
- `SetSplit.qml`: A splitter: panes side by side (or stacked), the dividers between them dragged to give one more room
- `SetSwitch.qml`: A toggle switch: a slide in a slot, with a lamp that is lit while on
- `SetTabBar.qml`: A tab bar: SetTabButtons in a row, or (`vertical`) in a column down the side of the window
- `SetTabButton.qml`: A tab
- `SettingsWindow.qml`: SETTINGS: every key of shell.json in a window of its own (a normal window, which the compositor tiles or floats as it does any other)
- `SetTip.qml`: A tooltip: a small plate under the pointer's control
- `SetToolButton.qml`: A tool button: a small icon key for a toolbar
- `SoundMapEditor.qml`: The settings window's Sounds › Your sounds page: every sound the shell plays, a row each (SoundMapRow): its key (the files in assets/sounds, and the ...
- `SoundMapRow.qml`: A row of the Your sounds page (SoundMapEditor): a key to hear the sound, its name, the file it plays, a key to look for a file on disk and one back ...
- `Store.qml`: The settings window's copy of shell.json

### modules/shiftlog

- `ClearTime.qml`: The foot of a cleared card's report, at its right end: TIME TO CLEAR, how long the work itself took (the order's `spent`, free text), beside the time ...
- `ShiftLogPane.qml`: THE SHIFT LOG: the operator's logbook and the work orders (services/ShiftLog)
- `ShiftLogWindow.qml`: THE SHIFT LOG in a window of its own (ShiftLogPane.qml is what it shows)

### modules/shutter

- `Exposure.qml`: One screen under the shutter: the frozen copy of the screen, and over it the sight
- `HeadChip.qml`: A small chip in the darkroom's header: a glyph and a word, lit under the pointer (KEYS, which only shows a card, and the key to and from fullscreen)
- `Preview.qml`: The darkroom: a shot just taken, held up on a plate before anything is done with it
- `Shutter.qml`: Freeze-frame screenshots
- `TextBoxMark.qml`: The sign on the darkroom's text box key: a dotted square with Aa in it

### modules/simulator

- `SimWindow.qml`: One window of the simulator's own annunciator, styled after the shell's: dark when normal, lit in its colour when its condition holds, and flashing ...

### modules/storage

- `StoragePane.qml`: THE SPENT FUEL POOL: what fills a filesystem (services/Storage)
- `StorageWindow.qml`: THE SPENT FUEL POOL in a window of its own (StoragePane.qml is what it shows): what fills a filesystem

### modules/switcher

- `Switcher.qml`: WINDOW CONTROL: the Alt+Tab plate

### modules/sysmon

- `SysmonPane.qml`: THE PARAMETER DISPLAY: the machine's own figures of its work (services/Sysmon), a tab a kind of hardware
- `SysmonPlate.qml`: One plate of the parameter display (a SystemPlate of the plugin's SystemMonitor): its name, its chart with what each line was under the pointer, and ...
- `SysmonRow.qml`: A row of a plate of the parameter display: a label and its value, or the cells of a table, over a bar as long as the share it is of its whole
- `SysmonWindow.qml`: THE PARAMETER DISPLAY in a window of its own (SysmonPane.qml is what it shows): the system monitor

### modules/toasts

- `ToastStack.qml`: The toasts (services/Toasts.qml): small plates that come up out of the bottom frame edge beside the bar, newer ones stacking above, and go back down ...

### modules/tools

- `ArchiveWindow.qml`: THE ARCHIVE: every picture under the pictures directory (xdg PICTURES, or ~/Pictures; subfolders too, hidden ones left out), the screenshots ...
- `ConverterWindow.qml`: The converter: a value in units, or a time across time zones
- `HashWindow.qml`: The checksum window: the MD5, SHA-1, SHA-256 and SHA-512 sums of a text typed or pasted here, or of a file (its path typed, or the file dropped on ...
- `Instruments.qml`: The tool rack's later instruments, and what they share: QR READ a region picked with slurp, shot with grim, read by zbarimg QR MAKE the clipboard's ...
- `InstrumentWindows.qml`: The windows of the tool rack's later instruments (Instruments.qml): each made only while it is out, so none costs anything put away
- `Lens.qml`: The ruler and the magnifier: an overlay on the focused screen
- `Measures.js`: The converter's units (modules/tools/ConverterWindow.qml), by family: each unit its key, its name and how many of the family's base unit it is, by ...
- `MediaPicker.qml`: The trimmers' list of files (TrimWindow, SoundTrimWindow): the files of some kinds found in some places, newest first, under a line that takes a path ...
- `QrWindow.qml`: The QR window: the text a QR READ found (COPY, and OPEN for a link), or the code QR MAKE drew from the clipboard, large enough to scan off the screen ...
- `RegexWindow.qml`: The regex tester: a regular expression (JavaScript's kind: the shell's own) tried on a text as either is typed
- `ScratchWindow.qml`: The scratch pad: a text turned to or from base64 and URL encoding, or a piece of JSON laid out or packed (Instruments.convert)
- `SoundTrimDeck.qml`: The sound trimmer's deck (SoundTrimWindow.qml): a sound file's waveform with a handle at each end
- `SoundTrimLevel.qml`: The sound trimmer's volume slide (SoundTrimDeck.qml): a fader standing beside the waveform, its cap at the top for the sound's own level and at the ...
- `SoundTrimPlayer.qml`: The sound trimmer's player (SoundTrimDeck.qml)
- `SoundTrimWindow.qml`: THE SOUND TRIMMER: a sound file with its two ends cut off, and spans cut out of the middle if wanted
- `Toolbox.qml`: The tool rack: a plate that floats up in the middle of the screen with the desk's small instruments on it, a key each: 1 SCREENSHOT the frozen ...
- `TrimDeck.qml`: The trimmer's deck (TrimWindow.qml): the video, a strip of its frames with a handle at each end, and the keys
- `TrimWindow.qml`: TRIM VIDEO, the video trimmer: a video with its two ends cut off

### modules/units

- `UnitsPane.qml`: THE UNITS: systemd's units, the system's and the user's own (services/Units), so a SAFETY SYSTEM FAULT can be seen to from where it is named
- `UnitsWindow.qml`: THE UNITS in a window of its own (UnitsPane.qml is what it shows)

## apps

Roots of app processes: an app as a Quickshell instance of its own (docs/dev/app-processes.md).

### apps/common

- `FilePicker.qml`: The file picker as an app process has it, in place of services/FilePicker.qml, and asked in the same way (its head says how): the core shows its own ...
- `Hypr.qml`: Hyprland as an app process needs it, in place of services/Hypr.qml: its own window, and nothing sent
- `Pulse.qml`: The clock of the ambient motion in an app process, in place of services/Pulse.qml: the core's rings in a window's header (CoreView) at the same rate
- `ShellApps.qml`: The apps as an app process has them, in place of services/ShellApps.qml: itself, and no other
- `ShellJson.qml`: A setting changed from an app process, in place of services/ShellJson.qml: the core writes shell.json, the only one that does, and the change comes ...
- `Toasts.qml`: Toasts raised in an app process, in place of services/Toasts.qml: handed to the core, on whose frame they show
- `Wallpapers.qml`: No wallpaper, in place of services/Wallpapers.qml: an app process draws none, and the scheme made from the image on show (services/Colours.qml) is ...
- `WindowKeep.qml`: What an app process keeps of its window, in place of services/WindowKeep.qml: the size the core gave for it to open at, and the window's own size ...
- `Windows.qml`: The keeper of an app process's one window, in place of services/Windows.qml, whose keepers (and their file) are the core's

### apps/editor

- `shell.qml`: PROCEDURES AS A PROCESS OF ITS OWN (editor.ownProcess): the text editor's window and the one editor in it, which holds the open files, their recovery ...

### apps/grapher

- `shell.qml`: THE GRAPHER AS A PROCESS OF ITS OWN: what the ground for app processes is tried on (check_app_process.py)

## plugin

The C++ QML module `Criticality`: what QML should not compute.

### plugin/src

- `appcatalogue.h`: The launcher's search over the installed applications (services/Apps.qml owns the one there is; LauncherModel reads it)
- `appline.h`: What ties an app that runs as a process of its own to the core that started it, as far as QML can't see it (services/CoreLink.qml and ...
- `arcgauge.h`: 270° analogue gauge, as on the SDDM core monitor: a track, an amber warn band, a glowing value arc, ticks and a needle
- `audiometer.h`: What the speakers are playing, measured: a PipeWire capture of the default output's monitor, read only while `active` (the stream exists only then ...
- `childprocess.h`: What the text editor's helper processes (language servers, formatters) share: the environment they get, a death tied to the shell's, and how their ...
- `codeassist.h`: One editor buffer's link to its language server and formatter
- `codedocument.h`: One buffer of the text editor: the file behind a QML TextEdit
- `codefiles.h`: What the text editor needs to know about a file before it opens it: is it there, is it text, can it be written, what language is it, and which ...
- `codegutter.h`: The text editor's gutter: line numbers, the worst fault on each line (a lamp in the severity's colour) and a tint behind the current line, for the ...
- `codehighlighter.h`: The editor's highlighter: KSyntaxHighlighting's parser, coloured from the shell's scheme instead of a KDE theme
- `codehover.h`: One buffer's question "what is this word" (internal to CodeAssist): the language server and the shell's own docs (worddocs.h, pythondocs.h) asked ...
- `codemarks.h`: The marks laid under the editor's text: find matches as a filled box and faults (a language server's diagnostics) as a wavy line in the severity's ...
- `compiledqml.h`: The module's plugin, written out (Qt would generate one) for the sake of one more job as it is loaded: giving Qt the shell's QML and JS files ...
- `crashinfo.h`: Makes sure Quickshell can start the shell again after a crash
- `diffmodel.h`: Two files compared, or one file against a git revision, as rows for the channel check (modules/diff, services/ChannelCheck.qml)
- `dirmodel.h`: One directory, for the file manager's panes (modules/files/FilePane.qml)
- `filechooserportal.h`: The backend of xdg-desktop-portal's file chooser: other applications' open and save dialogs, answered by the shell's picker (services/FilePortal.qml ...
- `filefacts.h`: What a path is, asked without opening it
- `fileops.h`: The file manager's jobs (services/Files.qml makes the one FileOps): copy, move, trash, restore, delete, make, rename, chmod, extract and compress ...
- `fileutil.h`: What the file manager's two halves (DirModel, FileOps) share: file names as bytes, and where the trash is
- `foldertrust.h`: The folders the user trusted the editor's language servers and formatters to run in (services/EditorTrust keeps them in editortrust.json and sets ...
- `formatter.h`: Runs an external formatter over a buffer's text, once per run()
- `glow.h`: In-place approximate gaussian blur: three passes of a separable box blur over a premultiplied ARGB image
- `hexcell.h`: One hexagonal fuel assembly, as drawn in the reactor core: a filled hex, an optional border ring and an optional inner hex, with a bloom
- `hovertidy.h`: What a language server says of a word, made ready for the editor's hover card: every server lays its answer out in its own way (clangd puts the ...
- `inputmethod.h`: The on-screen keyboard's link to the compositor
- `journalmodel.h`: The sequence of events: the journal's lines as `journalctl -o json` says them, one JSON object a line fed in by QML (services/Journal.qml runs the ...
- `keyinfo.h`: Names for what a key event carries, for the key interrogator (the tool rack): QML gets the numbers, not what they are called
- `languageclient.h`: One language server: its process, the JSON-RPC between us, and its life
- `languagepool.h`: The text editor's language servers and formatters: which command serves which language, which project folder a file belongs to, and one running ...
- `launchermodel.h`: The launcher's rows (modules/launcher/Launcher.qml), in the order shown: what QML works out first (a sum or a conversion), the apps the line finds in ...
- `lazypainted.h`: A painted item that only paints while it can be seen
- `lockkeys.h`: Caps Lock and Num Lock state, read from the keyboard LEDs in sysfs
- `logger.h`: The shell's log: one file on disk, $XDG_STATE_HOME/criticality/shell.log (or $CRITICALITY_LOG; "off" for none), so it outlives a crash, a hard reboot ...
- `logindsession.h`: This login session, as logind sees it
- `markdownblocks.h`: Markdown cut into the parts components/Markdown.qml lays out one by one, a row each {code, text, lang, long}: each paragraph (prose), and each fenced ...
- `markdownhtml.h`: The common inline HTML of a Markdown file, for the document reader (internal to MarkdownInk): <b>, <i>, <code>, <kbd>, <sup>, <br>, <a href>, <img ...
- `markdownink.h`: Markdown for a TextEdit (components/Markdown.qml), laid out safely and coloured by element
- `netsockets.h`: Every TCP and UDP socket on the machine and the bytes through each interface, for the effluent monitor (services/NetMon.qml): what `ss -tuanpi` and ...
- `notifhistory.h`: The event log's record: the notifications on record as the QML objects services/Notifs.qml makes for them, newest first, kept to `limit`
- `pathlinks.h`: a path found in some words: where, the absolute path, the line (0 none)
- `picturebudget.h`: The pictures one document may draw, shared by the MarkdownInk of each of its paragraphs (components/Markdown.qml makes one per page): 64 files read ...
- `plainfile.h`: Reading a file the editor was pointed at, on the GUI thread, without trusting what the file says it is
- `plantmonitor.h`: System instrumentation for the "core monitor": CPU load, memory, CPU temperature, load average and uptime, read straight from /proc and /sys on a ...
- `powermeter.h`: How much power the machine is drawing, in watts, from whatever it will tell an ordinary user: battery a discharging battery's power_now (or current x ...
- `procmonitor.h`: The busiest processes, for the fuel channel panel: what `top` shows, read from /proc on a timer, only while `running`
- `pythondocs.h`: What the Python that is installed says of a name of its own standard library ("math.pi", "builtins.len"), for the editor's hover card
- `retouch.h`: The darkroom's retouching desk: a picture (a screenshot) with marks drawn over it
- `serversetup.h`: What a language server needs beyond its command to be of use in one project folder: the things an editor's plugin for that server would know
- `sevensegment.h`: A row of slanted 7-segment LED digits, like the SDDM shift clock, with the unlit segments faintly visible and a blurred bloom around the lit ones
- `snapshot.h`: Saves part of an item as a PNG: the screenshot tool grabs its frozen ScreencopyView with this
- `soundboard.h`: The shell's sounds: short WAV files from `directory`, mixed into one PipeWire playback stream
- `stripchart.h`: Chart recorder: push() samples and the trace scrolls left, on graph paper with a nominal line and an amber pen at the newest sample
- `sysreadcpu.cpp`: The parameter display's CPU and memory readings (sysreader.h)
- `sysreader.h`: one line: a label and its value, or the cells of a table's row
- `sysreadio.cpp`: The parameter display's GPU, disk and network readings (sysreader.h)
- `sysreadpower.cpp`: The parameter display's power and sensor readings (sysreader.h), and the hwmon chips the other tabs take their temperatures from
- `systemmonitor.h`: A plate's rows, changed in place: a read that finds the same rows only says which of them read differently, so nothing is made again
- `telemetry.h`: The plant's auxiliary instrumentation, for the dashboard: network throughput, filesystems and GPUs
- `terminal.h`: A terminal: a shell on a pseudo-terminal, its screen kept by libvterm and painted as a grid of cells
- `textbox.h`: The darkroom's text box: how its text wraps inside it, where its caret is, and the box and its letters drawn
- `tracechart.h`: The parameter display's recorder: the histories of a SystemMonitor by their keys, drawn from where they are kept, so no sample passes through QML
- `transcript.h`: What has been said in one of the assistant's conversations: a channel's log (services/Assistant.qml), a row a message, a tool's call or a note, each ...
- `worddocs.h`: What the editor's hover card knows of a word by itself, for where a language server has nothing to say (a keyword, None, all of JavaScript and most ...
- `wordtable.h`: One table of assets/docs, read once and kept as its bytes: an entry is made of its line when it is asked for (worddocs.h)
- `wordtext.h`: The tokens of a text, a light scan for finding what a word is written in (worddocs.h): names, numbers, strings, comments and marks, with JavaScript's ...
- `workorderrows.h`: The shift log's work orders as the rows of its window's list (modules/shiftlog/ShiftLogPane.qml): searched, sorted, in groups and cut into rows of ...
- `zoneclock.h`: Time zones for the converter (modules/tools/ConverterWindow.qml), from Qt's own zone data (QTimeZone: the system's tzdata), so a time is read with ...

## helper

Small privileged programs the shell runs.

- `crit-gpu-sampler.c`: crit-gpu-sampler: the performance page's privileged view of an Intel GPU
- `crit-portal.cpp`: The shell's file chooser portal while the shell is away

## hypr

The Hyprland side: the Lua the user's config requires.

- `criticality.lua`: criticality.lua: what criticality-shell needs from a Hyprland Lua config (Hyprland 0.57+)
- `restart.sh`: Restart criticality-shell without the screen going bare (Hyprland, Lua config):
- `share-picker.sh`: The screen-share portal's picker for the shell's window recording: xdg-desktop-portal-hyprland runs it as its screencopy:custom_picker_binary ...

## hyprland-plugin

The shell's own Hyprland plugin (SCRAM close, focus and palm guards).

- `FocusLeave.hpp`: plugin:crit_focus:float_leave: a focused floating window loses keyboard focus (and reads inactive) when the pointer leaves it for the bare desktop
- `globals.hpp`: plugin:crit_scram:<name>, made in main.cpp (which documents each)
- `main.cpp`: criticality-scram: the SCRAM window close for Hyprland 0.57+ (Lua config)
- `PalmGuard.hpp`: plugin:crit_palm: touches that are a hand resting on the screen, not a finger meaning it, are held back from Hyprland and every app: those that land ...
- `Scram.hpp`: The SCRAM close: a window that closes loses its picture like a control-room monitor whose feed is cut
- `shader.hpp`: The SCRAM close, one fragment shader
- `Shaped.hpp`: What this plugin needs to know of hyprshapes' windows (window shapes are a plugin of their own, github.com/taksyon/hyprshapes): whether one is drawn ...
- `ShapedLogic.hpp`: Whether a window that has a shape (from the hyprshapes plugin) is drawn in it right now, or as a rectangle for the time being: hyprshapes' own rules ...

### hyprland-plugin/tests

- `check.hpp`: A minimal test harness (TEST, EXPECT, EXPECT_NEAR)
- `check_main.cpp`
- `shaped_logic_test.cpp`: Not part of the plugin build

### hyprland-plugin/tests/tools

- `build.sh`: Build the plugin against one exact Hyprland
- `compare.py`: Compare two renders, numerically
- `env.nix`: What the tools in this directory take from Nix, all from the pkgs of one NixOS configuration, so the compiler, the headers and the Hyprland are the ...
- `env.sh`: shellcheck shell=bash disable=SC2034 Shared settings of the tools in this directory
- `fuzz.sh`: Fuzz the Hyprland-free logic under ASan and UBSan
- `glsl.sh`: Check a plugin shader pair the way Hyprland 0.57 will take it, render it offscreen, and compare the render with a reference
- `mutate.py`: Mutation testing of the Hyprland-free logic: each mutant is the code with one small fault put in, and the unit tests have to fail on it
- `mutate.sh`: Mutation testing: would the unit tests notice if the logic were wrong? mutate.sh [SET...] --flake REF --host NAME [--out DIR] [--only NAME] ...
- `refraster.py`: Reference rasteriser: exact-geometry, supersampled coverage in numpy
- `render.py`: Offscreen render of a plugin shader pair (run through glsl.sh render)
- `scram_shader.py`: The SCRAM shader offscreen: is the close seamless? (run by scram_shader.sh) python3 -I scram_shader.py --vert V --frag F --main main.cpp --render ...
- `scram_shader.sh`: The SCRAM close's shader, offscreen: does it draw nothing but the window's own picture (no backdrop, no box, no glow cut off at the box's edge ...
- `static.sh`: Static checks of plugin sources, in the plugin's build environment
- `symcheck.sh`: Would the plugin load into this exact Hyprland? Answered without loading it
- `unit.sh`: Compile plain C++ (no Hyprland header) with ASan and UBSan and run it

### hyprland-plugin/tests/tools/fuzz

- `fuzz.hpp`: A small harness for fuzzing logic that needs no Hyprland: random and hostile inputs, properties that have to hold for all of them, and the sanitizers ...
- `sanitizer_selftest.cpp`: Are the sanitizers awake in this toolchain? "No report" from a fuzz run means something only for the kinds of fault that would have been reported, so ...

### hyprland-plugin/tests/tools/mutants

- `shaped_logic.py`: Faults for ShapedLogic.hpp, one for each rule its tests are there to hold

### hyprland-plugin/tests/vm

- `both.py`: Sections load and shapes of the test script (plugin-test.nix joins the parts; the helpers are helpers.py's): the shell's plugin and hyprshapes in one ...
- `helpers.py`: The first part of the test script of plugin-test.nix, which sets STRICT, SECTIONS, PLUGIN, SHAPES, OLD, SHELL_LUA, SOURCE and NONCE above it, puts ...
- `main.py`: The last part of the test script (plugin-test.nix joins the parts): the order the sections run in, the checks at the end, the summary run.sh reads
- `pix.py`: Pixel checks for the plugins' VM suite (helpers.py imports it; so does pix_selftest.py, on synthetic pictures, with no VM)
- `pix_selftest.py`: The pixel checks of pix.py tried on synthetic pictures: each check passes a picture that is right and fails one with the fault it is there to find (a ...
- `plugin-test.nix`: The shell's two Hyprland plugins, criticality-scram and hyprshapes, live in a Hyprland inside a NixOS test VM (QEMU, in the Nix build sandbox ...
- `run.sh`: Runs the plugins' VM suite (plugin-test.nix: a Hyprland with this checkout's plugin and hyprshapes inside a QEMU VM, in the Nix build sandbox) and ...
- `scram.py`: Section scram of the test script (plugin-test.nix joins the parts; the helpers are helpers.py's, the pixel checks pix.py's): the SCRAM close is ...
- `shell_lua.py`: The Lua the shell sends Hyprland for its shaped windows, out of services/Hypr.qml itself, so that the VM runs what the shell would send and not a ...
- `swap.py`: Section swap of the test script (plugin-test.nix joins the parts; the helpers are helpers.py's, case(), send() and SHELL both.py's): a session that ...

## nix

The package, the NixOS and Home Manager modules, the rig's shell.

- `hm-module.nix`: The Home Manager module, `programs.criticality-shell`: the shell, its settings, its Lua helper for Hyprland and the two Hyprland plugins
- `hyprland-plugin.nix`: criticality-scram, the shell's Hyprland plugin (hyprland-plugin/: the SCRAM close, focus and palm guards; window shapes are hyprshapes.nix), built ...
- `hyprshapes.nix`: hyprshapes, the Hyprland plugin that gives windows their shapes (github.com/taksyon/hyprshapes), built against the `hyprland` it is given, as ...
- `local.nix`: package.nix, built from this checkout instead of the GitHub release: pkgs.callPackage ./nix/local.nix { }
- `nixos-module.nix`: Hand a battery's charge controls to a group: the shell writes them itself, so it needs no root helper
- `package.nix`: Written as it would sit in nixpkgs (pkgs/by-name/cr/criticality-shell/ package.nix): it builds the tagged release from GitHub
- `rig.nix`: The programs the test rig (tools/rig) drives the shell with, as one environment: `pkgs.callPackage ./nix/rig.nix { }`, then its bin/ on PATH

## tools

Generators, the checks of the generated pages, the test rig.

- `check-ipc.py`: The IPC reference from one source: the QML's IpcHandlers
- `check-map.py`: The map of the tree from one source: the files' own header comments
- `check-settings.py`: Settings from one source: config/Config.qml
- `fake-hyprland.py`: A stand-in for Hyprland's IPC, for previewing the bar without Hyprland
- `gen-docs.py`: Build assets/docs/*.tsv, the words the editor's hover card has of its own for what a language server says nothing about (plugin/src/worddocs.h)
- `gen-emoji.py`: Build assets/emoji.tsv, the emoji picker's table, from Unicode's emoji-test.txt and CLDR's English annotations (search keywords)
- `gen-nerd.py`: Make assets/nerd.tsv, the glyph register's Nerd Fonts table (its NF key)
- `gen-schemes.py`: Generate the grey, high-contrast and sanrio schemes, assets/scheme/criticality-{dark,light}-{grey,high-contrast,sanrio}.txt, and the ones taken from ...
- `gen-shaders.py`: Compile the shell's fragment shaders, assets/shaders/*.frag, to the .qsb files beside them that a ShaderEffect loads (Qt's qsb, from qtshadertools)
- `gen-sounds.py`: Synthesise the shell's sound set into assets/sounds/
- `gen-symbols.py`: Build assets/symbols.tsv, the symbol side of the emoji picker: Unicode symbols (arrows, maths, Greek, currency, box drawing, ...) by group, named ...
- `gen-words.py`: The on-screen keyboard's swipe-typing word list

### tools/rig

- `changed.py`: Which checks a change can break: what `tools/rig/run --changed [BASE]` runs
- `fake_claude.py`: A stand-in for the `claude` CLI in the rig: canned turns, no model, no network
- `fake_journalctl.py`: The rig's journalctl: a follow in JSON (`--follow --output=json`, the journal window's) is answered from journal.jsonl beside this file, which a ...
- `rig.py`: The test rig: the shell from this working tree on a private desktop
- `stub.py`: Stand-ins for the commands a rig's shell must never really run: the ones that sleep, lock or switch off the machine, change the backlight or the ...
- `vptr.py`: A raw zwlr_virtual_pointer_v1 client: the rig's mouse

### tools/rig/checks

- `check_app_process.py`: The shell's apps as processes of their own, tried on the grapher (apps/grapher/shell.qml, which is not shipped): the core starts it, shows and hides ...
- `check_apparatus.py`: The apparatus rack as a picker: what's typed puts the best answers first, the plate keeps its height while a search thins the keys, and the picked ...
- `check_apps.py`: The shell's own apps, as services/ShellApps.qml lists them once: the list holds together (keys, windows, the modules shell.qml imports), the global ...
- `check_archive.py`: The archive (modules/tools/ArchiveWindow.qml) as a picture viewer: it lists every picture under ~/Pictures of the rig's home, subfolders too and ...
- `check_assistant.py`: The assistant: the plate and the window, with the fake claude
- `check_assistant_archive.py`: The assistant's conversations put away, in a file of their own (assistant-archive.json beside assistant.json, services/Assistant.qml archiveStore) ...
- `check_assistant_code.py`: Code blocks in the assistant's replies: a ```text block (text, txt, plain, plaintext, output, log), or one whose fence names no language, is shown as ...
- `check_assistant_delivery.py`: A message sent to the assistant is never lost without a word, and never sent twice: the shell, or the relay between it and the host, goes at the ...
- `check_assistant_end.py`: The end of the assistant's conversation, and its keys at the user's text size: a lit rule under the last message with an END tag (LIVE while a reply ...
- `check_assistant_focus.py`: The assistant's focus mode (assistant.focus, the FOCUS MODE key on a code tab's header menu, behind the more key): each stretch of tool rows is one ...
- `check_assistant_grid.py`: The assistant's conversation stays on the pixel grid as it scrolls: at a scale of 1.6 the view coasts by fractions of a device pixel, and the column ...
- `check_assistant_header.py`: The assistant's header, agents and last reply, at a font scale of 1.1: the lock key left of ASSISTANT and only the past conversations, a new one and ...
- `check_assistant_host.py`: The assistant's jobs outliving the shell (services/assistant-host.py)
- `check_assistant_links.py`: Paths in the assistant's replies as links (assistant.fileLinks, MarkdownInk's `paths`, PathLinks): an absolute path, a ~/ path and one relative to ...
- `check_assistant_low.py`: The assistant in a low window (tiled with another over or under it): what stands round the conversation draws in (AssistantPane `low`), so that more ...
- `check_assistant_memory.py`: What the assistant costs the shell in memory, step by step: a measurement, printed after its PASS
- `check_assistant_menus.py`: The assistant's bank menus (model, effort, permission mode, commands): each rises from its key as a plate (components/PlateMenu.qml), above the key ...
- `check_assistant_model.py`: The assistant's conversation as models and a ListView: a channel's log is a Transcript (plugin/src/transcript.h) and a reply's blocks are cut by ...
- `check_assistant_outside.py`: The assistant's history lists the conversations Claude Code keeps itself (services/Assistant.qml lookOutside, services/assistant-sessions.py): one a ...
- `check_assistant_shots.py`: The pictures a message was sent with, on the assistant's conversation: a row of thumbnails over the message's words, kept by path alone (no picture's ...
- `check_assistant_sure.py`: The assistant's "are you sure?": with agents at work, the stop key, Ctrl+C and ultracode turned off ask first (AssistantPane `confirming`)
- `check_assistant_tabs.py`: The assistant's Claude Code tabs (services/Assistant.qml): the first one and a fixed pool of four more (codeb to codee), each a conversation of its ...
- `check_assistant_work.py`: Work the assistant's conversation does not do: a pane not shown (the plate shut) makes no rows, and makes those in sight when it shows, read from the ...
- `check_assistant_workflow.py`: The assistant's line for a workflow at work: under the status line, a rod of how far it has got (by the phases of its script) and about how long it ...
- `check_audio_panel.py`: The audio panel's SHELL SOUNDS switch (modules/popouts/AudioPanel.qml): a click turns the shell's own sounds off, and another on again, by writing ...
- `check_bar_rail.py`: The bar's workspace rail up the side of the screen (modules/bar/Workspaces.qml): it is one side of a hex long and stands beside the active cell's ...
- `check_bay_edge.py`: A corner panel and the service bay on the same frame: the pointer run along the side frame beside the control panel's plate into the bay's stretch ...
- `check_brightness.py`: The backlight (services/Brightness.qml): a change the shell asks for (the keys' shortcuts, `brightness` over IPC, a rod) is marked as asked, which is ...
- `check_calendar.py`: The shift calendar in its window (modules/planner): it opens from the rack, the launcher and its IPC target, on the day it is asked for from the ...
- `check_changed.py`: What `tools/rig/run --changed` picks (tools/rig/changed.py): a few changed paths and the checks each must bring in, the whole suite where a file is ...
- `check_close_key.py`: The close-window key's first step, `panels dismiss`: it puts away the plates that are out, but a locked one stays out and doesn't count, so with only ...
- `check_compiled.py`: The QML compiled as the package is built: all of it is there and used, in the shell and in the editor's own process, where Quickshell's `//@ if` ...
- `check_converter.py`: The tool rack's converter: the unit tables of modules/tools/Measures.js checked case by case against the definitions, the conversion as the shell ...
- `check_cpu.py`: What the shell costs in CPU, state by state, against the budgets of cpu_baseline.json: the desktop idle, each dashboard page, bar panel and app ...
- `check_crash.py`: A shell that crashes comes back: Quickshell starts it again, whichever of the new shell and the crash reporter reads the crash record first, and its ...
- `check_darkroom.py`: The screenshot preview's retouching desk (modules/shutter/Preview.qml, and its Retouch item in the plugin): a style chosen with a mark picked up is ...
- `check_darkroom_textbox.py`: The darkroom's text box (Retouch's `textbox` tool, plugin/src/textbox.cpp, and its key in modules/shutter/Preview.qml): Shift+T takes it up, a drag ...
- `check_dashboard.py`: The dashboard's core (modules/dashboard/OverviewPage.qml) turns while it is on screen and is held still, its animation stopped, while it is not ...
- `check_desktop.py`: The desktop side, against the fake Hyprland: what Hyprland announces shows up in the shell's state, the bar's workspace cells send the right dispatch ...
- `check_diff.py`: The channel check, the diff window: two files side by side with the changed words marked, the unified view, change to change, a file against git HEAD ...
- `check_editor_header.py`: The editor's header: the core and the menu key at the top left, the key sliding the menu bar out (FILE, EDIT, VIEW, HELP), a menu dropping down from ...
- `check_editor_hostile.py`: Files and servers that lie to the editor do not hang or kill the shell: a link to /dev/null or /dev/zero and a FIFO are refused at once as no plain ...
- `check_editor_hover.py`: The editor's hover card says what a word is, in each language: what the language's server says (the real ones' answers, recorded in ...
- `check_editor_menu.py`: The editor's text menu: a right click on selected text opens it with the selection kept, its rows do what the editor's keys do (a cut takes the text ...
- `check_editor_process.py`: The editor as a process of its own (editor.ownProcess on as the shell starts; apps/editor, docs/dev/app-processes.md): every way to open a file ...
- `check_editor_search.py`: The editor's search across the project folder's files (Ctrl+Shift+F): the left column turns to the search panel, a typed query finds the lines under ...
- `check_editor_split.py`: The editor's split view: Ctrl+\\ puts the next tab beside the file with the keys and Ctrl+Shift+\\ below it, typing goes to the focused pane only, F6 ...
- `check_editor_tabs.py`: The editor's tabs (modules/editor/TabStrip.qml): all one width whatever their names, and with the pointer on the strip the × of the next tab comes ...
- `check_editor_trust.py`: The editor's trust gate (services/EditorTrust, FolderTrust): a file in a folder nobody trusted starts no language server and runs no formatter on ...
- `check_files_deck.py`: Fuel handling's sample deck (modules/files/FilesDeck.qml): with a sound under the cursor the foot of the places shows its name, PLAY and where it is ...
- `check_files_going.py`: Going back and forward in the file manager: the two arrow keys at the head of a directory (none for up: the crumbs and Backspace do that), and two ...
- `check_files_header.py`: Fuel handling's header, as the editor's: the core and the menu key at the top left, the key sliding the menu bar out (FILE, EDIT, VIEW, GO, HELP), a ...
- `check_files_nametip.py`: Fuel handling's tip of a name cut short (modules/files/FilePane.qml): the pointer resting on a file's or a folder's name too long for its row (the ...
- `check_files_preview.py`: Fuel handling's preview (modules/files/FilesPreview.qml): a picture under the cursor shows at the foot of the places, read at the size shown (a ...
- `check_files_search.py`: Fuel handling's search inside files (Ctrl+Alt+F, modules/files/ FileHits.qml over components/TextSearch.qml): the pane's field searches the text of ...
- `check_files_settings.py`: The file manager's own settings: Settings… in its EDIT menu lays a sheet over the directories (no window) with every `files.` key of shell.json in ...
- `check_files_side.py`: The side bar of the file manager and of the file picker: its edge is dragged to a width that is kept, held between limits, and a double click puts it ...
- `check_files_station.py`: The station, the places at the head of the file manager's side bar: the plus level with its name lays a sheet over the panes to add, take out, name ...
- `check_fuelmap.py`: The fuel map (modules/fuelmap/FuelMapWindow.qml) on its way into a workspace: the card it zooms into shows the wallpaper round its windows, as the ...
- `check_gitconsole.py`: Configuration control, the git console: on a throwaway repository of its own it reads status, branches and history only while open, stages, unstages ...
- `check_hardware.py`: The penetrations, the hardware window: the survey is read when the window opens and on REFRESH or F5, never while it is shut, the bus picked is the ...
- `check_hostile_files.py`: Paths and words another program chose, held to what they should be: the Markdown reader and a notification's picture given a pipe, a device or a file ...
- `check_hosts.py`: A machine's own settings (the `hosts` key of shell.json, config/Config.qml): its entry is laid over the rest on that machine only, followed live ...
- `check_idle.py`: The idle dimmer and wluma: wluma (automatic brightness), where it runs, is stopped while the backlight is dimmed and started again after, so it does ...
- `check_journal.py`: The sequence of events, the journal window: journalctl's follow runs only while the window is open and seen and goes on from its last line when seen ...
- `check_keep_awake.py`: Keep awake (services/KeepAwake.qml) over a restart of the shell: what is set is kept in keep-awake.json ({"minutes": N, "until": ms}, compact) and is ...
- `check_launcher_counts.py`: The launcher's "most used" counts an app whose first window Hyprland opens (started by a key of Hyprland's or anything else), matched to its desktop ...
- `check_launcher_model.py`: The launcher's results as a C++ model (plugin/src/launchermodel.h) over a catalogue of 1,500 desktop entries: the apps are ranked as the old ...
- `check_layout.py`: Layout variants: the bar on each edge, at two text sizes, on two screen sizes, with the frame tools as slots or as the service bay
- `check_live_core.py`: The live wallpaper (modules/background/Core.qml): the coolant's place is added up a tick at a time, so a new memory figure moves no streak and only ...
- `check_load.py`: The shell comes up clean on the rig, and the rig's own parts work
- `check_lockkeys.py`: The bar's Caps and Num Lock lamps read the keyboard LEDs only while the screens are on, and read them again the moment they come back
- `check_look.py`: The two looks (appearance.look, services/Look.qml; docs/dev/looks.md)
- `check_netmon.py`: Effluent, the network monitor: the C++ reader (NetSockets) sees the sockets a helper opens in the shell's network namespace, with their owner and ...
- `check_notif_history.py`: The event log at length: with 600 notifications on record (its most, notifications.history) adding one, opening the log with every one unread and ...
- `check_pdf.py`: Records room, the PDF reader (services/PdfReader.qml, modules/pdf): a PDF made here by hand opens with its page count and sizes, only the pages in ...
- `check_picker.py`: The file picker (services/FilePicker.qml, modules/picker): asked for one file, several, a folder or a place to save, it answers once with what was ...
- `check_picker_callers.py`: Where the shell asks the file picker: the editor's Save as and Open files, the key beside a path in the settings, and the BROWSE keys of the Records ...
- `check_picker_trash.py`: The trash from the file picker (modules/picker/PickerTrash.qml): a right click sends what is picked there and UNDO fetches it back, as in the file ...
- `check_plates.py`: The frame's plates, as services/ShellPlates.qml lists them once
- `check_portal.py`: The file chooser portal (services/FilePortal.qml, the plugin's FileChooserPortal, helper/crit-portal.cpp) on the rig's private bus, called as ...
- `check_power_switches.py`: The power supply panel's switches (services/PowerSwitches.qml, the BatteryPanel row): ALWAYS-ON USB and TURBO read and write their sysfs files (here ...
- `check_processes.py`: The processes window reads /proc through the plugin's ProcessMonitor only while it is on screen, with no shell reader of its own, and its list keeps ...
- `check_rail.py`: The dashboard and launch control run out on a rail and lock: the leading edge flashes as a whole stroke puts the plate home (RailLock), the plate ...
- `check_reader.py`: DOCUMENT CONTROL, the Markdown reader: `reader file <path>` opens its window on the file, laid out by the shared Markdown renderer (a heading read ...
- `check_recorder.py`: Recording a region: slurp's picker shows, a drag picks the region, and wf-recorder records it to a file; recording a window: the switcher picks it ...
- `check_resize_hold.py`: Heavy windows being resized (windows.holdTextOnResize, ReflowHold): the editor's text, the assistant's conversation, the shift log's page and the ...
- `check_rig.py`: The rig's own hands: keys, the pointer, the stand-in commands, a restart, and the shell's sandbox
- `check_runner.py`: The runner leaves nothing behind when it is interrupted or killed
- `check_schemes.py`: The bundled colour schemes: every one the shell names has its file, whole and as tools/gen-schemes.py makes it, and the shell takes each when it is ...
- `check_settings.py`: Settings and config: shell.json written, read, edited, locked and broken; the settings schema against Config; where state goes; and the docs against ...
- `check_settings_window.py`: The settings window's own parts: the table of every setting keeps its tick, its filter and its title apart at any width; a tip stays up for as long ...
- `check_shiftlog.py`: The shift log: notes and their times, the free-form notes page, work orders with a description that can be changed and scrapped while they hang, the ...
- `check_shiftlog_many.py`: The shift log with 300 work orders: what opening the window, a keystroke in the orders' search and a change to one order cost (timed with the probe ...
- `check_shiftlog_sync.py`: The shift log's SYNC (ShiftLog.sync, services/shiftlog-sync.sh): work orders carried between two machines through a file in scratch clones of a ...
- `check_sound_own.py`: A file of the user's own for one sound (sounds.own): made into a WAV under the state directory by ffmpeg and played in place of the bundled sound; a ...
- `check_sounds.py`: Which sound each thing makes, one check to a family of them: the bar's strokes, the frame folding away, the bar in the hand, a popout handed on, a ...
- `check_soundtrim.py`: The sound trimmer (modules/tools/SoundTrimWindow.qml and its deck): the tool rack's key opens it, its list finds a sound file, the waveform is read ...
- `check_statefile.py`: The shell's state files ($XDG_STATE_HOME/criticality/*.json and the shift log's notes page): every service reads the file as it is on disk and leaves ...
- `check_static.py`: Checks of the tree itself: no rig, no shell
- `check_sysmon.py`: The parameter display, the system monitor (services/Sysmon.qml, modules/sysmon, the plugin's SystemMonitor)
- `check_terminal.py`: The terminal's face: the panel font when it is monospaced, the system's monospace when it is not (a sans panel font pulled the grid apart)
- `check_unseen_ticks.py`: What the services do while nobody looks: the shared ambient tick stops with the bar hidden, the screens off or no reader; the radiation monitor steps ...
- `check_untrusted_text.py`: Text the shell did not write (a model's reply, a Markdown file, a notification's body, a language server's hover) is never taken as HTML and never ...
- `check_updates.py`: The update status: a submodule of the flake with commits since the switch is listed by their titles, on the panel's readout and over IPC
- `check_variants.py`: A rig with other options: a HiDPI screen, a classic-syntax Hyprland, and the shell as a normal session runs it, without CRITICALITY_RIG
- `check_vim_fields.py`: Vim's basic keys in the shell's text fields (windows.vimFields, components/VimField.qml and VimEdit.js): the key logic case by case in a one-line ...
- `check_wheel_away.py`: A wheel beside every plate while the frame holds its focus grab puts the launcher away, as a click there does (modules/drawers/WheelAway.qml), once a ...
- `check_window_shapes.py`: The shell's windows drawn as one cut-corner plate (the archive, checksum, converter, QR code, regex, scratch pad and both trimmers) and the ...
- `check_window_zoom.py`: An app window zooms as a browser zooms a page (components/AppWindow.qml, services/Zoom.qml): Ctrl and plus, minus or 0 over the settings window lay ...
- `check_windows.py`: Every window, panel and plate the shell has: asked for over IPC it really comes up, once, with no error in the log, and goes away again

### tools/rig/checks/hover

- `record.py`: Record what the real language servers say of a word, for check_editor_hover.py: answers.json beside this, which its stand-in server (server.py) gives ...
- `server.py`: A stand-in language server for check_editor_hover.py: it gives back what the real one said of each word (answers.json, recorded by record.py)

## IPC targets

`crit-shell ipc call <target> <function>`; `docs/crit-shell.txt` has every
function. Where each target is handled:

- `modules/lock/Lock.qml`: lock
- `modules/rig/RigProbe.qml`: rig
- `modules/shutter/Shutter.qml`: screenshot
- `modules/tools/Instruments.qml`: instruments
- `services/Alarms.qml`: alarms
- `services/AppProcesses.qml`: app-host
- `services/ChannelCheck.qml`: diff
- `services/ChargeLimit.qml`: charge
- `services/Chrono.qml`: stopwatch, timer
- `services/CoreLink.qml`: app
- `services/Displays.qml`: displays
- `services/Drives.qml`: drives
- `services/Files.qml`: files
- `services/FuelMap.qml`: fuelmap
- `services/GitConsole.qml`: gitconsole
- `services/Idle.qml`: idle
- `services/KeepAwake.qml`: keepAwake
- `services/Lamps.qml`: lamps
- `services/Logging.qml`: log
- `services/Mimic.qml`: mimic
- `services/NetMon.qml`: netmon
- `services/Network.qml`: vpn
- `services/NightLight.qml`: nightlight
- `services/NixStore.qml`: nix
- `services/Notifs.qml`: notifs
- `services/Osk.qml`: osk
- `services/PdfReader.qml`: pdf
- `services/Perimeter.qml`: perimeter
- `services/Players.qml`: media
- `services/Polkit.qml`: polkit
- `services/PowerSwitches.qml`: power
- `services/Procedures.qml`: editor
- `services/Processes.qml`: processes
- `services/Reader.qml`: reader
- `services/Recorder.qml`: record
- `services/Scroll.qml`: scroll
- `services/Session.qml`: session
- `services/ShellApps.qml`: alarm-history, bluetooth-window, cheatsheet, grapher, hardware, journal, network-window, plant-room
- `services/ShellState.qml`: apps, assistant, assistant-window, bar, bay, brightness, calc, calendar, controls, dashboard, emoji, launcher, osd, panels, settings, switcher, terminal, tools
- `services/ShiftLog.qml`: shiftlog
- `services/Sounds.qml`: sounds
- `services/Storage.qml`: storage
- `services/Sysmon.qml`: sysmon
- `services/Tablet.qml`: tablet
- `services/Toasts.qml`: toast
- `services/Units.qml`: units
- `services/Updates.qml`: updates
- `services/WakeAlarms.qml`: alarm
- `services/Wallpapers.qml`: wallpaper
