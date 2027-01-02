<!-- docs/manual.md -->
# Criticality Shell manual

The full reference for every part of the shell. The [README](../README.md)
has the overview, screenshots and install steps; [config.md](config.md)
lists every `shell.json` key and [crit-shell.txt](crit-shell.txt) every
IPC call.

A button that shows only an icon says what it does, with its key where it
has one, once the pointer has rested on it for half a second.

## What's on the bar

From top to bottom (or left to right, along the top or bottom). Up a side
the workspaces stand over the core, whichever of the two `bar.entries`
puts first when they are side by side:

| Entry | What it shows | Hover / click |
|---|---|---|
| `logo` | The reactor core. Its rings spin faster as CPU load rises, and it SCRAMs (dims, red trefoil) past `plant.tempWarn`. | Core monitor (with the shell's own PID under the core) |
| `workspaces` | Hex fuel cells, one per workspace. Pips count the windows; a red rail one hex side long stands beside the active one's left side; on a switch it runs like current round the outside of the hexes between, every leg parallel to a side of them and at its own length all the way, into its place by the new cell (landed in about a third of a second next door, six tenths across the plate); out of a special workspace it sets off among the special cells while their drawer shuts over it. Along the top or bottom of the screen it slides along the row instead, its leading end first. Urgent cells flash amber. Special workspaces get cells of their own below, yellow, blue and green by turns and labelled with their name's first two letters, plus a spare **+**. They stay tucked in a drawer under the numbered cells until a special workspace opens, then slide out, and the rail runs down to it in its colour. | Click to go there, scroll to step (one workspace per touchpad swipe; with a special workspace open, through the specials); click a special cell to open it or switch to it (again to close it), **+** for a new one |
| `launcher` | Not in the default list, and no key: the [launcher](#launcher) has its slot in the frame. Up a side bar it says where the core logo goes instead (the logo moves to its place), or right under the workspaces when that place is right over them. | |
| `activeWindow` | The app's name, reading up the bar right under the entry before it (the workspaces), in a stretch of the bar always `bar.activeWindow.maxLength` long, so the pocket's cut after it stays put: a longer name is cut short. On a wide bar (`bar.width`) it stands in the bar's pocket instead (the `spacer`), `\| NAME` in the channel the pocket cuts, across the middle of its floor, reading upwards on a bar on the left and downwards on one on the right, cut to `maxLength` or the floor (`bar.activeWindow.title` adds the window's title under the name, where the channel is deep enough for both lines); its own place is given up to the spacer, so the pocket runs on from the entry before it, and the vent grille moves out of the channel onto the bar beside it (a pocket too short for even the `… ›` mark keeps the grille in the channel instead). On a top or bottom bar it hangs in the pocket like a tab: centred on it, in the recess between the frame and the bar's edge, cut to `maxLength` or the pocket's floor (`bar.activeWindow.title` adds the window's title after the name, in three times that length); it fades as the drawer coming out of the pocket closes it over. A top or bottom bar with no room for a pocket has it lying right after the entry before it instead. In the pocket its panel opens on a click only (hover there is the drawer's way in, and a finger there opens the drawer). The dashboard coming down puts the panel away, pinned or locked as it may be, and so does the launcher coming up out of a bottom bar's pocket. `NO LOAD` when nothing has focus. Where the bar has no room for even a stub of the name (a short screen, or one scaled up), it becomes `… ›`. | Window details (title, class, workspace) and [keys to act on it](#the-window-panel) |
| `spacer` | Pushes everything after it to the bottom (or the right). The bar's pocket is cut where it lies. | |
| `tray` | System tray icons, less any named in `bar.tray.hidden`. | Left: activate. Middle: secondary. Right: menu |
| `status` | The master alarm lamp, then annunciator lamps for Caps/Num Lock, a Hyprland submap that is on (a locked key layer, by name; click lets go), keyboard layout, audio, network, Bluetooth and notifications, a drive lamp while a removable drive is in (see [Removable drives](#removable-drives)), plus the battery as a control rod. Audio is one lamp for speaker and mic: lit red when the output is muted, amber with a mic-off mark when only the mic is. The notification lamp lights amber while some wait unread (with how many), flashes red for a critical one, and shows a struck-out bell while silenced. The alarm lamp flashes while an alarm on the [annunciator](#annunciator) waits to be acknowledged and stays amber while acknowledged ones stand. | Panels for each; on the alarm lamp, click pins the board and right-click acknowledges; the audio panel has a SHELL SOUNDS switch that turns the shell's own sounds off and on (see [Sounds](#sounds)), a mixer with a level for each app playing sound, and a chevron under each level meter (OUTPUT DEVICES, INPUT DEVICES) that slides out a plate with those devices to pick from, one plate at a time: a plate of its own past the panel's edge, as tall as its list and no taller, level with its chevron. It leaves by the side with the room, and the chevrons stand on that side of the panel: to the left off a bar down the right of the screen or the right half of a bar along the top or bottom, else to the right. The network panel connects on click, and for a new network with a password opens a key field under it; until that shuts the list stands still, so a scan moves nothing under your typing (a network no longer in range says OUT OF RANGE and keeps its place). On the audio lamp: click mutes the output, right- or middle-click the mic, scroll sets the volume. On the notification lamp: hover for the latest few (a two-finger swipe right on one dismisses it), click for the event log (the hover panel goes away for it), right-click to silence |
| `clock` | Seven-segment hours, minutes and seconds, with the date under them (on a top or bottom bar, under the one line of digits). | Shift calendar |
| `power` | The SCRAM button. Click to lift its glass guard and open the plant power panel; with the guard up, hold the red button 1 s to trip (it asks to confirm). Shutting down, from here or the panel, plays a short trip alarm and shuts the containment doors first. | Plant power control |

The wheel, or a swipe of two fingers, changes workspace over the cells and
in the corner of the screen beside them (top left, top right with the bar
on the right, bottom left with it along the bottom): throw the pointer
into the corner and scroll, without aiming. It works from the corner to
the last cell, at any depth of the bar and over the core too, as long as
nothing but the core stands before the cells. `bar.scroll.workspaces`
`false` turns it off.

The bar can be dragged to another edge: press on it anywhere, with the
pointer or a finger, and carry it well off the bar. It comes away with
the pointer, shrinking as it leaves its edge, and each edge of the screen
shows where it could stand, the one nearest the pointer lit. Turned
towards an edge across from the last, the bar swings round to lie as it
would there; brought up to that edge it grows back to its full length and
settles into its place, and the strip lights up. Letting go once the
strip is lit up (in it, or near enough that the bar has begun to grow
back) snaps the bar into its place there and moves it (it writes
`bar.side` to `shell.json`); letting go anywhere further off, or back on
its own edge, sends it back into its own place and changes nothing. A
click on a bar item is still a click: the bar only lifts once the press
has left it. Nothing opens on hover while the bar is carried.

With the bar on the right (`bar.side`), the level gauges, the event log,
the calculator, the timer and the checklist come out of the left frame instead of the
right, mirrored, and the window's name reads downwards on the bar. The
gauges come out over the event log when both are out.

The bar keeps its size for each edge (`bar.sideSizes`): moved to another
edge, by dragging it or with the settings window's Side, it takes the
width (up a side) or height (along the top or bottom) it had when it was
last there, and the size it had on the edge it left is kept for that one.
An edge it has never stood on takes `bar.width` or `bar.height` as they
are. Changing the side and the size together, in the file, keeps the size
given.

On a top or bottom bar (`bar.side`, `bar.height`) the entries run left to
right: the workspace cells in a row with the rail along the screen edge,
the active window's name in the pocket after them, like a tab, the tray,
lamps, clock and SCRAM at the end. Popouts drop down from a top bar and
rise from a bottom one, over the item that opened them; near either end
of the screen one fits into that corner instead, flush with the side
frame and braced into it. The window panel is centred on the name in the
pocket (with no pocket, it lines up with the end of the workspaces).

Between the workspaces (the window's name, up a narrow bar) and the tray
(where the `spacer` lies) the bar
has a pocket cut in it, on any edge: its edge angles out to the frame and
back in at the tray, so the frame itself shows there. At the bar's usual
size the cut runs at 45°; the wider the bar, the steeper it stands, square
to the frame at the widest the settings window offers (160 px up a side,
120 along the top or bottom). Up a side, that's all it is: a channel with
a vent grille across its floor (on a wide bar the window's name stands
in the channel and the grille is on the bar beside it). Along the top
or bottom, the drawer on the bar's edge comes out of the pocket, under
the window's name hanging in it. Under a
top bar that is the dashboard: rest the pointer on the top edge of the screen in the pocket to bring it
down. Over a bottom bar it is the launcher, with its slot down in the
bottom frame at the pocket's floor (hover, click or drag it, as on the
frame). The plate comes out of the bar's edge, centred on the pocket, and
the pocket fills in behind it as it comes, so the bar's edge runs
straight over it while it is out; put away, the pocket opens again. The
other of the two keeps its usual place on the free edge: the launcher at
the bottom middle under a top bar, the dashboard at the top middle over a
bottom one. With too little room for a pocket (the bar crowded, or no
`spacer` in `bar.entries`) there is none, and that drawer comes out on
its shortcut or a finger only. The bar's own panels
leave the pocket its shape along the top or bottom: the panel of anything
beside the pocket (a lamp, the clock, the core) keeps to that side of it,
between the pocket and the screen's corner. The annunciator, the widest,
draws its windows in a little to fit; a panel still too wide for the room
there pushes that end of the pocket along, and the window's name stays put.
A panel that hangs from the bar across the pocket's mouth (the window's
under its name, the bar's menu there; up a side, a lamp's beside a slant)
has the pocket fill in for it, so it joins a straight edge; the window's
name stays where it stands, on the bar meanwhile. The control panel and the apparatus rack
live in [hot corners](#hot-corners) away from the bar, wherever it
stands.

With the bar tucked into the frame (`bar.persistent` `false`, or hidden by
its key) the pointer on its edge brings it out. Along the top or bottom it
shares that edge with the dashboard or the launcher, and they take turns.
The stretch of the edge where that drawer comes out, the place of the
bar's pocket whether the bar is out or in, brings the drawer
alone, out of the bare frame (the launcher for the pointer with
`launcher.showOnHover`; its slot there is clicked or dragged as ever). The
rest of the edge brings the bar. Once the bar is out, the drawer comes
out of its pocket as it does from one that is always there, and the bar
stays until the drawer has gone. A drawer that came out of the bare frame
stays where it is: one the pointer brought keeps the bar in until it has
gone, and one opened to stay lets the bar out underneath it. Nothing else
comes out of the bar's own edge, so a bar tucked up a side has it to
itself.

On a wide bar (`bar.width` where the status lamps go two abreast, about
90 px at `appearance.ui` 1), workspaces and lamps form a two-column grid,
the tray lies in one row and the battery on its side. Status lamps, tray,
battery and workspaces then open their panels on a click, not on hover, so
the pointer can cross them on its way to a panel. There, audio mutes the
output on a middle click and the mic on a right click, Bluetooth switches
its radio on a right click, and notifications open the event log on a
middle click and silence on a right click. The notifications panel lists
the latest seven events and has a CLEAR ALL key, which takes every event
off the record, the ones not listed too.

`bar.clickToOpen` does the same on any bar: no entry opens its panel on
hover, only on a click (the core, the window legend, the lamps, the
battery, the clock and the wattmeter), with the lamps' own clicks moved to
the middle and right buttons as above. Every entry that opens a panel shows
the pointing hand.

A **right click on the bar** itself, anywhere but on a tray item or a
status lamp (a tray item opens its own menu, and the lamps keep the right
button for the switches above), opens the bar's menu at the pointer. It
has two rows. **BAR SETTINGS** opens the settings window on its Bar tab.
**EDIT BAR** turns the menu to a page for the changes made most often,
each seen on the bar at once and written to `shell.json`. The chips at its
head pick one of four leaves, the PROFILE key over them a fifth ([Bar
profiles](#bar-profiles)), and three keys stand under every leaf:

- **UNDO** takes the last change back, and the one before it at the next
  press, up to twenty. **Ctrl+Z** does the same while the page is up. A
  drag along the track, or an entry dragged along the bar, is one change.
- **RESET** puts the bar back as it was when the page opened.
- **DEFAULTS** makes it the shell's own bar: every setting under `bar`,
  the lamps, the tray's hidden names and a screen's own list with them
  (the sizes kept for each edge, `bar.sideSizes`, and the profiles
  stay). RESET and DEFAULTS are changes too: UNDO takes either back
  whole.

A key with nothing to do is dark. The changes are counted from when the
page opened and forgotten when it is put away. A change that moves the
bar to another edge shuts the page as SIDE does; opened again within two
minutes it is the same sitting, with its changes to take back and the
same bar to reset to. They cover what the page and the dragging change,
not what the settings window or an editor writes meanwhile. A profile
put on the bar, saved, renamed or removed is a change like the others.

**BAR**

- **WIDTH** (HEIGHT along the top or bottom): drag the track, turn the
  wheel over it (2 px a step), or press − and + (1 px). The reading turns
  amber and the bar takes the size when you let go, or a moment after the
  last press: the page stands against the bar and would otherwise move
  under the pointer.
- **SIDE**: the edge the bar stands on. The page shuts as the bar moves.
- **THIS SCREEN ONLY** gives the screen the menu was opened on a side
  and a size of its own (`bar.screens`: `side`, `width`, `height`), begun
  as what it has now. From then on SIDE and the size above change that
  screen's bar alone, and so does dragging its bar to another edge; the
  other screens keep everyone's. Off again, the screen's own are dropped
  and its bar goes back to everyone's edge and size. The frame, the
  panels out of the bar, the drawers on its edge, the launcher's slot and
  the room kept clear of windows all go by the bar of the screen they are
  on. A screen's own bar keeps one width and one height, whichever edge
  it is on (the sizes kept for each edge, `bar.sideSizes`, are everyone's
  bar's).
  A screen is known by its output's name: with one `shell.json` on
  several machines, two screens of one name (two laptops' `eDP-1`) share
  what is set here, unless it is under `hosts.<name>.bar.screens`.
- **ALWAYS SHOWN** and **CLICK TO OPEN** (`bar.persistent`,
  `bar.clickToOpen`).
- **WORKSPACE CELLS**: how many are shown (1 to 20), and **EMPTY CELLS**
  on or off.
- **CLOCK**: 24 hours, seconds, the date.
- **A BAR ON**, with more than one screen: a chip for each, lit where
  there is a bar (`bar.excludedScreens`). The last bar there is stays:
  the menu that would bring one back is on it.

**ENTRIES**

- Everything the bar can hold, in the bar's order. A click on a name
  takes it off the bar or puts it back (at the end); the arrows move it a
  place. WATTMETER is the `output` entry, POCKET the `spacer`.
- While the page is up, every entry on the bar itself wears an amber
  outline: take hold of one and drag it along the bar, a bright line
  marking where it would stand, and let go. (The entries open no panels
  meanwhile.) Up a side the core stays under the workspaces wherever it
  is dropped beside them.
- **OWN LIST** gives the screen the menu was opened on a list of its own
  (`bar.screens`), begun as a copy of what it shows; from then on the
  page and the dragging change that list and the other screens keep
  theirs. Off again, the screen's list is dropped and it shows
  everyone's. The entries, the side and the size can differ between
  screens (THIS SCREEN ONLY on the BAR leaf for the last two); the lamps,
  the clock and the rest are the same on all of them.

**LAMPS**: each status lamp on or off (`bar.status`).

**TRAY**: what is in the tray now, lit where it is shown; a click leaves
an item out by its id, or puts it back (`bar.tray.hidden`). Names left
out that nothing in the tray answers to just now are listed as *not
running*: a click drops the name.

The arrow in the page's header goes back to the two rows. A second right
click on the bar puts the menu away.

A panel that comes out of the bar goes back in when the pointer leaves, or,
if you clicked for it, on Escape or a click elsewhere. The lock key in its
header keeps it out through all of that and gives the keyboard back, so you
can work with it standing there. Press the key again, click the panel's bar
item or open another panel with a click to let it go (`crit-shell ipc call
bar close` does too). Your close-window key passes a locked panel by and
closes the window under the pointer, as it does for any locked plate (the
dashboard, the rack, the launcher, the calculator, the timer, the
assistant); with an unlocked one out as well, it puts that one away first.

What flashes or ticks on the bar is drawn in a small window of its own while
it does: a flashing lamp, the clock's digits, the battery while it charges
or runs low, an urgent workspace, the ring round the armed SCRAM. The bar
is part of one screen-sized window, and a flash there would have the whole
screen put together again each time; this way only those few pixels are.

### Bar profiles

A profile is a named copy of the bar's layout: one for the desk with its
big screens, one for the road. Over the chips of EDIT BAR the **PROFILE**
key names the one in force (NONE at first; `· CHANGED` once the bar is no
longer what it holds) and turns the page to the PROFILES leaf:

- Type a name and press Enter or **SAVE AS**: the bar as it stands is
  kept under it. A profile saved here holds the bar's side, its width and
  height, whether it is always shown, its entries (and each screen's own
  list, side and size) and the status lamps.
- A click on a profile puts it on the bar: the settings it holds are
  copied over the bar's, in one change that UNDO takes back. The rest of
  the bar stays as it is.
- The keys at the end of its row: the disk keeps the bar as it stands
  now under that name (a profile changes only when you save it); the
  screen ties it to the screens connected now, or unties it (lit while
  tied); the pencil puts its name in the field to be changed; the bin
  removes it.

A profile tied to screens is put on by itself: when a screen is plugged
in or taken out, the shell waits a moment for them to settle and looks
for a profile whose every output is connected. Of several, the one that
names the most outputs is taken, then the first by name; a toast says
which went on. It looks only when the set of screens changes: a profile
you pick by hand stands until then, over a restart of the shell too. The
profile already in force is not put on again, so what you changed on it
since stays; but changes not saved into a profile are lost when another
one takes its place, by hand or by a screen. With no profile tied to any
screen nothing ever switches by itself.

In `shell.json` a profile is the keys of `bar` it holds, written as they
are there, and an optional `outputs`:

```json
"bar": {
    "profiles": {
        "docked": {
            "outputs": ["Dell Inc. DELL U2720Q 7XKJ123", "eDP-1"],
            "side": "left", "width": 90,
            "entries": ["logo", "workspaces", "spacer", "tray", "status", "clock"]
        },
        "travel": { "outputs": ["eDP-1"], "side": "bottom", "height": 44, "persistent": false }
    }
}
```

An output is named by its connector (`eDP-1`) or by what the monitor is
(`description` in `hyprctl monitors`: the same whichever socket it is
in, and what the screen key writes), in any case. One written by hand
may hold any key of `bar` (`"clock": { "showSeconds": false }`) or a
single one: only what it holds is changed. With the two above, the
laptop alone gets `travel`, and with the Dell plugged in `docked`, which
names more. `bar.profile` is the name last put on; the shell writes it,
and it rewrites `profiles` with the names and keys in alphabetical order
when the page changes one.

```bash
crit-shell ipc call bar profile travel   # put one on by name
crit-shell ipc call bar profiles         # list them, the one in force marked *
```

### The window panel

The active window's name on the bar opens a panel on that window: its
title, class, workspace, process and size, and keys to float it, pin it,
fill the screen with it, send it to another workspace and close it. Every
key acts on the window the panel shows, whatever has the focus by then.

CLOSE asks the window to go. The key beside it is for one that won't, and
has to be held: HOLD TO KILL sends its process SIGKILL (the key says which
process). The shell's own windows belong to the shell itself, bar and all,
so on one of those the key reads HOLD TO SHUT and shuts that window alone,
as its own close does; unsaved work is kept or asked about. The editor in a
process of its own (`editor.ownProcess`) is killed as any program is, and
what was unsaved is there again when you next open it.

### The reactor metaphor

| On the panel | Is really |
|---|---|
| Thermal power | CPU use |
| Core outlet | CPU package temperature |
| Primary pressure | Memory in use |
| Neutron flux | The CPU trace on the strip chart (last 3 minutes) |
| k<sub>eff</sub> | Whether load is rising (> 1, *supercritical*), steady (1, *critical*) or falling (< 1, *subcritical*). It's the ratio of this sample's smoothed CPU to the last one's, which is how the effective multiplication factor of a real core works. |
| Rods · cores | CPU cores and clock speed |
| Area radiation monitor | Nothing real: a mock Geiger tube in the core monitor. It reads ordinary background (~0.1 µSv/h) at idle, a little more under load, and alarms (ALERT 2.5, HIGH 25 µSv/h) when the core outlet runs hot. Its counts are random, so the reading wanders like a real survey meter's, and its dose adds up on the operator page. |
| Fuel channels | The busiest processes. Putting a channel's rod in sends it SIGTERM; scramming it, SIGKILL. |
| Gross output (MWe) | The power the machine draws, a megawatt to the watt: a laptop idles at about 6 MWe. On the power supply panel. |
| Load dispatch: base load / load follow / peaking | The power profile: saver / balanced / performance |
| Annunciator | Alarms for failed units, full or failing disks, critical journal messages, a stale flake pin and the like |
| SCRAM | Shut down. Every session action needs a 0.9 s hold, so you can't trip the reactor by accident. |
| Trip & restart / hot standby / cold standby / seal containment / end shift | Reboot / suspend / hibernate / lock / log out |

## Install

### NixOS with Home Manager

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
  # optional: written to ~/.config/criticality/shell.json
  settings = {
    bar.workspaces.shown = 8;
    plant.unitName = "UNIT 02";
  };
};
```

This starts the bar as a systemd user service with your graphical session.

For an Intel GPU's load by engine and the chip's power on the performance
page, also import the NixOS module (in the system configuration) and turn
on the GPU sampler:

```nix
imports = [ inputs.criticality-shell.nixosModules.default ];
programs.criticality-shell.gpuSampler.enable = true;
```

It installs `crit-gpu-sampler` as a wrapper with one capability,
`CAP_PERFMON`: the kernel keeps the xe driver's engine counters and RAPL's
energy counters behind it. The shell runs it only while the performance
page is open. Elsewhere `setcap cap_perfmon+ep` on
`libexec/crit-gpu-sampler` does the same.
To launch it from Hyprland instead, set `systemd.enable = false` and add
`crit-shell` to your autostart, or let `criticality.lua` do it (below).

The flake (`x86_64-linux`, `aarch64-linux`) provides
`packages.<system>.default`, `homeManagerModules.default`,
`nixosModules.default` and `devShells.default`.

Home Manager options:

| Option | Default | What it does |
|---|---|---|
| `enable` | `false` | Installs the package. |
| `package` | the flake's | The package to use. |
| `settings` | `{}` | Written to `$XDG_CONFIG_HOME/criticality/shell.json`, only when non-empty. |
| `hyprland.enable` | `false` | Links `share/criticality-shell/hypr/criticality.lua` to `~/.config/hypr/criticality.lua`. |
| `filePortal.enable` | `false` | The shell's file picker for other applications' dialogs, where Home Manager sets up the portals ([how](#other-applications-file-dialogs)). |
| `systemd.enable` | `true` | A user service, `criticality-shell`, that starts the shell (`Restart=on-failure`). |
| `systemd.target` | `config.wayland.systemd.target` | The target it's part of and wanted by. |

The NixOS module (in the system configuration) adds what needs root:

| Option | What it does |
|---|---|
| `gpuSampler.enable`, `.package`, `.group` (default `"users"`) | A `crit-gpu-sampler` security wrapper with `CAP_PERFMON`, run only while the performance page is open. |
| `chargeLimit.enable`, `.group` | Lets that group write the battery's charge sysfs files and Lenovo's always-on USB ([Switches](#switches-charge-limit-and-history)). |
| `turbo.enable`, `.group` | Lets that group turn the processor's turbo boost on and off ([Switches](#switches-charge-limit-and-history)). |
| `ddc.enable` | Turns on `hardware.i2c`; add your user to the `i2c` group ([Displays](#displays)). |
| `filePortal.enable`, `.package` | The shell's file picker for other applications' dialogs, where NixOS sets up the portals ([how](#other-applications-file-dialogs)). |

### Hyprland

The shell answers Hyprland's global shortcuts (`criticality:<name>`), so
it needs keys bound to them, and its layers want their own animations.
With a Lua config (Hyprland 0.57+), `hypr/criticality.lua` does both and
starts the shell. `programs.criticality-shell.hyprland.enable = true` links
it to `~/.config/hypr/criticality.lua` (or copy it from the package's
`share/criticality-shell/hypr/`); then, in your `hyprland.lua`:

```lua
require("criticality").setup({
    -- each overrides a default key; a list for several, false for none
    keys = { dashboard = "SUPER + D", controls = "SUPER + C" },
    -- false when the systemd service starts the shell
    autostart = true,
})
```

The defaults are the table at the top of the file: Super tapped on its
own for the launcher, Super+L to lock, Alt+Tab for the window switcher,
Print for the shutter, the media and brightness keys, and so on. With a `hyprland.conf`, bind the same
shortcuts yourself ([Keybinds](#keybinds-ipc)).

The default keys (`M.keys` in `hypr/criticality.lua`; override any in
`setup({ keys = { … } })`):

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
| Brightness keys | Backlight, or a desktop's monitors |
| Ctrl+Super+Shift+R / Ctrl+Super+Alt+R | Kill / restart the shell (on release) |

The control panel, settings, timer, stopwatch, checklist, terminal, recording a window
(`criticality:recordWindow`), the pick mode (`criticality:pick`) and a few
others have shortcuts with no key by default.

Two Hyprland plugins go with the shell, and it runs without either. Its
own, `criticality-scram`, has the SCRAM close ([SCRAM close](#scram-close)),
floating windows that let go, and palm rejection (below). The other,
[hyprshapes](https://github.com/taksyon/hyprshapes), is a project of its
own and gives windows other shapes than a rectangle
([Window shapes](#window-shapes)).
`programs.criticality-shell.hyprland.plugin.enable = true` builds both
against your `pkgs.hyprland`, and `setup()` loads them. Without Nix, build
the first with `make -C hyprland-plugin` and hyprshapes as its README says,
and give `setup()` their paths:

```lua
crit.setup({
    plugin = "/path/to/criticality-scram.so",
    hyprshapes = "/usr/lib/hyprland/plugins/hyprshapes.so",
})
```

If something else loads hyprshapes already (hyprpm, or a `hl.plugin.load`
of your own), leave that path out, or with Home Manager set
`setup({ hyprshapes = false })`: a plugin must not be loaded twice.
`setup({ plugin = false })` loads neither. A plugin only loads into the
Hyprland it was built against, so rebuild both after a Hyprland update.
Close windows with `require("criticality").close()` so the SCRAM plays
before the window goes.

The shell's own app windows (files, the editor, the assistant, the shift
log and the rest) take a tile in Hyprland's layout as they open
(`windows.tile`, on by default; Settings, Appearance, "Shell windows
tile"). Turned off, they float, centred, at the size they ask for or the
size you last gave them, and the ones open at the time are tiled or
floated at once. The darkroom, the [file picker](#file-picker) and the
[settings window](#settings) always float, and a window put back after a
restart comes back tiled or floating as it was left. `setup()` floats
them until the shell says otherwise; the shell switches that rule over
`hyprctl eval`, as it starts and again after each config reload, so it
needs the Lua config (with hyprland.conf, write a `windowrule` for class
`org.quickshell` yourself). A rule of your own that floats that class by a
tag wins over the shell's, as Hyprland goes over the tag rules again after
all the others: leave `org.quickshell` out of it. A window that has to come over the darkroom
(the shift log, handed a shot) is floated as it opens all the same.

The shell's plugin lets a floating window go when the pointer leaves it
(`windows.unfocusOnLeave`, [config](config.md#windows)). With Hyprland's
follow-mouse, focus moves to whatever window the pointer enters, but
leaving a floating window for the bare desktop kept it focused: the
desktop is the wallpaper, which takes no focus. Now the window loses focus
there and shows as inactive, and coming back over it focuses it again. It
takes a real leave: a window focused from the keyboard or the switcher, or
opened while the pointer was out on the desktop, keeps focus until the
pointer has been over it and left, and a pointer that doesn't move never
unfocuses. Crossing the bar, the frame or a popout on the way out counts as
leaving once the pointer reaches the desktop; holding a button (a drag, a
text selection), an open menu, a fullscreen window and touch never do. The
rules in full are in `hyprland-plugin/README.md`.

It also keeps a hand resting on a touchscreen away from the apps
(`touch.*`, [Palm rejection](#palm-rejection)): touches while the pen is
near, and touches beside one already held back, never reach a window,
and Hyprland neither refocuses nor swipes for them.

Without Home Manager, `nix run .#` or `nix profile install .#` gives you a
`crit-shell` command.

The package bundles the plugin, and points the shell at Hack Nerd Font,
DejaVu Sans (for symbols Hack lacks), STIX Two Math (the graphing calculator's) and Material Symbols Sharp from nixpkgs, so you don't need any
fonts installed.
It also brings `brightnessctl`, `wl-copy`, `notify-send`, `bc` (the
calculator's sums), libvterm (the terminal tray's screen), libzip (the
spreadsheet's Excel files) and KDE's
KSyntaxHighlighting (the text editor's syntax colours) for the shell to run, and for the tool rack `cliphist`,
`hyprpicker`, `ffmpeg` and Qt Multimedia (TRIM VIDEO and the sound trimmer) and `tesseract` with English (a `tesseract` earlier on your
`PATH` wins, for other languages). Something still has to record the
clipboard history ([Tool rack](#tool-rack)).

### Arch Linux

`packaging/arch/PKGBUILD` builds the tip of the main branch into a
`criticality-shell-git` package:

```bash
cd packaging/arch && makepkg -si
```

`packaging/arch/release/PKGBUILD` builds the tagged release instead, as
`criticality-shell`; the two packages replace each other.

It installs the plugin, the shell under `/usr/share/criticality-shell`, and
the `crit-shell` and `crit-shell-restart` commands, and pulls in Quickshell,
Qt and the fonts from Arch's own repositories; the tools behind single
features (the recorder, the text grab, the night light, …) are optional
dependencies, listed with what each is for. Start it with `crit-shell -d`,
or from Hyprland through `/usr/share/criticality-shell/hypr/criticality.lua`
as under [Hyprland](#hyprland). The two Hyprland plugins (the SCRAM close,
window shapes) are not in the package, since each has to be built against
the Hyprland you run: `packaging/arch/README.md` has the steps.

One thing differs from the Nix package: what the NixOS modules set up round
the shell is yours to set up: Suricata and the
firewall log for the network monitor, the blocklist's timer, the update
commands (`updates.*` are NixOS's by default).

### Other distributions

You need Quickshell 0.3 or newer, Qt 6.5 or newer (with its Wayland client
module), PipeWire, libxkbcommon, wayland, libvterm 0.3, libzip and KDE's
KSyntaxHighlighting 6 (`syntax-highlighting` on Arch, `libkf6syntaxhighlighting-dev`
on Debian; all with their development headers), wayland-scanner, CMake, Ninja, pkg-config, and the
[Material Symbols Sharp](https://github.com/google/material-design-icons/tree/master/variablefont)
fonts, [Hack Nerd Font](https://www.nerdfonts.com/font-downloads) (the
"Hack Nerd Font Propo" family), DejaVu Sans and, for the graphing
calculator, [STIX Two Math](https://github.com/stipub/stixfonts). For the brightness gauge
to set the backlight, have `brightnessctl` on your `PATH` (the Nix package
brings its own); for screenshots on the clipboard,
`wl-copy` (wl-clipboard). The screenshot editor is built in; an outside one
(Shift+E in the preview) is whatever `screenshot.editor` names. The control panel uses `rfkill`
(util-linux) for airplane mode, `wf-recorder` and `slurp` to record the screen,
`gpu-screen-recorder` to record a single window,
`xdg-user-dir` to find your videos directory, `pactl` (PipeWire's Pulse
server) to record sound and microphone together, and `notify-send` to say
where a recording went. The emoji picker needs the Noto Color Emoji font (or set
`emoji.font`), the calculator `bc`. The tool rack uses `cliphist` for the clipboard history,
`hyprpicker` for the colour pick and `tesseract` (with the language data for
`screenshot.textLanguages`) for the text grab. [Other programs' colours](#the-colours-of-other-programs)
use `dconf` for GTK's light or dark.

```bash
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
```

```bash
cmake --build build
```

```bash
sudo cmake --install build
```

```bash
quickshell -c criticality
```

That installs the plugin to `/usr/lib/qt6/qml/Criticality` and the shell to
`/etc/xdg/quickshell/criticality`. If your distribution keeps QML modules
elsewhere (`qtpaths6 --query QT_INSTALL_QML` says where), pass
`-DINSTALL_QMLDIR=…` to match.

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
- Arch: `makepkg -si` again in `packaging/arch`.
- CMake: pull, rebuild and install again, then restart the shell.

### Hacking on it

```bash
nix develop
```

```bash
cmake -B build -G Ninja && cmake --build build
```

```bash
QML_IMPORT_PATH=$PWD/build/qml quickshell -p .
```

Quickshell reloads QML when you save. Only changes to `plugin/` need a rebuild.

The build also compiles the shell's QML to Qt's bytecode, which takes
about 0.8 s off a start. Each compiled file goes by a checksum of the source
it was made from, and by the version of Qt: a file you edit, or one built
for another Qt, is loaded from its source, so there is no cache to clear. `QT_LOGGING_RULES=criticality.compiled.debug=true` prints which way
each file was loaded.

## Configuration

The shell reads `$XDG_CONFIG_HOME/criticality/shell.json` (or the file named by
`$CRITICALITY_CONFIG`) and reloads it when it changes. Every key is optional:
anything you leave out keeps its default. [docs/config.md](config.md)
lists every key with its default and what it does, and the
[settings window](#settings) sets each of them without the file open.
[assets/shell.default.json](../assets/shell.default.json) is the whole file
at its defaults, to copy and start from.

Text sizes are logical pixels, so they follow your monitor scale. The default
body text is 14 px and the smallest labels 11 px, the usual desktop sizes; set
`appearance.fontScale` if that reads too small or too large on your screens.

### One file, several machines

One `shell.json` can serve several machines (kept in git, say) and still
give each a few settings of its own. Its `hosts` key holds, for each host
name (as in `/etc/hostname`), a part of the file written as the whole file
is; on that machine the shell runs with it laid over the rest:

```json
{
  "bar": { "side": "top" },
  "hosts": {
    "yoga9i": { "appearance": { "fontScale": 1.2 }, "bar": { "side": "left" } }
  }
}
```

On `yoga9i` the bar stands on the left with larger text; everywhere else it
is on top. Objects are merged key by key, a list or a value replaces the
shared one whole, and a key set to `null` in an entry is taken out there
(a key of a shared map dropped on one machine, or a setting at its
default, or a whole section at its defaults, whose keys are then written
to the entry); an edit to an entry applies live like any other. A change the shell writes
(the [settings window](#settings), the bar dragged to another edge, a
calendar subscribed to) goes into this machine's entry when the entry
already has that key, and to the shared part otherwise, so the other
machines keep theirs. The bar's sizes follow `bar.side`, and a key taken
out of a map in the settings window on a machine whose entry holds the
map is written there as a null. `$CRITICALITY_HOST` names the machine in place of
`/etc/hostname`. The older `plant.hosts` and `idle.hosts` still work, and
win over `hosts` for the keys they give. What the shell runs with, the
entry laid over the file, is written to
`$XDG_RUNTIME_DIR/criticality/shell.in-force.json` (an app of the shell
that is a process of its own writes one too, with its name in it).

### Colours

Eight schemes of its own come with it, and ten taken from well-known
editor themes (below):

| Scheme | Look |
|---|---|
| `dark` | The default: the reactor hall at night, black plate and lit lamps. |
| `light` | The day shift: pale instrument-grey paint, the same red, teal and amber deepened to read on it. |
| `dark-grey` | The hot cell, in bare metal: gunmetal plates in a carbon frame, grid-iron and brushed-steel edges, chrome engraving and type, lit in colours of their own. Corium (the molten core's red-orange) for alarms, Yellowcake for warnings, Cherenkov blue for coolant, Tritium green, Sodium-lamp orange, Cobalt-60 blue and Americium violet. |
| `light-grey` | The radiochemistry lab: agate-grey cabinets, a shade darker than the usual enclosure grey, with legends printed in the bench's colours. Trefoil magenta (the radiation sign's original 1946 colour) for alarms, Sodium-fire orange for warnings, Heavy-water petrol blue for coolant, Trinitite green, Yellowcake mustard and Neptunium violet. |

| `dark-high-contrast` | Emergency lighting: black plates, light-grey edges, white text and lamps bright enough to read at a glance, every one 7:1 or better against black. |
| `light-high-contrast` | The survey sheet: white plates, black edges and text, and lamps deep enough to read like print, 6.7:1 or better against white. |
| `dark-sanrio` | The sleepover: the same room with the lights off and a bow in its hair. Plum-black plates, lilac edges, pink-white type, and lamps off a sticker sheet: bow pink for the alarm, custard for the warning, cloud blue for nominal, mint for good and lilac for the extra. |
| `light-sanrio` | Strawberry milk: pink plates in a whipped-cream frame, ribbon-pink edges and plum ink, the same sticker sheet deepened to print on pink (ribbon red, custard, cloud blue, clover, purple). Its glass is plum, lit in candy. |

The editor themes, a dark and a light one of each, under the names their
authors give them:

| Scheme | Theme |
|---|---|
| `tokyo-night` | Tokyo Night, its "Night" style (the darkest of its three dark ones): ink-blue plates, a darker frame, lamps in its neon red, orange, cyan, green and magenta. |
| `tokyo-night-day` | Tokyo Night's light style, "Day": pale blue-grey plates and blue ink. A soft theme: its text and lamps are fainter on the plate than the shell's own light scheme. |
| `github-dark` | GitHub's dark default: blue-black plates, an almost black frame, Primer's lamps. |
| `github-light` | GitHub's light default: white plates in a pale grey frame, Primer's inks. |
| `one-dark` | Atom's One Dark: slate plates and soft lamps. |
| `one-light` | Atom's One Light: off-white plates, clear inks. |
| `gruvbox-dark` | Gruvbox dark, medium contrast: warm charcoal plates, cream type, retro lamps. |
| `gruvbox-light` | Gruvbox light, medium contrast: cream plates, the faded inks. |
| `catppuccin-mocha` | Catppuccin's darkest flavour, Mocha. Its colour names are the shell's own, so it goes in as it is. |
| `catppuccin-latte` | Catppuccin's light flavour, Latte. Its yellow, peach and sky are pale on its paper, here as in an editor. |

Their colours are the themes' own, copied from the palettes they publish
and not adjusted. What the shell decides is where each goes: the editor's
background is the plate, the darker chrome round it (side bar, title bar)
the frame, comments and line numbers the engraving. The roles stay put, so
a gauge reads the same in every scheme: the theme's red rings the alarm
(even where the theme's own accent is blue or mauve), its yellow warns,
its cyan or aqua is nominal, its green good, its purple the violet extra.
A light one's display glass is its dark sibling's, lit in the sibling's
colours: Latte's clock is Mocha's.

Clocks, counters and chart traces sit behind a display window: smoked glass
that stays dark in every scheme, as real instrument displays do, with its own
lit colours. On the light schemes that means a clock is lit on glass rather
than printed on the plate. The core view looks out through a dark viewport
for the same reason. A scheme sets the glass and its colours as `display`,
`displayEdge`, `displayGrid`, `displayText`, `displayLabel`, `displayBright` (the
brightest text on it: without one, the scheme's own on a dark scheme and
near white on a light one) and
`displayRed`/`Yellow`/`Teal`/`Green`/`Mauve`/`Sky`/`Peach`/`Blue`; a scheme
file without them gets dark glass and the default lamps when it's light, and
its own plate and lamps when it's dark.

The grey, high-contrast and sanrio ones and the editor themes are generated by `tools/gen-schemes.py`. Switch schemes in the
launcher with `:scheme`, or set `appearance.scheme`. A scheme
picked in the launcher is kept in `$XDG_STATE_HOME/criticality/scheme.json`
and wins over `appearance.scheme` until you pick another.

`appearance.scheme` also takes a scheme file of your own, in either format:

- **`scheme.json`**: the file the Caelestia CLI writes, for example
  `~/.local/state/caelestia/scheme.json`. Point `appearance.scheme` at it and
  the bar recolours itself whenever you switch schemes.
- **A `name hex` list**: like the bundled ones in `assets/scheme/`
  (`criticality-dark.txt` and so on).

A file set there is offered in `:scheme` alongside dark and light.

**The scheme editor**, on the [settings window](#settings)'s Appearance ›
Colours page, makes a scheme of your own from the one that is on. Every
colour the shell reads from a scheme is listed there in groups (plates,
ink, lamps, containers, the display glass), each with its hex, the shell's
own name for it where it has one (`accent`, `edge`, `engraving`, …) and
its contrast ratio against what it is drawn on (WCAG 2: 4.5 is AA for text,
7 AAA, 3 for large text and a control's edges), graded AAA, AA, LARGE or
LOW. Pick one to set it on the colour wheel or by hex. A change shows on
the whole shell at once, the window included, and stays a preview until it
is saved. Beside the wheel the pairs that matter most are read out (body
text, labels and engraving on a plate, each lamp on a plate, a legend on a
lit annunciator window, each readout on the glass), over a specimen plate.
**Save as** writes the whole scheme as a `name hex` list to
`$XDG_CONFIG_HOME/criticality/schemes/<name>.txt` and switches to it;
**Save** writes over one of those. Schemes there are offered in `:scheme`
too. Switching scheme, or **Drop changes**, gives up what isn't saved.

The bar uses the Material roles (`primary`, `surfaceContainer`, …) as
Caelestia does. It also uses the Criticality names `red`, `teal`, `amber`,
`yellow` and `blue` for the accent, coolant, hazard, uranium and ion colours.

### The colours of other programs

With `colours.apps` on (Settings, Appearance › Look, "Colours of other
programs"; off by default), GTK programs, Qt programs and Hyprland's window
borders and shadow follow the shell's scheme, light ones too. A scheme you
are trying out in the editor is sent on once it has stood still for a moment.

Not everything can change while it is open:

| | With the scheme | After you start the program again |
|---|---|---|
| Hyprland's borders and shadow | the colours, at once and with no config reload | |
| Qt programs, through [qtengine](https://github.com/kossLAN/qtengine) | the colours | a program written in QML alone |
| GTK 3 (Thunar) | the icons | the colours, and light or dark |
| GTK 4 and libadwaita | everything, when you go from a dark scheme to a light one or back | the colours, between two dark schemes or two light ones |

GTK 3 reads its colours once, as a program starts, and they lie over the
theme's: an open one stays dark when you go to a light scheme. Some programs
stay running with no window open: for Thunar, `thunar -q` ends it, and the
next window has the new colours.

**Terminals are left out**: they keep the colours of their own settings. So
does anything that draws itself with colours of its own, such as a browser's
pages or an editor's theme. (Going to a light scheme or back does change the
desktop's light or dark preference, and what goes by that follows: many
programs, and web pages in a browser set to the system's theme.)

`crit-shell ipc call colours apps` says how each of the four is hooked up on
your machine, and which files were left alone.

**What is written.** The shell makes its files in
`$XDG_STATE_HOME/criticality/app-colours`: `gtk.css`, `qt.colors` (a KDE
colour scheme), `hyprland.lua` and `state.json` (what was set before). Each
says in its first line that the shell made it, and a file there or in
`~/.config` that does not say so is never written over: the shell leaves it,
tells you once in a toast and goes on with the rest. Over `dconf` it also
sets three keys of `/org/gnome/desktop/interface/`: `color-scheme`, and
`gtk-theme` and `icon-theme` where the other one of the pair is installed
(`adw-gtk3` and `adw-gtk3-dark`, `Papirus-Light` and `Papirus-Dark`).

**Hooking it up:**

- **GTK**: where you have no `~/.config/gtk-3.0/gtk.css` or
  `~/.config/gtk-4.0/gtk.css`, the shell makes one, and there is nothing to
  do. Into one of your own (or Home Manager's) put this line, with your own
  home directory in it. GTK takes an `@import` anywhere in the file, and at
  the end it goes over the colours above it. With no such file yet, GTK
  prints a warning and goes on. (A line of your own added to one the shell
  made makes the file yours: the shell leaves it alone from then on, and
  does not take it away.)

  ```css
  @import url("file:///home/you/.local/state/criticality/app-colours/gtk.css");
  ```

  GTK 3's stock theme uses few of these colours:
  [adw-gtk3](https://github.com/lassekongo83/adw-gtk3) as the theme uses
  them all. Its GTK 4 half keeps a blue accent, though, unless the
  `gtk-4.0/gtk.css` also has this line (the shell's own has it):

  ```css
  :root { --accent-bg-color: @accent_bg_color; }
  ```

  Light or dark needs `dconf` (the Nix package brings its own;
  elsewhere install it), and GTK 4 is told of it by the desktop portal, so
  have `xdg-desktop-portal-gtk` running. Under X11 or XWayland GTK reads
  `settings.ini` instead, which the shell leaves alone, so such a program
  gets the colours but stays with the theme named there. A
  `gtk-application-prefer-dark-theme` in GTK 3's `settings.ini` keeps it dark
  whatever the scheme: take it out.
- **Qt**: install qtengine, set `QT_QPA_PLATFORMTHEME=qtengine`, and name
  the shell's file in `~/.config/qtengine/config.json`:

  ```json
  { "theme": { "colorScheme": "/home/you/.local/state/criticality/app-colours/qt.colors" } }
  ```

  Take `QT_STYLE_OVERRIDE` out of your environment (NixOS sets it for
  `qt.style`): a style like `adwaita-dark` has colours of its own and shows
  none of these. The file has to be there, for without it Qt is KDE's light
  grey. So the shell leaves its last one in place when you turn this off. To
  have colours of your own come back instead, put a KDE colour scheme at that
  path yourself, before you turn this on, with
  `# criticality-shell's default` as its first line: the shell keeps a copy
  beside it and puts it back.
- **Hyprland**: with a Lua config there is nothing to do. The shell sets
  the four window border colours and the shadow's, and sends them again after
  a config reload. A `hyprland.conf` gets none of it. For other colours, or
  to have them from the first moment of a login, give your config a function
  named `criticalityRecolour`. The shell then calls that and sets nothing
  itself:

  ```lua
  function _G.criticalityRecolour()
      local state = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
      local ok, scheme = pcall(dofile, state .. "/criticality/app-colours/hyprland.lua")
      if not ok or type(scheme) ~= "table" then scheme = {} end
      hl.config({
          general = {
              col = {
                  active_border = "rgb(" .. (scheme.primary or "ff474c") .. ")",
                  inactive_border = "rgb(" .. (scheme.outline or "6e7681") .. ")",
              },
          },
      })
  end
  criticalityRecolour()
  ```

  Read the file with `dofile`, not `require`: Hyprland watches what
  `require` finds and reads the whole config again each time it is written.
  With `appearance.windowBorders` on, the borders take the frame's line
  colour as before, over all of this.

**Turned off**, the shell takes its files away, sets the three keys back to
what they were (one you have changed since stays as you set it) and tells
Hyprland, which reads its config again if it has no `criticalityRecolour`.
GTK programs that are open keep the colours until you start them again.

If Home Manager sets one of those three keys (`dconf.settings`), it sets it
again at every rebuild and boot: take it out there, or light and dark go
back to its value until you next switch schemes.

### The plain look

`appearance.look` (Settings, Appearance, "Look") is `"reactor"`, the control
room, or `"plain"`: rounded corners, a sans face, sentence case and everyday
names, with no levers, plates or engraving. It has the same controls and
follows the same colour scheme, dark or light. It changes at once, both ways.

**It is unfinished: only the [control panel](#control-panel) follows it yet**,
and everything else stays as it is. The text is in `appearance.sansFont` if
you have changed that from its default, else in your system's own sans.

## Frame tools

The event log, the assistant, the level gauges, the calculator, the
timer and the checklist come out of the right frame (the left, along a bar on the right),
and the launcher out of the bottom. `border.tools` sets how they show
there while they are put away:

- `"slots"` (the default): a lit slot for each, shining softly at rest,
  brighter under the pointer, fully lit while its plate is out or
  something is going on (unread events, a running timer, Claude at work
  or with a reply you haven't read). Claude's slot is teal while Claude
  is at work and orange while a reply waits to be read.
- `"dark"`: the same slots in the same places, unlit at rest: no glow and
  no colour, only the slot's engraving. Resting the pointer against an
  edge of the screen (`border.toolsDwell`, 180 ms) wakes the slots in that
  edge, which stay lit a moment after it has gone. A slot lights by itself
  only when its tool wants looking at: steady for Claude waiting for
  leave or with a finished reply you haven't read yet, flashing for a
  timer ringing or a critical notification. Unread
  events and a running timer light nothing (the bar's lamps say those).
  The gauges' mark shows only while they are out.
- `"bay"`: no slots at all. One service bay at mid-height of the tool edge,
  marked by two seam ticks in the frame's own line, holds all six. Rest
  the pointer on that stretch of frame and a rail of keys comes out: LOG,
  ASSISTANT, LEVELS, CALC, TIMER, CHECKLIST, each with what its tool has to
  say (work orders open, Claude busy, asking, with a NEW MESSAGE or with
  agents AT WORK after the reply, the volume, time left, how many items
  are left). A key brings its
  tool's plate out and the rail goes back in: the assistant, the
  calculator, the timer and the checklist level with their keys (under a bottom bar too,
  where their slots would otherwise move to the top frame) and the gauges
  at mid-height, as ever. LOG is the shift log's key: it opens the logbook
  and the work orders in their window, on today's page (the event log
  still comes out of the frame from the bar's notifications lamp, its
  shortcut and `crit-shell ipc call notifs toggle`). A key whose
  plate is out stands latched, and pressing it puts the plate away (on
  TIMER with the bell going, it stops the bell first). The wheel on LEVELS
  turns the volume without bringing the rods out.

  With `border.toolsRelease` on (Settings, *Open on release*; off until
  asked for), one stroke on a touchpad does it: run the finger to the frame, wait
  for the rail, go on to a key and lift the finger there. The key it is
  lifted from opens. A finger that has not moved since the rail came out
  opens nothing, nor do two fingers or a lift off the rail; a tap or a
  click opens a key as ever. For this the shell reads the touchpad
  itself while the rail is out, and only then (`libinput record`, as you:
  it takes the `input` group, and without that a key is tapped).
  The whole rail is keys: between two of them, or between them and the
  edge of the screen, the pointer is on the nearest.

  The rail has a fixed place and its keys keep their order, so each key
  lines up with its own stretch of frame: a click on the frame there,
  without waiting for the rail, opens that tool at once. A click anywhere
  else on the tool edge shows the rail and holds it out until a click
  elsewhere, as do a finger on the edge (a tap, or a stroke either way: no
  tool opens under it, so the rail waits for a tap on a key or elsewhere)
  and `crit-shell ipc call bay toggle` (`open`, `close`).

  A **right click on the rail**, or on its stretch of frame, puts **EDIT
  RAIL** out beside it (`crit-shell ipc call bay edit` does too) and holds
  the rail: every tool as a row, lit while it has a key. A click on a row
  takes the tool off the rail or puts it back where it was; the arrows
  move it a place up or down; DEFAULTS is all six in the shell's own
  order. The rail follows at once, and each change is written to
  `shell.json`. A second right click puts the page back in. A tool whose
  own setting has it off (the calculator with `calculator.enabled` false,
  say) reads OFF and has no key whatever the list says.

Which tools, and in what order, is two settings that hold in all three
ways of showing them. `border.toolsOrder` is the order: down the rail,
and with slots the order of the calculator's, the timer's and the
checklist's under the gauges (the event log's slot, the assistant's and
the gauges' mark keep their places). A name the shell does not know is
passed over, and a tool the list does not name stands after those it
does, so a list written today still shows a tool the shell gains later.
`border.toolsHidden` names the tools left out: no key and no slot. One
left out still opens by its shortcut and its IPC call, and the gauges
still come out as the volume changes.

  The control panel or the apparatus rack out of a corner on the same
  edge (the control panel's bottom right under a top bar) stays out while
  the pointer runs up the frame beside it into the bay's stretch: the
  rail comes out over the plate, and the plate goes only once the
  pointer is off both.

  A tool that wants looking at puts a flag out of the frame at its key's
  place: steady amber for Claude waiting for leave, steady orange for a
  reply of Claude's that finished while you weren't looking (the ASSISTANT
  key reads NEW MESSAGE, in orange, until you open the plate on that tab;
  the short stripe on that flag's outer edge is cyan),
  flashing red for a timer ringing (a critical notification flashes the
  bar's lamp, not a flag here). A click on it opens the tool, on the tab that wants you. The pointer resting on the
  orange flag brings the reply itself up beside it: the tab it is from,
  then its words, plain, up to about 1,200 characters or sixteen lines,
  with MORE ON THE TAB under them where it was cut. Reading it there
  leaves it a new message and the flag out; the pointer gone, so is the
  tip. One flag is out at a time,
  the most pressing; any other, and every one while some tool's plate is
  out, keeps to the frame as a lamp lit in it at the same place. Colour on
  the rail says condition only (teal: going on, orange: a reply to read,
  amber: waiting for you, red: now); the keys are otherwise all one metal.

  Which tools have a key follows their own `handle` settings
  (`notifications.handle`, `assistant.handle`, `calculator.handle`,
  `timer.handle`) and `osd.enabled`; the checklist always has one.

In `"dark"` and `"bay"` the launcher's slot in the bottom frame (it has
one up a side bar) is unlit at rest too, wakes with the pointer against
the bottom frame and is lit while the launcher is out. The idea of both is the dark cockpit rule:
while all is well nothing at the edge of the screen is lit, so nothing
there draws the eye from the window being worked in.

### Which plate is on top

Plates that come out over each other (the assistant and the apparatus
rack, the dashboard and the control panel, a bar panel and whatever is
beside the bar) stack in the order you brought them out: the last one is
on top. Bringing one out again while it is already out puts it back on
top: hovering its corner or edge, its shortcut, its slot or bay key, or
IPC. Its shortcut, slot or bay key, pressed while the plate is out but
partly under another, brings it up instead of putting it away; pressed
again, it goes. A click anywhere on a plate, or on a tray it puts out
(the dashboard's terminal and fuel channels, a bar panel's tray menu),
brings it up too, as a click does a window. A plate is solid: a click or
a turn of the wheel on a bare part of the one on top (its rim, the room
between two rows) stops there, and does nothing to the plate under it.
The level gauges come up on
top each time they come out or a level changes. The bar and the frame
stay under every plate, and the service bay's rail, toasts and
notification cards over every one. The shell's screen-wide layers (the
window switcher, mimic panel, fuel map, cheatsheet, SCRAM confirm and
two-key authorisation) and the on-screen keyboard are always over all of
them.

### Sizing a plate

The assistant plate, the event log, the launcher and the emoji picker can
be made wider or narrower, and taller or shorter, by dragging their
edges. With the pointer on an edge that can move, the cursor turns to a
resize arrow and a thin teal line lights along that edge; drag it, and
the plate follows, with its width (W) or height (H) shown in plate units
while you drag. A double click on an edge gives that length back to its
default, which is the setting's again. A size dragged wins over the
setting until then; changing the setting afterwards lets the dragged
size go.

| Plate | Its width | Its height | Limits |
|---|---|---|---|
| Assistant | the free edge (`assistant.width`) | top or bottom: both move, as it stays level with its slot | 320 units to half the screen wide, 260 to what the frame has room for |
| Event log | the free edge (`notifications.logWidth`) | its foot (its top stays in the corner; as tall as the frame to start with) | 300 units to half the screen wide, 200 units to the frame's height |
| Launcher | either side: both move, as it stays centred (`launcher.width`) | its top, in whole rows (`launcher.shown`) | 420 to 1400 units wide, 3 to 20 rows, never more than the screen has room for |
| Emoji picker | either side, in whole glyphs (`emoji.columns`) | its top, in whole rows (`emoji.rows`) | 8 to 28 glyphs across, 3 to 14 rows, never more than the screen has room for |

A launcher brought up by the pointer (`launcher.showOnHover`) stays up
while the pointer rests on one of its edges, as anywhere else on it, and
while an edge is held, even with the pointer outside it; it goes once
you let go out of it.

The sizes are kept in `$XDG_STATE_HOME/criticality/plates.json` (by
plate, in plate units, so they follow the UI scale) and are the plates'
sizes from then on, after a restart too, on every screen. The other
plates keep the size they give themselves: the dashboard's pages, the
bar's panels (the calendar and the clock among them), the calculator,
the chronometer, the control panel, the apparatus rack and the tool rack
are laid out to fixed sizes their contents do not reflow from.

A plate you have [moved](#moving-a-plate) keeps the edge across from the
one you drag where it is, as a window does, rather than moving both.

### Moving a plate

Seven plates can be dragged along the edge of the frame they come out of,
to where you need them: the launcher and the emoji picker along the
bottom, the dashboard along the top, and the assistant, the calculator,
the chronometer and the checklist up and down their side.

Take a plate by what joins it to the frame: either of the two gussets
that brace it, or the strip of bare steel between them. The cursor there
turns to an arrow that shows which way the plate goes, and a thin teal
line lights along the join. The plate goes with the pointer and stops
clear of the frame's corners. A click there moves nothing. Dragged near
the place it takes by itself, it drops into it; a double click puts it
back there from anywhere.

- The place is kept in `plates.json` beside the size, as a part of the
  room there is along that edge, so it holds on another screen, at
  another UI scale and for a plate of another size, and after a restart.
  The calculator, the chronometer and the checklist keep one place for
  the side and another for the top frame.
- The launcher's slot, and the strips of frame that bring the launcher
  and the dashboard out for the pointer, go along with the plate. Out of
  a bar's pocket they stay in the pocket, and only the plate moves; the
  plate then waits a little longer for the pointer to reach it.
- What hangs on a plate goes with it: the editor's bench stays level with
  the assistant, and the dashboard's terminal under its middle. With the
  dashboard at the right end, it makes way while its fuel channels are
  out.
- A plate the pointer brought out stays out while you hold it.

They slide only along their own edge, not to another one. The plates that
live in a corner (the control panel, the apparatus rack, the event log),
the bar's panels, the level gauges, the tool rack and the service bay's
rail stay where they are.

## Annunciator

The alarm board, for things nothing else on the bar watches. It comes out
of the alarm lamp at the top of the status lamps (hover, or click to pin
it), or with `crit-shell ipc call bar open alarms`. Each alarm has a
window, dark with an engraved legend while all is well, and the board runs
the way a control room's does:

- A window that **trips** flashes, and a toast says what tripped. The first
  to go since the board was last quiet flashes fast and any that follow it
  flash slowly, so you can tell what started it. The flashing keeps time
  with the horn: the master alarm lamp is lit while each round of the
  horn's loop sounds its first note or beep, and dark for the rest. A
  horn of your own in `sounds.directory` sets the beat too (one round of
  `alarm.wav` is one flash).
- **ACK** (or a right-click on the bar's lamp) acknowledges: every flashing
  window goes steady. The toast has an **ACK** key of its own, for a red
  alarm and an amber warning alike, that acknowledges that one window and
  puts the toast away; the horn sounds on while another red one is still
  flashing.
- When its cause **clears**, an acknowledged window drops to an outline and
  waits.
- **RESET** puts cleared windows out.
- **TEST**, while held, lights every window, every lamp on the bar and
  every segment of the clock.

The windows stand in a column to a system (PRIMARY, ELECTRICAL, SYSTEMS,
STORAGE), with a few blank spares. Point at a window to read what it means, and what tripped it, on the
display under the board. A window that comes back within five minutes of
clearing only goes steady again, so a temperature hovering at its limit
doesn't ring all day; one that gets worse after ACK (another unit fails)
trips afresh. What you've acknowledged is remembered across restarts. A
window keeps what it had to say after ACK and after its cause clears (the
journal's messages, the unit that failed), until RESET puts it out. Click a window that is lit (flashing, steady, or cleared and waiting for RESET) and a report tray slides out to the right with all of it: every journal message, every failed unit, each volume or drive, and since when. Click it again to push the tray back.

**HISTORY**, the fourth key under the board, opens the alarm history in a
window of its own, and the panel stows to make way, locked or not (also
`:alarms` in the launcher, or `crit-shell ipc call alarm-history toggle`). Every turn of every window is
on record there: each trip (marked FIRST OUT where it started a round) with
what it said and its whole report as it stood, ACK, the cause clearing, a
return before RESET, and RESET, kept in
`$XDG_STATE_HOME/criticality/alarm-history.json` (the last
`alarms.history` of them). The entries run newest first, a day at a time;
pick one to read it whole on the right with the rest of its episode, trip
to RESET, and the time between each. With nothing picked it tallies the
trips by window. Filter by window, by trips alone, or by any word. Beside
the board's record are two logs to browse the same way: **JOURNAL**, the
system journal's critical messages, errors or warnings a boot at a time,
and **SHELL LOG**, the shell's own log (its errors, its warnings too, or
all of it). Ctrl+C copies the entry picked; the arrows go up and down.

| Window | Trips when |
|---|---|
| CORE OUTLET TEMP HI | The CPU is over `plant.tempWarn` (by default, within 5 °C of the sensor's critical limit) |
| PRIMARY PRESS HI | Memory is over `alarms.memoryPercent` |
| NEUTRON FLUX SUSTAINED HI | The 5 minute load average is over the core count times `alarms.loadPerCore` (1 by default; 1.5 lets builds and test runs by) |
| STATION BATTERY LO | On battery, at or under the first of `battery.warnLevels` |
| OFFSITE POWER DEGRADED | Plugged in with the battery still running down (a weak charger), or a USB-C charger offering under `alarms.chargerWatts` |
| LOAD DISPATCH MISMATCH | The laptop's power-mode key changed the firmware's power profile and the power-profiles daemon wouldn't follow, after three tries |
| SAFETY SYSTEM FAULT | A system unit has failed |
| AUX SYSTEM FAULT | One of your user units has failed |
| PLANT COMPUTER CRITICAL | The journal holds recent critical messages. ACK clears it at once (seen messages are done with), so RESET can follow. A crash the shell's own test rig caused on purpose is passed over (its core limit is 1); any other crash is on it |
| UNPLANNED SHUTDOWN | The machine last went down without shutting down |
| STORAGE POOL LEVEL HI | A filesystem is over `alarms.diskPercent` |
| STORAGE POOL INTEGRITY | A drive reports SMART trouble (through UDisks) |
| FUEL BURNUP HI | The pin in `alarms.flakeLock` is older than `alarms.flakeDays` |
| RESTART REQUIRED | NixOS: the running kernel isn't the installed system's |

A window with nothing to read it from (no battery, no UDisks, no flake.lock,
not NixOS) is out of service and shown faint. Take others out with
`alarms.disabled`; the thresholds are under [`alarms`](config.md#alarms).
The checks use `systemctl`, `journalctl`, `busctl` and GNU `df`.

```bash
crit-shell ipc call alarms list         # every window and its state
crit-shell ipc call alarms ack          # or reset
crit-shell ipc call alarms test         # a 2.5 s lamp test
crit-shell ipc call alarms history 20   # the last 20 turns of the windows
crit-shell ipc call alarm-history toggle  # the alarm history window; or open, close
```

### Windows for your scripts

The board's blank spares are yours: a script trips one with a key of its
own, a legend and what to say, and it behaves like any other window
(flashing, ACK, the toast, the history). The first takes PRIMARY's spare,
the second STORAGE's, and four more open an AUXILIARY column of their own.
Tripping a key that is already lit only changes what it says. Clearing it
is the cause going away: an acknowledged window drops to an outline and
waits for RESET, which frees the spare. Lit windows outlast a restart.

```bash
crit-shell ipc call alarms trip backup "BACKUP|OVERDUE" "No snapshot for 3 days"
crit-shell ipc call alarms warn ups "UPS ON|BATTERY" "Mains lost at 14:02"   # amber, not red
crit-shell ipc call alarms clear backup
```

The key is letters, digits, `.`, `_` and `-`, up to 32, and can't be a
built-in window's. A legend's lines are split at `|`, two of 16 at most
(a longer one breaks at its middle space).

### Lamps for your scripts

Quieter than an alarm: a lamp on the bar, among the status lamps, lit until
a script (or you) puts it out. Its level picks the colour: `info` (coolant),
`ok` (green), `warn` (amber) or `error` (red, flashing). Hover for the
list; right-click one to put it out. They outlast a restart too
(`bar.status.lamps` hides them).

```bash
crit-shell ipc call lamps set build build warn "Nightly build running"
crit-shell ipc call lamps set build check_circle ok "Nightly build passed"
crit-shell ipc call lamps clear build
crit-shell ipc call lamps list
```

The icon is any Material Symbols name.

## Fuel channels

The processes carrying the load, heaviest first: what `top` shows. The key
under the dials on the dashboard's performance page names the hottest one
and ejects the list from the dashboard's right edge on a tray of its own,
like a disc drive's; the key again takes it back in, and so does leaving the
page (`crit-shell ipc call bar open channels` opens it as a panel of its
own). Each channel has its
PID, its power (CPU, where 100% is one whole core) on a rod track, and its
mass (resident memory); POWER and MASS choose the sort.

Hold one of your own processes for `session.holdMs` to put its rod in: it's
sent SIGTERM. If it stays up, hold it again to scram it with SIGKILL. Other
users' processes carry a padlock and can't be signalled. While the pointer
is on the list its order holds still, so a row can't move out from under
it. `plant.channels` sets how many are listed. The list is only sampled
while the performance page or the panel is open.

## Power supply

The battery rod's panel is the battery and the generator together. At the
top, the charge on a seven-segment readout, a fuel track, the time left (or
to full), the energy held and the battery's health. UPower works the time
out about twice a minute, from what was drawn then; the key beside it, on a
laptop, works it out again at once from the power drawn at that moment
(after closing a game, say), and that stands until UPower's next figure. While a USB-C charger
feeds the machine, GRID INPUT says what kind it is (USB-C PD, PD PPS, or
plain USB-C without Power Delivery) and the contract it agreed with the
port: the watts it is rated to give, at how many volts and amps. That is
what the charger offers, not a measurement: laptops don't meter their own
input, so what actually flows shows only as the battery's charging rate.
Some ports' firmware gives only part of it (the kind and the amps, say,
and no volts): then the rating reads NOT GIVEN.
Under it, GROSS OUTPUT:
the power the machine draws, read as the plant's electrical output, a
megawatt to the watt, with what the reading covers, a dial, three minutes
of trace, and the peak, mean and energy since the shell started. Then LOAD
DISPATCH, which sets the power profile (base load, load follow and peaking
for saver, balanced and performance).

A laptop's own power-mode key often changes only the firmware's profile
(the ACPI platform profile), not the power-profiles daemon's, so it would
move half of the power mode and the panel would not show it. The shell
passes such a change on to the daemon (`battery.followPlatformProfile`), so
the key and the panel set the same thing, and a toast names the mode
whenever it changes (`toasts.powerProfile`). When it changes because the
charger went in or out (TLP switches it), that toast sounds the charger's
sound instead of its own. Each mode otherwise sounds its own recorded sound
(`power-saver`, `power-balanced`, `peaking-boost`), not the toast's note. The panel lights the mode as
soon as it is asked for. The daemon gets three tries to take it: after
that the panel goes back to the mode the daemon has, a toast says so, and
if it was the key's change the annunciator lights LOAD DISPATCH MISMATCH
until the two agree again.

Where the output reading comes from, best first:

1. **A discharging battery**: the whole machine.
2. **RAPL's platform zone** (`psys`): the whole machine.
3. **RAPL's CPU package zones**, plus a GPU's own power sensor: the
   processor (and GPU) only, so less than the wall draw. The panel says
   which it is, and lists each part.

RAPL's counters (`/sys/class/powercap/*/energy_uj`) are readable only by
root on most systems, since reading them fine-grained is a side channel. So
a laptop reads on battery and has no output reading on mains, and a desktop
has none unless you make the counters readable (a udev or tmpfiles rule
setting them `0444`) or it has an AMD or Intel GPU with a power sensor.

### Switches, charge limit and history

Under the battery is a row of switches, each with its name on a label
plate over it; hold the pointer on one to read what it does. While it is
on, the plate and the switch are lit in a colour of its own: always-on USB
the scheme's yellow, the auto saver its green, turbo its cyan and
conservation its magenta. A switch shows only where the machine has it.

- **ALWAYS-ON USB**: Lenovo's always-on USB port (the ideapad driver's
  `usb_charging`) keeps giving power while the laptop sleeps or is off.
- **AUTO SAVER** (`battery.autoSaver`): power saver when the charger
  comes out, and the mode it had before back when the charger goes in. It
  waits a moment after the charger, so TLP (which switches the mode by
  itself) goes first, and for a few seconds puts power saver back if
  something else takes it away (a power-mode key press in those seconds
  is followed when they are over). A mode picked by hand on battery is kept. The switch
  writes the setting to shell.json.
- **TURBO**: the processor's turbo boost (intel_pstate's `no_turbo`, or
  cpufreq's `boost`). Off runs cooler, quieter and longer on battery.
  Where TLP sets `CPU_BOOST_ON_AC`, `_BAT` or `_SAV`, it sets turbo again
  at the charger or a change of mode; the switch follows it.
- **CONSERVATION** holds the battery short of full, which keeps it young
  on a machine that lives plugged in: Lenovo's conservation mode (about 60
  to 80 %, the firmware's choice).

Where the ideapad driver has no conservation mode, the battery's own end
threshold takes its place, with keys for 60, 80, 90 and 100 %.
Those files belong to root, so on NixOS turn on
`programs.criticality-shell.chargeLimit.enable` (the flake's NixOS module):
a udev rule hands them to the `users` group (`chargeLimit.group`), and the
shell writes them itself with no root helper. Elsewhere, the same rule by
hand, or the panel shows the setting read-only. The same option opens
always-on USB; `programs.criticality-shell.turbo.enable` opens TURBO (a
tmpfiles rule, `turbo.group`). From a script:
`crit-shell ipc call charge status`, `charge conservation on|off`,
`charge limit 80`; `power status`, `power usb on|off`,
`power turbo on|off`, `power saver on|off`.

CHARGE HISTORY is UPower's record of the charge over the last 6 hours, 24
hours or 7 days, the limit drawn across it.

A machine with no battery has no battery rod to open the panel from: put
`output` in `bar.entries` for a small wattmeter on the bar that does (it
shows the same MWe figure, and hides where nothing can be read), or call
`crit-shell ipc call bar open battery`.

## Bluetooth

The Bluetooth lamp's panel has the adapter's power switch, a scan switch
and the devices: connected first, then paired, then the rest; click one to
connect or disconnect it. A connected device that reports its battery
has the charge at the right of its row, in percent beside a battery mark:
amber at 20% and under, red at 10% and under. The level is BlueZ's where
it has one (a headset's gets there through PipeWire, which needs BlueZ's
`Experimental` setting on), else UPower's for the same address (a pad or
a keyboard whose battery only the kernel reads); it follows the device as
it changes, and a device that reports none has nothing there. The settings
window's device line carries the same number. Switching the adapter on lifts an rfkill soft
block first (`rfkill unblock bluetooth`), which BlueZ alone won't.

Where [Blueman](https://github.com/blueman-project/blueman) is installed,
the panel also has what its tray applet's menu offers: send files, the
device manager, adapters, local services and the applet's plugins. So the
applet can go on running (it does the pairing prompts and file transfers)
without its icon: `"bar": { "tray": { "hidden": ["blueman"] } }`.

**Bluetooth settings…** at the foot of the panel (or `:bluetooth`, or
`crit-shell ipc call bluetooth-window toggle`) opens a window with the rest:
each adapter's power, name, whether other devices can see it and pair with
it and for how long; and every device it knows, with pairing, a name of
your own, trusted, blocked, allowed to wake the machine, and forgetting it.
Devices with no name of their own are left out unless asked for.

## Network settings

**Network settings…** at the foot of the network panel (or `:network`, or
`crit-shell ipc call network-window toggle`) opens a window over
NetworkManager (through `nmcli`). Down the left, each device with its MAC,
MTU, addresses, gateway and DNS servers (selectable, to copy). On the right,
the saved connections, every network joined before among them, in range or
not, active first, then by priority: double-click one to bring it up or
down, click it to edit it. In the network panel a saved network has a key at
its end that opens the window on it. The editor has its name, a Wi-Fi
network's password (kept hidden; typing replaces it, an empty field leaves
it), whether it connects by itself and at what priority, metering, a Wi-Fi
network's hidden flag and MAC address, and for IPv4 and IPv6 the addressing
(automatic, fixed, link-local, shared, off), fixed addresses and gateway,
DNS servers (and whether only those are used) and search domains. Those are
its COMMON tab; beside it is a tab to each section of the profile
(CONNECTION, WI-FI, SECURITY, IPV4, IPV6, PROXY, and whatever else its kind
has: WireGuard, 802.1X, a bridge), holding every setting nmcli has there
under nmcli's own name (`man nm-settings-nmcli` says what each does). A
setting nmcli lists choices for is a box of them, in which anything else can
still be typed; yes or no is a switch; the rest are fields, where an empty
one clears the setting and a secret stays hidden until replaced. A tab
counts its unapplied changes, and LIVE shows what the connection has now
(addresses, routes, DHCP options) to read and copy. Changes wait for APPLY,
which also brings an active connection up again to take them; FORGET,
pressed twice, deletes the profile. A changed password is handed to `nmcli`
on its input, never on its command line, where any program could read it.
The header switches networking and Wi-Fi, joins a hidden network (its key
goes the same way; one saved before keeps its profile and takes the new key,
and a new one that will not connect leaves nothing behind), and opens
`nm-connection-editor` (where installed), which is still the place to make a
new VPN, 802.1X, WEP or bonded profile.

## Safety record

The sign at the top of the plant power panel counts the days since the
last unplanned shutdown: the machine going down with the shell still up,
because the power went, it froze or the battery ran flat. The shell's
[log](#logs) is how it knows (the session before never wrote its stop, and
the machine has booted since), so it needs `logging.enabled`. A shell that
crashed or was killed doesn't count. The sign also gives the date of the
last one and the longest run on record, and the next start after one trips
UNPLANNED SHUTDOWN on the annunciator (ACK it and it can be RESET at
once: it reports something over). The record is kept in
`$XDG_STATE_HOME/criticality/safety.json`.

## Dashboard

The auxiliary console is run down out of the top of the frame on a
motorised rail: it speeds up evenly, runs at one speed, brakes to just
short of its stop, then takes one quick last step home and locks, its
leading edge strobing and the plate dimming once as the power takes the
load (the light keeps to the plate's own outline: its cut corners stay
dark, and the strobe runs down into its notch). Going back up, the motor takes hold (a faint flash) and brakes it
into the frame. Nothing bounces. It has Caelestia's
four dashboard pages, as control-room instruments, and an operator page of
its own. Once it has stowed, it comes down on its first page again the
next time, whichever page it was left on:

![The dashboard page: shift clock and operator, the month, the core, the audio feed and the weather outside](dashboard.png)

| | | |
|---|---|---|
| ![The media page: a tape deck with cover art, reels, counter and transport keys](dashboard-media.png) | ![The performance page: six dials, a rod per CPU core, the flux recorder, network, storage and GPU](dashboard-performance.png) | ![The weather page: current conditions, wind vane, humidity, barometer, daylight, a 24 hour recorder and five days ahead](dashboard-weather.png) |

| Page | What's on it |
|---|---|
| **Dashboard** | Shift clock and operator, the month, the core (k<sub>eff</sub>, power, outlet), the audio feed with transport keys, and the weather outside. The core and weather panels open their pages, and the month the [calendar's window](#calendar). The core turns as the bar's does, faster as the load rises, even with the bar's held still (`appearance.animateCore`), and only while you can see it: it stops as the dashboard goes back up, on the other pages, with the screens off and while the session is locked, so it costs nothing then. While it turns it is drawn in a small window of its own laid over the page, as the bar's core is, so its turning redraws those few pixels and not the whole screen; while the plate or the pages move, and while another panel lies over it, it holds still in the dashboard itself, from the angle it had. `dashboard.spinCore` `false` holds it still. |
| **Media** | A tape deck: cover art in a scanline window (a local file, or fetched from the web address the player gives, as Cider, Spotify and web players do), reels that turn at tape speed and wind from one to the other as the track plays, and a pinch roller that presses the tape to the capstan while it plays. A VU meter per channel reads what's actually coming out of your speakers, with true VU ballistics and a peak lamp; the head shows its spectrum and the bridge the strongest tone, in Hz. These come from a PipeWire capture of the default output, made only while the page is open, which never keeps an idle output awake. Then a seven-segment counter, seek bar, the output's volume (click or drag, or the wheel on it; its icon mutes; amber past 100%), transport keys and shuffle. The chevrons beside them step through the players (MPRIS), and the SOURCE key lists every source: the players running, each with its state and track, and the music apps installed but not running (Cider, applesauce, Spotify, Tidal, Strawberry and the like, or `dashboard.media.apps`). A click puts a player on the deck, or starts the app and puts it on once its player appears. The pick is kept across restarts; with none, the first of `dashboard.media.preferred` that is playing takes the deck, else whatever plays. `dashboard.media.hidden` leaves players off altogether (a browser's tabs). An app the SOURCE list starts opens on a special workspace of its own under Hyprland (`dashboard.media.workspace`, "music"), not on the one you are on, and the view goes to it once its window is up; a click on any ordinary workspace's cell on the bar puts a special workspace away again. The key beside SOURCE lists the playlists of the source on the deck, and a click plays one: any player with the standard MPRIS playlists interface (Strawberry, Rhythmbox, applesauce, with nothing to set up), and Cider through its own local API. Cider wants an app token for that: make one in Cider under Settings > Connectivity > Manage External Application Access, once on each machine. The shell reads it from Cider's own settings file, so there is nothing more to do; a token saved alone in the file `dashboard.media.ciderToken` names (`~/.config/criticality/cider-token`; keep it out of any repository) is used first. `crit-shell ipc call media playlists` and `media playlist <name>` do the same from a script. A second row of keys under the transport has the order of play and the track itself: shuffle and repeat (off, the list, the one track) for any player that offers them; with Cider or applesauce on the deck, autoplay, a heart that puts the track in your favourites (lit while it is there) and a key that adds it to your library, through the player's own local API (Cider's with the same token; applesauce's, which speaks the same one on `dashboard.media.applesaucePort`, with none); and SHOW, which brings the source's own window into view wherever it is, special workspace and all. A source that gives no timecode (Firefox, for many sites) gets the shell's own count of how long the track has played, `--:--` for the length, and no seeking. Web players whose clock runs on across tracks (Apple Music's site) are counted from the start of each track. Under the cover art is a glass for the track's lyrics, when its source gives any: a player's own (the MPRIS metadata field `xesam:asText`, as plain text or as LRC, `[mm:ss.xx]words`, which applesauce sends), and for applesauce also its own address (`/api/v1/lyrics` on `dashboard.media.applesaucePort`), which has a time for each word. With times the line being sung is lit, a mark beside it, the sung part of it word by word where the source times the words, and the sheet moves to keep it in place; scroll it by hand (wheel, two fingers, a finger) and it stays where you put it for a few seconds, then goes back to the singing. Without times the whole text is there to scroll through; with no lyrics the glass says so. `crit-shell ipc call lyrics set <text>` gives the track on the deck lyrics of your own, plain or LRC, until the track changes (`lyrics clear` takes them away, `lyrics status` says what is up and where from). Nothing is read, asked or timed unless the page is in view. `dashboard.media.lyrics` (on) takes the glass away and stops all of it. |
| **Performance** | Six dials, each tagged with what it reads (CPU load and temperature, RAM, swap, GPU load and temperature), a recorder channel per core (up to 12 cores; more get a row of rods), the CPU flux recorder, network in and out with the link (its name, signal, the traffic since boot and the peak), storage per volume, the battery (charge, time left or to full, energy held) over a recorder of what the machine draws, and the GPUs in two bays, PRIMARY and SECONDARY, with VRAM and a load recorder: a dedicated card takes the first bay and the integrated one the second, and with a single GPU the second bay is marked OFFLINE. Every system keeps one colour across its instruments: CPU teal, memory violet, GPU amber, network blue and peach, storage white, and each section's title is in its colour. Temperatures are always °C. A GPU that's runtime-suspended shows STANDBY and isn't woken to read it. NVIDIA is read with `nvidia-smi`, at most every 10 s. An Intel (xe) GPU's load is the share of the time its busiest GT was awake, from its idle time in sysfs (no privilege; reading it never wakes the GPU; awake isn't quite working, so it reads a little high). With the GPU sampler installed ([above](#nixos-with-home-manager)) its bay also shows render, video and compute each, its clock, and the chip's power less its cores and memory (the GPU with the rest of the chip; there is no GPU power counter on these chips). The engine counters hold the GPU awake while open, so the sampler leaves a sleeping GT alone and gives an awake one a 100 ms glance per sample. The dials follow the first bay that reads, so a dedicated card's load wins over the integrated one. |
| **Weather** | Current conditions, a wind vane, humidity, barometer, a daylight track, a 24 hour temperature and precipitation recorder, and five days ahead. |
| **Operator** | The personnel record. Credentials: your photo, name and login, a badge number, clearance (supervisor if you're in `wheel`), station, session, shell, kernel and time on shift. Station equipment: the machine's hardware, listed the way fastfetch does (model, CPU, GPUs, memory, swap, disks, displays, battery health, network adapters), signed off with the scheme's colours. Dosimetry: days to the quarterly TLD badge change on a seven-segment display, the badge serial and dates, the shift dose from the area radiation monitor and year-to-date dose against the 20 mSv administrative limit. Zone access: a keycard lamp per area, lit for each Unix group you're in (`wheel` opens containment, `docker` the hot cell, `video` the CCTV...), then a key to lock the console and a hold-to-confirm END SHIFT that logs out. The dose, serials and due dates are a mock, steady for a given user. |
| **Simulator** | A training reactor to hold at power. Drag the rod bank and the coolant pump to keep k<sub>eff</sub> at one, read on dials for k<sub>eff</sub>, power, core temperature and period, while faults come in: pump trips, stuck rods, feedwater loss and sensor drift. The score is the time held in the band (k<sub>eff</sub> within 0.002, power 80-120 %, core under 330 °C), shown with the best, which is kept in `$XDG_STATE_HOME/criticality/simulator.json`. Over-temperature, over-power or a short period trips the reactor and ends the run, as does SCRAM. Its alarms are its own: a small annunciator on the page (ACK silences it, PUMP RST and RECAL clear their faults) and the horn, never the shell's real annunciator. The model only runs while the page is in view. |

Bring it down by touching the top edge above it (`dashboard.showOnHover`), or
with `crit-shell ipc call dashboard toggle` or the Hyprland global
shortcut `criticality:dashboard`. Opened that way it stays down and takes the
keyboard: **1**-**6**, the arrows or Tab change page, Esc raises it. The
padlock key at the top left locks it down: it then stays open whatever the
pointer does and leaves the keyboard to your windows, until you unlock it or
raise it with the toggle. Turn the
hex knob or click a page key to change page with the mouse, or call
`dashboard next` / `dashboard prev` (global shortcuts `criticality:dashboardNext`
and `criticality:dashboardPrev`). A click on the key of the page already up
raises the console, as a click elsewhere does (a locked one stays down).
Only the console's own keys count: opening it on a page from the bar, the
shortcut or IPC is not a first click.

On a touchpad, swipe two fingers left or right over it to turn the page
(fingers left for the next one), one page per swipe, once the swipe has gone
`dashboard.swipeDistance` px. This assumes natural scrolling, the touchpad
default, since Hyprland doesn't tell the shell.

### Calendar

The month on the dashboard's first page marks the days that have something
logged, and names the next entry due under it. The full calendar is a
window of its own, the shift calendar. A click on a day of that month opens
it on that day, and the key in the month's header opens it on today; the
dashboard goes as it opens (a locked one stays). The bar clock's panel does
the same with its month and its key, the shift log's CALENDAR key opens it
on the log's page, and a reminder clicked opens it on its day. It is on the
[apparatus rack](#apparatus-rack) too, `:calendar` in the launcher, the
global shortcut `criticality:calendar` (Super+Shift+K) and
`crit-shell ipc call calendar toggle` (or `open`, `close`). Asked for on
another day while it is open, it goes to that day. It is one of the
[windows of the apps](#windows-of-the-apps): it follows you, and it opens
at the size you last gave it, or at `calendar.size` of the screen's area
(half) until you resize it.

The month is on the left, each day listing what's on it; the picked day's
entries and the entry form are on the right. Click a day to pick it,
double-click it (or press N or Enter) for a new entry there, click an entry
to change it; with the form open, a click on another day moves the entry
there. An entry has a title, a time (`14:30`, `2pm`; none for all day), a
repeat (once, daily, weekly, monthly, yearly) and reminders: on time, 10
minutes, an hour and a day ahead, as many of the four keys lit as you want,
or none. Each lit key is a reminder of its own, and the line over the keys
says them all, as the entry's row does: REMIND 1D AHEAD, 1H AHEAD AND ON
TIME, or NO REMINDER. A new entry starts with those of the last one. Arrows move the day, PgUp/PgDn
or the wheel the month, and so do two fingers across the touchpad over the
month, here and on the bar clock's panel: to the left for the next month,
to the right for the one before, one month a swipe however long it runs
(lift the fingers for another). T comes back to today, Escape puts away the form
(or the subscribed calendars) and leaves the window open: close it with
your close-window key, its shortcut or `calendar close`. I turns the right
side to the subscribed calendars
([below](#other-calendars-a-url-or-an-ics-file)).

An entry can have **notes and files**. The notes key, beside an entry's
delete key, turns the right side to them, and is alight on an entry that
has any; the form has one too, which saves the entry first. The notes are
plain text, kept as you type. ATTACH opens the
[file picker](#file-picker): each file, up to 100 MB, is copied to
`$XDG_STATE_HOME/criticality/calendar-files` and shown in a row. A click on
the row opens it, its cross, held, puts the copy in the trash, and so does
deleting the entry; your own file is never touched. DONE or Escape goes back
to the day.
A repeating entry has the same notes and files each time it comes, and a
subscribed calendar's entries have none.

A reminder is a desktop notification, so it pops up and stays in the event
log. A click on it opens the calendar on that day, with the entry lit for
a few seconds. An all-day entry's reminders count from 09:00. One that fell due while
the machine was asleep or the shell down is sent when it's back, within
twelve hours; if several of one entry's did, it is told of once. Entries are kept in `$XDG_STATE_HOME/criticality/calendar.json`,
and can be logged from a script:

```sh
crit-shell ipc call calendar add 2026-12-18 14:30 "Dentist"   # or today, tomorrow; "" for all day
```

#### Other calendars: a URL or an .ics file

The calendar can show other calendars beside your own entries: a phone's,
a work one, public holidays, a file a script writes. They are read-only:
their events show in the calendar's colour with READ-ONLY beside them,
can't be changed here, and never remind.

To add one:

1. Open the calendar and press the **import key** (the calendar with a
   plus, left of TODAY), or press `I`. The right side turns to the
   subscribed calendars, with a form under them.
2. **NAME**: what to call it (it shows beside each of its events).
3. **FROM**: where it comes from, one of
   - a feed's address: `https://…/basic.ics` or `webcal://…` (read as
     https). It is fetched again every `calendar.refresh` minutes (30),
     and a copy is kept, so it still shows offline;
   - an `.ics` file's path: `/home/you/cal.ics` or `~/cal.ics`, typed or
     picked with the FILE key ([file picker](#file-picker)). The file is read where it is, again at every refresh, so a changed file shows
     without importing it again. It isn't copied: move or delete it and
     its events go.
4. Pick a **colour** and press SUBSCRIBE (or Enter in FROM). Its events
   appear within a few seconds. The form stays for another; DONE, the
   import key or Escape goes back to the day.

Each subscribed calendar is listed there with FEED or FILE and its
address. One that couldn't be fetched or read is outlined red and says why
(`HTTP 404`, `No such file`, …). The bin key beside one drops it: its
events go, your own entries are untouched.

Where the address comes from:

- **iCloud**: Calendar app, the (i) beside a calendar, Public Calendar on,
  Share Link: a `webcal://` address.
- **Google Calendar**: the calendar's Settings, "Secret address in iCal
  format" (private) or "Public address in iCal format".
- **Outlook / Microsoft 365**: Settings, Calendar, Shared calendars,
  Publish a calendar, the ICS link.
- **Nextcloud and other CalDAV**: the calendar's share menu, the
  subscription (export) link ending in `?export`.
- **A downloaded file** (an invitation, a timetable, a holidays file):
  keep it somewhere it can stay and give its path.

Times are shown in your local time zone whatever the calendar uses: UTC
times (ending in `Z`) and times in a named zone are converted, daylight
saving included; a time with no zone at all is taken as local. Zones named
the Windows way by Outlook ("Eastern Standard Time") are understood, and a
zone only the file itself defines is read from its definition. Repeats
(daily, weekly, monthly, yearly, with their exceptions) are followed from
two months back to about fifteen months ahead.

The list is `calendar.subscriptions` in shell.json, which the form writes
for you; Settings has the same list (Calendar, Subscriptions), with the
URL field taking a file's path too:

```jsonc
"subscriptions": [
  { "name": "Work", "url": "https://example.org/work.ics", "colour": "#4fd8c4" },
  { "name": "Moon", "url": "~/calendars/moon.ics", "colour": "#c8ced6" }
]
```

### Terminal tray

The key at the right of the selector (`terminal`) ejects a tray from under
the plate, the way the fuel channels eject from its right edge: a
terminal, 80 by 18 unless `terminal.columns` / `terminal.rows` say otherwise,
running your `$SHELL` (or `terminal.shell`). `crit-shell ipc call terminal
toggle`, the global shortcut `criticality:terminal` and the launcher's
`:term` bring the dashboard down with the tray already out.

While it's out the keyboard is the terminal's, Esc included (so vim works):
raise the dashboard with its shortcut or a click elsewhere, or push the tray
back with its key. It goes back in with the dashboard, and the session is
kept: the shell, its history and whatever was running are there the next
time, until you `exit` (which puts the tray away; the next time starts a new
one) or the shell restarts. With the plate locked, a click elsewhere hands
the keyboard back to your windows and leaves the tray out; a click in the
terminal takes it again. Each screen's dashboard has its own session.

It is a terminal of the shell's own (the plugin's `Terminal`: a pty, and
libvterm for the screen), so it speaks xterm's language (`TERM` is
`xterm-256color`): colours to 24 bits, the alternate screen, mouse reporting,
bracketed paste, and scrollback (`terminal.scrollback` lines; the wheel or
Shift+PageUp/PageDown). Drag to select, or double click a word: that is the
primary selection, for a middle click or Shift+Insert. Ctrl+Shift+C copies it
to the clipboard and Ctrl+Shift+V pastes (through `wl-copy` / `wl-paste`).
Hold Shift to select in a program that takes the mouse. It draws in the
scheme's display colours and `appearance.font` when that is monospaced (a
sans panel font would pull its grid apart, so then it takes the system's
`monospace`, as fontconfig names it); it has no ligatures, images
or input method, so it's for the quick command, not a replacement for your
terminal.

Weather comes from [Open-Meteo](https://open-meteo.com) (no key). With
`dashboard.weather.location` empty, the shell finds you from your public IP
with [ip-api.com](https://ip-api.com), as Caelestia does; set a place name or
`"lat,lon"` to skip that lookup. It's fetched only while the dashboard is
open, at most every `refreshMinutes`.

## Hot corners

The control panel and the apparatus rack live in two corners of the frame,
with nothing to mark them: push the pointer into the corner and the plate
comes out of it, joined to both frame edges there (a pointer thrown at a
corner stops in it, so it's the easiest place on the screen to reach). The
plate goes again when the pointer leaves the corner and the plate, unless
it was opened by its shortcut, IPC or touch. While a plate is out, the
frame beside it counts as the plate: the pointer can run along the
screen's edge there without the plate going. On a touchscreen a tap in the
corner, or a stroke from it any way (along either edge or out of it),
brings it out to stay until a tap elsewhere.

The corners are the ones away from the bar:

| `bar.side` | Control panel | Apparatus rack |
|---|---|---|
| `"left"` | top right | bottom right |
| `"right"` | top left | bottom left |
| `"bottom"` | top right | top left |
| `"top"` | bottom right | bottom left |

The corner takes a short stretch of the top or bottom frame and a shorter
one of the side frame, clear of the slots in it. While the control panel
is out over the top-right corner, notification cards step back into the
frame until it goes. `controls.showOnHover` and `apps.showOnHover` set to
`false` leave a corner dead.

## Control panel

The auxiliary bus comes out of its [hot corner](#hot-corners) (top right
with the bar on the left), or with `crit-shell ipc call controls toggle` or
the global shortcut `criticality:controls`. Its levers, keys and rows are
drawn at seven tenths of their size (`controls.scale`), which makes the
panel about as tall as the apparatus rack; `1` is their full size. (The
plain look's sheet is not scaled.)

With `appearance.look` `"plain"` it is a rounded sheet beside the corner, with
the same controls ([The plain look](#the-plain-look)). Tab then goes from one
control to the next, Space or Return presses it, and the left and right arrows
move a level.

On it:

- **Toggle switches** for Wi-Fi (NetworkManager), Bluetooth, the microphone and
  airplane mode (every radio, through rfkill): a chrome bat-handle lever through
  a hex nut, thrown up to the red ON plate (which lights) or down to OFF. ALERTS, under them, silences notification popups (see
  [Notifications](#notifications)).
- **Recording.** The red key records the focused screen with `wf-recorder`,
  and stops it again. The key beside it picks what is recorded, in turn: the
  focused screen, REGION (an area you pick with `slurp`) and WINDOW (see
  [Recording a window](#recording-a-window)). SOUND records what your speakers play and MIC your microphone (the default
  input). With both on, they're mixed into one track through a sink made for
  the recording and taken down after it. Files go to `recording.directory`
  (default: Recordings/ in your XDG videos directory), and a notification says
  where. A red lamp blinks in the control panel's corner while it runs. Encoding is on the GPU
  (VA-API) when it can be, else on the CPU (`recording.hardware`). A finished
  recording opens in [TRIM VIDEO](#trim-video), to cut and save it
  (`recording.trimAfter`; off for only the notification).
- **Keep awake.** Holds off idle (screen blanking, locking, sleep) for 30
  minutes, 1, 2 or 4 hours, or until you turn it off, through Wayland's idle
  inhibitor, so hypridle and similar daemons respect it. It is kept through
  a restart of the shell in the same login (a rebuild that restarts it, or
  you restarting it), quietly, with no toast: a number of minutes comes back
  with the time it had left, or off if that ran out while the shell was
  down, and until-off comes back on. A new login (a reboot, logging out and
  in, a new Hyprland) starts with it off, whatever was set: nobody asked for
  it in that session. It is kept in
  `$XDG_STATE_HOME/criticality/keep-awake.json` (`{"minutes":60,"until":<ms
  since the epoch>}`; `-1` and `0` for until-off and off, with `until` 0).
  If that file can't be read, keep awake still turns on and off: a toast
  says the file can't be read and that changes to it are refused, which
  holds for the file, but keep awake's own change is made (in memory, with
  no second toast), and what you chose is written once the file reads
  again.
- **Night light** (see below): AUTO, ON or OFF, and a rod for how warm the
  night is.
- **Rotation lock**, on a convertible with an accelerometer (see
  [Tablet](#tablet)).
- Volume and brightness rods, with a bright line at the level.

```bash
crit-shell ipc call controls toggle     # or open, close
crit-shell ipc call record toggle       # or start, stop
crit-shell ipc call record window       # pick a window and record it alone
crit-shell ipc call keepAwake set 60    # minutes; -1 until turned off, 0 off
crit-shell ipc call keepAwake off
```

#### Recording a window

WINDOW records one window and nothing else: it follows the window when it
moves, and what lies over it stays out of the picture. The red key (or
`criticality:recordWindow`, which has no key by default, or `crit-shell ipc
call record window`) brings up the [window switcher](#window-switcher) as a
picker, titled WINDOW CONTROL · RECORD, on the window you are in: Enter or a
click records the window picked, Escape leaves it. The red key, the
shortcut or `record stop` stop it, and it is saved, trimmed and announced as
any recording is.

Wayland gives no recorder a single window directly, so it goes through the
screen-share portal (xdg-desktop-portal-hyprland), as a browser sharing a
window does: `gpu-screen-recorder -w portal` records what the portal hands
it, and needs no special permission (the Nix package brings it; on Arch it
is an optional dependency). The portal asks which window with its own
picker, unless the shell's is set up to answer it: `crit-share-picker`
takes the window you picked in the switcher and answers at once, and hands
every other share (a browser, a call) on to Hyprland's own picker, or to
the shell's ([below](#sharing-the-screen)).

```ini
# ~/.config/hypr/xdph.conf; restart xdg-desktop-portal-hyprland after
screencopy {
    custom_picker_binary = /path/to/crit-share-picker
}
```

With Home Manager, `programs.criticality-shell.hyprland.sharePicker.enable
= true` writes that file (the whole of it) with the package's path. Without
it the portal's picker comes up after the switcher. Either way the
recording's clock starts once the portal has handed the window over, and
stopping before that (with the portal's picker still up, say) cancels with
no notice. Without `gpu-screen-recorder` a notification says it is needed;
one says so when the portal didn't hand the window over (the window closed
meanwhile, or the share was refused), and another when it did but nothing
would encode it. Sound and the microphone are mixed by gpu-screen-recorder
itself. With `recording.hardware` on, a GPU encoder that won't start falls
back to the CPU, as for a screen: the portal is asked once more, and the
shell's picker answers again (without it, you pick the window a second
time); off records on the CPU.

#### Sharing the screen

A program that asks to see the screen (a call in the browser, OBS) can be
answered from the shell's own plate, **REMOTE VIEWING**, in place of
Hyprland's picker window. It is off until you ask for it, and needs two
things: the portal set to run `crit-share-picker`, as for recording a
window just above, and `recording.sharePicker` on (Settings, under Screen
recording).

The plate has the kinds along its top, **SCREEN**, **WINDOW**,
**WORKSPACE** (where the portal offers any) and **REGION**, each screen and
window with a still picture taken as it is listed, the window last used
first. Click one (or use the arrows) and press **SHARE**, Enter, or click
it twice. Nothing is picked when the plate comes up, so an Enter you were
typing elsewhere shares nothing. REGION has a key to draw a box with the
pointer (Space does it too); the box is picked, not shared, until you say
so, and can be drawn again. The line at the foot says what will be shared.
The tick box, or T, allows the program a **restore token**, with which it
can have the same again later without asking; it starts as
`screencopy:allow_token_by_default` in `xdph.conf` has it. Tab and 1 to 4
go through the kinds. **CANCEL**, Escape or a click off the plate refuses.

Whatever the shell does, sharing goes on working: with the setting off, no
shell running, one already asking, or one restarted while it asked,
`crit-share-picker` runs Hyprland's own picker.

### Apparatus rack

A plate out of its [hot corner](#hot-corners) (bottom right with the bar on
the left) with a key for each of the shell's own
apps: files, the text editor, the assistant (in its window), the terminal, settings, the grapher, the
calculator, the calendar, the timer and stopwatch, the shift log, the event
log, the alarm history, the processes, units, storage, displays, network and
Bluetooth windows, the plant room, the mimic panel, the spreadsheet, the
maps, the tool rack and each of its tools, and the on-screen keyboard. Push
the pointer into its corner, tap or stroke from there on a touchscreen, or use
`crit-shell ipc call apps toggle` or the `criticality:apps` shortcut
(Super+A by default), which
give it the keyboard: type to find a key, arrows to move, Enter to start
it, Escape to put it away. A key puts the rack away and opens its app.
How an app's window behaves once it is up is in
[Windows of the apps](#windows-of-the-apps).

A key says what its app is, where the app's window has a name from the
plant: TEXT EDITOR opens PROCEDURES, MARKDOWN READER DOCUMENT CONTROL,
DIFF VIEWER CHANNEL CHECK, PDF VIEWER the RECORDS ROOM, IMAGE VIEWER
RADIOGRAPHY, NETMON the EFFLUENT MONITOR, GIT CONSOLE CONFIGURATION
CONTROL, SPREADSHEET HEAT BALANCE and MAPS SITE SURVEY. Typing the plant's name finds the key too.

The dashboard, the launcher and the simulator are not on it: the first
two have their own shortcuts and places in the frame, and the simulator
is a tab of the dashboard.

What you type puts the best answers first, and Enter starts the first:
a key whose name is what you typed, then names that start with it, then
names with a word that starts with it, then initials (`sl` finds SHIFT
LOG), and last the other names a key goes by (`log` puts SHIFT LOG and
EVENT LOG before JOURNAL, which also answers to "log"). The keys found stand at the
top of the plate, which keeps its height while you type, so the line
you type in stays where it is. That line is out of sight until it is
wanted: the magnifier key beside the title holds it. Type, and it comes
out over the title; empty it, and it goes back. The key itself brings it
out too, and pressed again empties it and puts it away.

The picked key is lit: its face takes its lamp's colour and stands out
from every other key by its lightness, not its hue alone, with a dark or
light legend, whichever reads. The
pointer over a key only lifts its face a little and leaves its lamp
dark, so the lit key is always the one Enter starts.

Four more keys stand at the end of its title line (rest the pointer on
one to read what it does). The first is a drop-down
of the order the keys stand in: RACK ORDER (the shell's own, the one to
learn places by), A TO Z, Z TO A, MOST USED (the ones you start most
first) and LAST USED (the latest started first); Ctrl+S goes round them,
and the title says the one it came to.
The next two choose how the apps are shown, the lit one being the one
in use: a grid of keys, or a list (the one it starts with), a row to
each app with its icon and its name (Ctrl+T
changes between them). Rest the pointer on a row, and a line beside the
plate says what the app is. The plate is as narrow as the list's names
let it be, and widens for the grid's four keys to a row; it is as tall
either way and scrolls, with a thin mark at its edge for where you are. With something typed, the best answers still come first
and the order chosen only settles equals.

The last is the lock key, which keeps the rack out: an app started
leaves it there with a fresh line, for the next one; Escape, a click
elsewhere and another plate coming out only take the keyboard away, and
a click on its line or its magnifier key brings it back. Its own shortcut, `apps close`, a
stroke back toward the frame and a fullscreen window still put it away,
and unlock it.

The rack remembers the order and the view, and how often and how lately each app was
started, in `$XDG_STATE_HOME/criticality/apps.json`. The file keeps no
list of keys, so an app the shell gains later is on the rack with an
older file too: at its place in RACK ORDER, and among the ones never
started in MOST USED and LAST USED. Over IPC:

```sh
crit-shell ipc call apps view list     # or grid
crit-shell ipc call apps sort az       # rack, az, za, used, recent
```

The same keys are the launcher's APPARATUS tab too, in the order chosen
on the rack (always as a grid).

### Windows of the apps

Sixteen of the apps stand in a normal window, which takes a tile in
Hyprland's layout as it opens, or floats, centred, with `windows.tile`
off ([Hyprland](#hyprland)), but the settings, which always float: Fuel
handling, Procedures, the assistant, settings, the graphing
calculator, the shift calendar, the shift log, the alarm history,
processes, the effluent monitor, units, the spent fuel pool, displays,
network, Bluetooth and the plant room. They share one frame, so they behave alike:

- **There is one of each, and it follows you.** Asked for while it is open
  on another workspace (or another screen), it moves to the workspace in
  front of you and takes the keyboard, rather than sending you to it.
  Open on this workspace already, `open` gives it the keyboard. Either
  way a floating one comes up on top of the other floating windows
  (Hyprland's own focus would leave it under one that opened after it). A
  tiled one stays among the tiles, and so under every floating window. Its key,
  its shortcut and `toggle` bring it the first time and put it away only
  once it is in front of you. This holds however it is asked for: the
  rack, the launcher, `tools run <key>`, its IPC target, a key on a
  panel (the alarm panel's HISTORY, the calculator's grapher key, the
  FUEL CHANNELS panel's processes key, a day on a month and the like) or
  an alarm's report. With a scratchpad (a special workspace) open, it comes into
  the scratchpad, and one that was shut opens there. That holds too when
  your Hyprland config puts the scratchpad away on a click beside its
  windows and the click was on the bar or a panel
  ([Empty special workspaces](#empty-special-workspaces)). Off Hyprland there is nothing to follow with: `open`
  on an open window does nothing and `toggle` closes it.
- **It opens at the size you last gave it.** Resize a window and it opens
  at that size from then on, after a restart of the shell or of the
  machine too. The sizes are in
  `$XDG_STATE_HOME/criticality/windows.json`. A size is written there
  a moment after you resize the window and again as it shuts, so it is
  kept too when the shell or the session ends with the window still
  open. A window you never resized
  keeps none: it opens at its own
  size, which for most is `settings.size` of the screen, and goes on
  following that setting and the screen. A size the compositor put it up
  at (among the tiles, by a window rule of yours) is not one you gave,
  and neither is the screen's size while the window is fullscreen or
  maximised. A tiled window keeps the size it last floated at. The size
  a window has in its first half second counts as the size it came up
  at, so a size set that early (by a key or a script, as it opens) is
  not kept. A size kept on a larger screen is held to the screen the
  window opens on, and stays as it was for the larger one. To give a
  window its own size back, take its line out of `windows.json` while
  the shell is not running. The [assistant's](#in-a-window-of-its-own)
  and the [shift log's](#shift-log-file-manager-and-the-mimic-panel) are
  the two windows that keep your size for the login session only: each
  session the assistant first opens at a phone's size and the shift log
  at a clipboard's.
- **It goes down to a short window.** No window asks for more height
  than a quarter of the screen gives it: at text scale 1.2 on a screen
  of 1800 x 1125 (2880 x 1800 at a scale of 1.6) each draws whole at
  520 high or less, so a window tiled into a quarter of the screen
  keeps its text and keys at their size. What does not fit then
  scrolls: the lists, the penetrations window's buses, the plant
  room's waste disposal box, the converter's page, the configuration
  control's branch page; its commit box gives way to keep rows for the
  changes. Where a window is narrow, its keys make
  room rather than lie over the rest: the network window's keys go
  under its title and wrap, the alarm history's filter box gets
  narrower.
- **It zooms like a browser**, both ways a browser does. A two-finger
  pinch on the touchpad over a window magnifies the picture of what it
  holds, about the pointer, up to 500%: nothing in it changes size or
  moves about, no line wraps anew, you only look closer. Magnified, two
  fingers (or the wheel) move you about in it, and a scroll begun with
  the picture at its edge scrolls the list under it as always; clicks,
  drags, selecting and menus land where you see them. Drawing the
  fingers together ends at 100%, never under it, and the pinch is not
  kept: a window opens at 100%. A window drawn in its plate's shape
  keeps that outline, with the picture inside it.
  Ctrl and plus (or =), minus or 0 in a window zooms what it holds as a
  browser zooms a page: the window's content is laid out as it would be
  in a window that much smaller, and drawn magnified to fill this one,
  so the text and everything sized with it grow while the lines and
  columns take the room left. Ctrl+plus and Ctrl+minus go along a
  browser's stops (50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200, 250
  and 300%), and Ctrl+0 is 100% again (and ends a pinch). A small
  readout over the top right corner says how far while either changes.
  This zoom is kept for each window, in
  `$XDG_STATE_HOME/criticality/zoom.json` (`{"settings": 1.25}`), so the
  window opens at it again, after a restart too; the tool rack's windows
  keep theirs by title. While a window is zoomed its text is drawn from
  the letters' outlines, which stay sharp at any size, and at 100% again
  as the screen's own type (a file in the editor with very long lines, a
  minified one say, stays in the screen's type and is a little soft: its
  outlines would take gigabytes); the editor's line numbers and the terminals are
  painted anew at the size they are seen at. A part of a window with a
  zoom of its own keeps the pinch to itself, and the window is not
  magnified by it there: on the grapher's paper a pinch zooms the graph,
  and beside it, over the lines, the window. In the
  [maps](#site-survey-maps) and the PDF reader the window is never
  magnified by a pinch. A Ctrl+plus of its own (a PDF's) comes before the
  window's too.
  Menus and tooltips that open over a window stay at their size (the
  editor's go with its zoom). The
  pinch is the one Hyprland passes on to the window under the pointer: a
  two-finger pinch, unless a gesture of your Hyprland config takes it
  (an `hl.gesture` with `fingers = 2` and `direction = "pinch"` and no
  `mods`; one with `mods = "SUPER"` leaves the plain pinch to the
  window).
- **Escape never closes or hides it.** A window is closed with your
  close-window key, by its key or shortcut again, or over IPC (`close`,
  or `toggle` once it is in front of you). Escape is left for what is
  inside the window: it clears or leaves a search, shuts a menu, a
  question or a sheet, cancels an edit, and with nothing of the kind to
  do it does nothing. That keeps the key free for the text boxes, where
  it is to mean what it means in Vim. (Before, Escape hid some of these
  windows without closing them, so they stayed open out of sight and
  their key had to be pressed twice.) A close key of a window's own
  stays: Ctrl+W in Fuel handling and in settings.
  The screenshot preview is not one of these windows and keeps its
  Escape: it puts the desk away, then closes the preview. So does the
  fuel map, an overview with nothing to type in.
- **A heavy one holds its text while you resize it**, with
  `windows.holdTextOnResize` on (Settings, Window resizing, "Hold text
  while resizing"; off by default while it is tried out). Laying long
  text out again at every step Hyprland sends is what makes a window
  trail the pointer, so while the size keeps changing four windows keep
  their heavy part at the width it had: the editor's text, the
  assistant's conversation, the shift log's page (its cards are cut into
  rows by its width) and the grapher's paper (drawn afresh at every
  size). The keys, panels and the frame round it still follow the drag;
  a part shrunk past the new edge is cut there, one that is now too
  small leaves room, until you let go. A moment after you stop
  (`Tokens.anim.slow`, about 0.4 s) it is laid out once at the new size,
  and a picture of it as it was fades into the new (`Tokens.anim.normal`).
  With animations off there is no moment to wait, so nothing is held: the
  part follows every step, as with the setting off. Nothing of it runs
  while the window is unseen. In the rig a held step
  costs the shell's main thread about 2 ms, against 10 ms (the editor,
  the shift log) to 55 ms (the grapher with a circle drawn) when not held.
- **It comes back.** A window left open when the shell restarts (its
  restart key, `crit-shell-restart`, a rebuild, a crash) is open again
  when the shell is, where it was, showing what it showed. See
  [after a restart](#windows-after-a-restart).

The seven windows of the [tool rack](#tool-rack) (the archive, the two
trimmers, the checksum, QR, regex and scratch pad windows) stand on the
same frame and keep to the Escape rule, but they do not follow you and keep no size:
each opens where you are, at its own size.
The plates of the frame, the fuel map and the screenshot preview are not
such windows, and keep their own keys.

#### Windows after a restart

With `windows.comeBack` (on by default; Settings, Window layout and focus, "Windows
come back") every app window that was open as the shell stopped is put up
again: on its workspace, at its place if it floated or among the tiles if
it did not, pinned if it was, with the floating windows over one another
as they were, those of other programs among them. The keyboard goes to the
window that had it, and to no other, and the workspace in front of you
stays. One that comes back out of sight is not marked as calling for you,
on the bar or the fuel map. The bar comes first, then the windows one after another, those in
front of you before the rest. Over a restart by the key, by
`crit-shell-restart` or by a rebuild you see nothing of that: a stand-in
with its picture holds each one's place until it is there and has drawn
itself ([how](#the-windows-over-a-restart)). Off, only the
[assistant's window](#in-a-window-of-its-own) comes back.

What each shows again:

| Window | What is there again |
| --- | --- |
| Fuel handling | both panes' folders, the row each was on and its filter, and which has the keys; not the terminal under them, whose shell went with the old one |
| Procedures (the editor) | its files, tree and vty, whatever `editor.restore` says, and with `editor.recovery` the unsaved edits as they were, with no question unless the file was changed on disk as well: then which to keep; [in a process of its own](#the-editor-in-a-process-of-its-own) too |
| Assistant | its tab, the words typed on each tab, back in the box and never sent by themselves (up to 256 KiB), the desk's columns, and the editor beside the conversation with its unsaved edits; not what was attached to a message being written |
| Document control | the file, READ or EDIT, how far down, and what was typed and not saved, all of it deleted too (up to 256 KiB) |
| Channel check | the two sides, or the file and its revision, one column or two, and how far down |
| Records room | the document, the page and how far into it, the fit, the zoom and the colours |
| Radiography | the picture, and whether it was fitted or how far it was zoomed |
| Settings | the section, the page, the search and how far down |
| Graphing calculator | its sheet and view (in `grapher.json` as ever) |
| Shift calendar | the day, and the entry being written or the one whose notes are up |
| Shift log | the page, its tab, the rack's tab and search, the archive if it was up, the order being changed or summed up or its time being written, the log's entry being changed, what was typed and not hung or logged, and how far down |
| Alarm history | the book, its filters and the entry read |
| Processes | the order, the tree, the search and the process picked, if it still runs |
| Effluent monitor | the tab, the order, the filters and what was picked |
| Units | the unit, the search and the filters |
| Spent fuel pool | the directory and the sizes last read; it is not measured again until you ask |
| Sequence of events | the unit, the priority and the search |
| Penetrations, Plant room, Displays | what was picked |
| Configuration control | the repository, the page, the file or commit picked and a message being written |
| Network settings | the profile and its tab, never what was typed in it |
| Bluetooth settings | the adapter, and whether nameless devices show; no scan is started |
| Parameter display | its tab, live |
| Heat balance | the file, the columns' widths, what is picked and how far down, a cell being typed in, and what was changed and not saved (up to 256 KiB as text), but not what could be undone |
| Site survey | the view and the mark |
| Trim video | the clips, all that was done to each, how it is to be saved, the clip in front and the place in it; not the steps to undo, nor a save that was under way (it is stopped, and what it had half made is gone) |

All of this is as it was at the moment the shell was told to go. After a
crash or a kill it is as it was a third of a second before, and an unsaved
edit in the editor two seconds. Something typed that was too long to be
kept is said to be lost in a toast.

Nothing you did is done again: no scan, commit, deletion or download, and
no message sent.
Nothing secret is kept (a passphrase, the address of a feed being typed).
What is gone since, a file or a folder, is left out, and its window opens
as it does with nothing to show. A window you shut stays shut.

The mimic panel and the cheatsheet do not come back: they lie over the
whole screen and take the keyboard. Nor do the file picker and the
polkit plate (what asked is gone or asks again), the darkroom (for the
shot of the moment) and the tool rack's windows, which keep no place,
TRIM VIDEO excepted.

None comes back in a new login session. Nor do they if the shell goes
down twice within 15 seconds of bringing them back: the next start brings
none, says so in the log and in a toast that names them, and you open
them again by hand. (A shell that was stopped, which its log says, did not go
down; with `logging.enabled` off any end so soon counts.) After a crash or
a kill, when there was no time for stand-ins (or with them off), a
window's fullscreen is not put back, and Hyprland's layout decides which
tile a tiled one gets. One that another program's fullscreen window hid is
hidden again as soon as Hyprland lists it: it may be seen over that for a
moment first.


### Vigilance device

The shell can take over from hypridle (`idle.enabled`, off by default):
after `idle.dim` seconds with no input it dims the backlight to
`idle.dimLevel` %, after `idle.lock` it locks, after `idle.screenOff` the
screens go off, and after `idle.sleep` the machine suspends (or runs
`idle.sleepCommand`). Before the lock, a VIGILANCE plate comes down over
every screen and counts `idle.warning` seconds away, ticking for the last
five: any key, any movement, or its ACKNOWLEDGE key stops it, the way a
train driver's vigilance device wants a hand on it. Keep-awake holds the
whole thing off, and so do idle inhibitors (a playing video), an app
making sound (`idle.holdOnAudio`) and a media player that is playing
(`idle.holdOnVideo`, a video in a browser with or without sound); the
counts start again from nought when it stops. `crit-shell ipc call idle
status` says what is holding it. Turn
hypridle's own timeouts off when turning this on, or both act. The dimming
and the brightness coming back are the shell's own doing, so the level panel
stays in for them. Where wluma (automatic brightness) runs as the user unit
`wluma.service`, the dimmer stops it first and starts it again a moment
after the brightness is back, since wluma takes any change it did not make
for one of yours and would learn the dimming. A shell that goes while
dimmed starts wluma again when it next starts.

One shell.json can serve several machines: `idle.hosts` names a host and
the keys that differ there, and the rest stay as written above it.
(`plant.hosts` does the same for the CPU's warning temperature and sensor.)

```jsonc
"idle": {
  "enabled": true, "dim": 300, "lock": 800, "sleep": 1600,
  "hosts": { "tower": { "dim": 0, "lock": 600, "screenOff": 600, "sleep": 3600, "sleepCommand": ["systemctl", "hibernate"] } }
}
```

```bash
crit-shell ipc call idle status     # what is armed, and when
crit-shell ipc call idle test       # the VIGILANCE count, without the lock at the end
crit-shell ipc call idle cancel
```

### Tablet

On a convertible, the shell reads the hinge's tablet-mode switch (with
`libinput`; your user needs the `input` group) and the accelerometer
(through iio-sensor-proxy: `hardware.sensor.iio.enable` on NixOS). Folded
into tablet mode, the built-in screen turns with the machine
(`tablet.autoRotate`: in tablet mode, always, or never), and a focused
text field brings up the [on-screen keyboard](#on-screen-keyboard)
(`tablet.keyboard`); folded back, the screen comes upright and the keyboard
goes. ROTATION LOCK on the control panel holds the screen as it is, and
outlasts a restart. Where no accelerometer can be read (`tablet status`
says so), the control panel has ROTATE keys instead while in tablet mode:
a quarter turn either way, or upright. The turn goes through the [displays](#displays)
service, so a config reload doesn't undo it.

```bash
crit-shell ipc call tablet status
crit-shell ipc call tablet lock     # or unlock
crit-shell ipc call tablet mode on  # pretend the hinge folded back
crit-shell ipc call tablet rotate left   # turn the screen by hand; or right, normal
```

### Palm rejection

A hand on a touchscreen touches it too: a hand gripping the edge to tilt
the lid, thumbs holding the machine in tablet mode, the heel of the hand
as the pen lifts away, knuckles beside the pen. The shell tells those from
a finger meaning it (`touch.*`, [config](config.md#touch)) in three
places.

- **Every app**, through the shell's Hyprland plugin (the one that draws
  the [SCRAM close](#scram-close)). libinput already ignores touches in a
  patch beside the pen while it is in range. The plugin ignores them all
  over the screen instead (`touch.penGuard`), and for half a second after
  the pen leaves range (`touch.penGrace`). A touch landing within 30 mm of
  one it is holding back is the same hand, held back too (`touch.palmReach`).
  A held-back touch reaches no window: not where it lands, not as it moves,
  not as it lifts, and Hyprland neither refocuses nor swipes for it. A
  touch already let through is never taken back part way.
- **The touch zones** at the screen's edges (each drawer's, see Touch
  under [Units, storage and processes](#units-storage-and-processes)). A
  finger resting still on one for `touch.holdTime` (half a second) is a
  grip: it opens nothing, whether it lifts or slides on. Two fingers on a
  zone at once, or a second landing on it within `touch.clusterTime`, are a
  hand: nothing opens until they have all lifted. A tap has to be quick.
- **The gesture daemon's swipes and pinches.** It makes no gestures while
  the pen is in range or just gone. A finger resting still within 20 mm of
  the screen's edge past `touch.holdTime` (a thumb holding the tablet) is
  left out of the finger count, so a three-finger swipe beside it is still
  a three-finger swipe and two fingers moving against it are no pinch. Two
  touches landing closer than `touch.clusterDistance` (10 mm) are a palm
  and left out until they spread apart: fingertips bunched for a pinch out
  can land that close, but a palm's parts stay together. Past five fingers
  at once it makes no gesture. The daemon reads these from `shell.json`, and again
  when it changes.

The plugin doesn't by default ignore the second of two touches landing
close together for the apps (`touch.clusterApps`): a pinch can begin with
the fingers together, and an app that lost the second finger would pan
instead of zooming. A touch already down when the pen comes into range is
cancelled by libinput, but Hyprland doesn't pass that on, so the app never
hears it end. And a drag and drop in progress (a file dragged with the
pen) still ends where the pen is when a held-back touch lifts: Hyprland's
drag code listens to every touch, held back or not.

### Touch test

A page for trying a touchscreen: what each touch and gesture came to.
Open it with the key under the touch settings (Settings, SCREENS, TABLET,
**Open the touch test**), the launcher's `:touch`, its key on the
apparatus rack, or

```bash
crit-shell ipc call touchtest toggle    # or open, close
```

- **The pad**, on the left. Every finger the shell is given while it is
  on the pad is a cross with its number and its place, and the header
  counts them; lifted, it says how many the touch had at the most. A
  mouse shows nothing there. (Three fingers and more are also the gesture
  daemon's, through Hyprland; a hand that palm rejection holds back never
  reaches the pad.)
- **Gestures (the daemon).** The last ten gestures a gesture daemon
  reported: its kind, how many fingers, which way, and when. The daemon
  tells Hyprland of a gesture, not the shell, so for this page it also
  writes each one to `$XDG_RUNTIME_DIR/criticality-gestures`
  (`touch.gestureFile`), in place, as one line `<n> <kind> <fingers>
  <direction>` with `n` counted up, so the same gesture made twice is
  read as two: `17 swipe 3 up`, `18 tap 1 -`. The line that stood there
  as the page opened is listed as made BEFORE. One can be said by hand
  too, and is listed with IPC beside its time:

  ```bash
  crit-shell ipc call touch gesture swipe 3 up
  crit-shell ipc call touch state         # what the page lists, as JSON
  ```
- **Edge zones (the frame).** While the page is up the frame's touch
  zones are lit on every screen, each with its name: the dashboard's and
  the launcher's on their edges, the control panel's and the rack's
  corners, and the strips at the slots of the tool edge. A tap on one, a
  stroke out of it, or a hand that palm rejection turned down (`hand`) is
  listed with the zone's name and the time, and the header says which
  zone a finger is resting on. The zones still do what they do: a tap on
  the launcher's brings the launcher.
- **Keyboard cue.** What the [on-screen keyboard](#on-screen-keyboard)
  goes by: what was used last (`touch` or `keys`), whether a text field
  has focus, whether the keyboard is up, when the screen was last tapped
  and the field last spoke, and whether the daemon has been seen to say
  every tap.

**Clear** forgets what is listed. Nothing here costs anything while the
page is shut: the daemon's file is not watched, the zones draw and say
nothing, a gesture said over IPC is dropped, and no clock runs while it
is open either (it lists what happened, with the time it happened). It
does not come back after a restart of the shell.

### Pointer speed

Settings, SCREENS, POINTER. Turn on **Set the pointer speed** and the
slider sets Hyprland's own `input.sensitivity` as you let it go: -1 is
the slowest, 0 libinput's own speed, 1 the fastest. It is sent over
`hyprctl eval`, as the shell starts and again after every config reload,
so it holds through a login and a reload. Off (the default), the shell sends nothing and your Hyprland
config's speed stands; turning it off reloads the config to put that
back. The one speed is for every mouse and touchpad: Hyprland has no
touchpad-wide speed, only rules per device by name, so a touchpad of its
own speed goes in your Hyprland config. Needs a Lua config (Hyprland
0.57+). Keys: [`pointer`](config.md#pointer).

## Displays

The screens, in a window of their own (`:displays` in the launcher, or
`crit-shell ipc call displays toggle`): on the left, the arrangement, each
screen at its place and its size in the layout; drag one to move it, and
let it go near another's edge to land against it. On the right, the screen
picked: on or off, resolution, refresh rate, adaptive sync, scale,
rotation, mirroring another screen, and brightness (the backlight for a
built-in panel, DDC/CI for a monitor, through `ddcutil`).

A change is made at once with `hyprctl eval 'hl.monitor{…}'` (so it needs
Hyprland 0.57 with a Lua config), and a strip asks whether to keep it:
without an answer in `displays.confirm` seconds the screens go back as they
were. What you keep is saved per screen under its make, model and serial
in `$XDG_STATE_HOME/criticality/displays.json`, not under its port, and
made again when the shell starts, when Hyprland reloads its config (which
puts its own monitor rules back) and when that screen is plugged in
(`displays.restore`). FORGET KEPT drops them all and reloads the config.

DDC/CI talks to monitors over I2C, which needs `/dev/i2c-*`: on NixOS,
`programs.criticality-shell.ddc.enable` (the flake's NixOS module) turns on
`hardware.i2c`, and your user needs its `i2c` group.

```bash
crit-shell ipc call displays toggle   # or open, close
crit-shell ipc call displays list     # each screen: mode, place, scale, rotation
crit-shell ipc call displays set DP-1 scale 1.5   # or mode, position, transform, vrr, mirror, disabled
crit-shell ipc call displays keep     # keep what set did; or revert
crit-shell ipc call displays reset    # forget the kept layouts
```

### Units, storage and processes

- **Units** (`crit-shell ipc call units toggle | unit <unit>`): every
  systemd unit of the system and the user, failed first, with a filter;
  the picked unit's status and its journal followed live; RESTART, START,
  RESET FAILED, and STOP held to confirm. System units ask polkit through
  the shell's agent. A failed unit on the SAFETY SYSTEM FAULT or AUX
  SYSTEM FAULT window opens here from the alarm panel. The keys go with
  the pointer: over the list they are the list's (its edge lights), and
  Up and Down step from the unit picked; over the line to narrow by they
  are that line's. Down from the line goes into the list, Up from the
  first unit back to the line.
- **Spent fuel pool** (`crit-shell ipc call storage toggle | open [path] |
  close`): each mounted filesystem with how full it is, and a squarified
  treemap of what fills it (`du -x` one level at a time, niced and
  ioniced, cached while open); click to go into a directory, the path to
  go back up, OPEN shows it in the file manager. STORAGE POOL LEVEL HI
  opens it on the full mount.
- **Processes** (`crit-shell ipc call processes toggle`, or the key on the
  FUEL CHANNELS panel): every process, search, tree view, CPU and memory
  history of the picked one (the last minute, read four times a second),
  any signal to your own processes (KILL is held).
- **VPN**: a padlock on the bar's network lamp (`bar.status.vpn`) and a
  lever for NetworkManager's WireGuard, OpenVPN and Proton profiles on the
  network panel and control panel, always there (red with the reason when
  thrown on with no VPN to bring up), IMPORT VPN in Network settings for a
  WireGuard `.conf` or OpenVPN `.ovpn` file, typed or picked (for Proton, kept while its app runs and
  worked through its tray menu; a warning when the packet detector sees
  only ciphertext), the profiles to pick from where there are several, and the
  CONTAINMENT VPN LOST window when one drops without the lever
  (`crit-shell ipc call vpn up | down | toggle | status`).
- **Effluent monitor** (`crit-shell ipc call netmon toggle | open | close
  | status`, or NETMON on the apparatus rack): the machine's network
  traffic, and marks on what looks suspicious. See
  [Effluent monitor](#effluent-monitor).
- **Touch**: a tap on a bar item pins its popout (tap it again, or
  elsewhere, to put it away). Each drawer has a touch zone at its place on
  the edge, the frame and the gap the windows leave beside it: a tap there,
  or a one-finger stroke from it any way, brings the drawer out to stay
  until a tap elsewhere. The dashboard's is on the top edge above it (the
  pocket of a top bar), the launcher's on the bottom edge under it (the
  pocket of a bottom bar), the control panel's and the apparatus rack's
  their corners, and the service bay's the tool edge (`border.tools`
  `"bay"`). With the tools in slots, a stroke in from a slot brings out
  the event log, the calculator, the timer, the checklist or the assistant. A stroke back
  to the edge on the dashboard's, the launcher's, the control panel's or
  the apparatus rack's plate puts it away (on the panel and the rack, once
  their rows have no further to scroll that way), and so does one on the
  bay's rail back toward its edge.
  The gesture daemon (Hyprland's) takes three fingers and more; one is the
  shell's. A finger resting still on a zone, or two at once, open nothing
  ([Palm rejection](#palm-rejection)).

### Records room: the PDF reader

RECORDS ROOM (PDF VIEWER on the apparatus rack, `:pdf` in the launcher,
Open with… in FUEL HANDLING for a `.pdf`, `crit-shell ipc call pdf
toggle|open <path>|close`) shows a PDF on a light table, its pages one
under another. Type a path in its open line, or pick one with BROWSE
(the [file picker](#file-picker)), or hand it one from the file manager
or over IPC. With a document open, OTHER FILE picks another, and Ctrl+O
brings the line back over the pages.

- **Pages** are drawn only when they come into view (and a screen either
  side), each at the width it is shown at, by poppler's `pdftocairo` in a
  process of its own, two at a time. A page waiting shows its number on a
  dark sheet. A zoom keeps the old picture, stretched, until the sharp one
  is made.
- **PAGE** shows the page in view and takes a number (Enter goes there);
  the arrow keys beside it step. PgUp, PgDn, Space, Home, End and the
  arrow keys move through the document. While you type in PAGE or SEARCH
  those keys are the field's: Escape, or a press on a page, gives them
  back to the pages.
- **Zoom**: the magnifier keys, Ctrl+plus and Ctrl+minus, Ctrl and the
  wheel, or a two-finger pinch anywhere on the window (which zooms the
  pages about the pointer, and never the window as a pinch does elsewhere,
  [below](#windows-of-the-apps)); Ctrl+0 or FIT WIDTH fits the widest page
  to the window, FIT PAGE the whole page in view. 100% is the printed size on a 96 dpi screen.
- **Reading modes**, the keys at the top right (M steps through them):
  NORMAL; DARK, which turns lightness over but keeps hue, so a red heading
  stays red on a dark page; SEPIA; and two high-contrast modes, BLACK ON
  WHITE and WHITE ON BLACK, which push greys and faint print to one side
  or the other. A mode is a shader over the page pictures: changing it
  draws nothing again, and it holds for the session.
- **SEARCH** (Ctrl+F) finds words, in any case, in the text `pdftotext`
  reads (once, the first time you search). The count says how many pages
  hold them; Enter or F3 goes to the next such page, Shift for the one
  before. It finds pages, and does not mark the words on them.

The pictures are kept in `~/.cache/criticality/pdf/`, a folder per
document (named from its path, size and time, so a changed file is drawn
afresh), and cut back to the newest 600 when the window shuts.

A PDF is treated as untrusted: its path is made absolute and always comes
after `--`, every tool runs under a time limit (20 s for the page list, 30
s a page), at most 5,000 pages are read, and no page picture is drawn
wider than 4,096 px or larger than 24 million px. A file that is not a PDF,
or is missing, says so in the window. The tools come with the package
(`poppler-utils`; `poppler` on Arch, an optional dependency); without
them the window says poppler is not installed.

Its check is `check_pdf` (`tools/rig/run pdf`): it makes a 40-page
PDF by hand and checks the page count and sizes, that only the pages in
view are drawn and at the width shown, a jump and a zoom, the picture of
each mode with nothing drawn again, the search, the cache cap, and what a
bad file and missing tools say. The reading-mode shader is
`assets/shaders/ink.frag`, compiled to the committed `ink.frag.qsb` by
`tools/gen-shaders.py`.

### Radiography: the picture viewer

RADIOGRAPHY (IMAGE VIEWER on the apparatus rack, `:image` in the
launcher, Open with… in FUEL HANDLING for a picture, "Open in the shell's
picture viewer" on a link in the assistant, `crit-shell ipc call pictures
toggle|open <path>|next|previous|close`) shows one picture on a viewing
glass: a PNG, JPEG, WebP, GIF, SVG or BMP, and an AVIF, TIFF or ICO where
Qt has the plugin for it. With nothing open, OPEN or Ctrl+O asks the
[file picker](#file-picker) for one.

```sh
crit-shell picture shots/plate.png   # from your folder, as other programs open a file
```

- **Fitted first.** A picture comes up whole, as large as the window
  lets it be and never larger than its own pixels (an SVG fills the
  glass, and is drawn again sharp at each size).
- **Zoom and move, with no mode to turn on.** The wheel zooms about the
  pointer, and so does a two-finger pinch (the picture, never the window
  as a pinch does elsewhere, [below](#windows-of-the-apps)). A press and a
  drag moves it; two fingers on the touchpad move it too. `+` and `-`
  zoom by a quarter, `0` fits it again, `1` shows it pixel for pixel, and
  a double click goes between those two. Up and Down move it, Shift with
  Left and Right sideways. `B` puts a light ground under a picture that
  is see-through. Ctrl with plus, minus and 0 is the window's own zoom,
  as in every window.
- **The folder's pictures.** Right, Page Down or Space goes to the next
  picture of the folder, Left, Page Up or Backspace to the one before,
  Home and End to the first and last, in the order a file manager lists
  them (`shot 2` before `shot 10`); it stops at the ends. Each comes up
  fitted.
- **The header** is the slim row of the editor and the file manager: the
  menu key (FILE and VIEW have everything above), the name, the file,
  and at the right its size in its own pixels, the zoom, and which of the
  folder's pictures it is (3 OF 12).
- **A GIF or an animated WebP plays**, for as long as the window is seen.
- **Large pictures.** A still picture is decoded off the shell's main
  thread. One larger than the screen is decoded at no more than the
  screen's long side, which is all that a fitted picture can show; zoomed
  past that, it is decoded whole, once, the soft one staying up until the
  sharp one is ready. One too large for Qt to decode whole stays soft.
- **A file that changes** is read again; one that goes says GONE FROM
  DISK, and one that is no picture THIS PICTURE CAN'T BE READ.

A picture is treated as untrusted: its path is only ever an argument, its
size is read from the head of the file by a small program of the shell's
(Pillow, with the package's Python; without it the size is known only
once it is decoded, and a large picture is decoded whole), and the
decoding is Qt's own.

To have it open pictures from anywhere, a double click in a file manager
or `xdg-open`, turn on **Settings › Files › Open pictures in the shell's
viewer** (`files.pictureDefault`, off by default). It is then the default
for PNG, JPEG, GIF and BMP, and for SVG, WebP, AVIF, TIFF and ICO where
Qt's plugin for the kind is installed. Turned off, they open in whatever
they opened in before. As for the [sound trimmer](#sound-trimmer), the shell writes
this in `~/.config/hyprland-mimeapps.list`, changes only its own lines
there and never `mimeapps.list` itself; the two live in that list side by
side. The package installs the entry it names,
`criticality-pictures.desktop`, whose `Exec` is `crit-shell picture %f`,
so after a restart onto a new build it needs the shell of that build
running. A picture opened this way takes the place of the one shown, and
the window comes to the workspace you are on.

Its check is `check_pictures` (`tools/rig/run pictures`): it makes its
pictures by hand (PNG, BMP, GIF, SVG), turns the rig's wheel and drags
with its pointer, and reads the zoom, the place and the decoded size back.

### Penetrations: the hardware window

PENETRATIONS (HARDWARE on the apparatus rack, `:hardware` in the launcher,
`crit-shell ipc call hardware toggle|open|close`) opens on the
[port map](#port-map-where-the-ports-are), a drawing of the machine
with what is in each of its sockets. Its other pages list every port and
adapter of the machine, as a plant lists the lines through its
containment wall, and says in a line what each can do. The buses down the
left are USB (each socket, with its USB 2 and USB 3 halves, what it holds,
and the devices with their speed, class and power draw), USB-C (power and
data roles, power delivery, alternate modes such as DisplayPort, the
partner plugged in, Thunderbolt and USB4 devices), DISPLAY (each connector,
the screen on it by its EDID name, its modes), AUDIO (cards, codecs and the
jacks the kernel can sense, with what each can tell is plugged in),
STORAGE, CAMERA, NETWORK (adapters and Bluetooth, each saying so when its
radio is switched off), POWER (battery health and cycles, chargers and
USB-C supplies), PCI (each device, its driver and its PCIe link) and BOARD
(the machine, board and firmware, from DMI). The bus whose cards show is
lit in the list. The count by a bus is how many of its cards are live; its
lamp is amber when one wants a look (an overcurrent, a battery under 70% of
its new size, a bus that could not be read). A radio you switched off is
no fault: its card is grey, not amber. Up and Down step through the pages.

It says what the machine's firmware and the kernel say, and no more: a USB
socket is named by its kernel port (`usb3-port2`), the two halves of a
USB 3 socket are one card only where the firmware pairs them, and the side
a socket is on is the firmware's word for it.

It is read without root, from sysfs and `lspci`, by
`services/hardware-survey.py`: when the window opens, on REFRESH (or F5),
and when udev sees a device come or go while it is open. Nothing is read
while it is shut. Checks: `check_hardware.py`, and the window's lines in
`check_windows.py`.

### Port map: where the ports are

PORT MAP, the first page of the penetrations window, draws a laptop from
above, its hinge at the top, with a line from each port to a label beside
it: its name, and what is plugged in now. A port in use is a filled block
with a thick line, an empty one an outline with a thin line. A port whose
place you have not confirmed is dashed, with "≈" by its name. Point at a
port or its label for its details; press it to keep them up and to place
that port alone (RECALIBRATE THIS PORT).

**Where a port is** comes from the first of these that knows:

1. Your calibration.
2. A layout the shell has for this model (`assets/ports`; none yet).
3. The firmware, if it can be believed. Many makers leave the same words
   for every port, and then none of it is used. It only names a side and a
   third of it, so it is shown as "approximate, reported by firmware".
4. Nothing: the port is in a list under the drawing, POSITION UNKNOWN.

**What is plugged in** always comes from the kernel. A device on a hub is
shown on the port the hub is in.

**CALIBRATE** goes round the machine with you. Unplug everything, plug a
device into any port, wait two seconds, press on the drawing where that port
is (or give the distance from the hinge and the length of the side in mm),
unplug it, and go on to the next. One device for each shape of port is
enough. The headphone jack is done the same way with any headphones. FINISH
shows the whole for a last look, and only SAVE writes it: cancel at any step
and the layout is as it was. Later RECALIBRATE starts from what you have, so
it can add one port or do all of them again.

On a machine with no battery it asks first whether it is a laptop, and to
leave everything plugged in: a desktop can be called a laptop by its firmware,
or drawn as one by hand. Pick TOWER or SMALL BOX over the map then.

- A mouse or keyboard dongle shows only the USB 2 half of a port, and a USB 3
  drive in a USB-C port often only the other. Either is enough to place it,
  but devices of the other sort may not show there until one has been tried
  in it too (in a second round: "this port is placed already", and the half
  is added). A USB 3 hub mostly shows both at once.
- Two devices at once can't be told apart: unplug both.
- A port nothing shows up on can be placed by hand. It has no live state.
- What is still plugged in when you go on from the first step is taken as
  built into the laptop.

Under the drawing, UNRESOLVED lists what the kernel has that can't be told to
belong to a port: halves the firmware pairs with nothing, and USB-C
connectors before a calibration. "Possible ports" are those the firmware
says nothing of; a calibration leaves out the ones you never used. The eye
key hides one that is not real. Ports of a Thunderbolt dock are not the
laptop's: its devices are "via dock".

Your layout is `$XDG_CONFIG_HOME/criticality/ports/<model>.json`, found by
the DMI vendor, product and version in it. EXPORT LAYOUT (or
`crit-shell ipc call ports exportTo <path>`) writes a copy to share, with
plain labels in place of your own and no serial numbers; `assets/ports/README.md`
has the format. `crit-shell ipc call ports dump` prints all that is known of
each port, and `ports calibrate` opens the window and starts.

It is read as the window opens and on events of udev (USB, USB-C, screens,
cards, power), ALSA (the jack) and the kernel's routing socket (a network
cable), never on a timer, and nothing listens while the window is shut. No
root is needed. The firmware's own distances in mm are not used: the kernel
does not show them. Check: `check_ports.py`, on made-up machines.

#### A desktop's port map

A desktop is drawn as a tower, back and front side by side (a tab each where
the window is narrow, with how many ports are in use), or as a small box for
a mini PC or an all-in-one. **Left and right on the back are yours as you
look at the back.** The box at the top right says what it is drawn as: it
follows the kind of case the firmware names until you pick one
(`crit-shell ipc call ports view laptop | tower | compact | auto`). THE WHOLE
CASE, over the drawing, shows one part alone, bigger.

The layout is kept by part: the motherboard, each card, the panels of the
case, the supply. What is plugged into a port is named under the port's own
name (a small window scrolls rather than cut them off), and a kind that no
program is told of (PS/2, serial, optical, the mains) says NO LIVE STATE. A
card that is taken out is flagged and its ports leave the map, with their
places kept for when it is back; a new one is flagged until its ports are
drawn; the rest stays as it was. INTERNAL (HIDE) on a port takes a socket
inside the case off the map.

**CALIBRATE** never asks for everything to be unplugged. Its steps are tabs,
so any can be gone back to:

1. *The case.* Drag the parts to where they are, add a front or top panel, put
   the supply at the other end. Sockets at the front or on top need a panel of
   their own, and the sound chip's front jacks go to it. A phone photo of the
   back helps. What is a card and what is on the board is a guess, and a key
   puts it right.
2. *Its ports.* Pick a kind and press where each is on the part. DRAW THE
   NAMED ONES puts in the network, sound and screen sockets the kernel lists.
3. *What is plugged in.* For each thing, press the port it is in. UNPLUG IT AND
   SEE is offered only for what is known through and through and does no harm
   by going: a stick with nothing of it mounted, a sound or video device,
   headphones, a printer, a network adapter or cable that no network uses. For
   all else it says why the thing stays in, and you follow its cable or press
   LATER. That is so for a screen; a drive that is mounted (in a container
   too), holds swap, is part of a volume or a loop device in use, or is being
   read or written that moment; an SD card; a cable or adapter that a network
   is on, by way of a bridge, a bond or a VLAN too; a keyboard or a mouse, a
   second one too (a receiver or a security key counts as one, and so does a
   Bluetooth adapter, whose keyboard may be asleep); a USB-C port that may
   power the machine or whose other end is not known to be plain USB; a hub,
   unless it is in such a port and every screen is known to hang on another
   cable; and whatever the kernel has no name for. So touch nothing before you
   press the key: it looks once more then, and every second until the thing is
   out, and takes it back, with a sound, if it has come to be needed. What it
   cannot see for sure is a program that has a stick to itself with nothing
   mounted (an image being copied onto it, a virtual machine). Two screens of
   one model are told apart by their connector, and the one asked about has the
   connector's name at its top. The last port of a kind on a card is worked
   out. IT IS INSIDE THE MACHINE is for lights and pumps on the board's own
   sockets; what is soldered on is taken for that unasked, and IT HAS A PORT in
   the list takes it back.
4. *The empty ports.* START, go behind the machine, and put a stick into each
   port by its number. One sound says it was found and the next is due, another
   that it was wrong or done before, a third (every 20 seconds) that it is
   still waiting; the keys play them first. The screen shows the last thing
   heard in large letters, and stays on and unlocked until nothing has been
   heard for ten minutes (it listens on after that, without the reminder). Take
   a spare stick with nothing on it that you need, not the dongle of your
   keyboard or mouse. What step 3 has no port for is named here first, as its
   port is among the numbers: tell it, or press that port to leave it out.
   During this step no drive is mounted by itself (`drives.automount`), as the
   stick is to be pulled out again. Two things at once are not guessed at: it
   asks for what you just put in to be taken out. In and out of one port twice
   within five seconds leaves out the next. Back at the screen, what was heard
   is beside the numbers: drag it to the right port if one was passed over.
5. *Save.* Ports the kernel has and nobody drew are most often sockets inside
   the case: LEAVE THEM OFF THE MAP hides those with nothing in them. Only
   SAVE writes the layout. Cancelled or cut off before, what you did is kept
   as a draft and offered the next time.

The file is `$XDG_CONFIG_HOME/criticality/ports/desktop/<machine>.json` (the
draft is under `drafts/` there); a layout an older shell made for the machine
is taken over and never written to. EXPORT LAYOUT by a part under the map, or
`crit-shell ipc call ports exportPart <part> <path>`, writes that part for
others who have the same board, card or model; a layout from somebody else
goes into `ports/modules/`. Besides what a laptop is read on, a desktop is read
again when something is mounted or unmounted and when swap changes, by the
kernel's own word, while the window is open, and once a second while something
is wanted out. `ports dump` says of each USB device what it is needed for;
hardware addresses in the names of network adapters are cut off, and your home
folder is `~`. Check: `check_ports_desktop.py`, and `check_ports_unplug.py` for
what must stay in.

### Parameter display: the system monitor

PARAMETER DISPLAY (SYSTEM on the apparatus rack, `:system` in the launcher,
`crit-shell ipc call sysmon toggle | open [tab] | close`) shows every
figure the machine gives of its own work, a tab a kind of hardware, each a
board of plates with a chart and rows under it:

- **Overview**: a plate for each of the others; a click on its name opens
  that tab.
- **CPU**: load and where it went (programs, kernel, I/O wait,
  interrupts), each processor's load over time, clock and temperature, who
  sets the clock (driver, governor, energy preference, turbo, platform
  profile), the time in each idle state, how long it was held back for
  heat, interrupts by source, context switches, load average, and pressure
  stall: the share of the time that something waited for the CPU.
- **Memory**: what holds it, swap by area, zram and zswap and what they
  pack, page faults and reclaim, pressure stall, and the error counts of
  ECC memory.
- **GPU**: load, memory, clocks, engines, temperatures, power, fans and
  the PCIe link, from sysfs for AMD and Intel (xe, i915) cards; an Intel
  card's engines are `crit-gpu-sampler`'s and an NVIDIA card's figures
  `nvidia-smi`'s. **A card the kernel has put to sleep is never read**, on
  any tab, as reading it would wake it: it says "asleep". One that is
  awake and may sleep again is read every ten seconds, which leaves it
  room to.
- **Disks**: throughput, operations, how long a read, a write and a flush
  take, the queue, temperature, scheduler and cache, and the drive's SMART
  record as UDisks keeps it (`services.udisks2.enable` on NixOS; reading
  the drive itself takes root), asked for every five minutes and when
  another drive is put in.
- **Network**: throughput, packets, errors and drops of each adapter, the
  virtual interfaces apart, TCP's connections and what it sent again.
- **Power**: what the battery gives or takes, its health and how long is
  left, each supply, the processor's own meters (RAPL) and its power
  limits, and how the machine slept. RAPL's counters are root's alone on
  most systems, which the plate says.
- **Sensors**: every chip in hwmon with the lowest and highest since the
  window opened and its limit, the kernel's thermal zones and what it
  cools them with.

What a machine has not got, or does not let you read, is said in words
("No battery in this machine"), never shown as a nought. `…` stands for a
rate that needs a second reading.

| Key | Does |
|---|---|
| `1` to `8`, Left, Right | the tabs |
| Space or P | PAUSE: nothing is read, and the charts stand still (a tab not seen yet is read twice, for its rates) |
| R | RATE: 0.25, 0.5, 1, 2 or 5 s between readings (`sysmon.interval`) |
| S | SPAN: 1, 2, 5, 15 or 30 min of history (`sysmon.span`) |
| C | COPY: the whole tab as text, its columns set apart by tabs |
| Up, Down, PageUp, PageDown | scroll |

A click on a row copies its value. The pointer on a chart says what it was
then. Where a processor's load has several readings to a pixel, the pixel
shows the highest. The keys at the foot open the window that goes deeper:
PROCESSES, NETMON, HARDWARE and the others.

It reads `/proc` and `/sys` without root, on a thread of its own, and only
while it is open and seen: shut, on a workspace out of sight, paused or
with the screens off, it reads nothing, and shut, it lets go of what it
had. The tab on show is read at the rate set, the others every ten seconds
so that their charts have something to show; the header says how long a
reading takes. The settings are `sysmon.*` ([config](config.md#sysmon)).
Checks: `check_sysmon.py`, which gives the reader a `/proc` and a `/sys` of
its own (`Sysmon.tree`), and the window's lines in `check_windows.py`.

### Sequence of events: the journal

SEQUENCE OF EVENTS (JOURNAL on the apparatus rack, `:journal` in the
launcher, `crit-shell ipc call journal toggle|open|close`) follows the
system journal live, as a plant's sequence of events recorder logs each
trip in order. A line a row: its time, its unit (a user unit by its own
name, the kernel as `kernel`), a band down its left in the colour of its
priority (red for emerg to crit, orange err, amber warning, violet notice,
teal info, grey debug) and its message, always plain text: terminal
escapes and control characters are taken out and markup shows as the
characters it is.

Narrow it by text (in the message or the unit's name), by a unit from
those of the lines held (or click a row's unit; again to let it go), and
by priority:
click a cell of the gauge to show that priority and the more urgent ones.
HOLD (or Space) keeps the rows still while new lines wait, counted in the
header; FOLLOW lets them in. Scrolled up, the list stays put while lines
come in; NEWEST (or End) goes back to the bottom. A right click on a
message copies the line.

It runs `journalctl --follow --output=json` only while the window is open
and seen: hidden, or on a workspace out of sight, the follow is stopped,
and seen again it goes on from the last line read, so nothing is missed or
doubled. It holds the newest 5,000 lines and drops the oldest; shut, they
are let go. The box on the [shift log's](#the-day-at-a-glance) LOG tab
shows the same feed, with its last 400 lines, a filter and a place of its
own: the two share one `journalctl`, which runs while either is seen, and
narrowing or holding the window leaves the box as it is. A unit leaves
the unit list once none of its lines are held, and the list keeps at most 500 units, those with the most lines (and the
one shown), so a program that names itself anew on every line cannot make
it grow without end. A message is cut at 4,000 characters. journalctl shows your own journal, and the system's if you are
in the `systemd-journal`, `adm` or `wheel` group. Check: `check_journal.py`
(the rig's `journalctl` is a stand-in its check feeds), and the window's
lines in `check_windows.py`.

### Channel check: the diff window

CHANNEL CHECK (DIFF VIEWER on the apparatus rack, `:diff` in the launcher,
Compare in [fuel handling](#fuel-handling)'s menu) puts two files side by
side, as an operator reads two redundant channels against each other, the
lines that disagree tinted (red taken out of A, green put into B) and the
words that changed inside a changed line lit brighter. Put a path on
CHANNEL A and one on CHANNEL B, typed or with the folder key beside each
(the [file picker](#file-picker)); leave B empty to read A against git, at
REVISION (HEAD when that is empty too) in the repository A is in. Two
folders work as well, a title row before each file in them.

- One list holds both sides, so they scroll together. Shift+wheel, or Left
  and Right, move along lines too long for their half.
- **NEXT** and **PREV** (n and Shift+N, F7 and Shift+F7, Alt+Down and
  Alt+Up) go from change to change, round from the last to the first. The
  header counts the lines put in and taken out and says which change is
  in view; the strip at the right shows where all of them are in the file
  (green put in, red taken out, amber both), the part in view framed, and
  a click on it goes there.
- **UNIFIED** (u) makes one column of it: each change's removed lines over
  its added ones, the old and new numbers before them.
- **RELOAD** (F5) compares again, after either file changed.

It never writes either file. git does the comparing (`git diff
--no-index`, or `git diff <revision> -- <file>`, with the whole file as
context), and the plugin's `DiffModel` reads its output, pairs the lines
and finds the changed words off the shell's main thread, so a file of a
hundred thousand lines does not hold the shell up. Comparisons of more than
a million rows, about 96 MB of git output, or 100 million characters of
text (tabs counted as the spaces they are drawn as), are refused as too
large to compare; a line longer than 5,000 characters is shown cut, with an
ellipsis (marked when the two sides differ only past the cut). A mark is placed by its column in
the fixed font: a line of wide characters (CJK, some emoji) has its marks a
little off. Nothing runs while the window is shut. A repository's own
programs never run: its fsmonitor, hooks and filters (clean, smudge,
process) are turned off for every git run, so a file inside a downloaded
repository is safe to compare against HEAD; a file whose filter changes it
on the way in is compared as it is on disk.

A file read against git is held first, too, if its repository names
programs of its own (the same test as the git console's, below), so that
nothing rests on one guard alone. The pane then says REPOSITORY HELD,
nothing of git's has run, and OPEN IN CONFIGURATION CONTROL takes you to
the placard there; once trusted, the comparison runs by itself. A new
revision, F5 or the window opened again asks again before git runs. Two files
compared with `--no-index` need no trust: git is run from `/` with whole
paths, so no repository's config or attributes are read (not even the
one the shell was started in).

From the command line:

```
crit-shell ipc call diff open <a> <b>          # b "" for a against HEAD
crit-shell ipc call diff revision <file> <rev>
crit-shell ipc call diff toggle|close
```

Checks: `check_diff.py`, and the window's lines in `check_windows.py`.

### Configuration control: the git console

CONFIGURATION CONTROL (GIT CONSOLE on the apparatus rack, `:git` in the launcher,
`crit-shell ipc call gitconsole toggle|open [path]|close`) is for everyday
git work in one repository, as a plant keeps every change to its design
under control.

- **The repository**: type a folder in it (`~/` is your home) and press
  Enter or OPEN, or pick one with the folder key
  ([file picker](#file-picker)); the console works at the repository's top. The last six
  opened are keys beside the field, and the window opens on the last one.
  `gitconsole open PATH` opens it straight on a folder.
- **CHANGES**: what is staged, changed and untracked, each file with its
  letter (M modified, A added, D deleted, R renamed, U a conflict, ? not
  tracked) and a STAGE or UNSTAGE key; STAGE ALL stages everything. Pick a
  file to see its diff. A changed file can have its changes thrown away
  with DISCARD CHANGES, held until its bar fills (the file goes back to
  what is staged, or committed); a file git does not track is never
  deleted from here. Write the message in the box under the list and press
  COMMIT or Ctrl+Enter to commit what is staged.
- **BRANCHES**: the local branches, the one you are on lit. Pick one to
  SWITCH to it (or double-click it), or hold DELETE BRANCH: git's own
  `branch -d`, which refuses a branch not merged, and never the one you are
  on. A name typed under NEW BRANCH and CREATE makes a branch where you are
  and switches to it.
- **HISTORY**: the last 300 commits, newest first. Pick one for its files
  and its diff.
- REFRESH (or F5) reads it all again. The header says the branch, its
  upstream with how far ahead and behind, and the counts. After an action
  it says what was done for a few seconds, or what git said went wrong
  until the next action or REFRESH.

It is safe by construction. Every git call is a list of arguments run
straight (no shell, nothing put together as a string), paths come after
`--`, and a branch name that could read as an option is refused. It knows
only status, diff, show, log, add, reset (of a path, to unstage), restore,
commit, switch and branch: nothing pushes, fetches, pulls, resets hard,
cleans or rebases. Diffs are read with no external diff program or text
conversion and with `core.fsmonitor` off, so a repository's own config
cannot make a read run a program, and git is kept out of submodules.

**A repository that runs programs of its own is held.** A folder that was
unpacked, copied or synced (not cloned) can carry a `.git/config` that
names a filter, an fsmonitor, a hooks folder and more, and git runs them
on a plain status, a diff, STAGE, DISCARD, COMMIT or SWITCH. Turning them
off is no answer: git-crypt and git-lfs are filters, and with them off
STAGE would put the plaintext of a secret into the index. So before any
of that the console reads, with commands that run nothing, what the
repository itself sets (its local and worktree config only: your own
global settings are never counted), the executable hooks in its hooks
folder, and its submodules (git would run each under its own config). A
setting is fine only if it is on a short list of keys that name no
program and do not move the work tree (`core.filemode`, `remote.*.url`,
`branch.*.merge`, `user.name` and the like, each by its own name: no
whole section is let through); anything else, every hook and every
submodule is listed. What is read is the repository git finds from the
top folder, the one every later command runs in, whichever folder you
gave. A repository with none opens at once. One
with any shows a placard, REPOSITORY HELD, with the list, and nothing more
runs until you hold TRUST (or BACK OUT). Trust is kept in `gittrust.json`
in the state folder, by the repository's folder and the exact list shown
(a hook by its contents, in the folder `core.hooksPath` names when it is
set, and so is a script in the repository that a listed setting names):
one more setting or hook, or a changed one,
holds it again, which is looked at on REFRESH and before every action.
The same holds on `gitconsole open PATH` and when the last repository is
taken up as the window opens. Git runs only while the window is open: when it
opens, after its own actions and on REFRESH, never on a timer. The list of
recent repositories is kept in `gitconsole.json` in the state folder.
Checks: `check_gitconsole.py` (on a throwaway repository under the rig's
own folder, with no global git config), and the window's lines in
`check_windows.py`.

### Effluent monitor

A network monitor, named for a plant's stack monitor. It reads every TCP
and UDP socket from the kernel's socket diagnostics (what `ss -tuanpi`
shows, read the same way, by the shell itself off its main thread) and
`/proc/net/dev`, without privileges, every `netmon.refresh` seconds while
its window is open and not at all once it is shut (unless `netmon.watch`
is on). Process names and PIDs show only for your own processes; other
users' and the kernel's sockets show as "not yours". A kernel that won't
give a table (built without `inet_diag` or `udp_diag`) leaves those
sockets out, and the line under the table says UNREAD and why.

- **CONNECTIONS**: each socket talking somewhere: the program, TCP or
  UDP, the remote host (by name where reverse DNS has one,
  `netmon.resolve`) and port, the state and the rate (TCP only, from the
  socket's byte counters). **PORTS**: each one listening, and on which
  address. **PROGRAMS**: both totalled by process (connections, distinct
  hosts, ports open, rate, marks); pick one to see its connections.
- SEARCH finds a program, address, host name, port or PID; MARKED keeps
  only what is marked; LOCAL shows loopback traffic, hidden otherwise.
  SORT by marks, rate or name. The order holds still while the pointer is
  on the table.
- **DETECTOR** and **REFUSED** (with `netmon.ids` and `netmon.firewall`
  on): the packet detector's alerts (time, severity, signature with how
  many times it fired, the far end) and the connections the firewall
  turned away (time, source, port, protocol, interface). Picking one
  shows both ends, the category and signature ID, or the burst its source
  is part of, with COPY and LOOKUP, and the open socket to that address
  if there is one. The PERIMETER lamps on the right say whether each feed
  is LIVE, OFFLINE (with why: no file, no leave to read it) or OFF.
- On the right: the busiest interface's traffic in and out as strip
  charts (pick another below them), then the picked socket: its program's
  file, both ends, every mark on it with its reason, and COPY, LOOKUP
  (opens `bgp.he.net` for the address, as a [web link](#web-links-and-the-link-window), only on a click),
  TRUST HOST, TRUST PROGRAM, SIGNALS (the processes window on it) and
  TERMINATE (SIGTERM, held). A picked socket that closes stays on show
  as it last was, marked CLOSED, so it can still be looked up, copied and
  trusted; it goes when you pick another.

The marks are rules of thumb, not detection. Each is amber (worth a look)
or red (looks like trouble), with its reason:

| Rule | Mark | When |
|---|---|---|
| `exe` | red | The program runs from `/tmp`, `/var/tmp`, `/dev/shm` or `~/.cache`, or its file was deleted after it started. Amber for a deleted file in `/nix/store`, which an upgrade and garbage collection leave behind. Amber too for an AppImage (`/tmp/.mount_*`), trusted by its program name since the mount changes each launch. |
| `blocklist` | red | The remote address, an internet one, is in the `netmon.blocklist` file. Private, link-local and loopback addresses are never checked against it, so lists that carry the bogon ranges (FireHOL level 1) don't mark the LAN. |
| `port` | red | The remote port is in `netmon.ports` (telnet, IRC, mining pools, backdoor ports). Amber on the LAN. |
| `ssh` | amber | Port 22, from a program that isn't an SSH client (ssh, scp, sftp, rsync, git, mosh, sshfs). |
| `listener` | amber | A port open on every interface that wasn't open before. |
| `talker` | amber | A program reaching the internet that never has before. |
| `fanout` | amber | A program reached more than `netmon.fanout` internet hosts in the last minute. |
| `scan` | red | A program is opening connections (SYN-SENT) to ten or more distinct host:ports at once, on two reads in a row. |
| `ids` | red | The packet detector (Suricata, `netmon.ids`) raised an alert on the remote address in the last `netmon.ids.hold` minutes. Red for severity 1, amber otherwise. TRUST THIS trusts the signature. |

Loopback traffic is never marked for where it goes, and the LAN only for
its port. Tor and VPNs aren't marked for being what they are. The first
ten minutes of reading ever are the baseline (LEARNING at the foot of the
window): the ports opened and the programs on the internet then count as
known, so `listener` and `talker` mark only what is new after it. TRUST THIS on a mark takes its own key as known (the
program and port, the port opened, the program); TRUST HOST silences every
mark on that address, TRUST PROGRAM every mark on that program. A trusted
mark stays listed, greyed, with UNTRUST. All of it is kept in
`$XDG_STATE_HOME/criticality/netmon.json`; delete the file to take a new
baseline.

With `netmon.watch` on, the same read runs every `netmon.interval`
seconds in the background, and a red mark that isn't trusted trips the
annunciator's EFFLUENT RADIATION HI window (`netmon`, in the AUXILIARY
column); a new one rings it again after ACK, and a line of its report
opens the monitor on that socket. `crit-shell ipc call netmon status`
prints the counts and every mark.

#### The perimeter: detector and firewall feeds

Two feeds the sockets can't show, each followed as it is written (one
`tail` or `journalctl -f` apiece, nothing polled), whether or not the
window is open:

- **Packet detector** (`netmon.ids`): Suricata's `eve.json`, its
  `event_type: "alert"` lines. Run Suricata yourself (on NixOS,
  `services.suricata` with the ET Open rules) and make the file readable
  to you. An alert at `netmon.ids.minSeverity` or worse trips the
  annunciator's PERIMETER INTRUSION window (`ids`): red when one is
  severity 1, amber otherwise. One signature from one address is one line
  however often it fires; ACK puts the lines to rest, and the same one
  rings again only after `netmon.ids.hold` minutes. Rules your own machine
  sets off in the ordinary run of things (its UPnP discovery reads as "SSDP
  Amplification Scan") go in `netmon.ids.quiet`: listed still, never rung.
- **Firewall log** (`netmon.firewall`): the kernel's `refused connection: `
  lines, which NixOS writes with
  `networking.firewall.logRefusedConnections` (TCP connection attempts the
  firewall turned away). Reading the kernel's journal takes the
  `systemd-journal` group (or `wheel`). Refused connections to
  `netmon.firewall.ignorePorts`, and to multicast and broadcast addresses,
  aren't listed. `netmon.firewall.burst` of them from one source inside
  `netmon.firewall.window` seconds trips CONTAINMENT PRESSURE HI
  (`firewall`, amber), called a port scan when they went to three ports
  or more.

A feed that can't be read only lights its lamp amber (OFFLINE) in the
monitor and never rings; it tries again a minute after its reader stops.
`crit-shell ipc call perimeter status` prints both feeds and what is
ringing.

### Shift log, file manager and the mimic panel

- **Shift log** (`crit-shell ipc call shiftlog toggle | open | close |
  today | day <YYYY-MM-DD> | notes | add <text> | wo <text> | orders |
  search <words> | clear <which> | done <which> <summary> | summary
  <which> <text> | spent <which> <time> | report <which> | attach <which>
  <file> | shots <which> | files <which> | archive | takeIn <file> | sync |
  synced`, `:log <text>` and `:wo <text>` in the
  launcher): a page of time-stamped notes for each day
  and work orders as tag-out cards, the most pressing first and the newest
  first among those of one priority. An order hung with `wo` is routine
  unless its first or last word says otherwise: `:wo --urgent replace the
  fan` (`--low`, `--routine`, `--priority`, `--urgent`; a leading `!` is
  priority too, `!!` urgent). From a terminal put the word last
  (`shiftlog wo "replace the fan --urgent"`): the command line takes a
  leading `--urgent` for an option of its own. What follows `--desc` (or
  `-d`) is the order's description, and the words before it its title:
  `:wo --urgent fan rattles -d only under load` (the priority may then be
  the title's last word, or the description's). `orders` lists the open
  ones with their ids, and `clear` clears the tag of the one you name, by
  its id, its title, or words that only one open title holds.

  A cleared order can carry a **summary** of what was done: `done
  <which> <summary>` clears it with one (how a Claude session that
  finished an order says what it fixed or built), and `summary <which>
  <text>` writes or changes it afterwards, on a cleared order too (`""`
  takes it off). `report <which>` prints its line, when it was hung and
  cleared, how long it hung for, its time to clear and the summary. What
  is left for you to try by hand goes onto the
  [checklist](#checklist) with `shiftlog toTry <which> <text>`: an item
  under the order's title as its heading, or one for each line of a text
  of several (a `-` or `*` at a line's start is left out). It prints the
  new items' ids, and names an order as `summary` does, so it works
  after `done` has cleared the tag (`shiftlog done 4f2a "the menu fixed"`,
  then `shiftlog toTry 4f2a "the menu opens under the bar"`). What you
  find wrong you write on the item there as a discrepancy. On a
  cleared card the
  **REPORT** key (a clipboard with a tick beside HANG TAG, lit cyan once
  a summary is written) opens a COMPLETION REPORT under its keys: how
  long the tag hung, from hung to cleared (HUNG FOR 3 D 4 H), worked out
  from the order's own times, and the summary. In a card too narrow for
  both the heading is REPORT, and the time is whole. Its pencil opens the
  summary to write: Ctrl+Enter or SAVE keeps it, Escape or CANCEL leaves
  it as it was. At the report's bottom right is the order's **TIME TO
  CLEAR**, how long the work itself took, which only you know: click it
  and write it (free text such as `40 min`). Enter keeps it, and so does
  leaving it (a click elsewhere in the window, another tab, the window
  shut); Escape leaves it as it was. From a terminal, `shiftlog spent
  <which> <time>` (`""` takes it off). It goes with the order through a
  sync.

  A hanging card has a **timer** key after SCRAP (a stopwatch; in a
  narrow card it is on a line of its own): a press starts timing the
  work on that order, and the key becomes the counter (`4:05`, amber). A
  press on it stops it, and its time goes onto the order's time to clear
  in whole minutes (half a minute and more counts as one; `40 min` and
  25 minutes more is `1 h 5 min`; after words that are no time, `half a
  day + 25 min`), which a hanging card then shows at its foot as SO FAR.
  One timer runs at a time: starting another card's stops the first, and
  clearing a tag (the key, `clear` or `done`) stops its own. Nothing
  counts in the background: the timer is the moment it was started,
  kept in the order (`timing` in `shiftlog.json`), so it runs on through
  a restart of the shell or of the machine, and the counter steps only
  while the window is up. It crosses to your other machines with the
  order: a timer started on one can be stopped on another (the clocks
  should agree). If two were started on two machines before they met,
  the one started later runs on and the other is stopped as of that
  moment. A machine still on a build from before timers shows none and
  leaves a running one alone, whatever it changes on the order. From a
  terminal: `shiftlog timer <which> start`, `shiftlog timer <which>
  stop` (`""` for `<which>` is the one running), and `shiftlog timer ""
  ""` says what is being timed; `report` has a running timer's count.

  The last key of a hanging card (two speech bubbles; not there with
  `assistant.enabled` off) **hands the order to the assistant**: the
  [assistant's window](#assistant) comes up on a new Claude Code tab
  named after the order (`WO` and the start of its title), with the
  order written out on its line (its ID, title, priority, time to
  complete, description, and the paths of its files) and its pictures
  attached to the message. Nothing is sent by the key: pick the tab's
  folder, model and mode if they should be other than usual, add what
  you want done, and press Enter. A press on the wrong card costs
  nothing: close the tab. With the five Claude Code tabs all open a
  toast says to close one first. Pictures that have not reached this
  machine yet are left out, and the message says how many are attached.
  From a terminal: `shiftlog hand <which>` (a cleared order too).

  Over the cards are two tabs, **TAGS** (the cards) and **OVERVIEW**: a
  broad view of every order as one line (its priority's colour, the
  title, its priority or CLEARED and, on a line with room for it, its
  ID), in groups by what the title is about, its start before the first
  colon (`panels: the clock drifts` goes under PANELS, shown as `the
  clock drifts`). With `shiftlog.groups` empty (Settings, Panels,
  Dashboard: Overview groups, under Shift log) every start the titles
  have is a group, A to Z; name groups there and only those are kept, in
  your order (`panels`, or `panels:` as the titles have it; capitals do
  not matter). Titles no group takes go under OTHER.
  A click on a group's heading folds it shut or opens it (kept while
  the shell runs); its heading counts the open orders and all of them.
  A click on a line shows its card on TAGS, lit. A search narrows the
  overview too.

  The first time in a login session the window floats (it opens
  floating), it is a clipboard's shape: standing up, 9 by 12.5, most of
  the height the bar and the frame leave (88 percent of it: 703 x 976
  on a screen of 2880 x 1800 at a scale of 1.6), the width following.
  On a short screen with large text (768 high, text scale 1.2) a
  clipboard that high is narrower than the window's least width, so
  it is that width and the clipboard's height. On a screen too narrow for it (one stood on end) it is
  held to the width they leave, in the same shape. From then on it
  opens at the size you last gave it, through restarts of the shell, as
  the [assistant's](#in-a-window-of-its-own) does: logging out starts a
  new session, and a clipboard again. (The first restart onto a build
  with this is no new session: a size you gave it before holds until
  you next log in.)

  Under the header are three tabs, **WORK ORDERS**, **LOG** and
  **NOTES**, and one shows at a time across the window: WORK ORDERS
  holds the boxes a new order is written in (its tab puts the cursor
  in the title) and, under them, the cards, on this tab alone; LOG the
  day's page, NOTES the free-form page. The window opens on WORK
  ORDERS, whatever tab it was left on, unless it is opened for a day:
  `shiftlog today`, `shiftlog day <day>`, a day of the calendar and
  `:log` open it on the LOG, `shiftlog notes` on NOTES. Opened again
  while it is up, it stays on its tab.

  LOG and NOTES fill the window from the tabs to its foot, with a scroll
  of their own for a long day or page (in a window too low for the log's
  parts, the window scrolls). WORK ORDERS is one page that scrolls: the
  header, the tabs, the new order's boxes and every card, so nothing is
  cut off in a small window. The cards are a list, made only as they come
  near the view, so a window with hundreds of orders opens and searches
  as fast as one with a few. The new order's boxes keep one height
  whatever the window's (a long description makes them higher). Standing
  up, the cards are one to a row, each the window's whole width. Give the
  window more width than height and the cards hang in **groups by
  urgency**, one group under another: URGENT, PRIORITY, ROUTINE and
  LOW, each a heading across the page in its colour with how many hang
  there (how many were found, while you search), and under it its cards
  in rows, left to right, the newest first and its cleared cards last.
  As many cards go to a row as the window has room for (each wide
  enough for its row of keys), and the cards of a row are one height.

  A note is written on the line at the top of the log; one that starts
  with a time (`06:40 pump started`) is stamped with it, and the time
  shows in cyan as you type while it is one the note will take. Click a
  note, or the pencil that shows when the pointer is on it, to change its
  words or its time (Enter keeps it, Escape leaves it; emptied, it goes);
  the cross takes it out.

  <a id="the-day-at-a-glance"></a>Under the notes is **THE DAY AT A
  GLANCE**: the 24 hours of the day on show as an event recorder's strip,
  with a lane each for the notes (amber), the orders hung (teal), the
  orders cleared (green) and the annunciator's trips (red, a warning's
  orange), a mark at the time of each, and a line of counts under it. The
  hours gone by are tinted as far as a hairline at the present time. The
  heading says what the mark under the pointer is, and how many more lie
  as close. A press on a note's mark brings the note into view and lights
  it for a moment, on an order's opens its card on WORK ORDERS, on a
  trip's opens the alarm history. PREV, NEXT and the calendar turn the
  strip with the page. (The trips are the ones the
  alarm history still has: `alarms.history`.)

  Under that, today, is **THE SYSTEM JOURNAL**, live: a line an entry, its
  time, its unit and its message, plain text in the colour of its
  priority from warning up. It keeps at the newest line unless you scroll
  up; NEWEST goes back down. **OPEN** brings up the whole journal with its
  filters ([Sequence of events](#sequence-of-events-the-journal)). On
  another day the box has that day's orders and trips as lines instead,
  and a click on one opens it as its mark does.

  In a window lying down with room for two cards side by side, the strip
  and the journal are beside the notes, not under them.

  **NOTES** is one page of free-form text that belongs to no day. It shows rendered as
  Markdown (headings, lists, bold, links, and fenced code on glass with
  a key to copy it, laid out and coloured as the assistant lays out
  Claude's replies, `assistant.markdown`). The **EDIT** key in its title bar makes it the text to type
  in, written as you go, until you press it again (DONE) or Escape. Tab
  there puts in spaces to the next stop of the editor's indent
  (`editor.tabWidth`, 4), never a tab character, and Shift+Tab takes an
  indent off the line; with several lines picked both do every one of
  them. A tab that is pasted in or already in the file is kept. A box
  of a task list (`- [ ]`) is ticked by a press on it, and written too. It
  is plain text in
  `$XDG_STATE_HOME/criticality/shiftlog-notes.txt`, and a change made to
  that file elsewhere shows on the page. `shiftlog notes` opens the
  window on it.

  A work order has a title and, if it needs one, a **description** under
  it. On the WORK ORDERS tab, the title box hangs a new one (Enter) and the box
  under it is its description, given as it is hung: Tab goes between
  them, Enter there starts a new line and Ctrl+Enter hangs the order.
  With no title nothing is hung, and what was written waits. The
  **HANG** key at the end of the title box does what Enter does: it is
  dim until there is a title, then lit in the colour of the priority
  picked. The four
  priority keys under them, **LOW**, **ROUTINE**, **PRIORITY** and
  **URGENT** on one line, each in its colour, pick the new order's
  priority (the picked one is lit). A click on one leaves the cursor
  where it was, so you can pick a priority in the middle of writing and
  go on typing; the same goes for the four on a card opened to change.

  A hanging card is headed by its tag's words and its priority: **DANGER ·
  DO NOT OPERATE** on an urgent one, **CAUTION · DO NOT OPERATE** on a
  priority one, and **REPAIR** on a routine or a low one. A cleared card
  says CLEARED.

  A card's title and description run across the whole tag, right of the
  band it hangs from. The description is shown rendered as Markdown, as
  the NOTES page is (a line break you typed is kept, and a heading is no
  larger than the card's title). A long one shows its first ten lines or
  so: **SHOW ALL** under it opens it to its end, **SHOW LESS** shuts it.
  The pencil opens it as the plain text it is, and a box of a task list in
  it (`- [ ]`) is ticked by a press on it. Under them its keys are in one row: **CLEAR TAG**
  (**HANG TAG** on a cleared card), the picture key, the paper clip, the
  pencil and a small **SCRAP**; a cleared card has HANG TAG and its held SCRAP. Under
  the row is the card's foot: when it was hung (and cleared), its time to
  complete and its ID.

  The pencil key on a hanging card (or a click on its title or its time to complete) opens the
  card: change the title, write the description (several lines if you
  like), say how long it should take in the **time to complete** line
  (free text such as `2 h`, `30 min` or `half a day`; empty for none),
  pick another priority, then **SAVE** (Enter in the title or the time,
  Ctrl+Enter in the description); **CANCEL** or Escape leaves the card as
  it was. Opened, the fields run across the tag too, the priorities on
  one line under them, and SAVE and CANCEL take the row of keys, over
  the ID. Tab goes round the three fields. A card with a time shows it
  beside when it was hung (TO COMPLETE 2 H), in its priority's colour. A hanging card also has a small
  **SCRAP** key, held like the one on a cleared card, for an order hung
  by mistake: it is out of the log, its files gone and its words and
  pictures in the [archive](#shift-log-archive), unless you
  [take it back](#shift-log-undo) with Ctrl+Z. From a terminal:
  `shiftlog retitle <which> <title>`, `shiftlog describe <which> <text>`
  (`""` takes the description off), `shiftlog estimate <which> <time>`
  (`""` takes the time off), `shiftlog priority <which> low |
  routine | priority | urgent` and `shiftlog scrap <which>`, the order
  named as for `clear`.

  Each card shows its **ID** after when it was hung: a click copies it,
  to paste wherever the order is to be named (`shiftlog clear <id>` and
  the commands above, or a message to Claude).

  <a id="shift-log-archive"></a>**The archive:** scrapping a tag, cleared
  or hanging, takes it off the log, which then has less to carry, and its
  words go to the archive. The **ARCHIVE** key in the window's header (`shiftlog
  archive` from a terminal) brings them up over the log as a page to
  read, not as tags: newest first, under a heading for the day each was
  cleared (or scrapped, for one that was still hanging), with its title,
  its times and ID in one line, its description, and what was done beside
  a teal rule, both laid out as Markdown. The line at the top searches:
  the orders stay that have every word typed in the title, the
  description, the summary or the ID. Up, Down, Page Up and Page Down
  scroll while you type there; Escape empties it, and Escape again (or
  **BACK**, or a click beside the page) puts the page away. An order's
  copy key takes it as Markdown.
  Its pictures are kept, and shown under its description (a click opens
  one); the page says how many are not here: from before they were kept, or
  put on at another machine and not carried over. Its files are not kept,
  and it says how many there were (they are in the desktop's trash).
  The archive is a file of its own,
  `$XDG_STATE_HOME/criticality/shiftlog-archive.json`, read only while
  the page is up and for the moment an order goes in. While it can't be
  read, scrapping is refused, since the words would be lost. Each machine
  has its own: SYNC does not carry it, but an order it takes away here
  because it was scrapped elsewhere goes into this one too, so all that
  is missing is what was hung and scrapped elsewhere between two syncs.
  `shiftlog takeIn <file>` reads those in from the other machine's
  archive file, or the orders of an older copy of `shiftlog.json`: the
  ones still in the log are left out, none is put in twice (the newer
  version stays), and the file is only read.

  **Searching the orders:** `:wo --search fan door` (or `:wo -s …`) in the
  launcher lists the open orders whose title or description holds every
  word typed, the most pressing first; `:wo --search` alone lists them
  all. Enter on one brings the log up with that card in view and lit for
  a few seconds (a search on the log that hid it is put away). Nothing is
  ever hung from a search, whatever Enter is pressed on. `shiftlog search
  <words>` prints the same list with ids.
  On the log itself, the magnifying glass on the WORK ORDERS tab, at
  the right end of the tabs' row over the HANG key, opens a search line
  that slides out to the left of it: the rack then holds only the cards, hanging or
  cleared, that have every word typed, and the row says how many it
  found. The key again, Escape in the line, or another tab puts the
  search away.

  A word can also be an order's **ID**, whole or its first four
  characters or more (`my0h9b`), in all three searches: it holds for the
  order whose ID starts with it, and a shorter word (`fan`) is only ever
  looked for in the text. Words and an ID's start go together, each
  holding: `my0h door` finds the orders whose ID starts `my0h` and that
  have "door". Plain words find open orders only in the launcher and
  `shiftlog search`, but an ID is precise, so a cleared order named by its
  ID is found there too, marked CLEARED (and Enter shows its grey card
  among the cleared ones). `shiftlog clear` and the other commands that
  name an open order take an ID's start the same way, when only one open
  order's ID starts with it (an open order's whole title, if it is the
  same as what you typed, is taken first).

  A work order carries pictures. A card's picture key (the clipboard in
  its row of keys; its tip says PASTE SHOT) puts the clipboard's picture
  on it (a screenshot just copied, or a picture file copied in a file
  manager). The screenshot preview's **WORK ORDER** key (Shift+W) brings
  the shot to the log in hand: it shows over the cards (its banner says
  how) until a card's picture key, amber while a shot is in hand (its
  tip says ATTACH SHOT), takes it, or you type a title and hang a new
  order with it (DISCARD drops it). The log comes up in front of the
  preview with the keyboard, wherever it was: shut, open on this
  workspace, on another workspace or screen, or in a scratchpad. A
  tiled log, and one that opens as a tile (`windows.tile`), is floated
  for this (Hyprland draws every tile under every floating window, and
  the preview is one), at the size it last floated at or the one it
  asks for, around where its tile was (centred if it came from another
  screen); toggling it floating again puts it back among the tiles. The preview stays open behind the
  log, so a marked-up shot can still be saved or copied. `shiftlog attach <which> <file>`
  attaches a file from a terminal and `shiftlog shots <which>`
  lists an order's pictures. On a card a click opens a picture; the mark
  in its corner, held, takes it off.

  <a id="shift-log-pictures"></a>The pictures are copies, named in the
  order's `shots` and kept as WebP in
  `$XDG_STATE_HOME/criticality/shiftlog-shots`, or in the
  [shared folder](#shift-log-sync-folder) if there is one. A picture goes
  on as it is and is made a WebP a moment later, so its file ends in
  `.webp` whatever the order calls it; `shiftlog shots` prints the file
  there is now. Nothing is lost of a screenshot: it comes to about 40 % of
  the PNG, and smaller than with loss, which also smears small coloured
  text. Only where quality 80 comes to less than half of that (a
  photograph, a wallpaper) is it used. The PNG goes once the WebP has been
  read back and is the same picture. A GIF stays one, and so does a JPEG
  that WebP would not bring to half its size, and a PNG that a WebP can't
  hold whole (16 bits a colour, or animated). The pictures of orders from
  before this are made over the first time the shell starts with it, in the
  background, those of cleared and archived orders too. (On Arch this needs
  `qt6-imageformats`; without it they stay PNGs.)

  A picture taken off an order is kept for another 30 days after
  [Ctrl+Z](#shift-log-undo) can't bring it back, then goes to the desktop's
  trash, if no order and nothing in the archive names it. Those of a
  scrapped order stay, with its words in the archive.

  Any other **file** goes on an order too, up to 100 MB: the **paper
  clip** in a hanging card's row of keys opens the
  [file picker](#file-picker), for one or several (a picture goes among
  the pictures), and `shiftlog attach <which> <file>` does it from a
  terminal. Each has a row under the pictures with its name and its size:
  a click opens it in the program for its kind, and the cross at its end,
  held, takes it off. They are copies, kept in
  `$XDG_STATE_HOME/criticality/shiftlog-files` (`shiftlog files <which>`
  lists them) and named in the order's `files`, so an order keeps its
  file when the one you picked goes, and the one you picked is never
  touched. A copy taken off, or whose order is scrapped, goes to the
  desktop's trash (once [Ctrl+Z](#shift-log-undo) can't bring it back).
  They stay on the machine they were put on: after a sync another one
  shows the name with MISSING.

  <a id="shift-log-undo"></a>**Taking a change back:** **Ctrl+Z** in the
  window takes back the last thing you did in the log, on whichever tab,
  and **Ctrl+Shift+Z** does it again: a tag cleared or hung again, an
  order hung, changed or scrapped, its summary and time to clear, a
  picture or file put on or taken off, an entry of the log written,
  changed or struck out, a box ticked, and the notes page's typing (from
  EDIT to DONE is one step; while you type there, the page takes it back
  bit by bit itself). A toast says what it was, and what it changed comes
  into view, lit for a moment. In a box you type in, what you typed last
  goes first; once that is gone, or if you did something else after it,
  the log's own changes are next. What is open to be changed (a card, a
  report, an entry) keeps Ctrl+Z to itself until you save or leave it.
  The last 50 changes are kept, while the shell runs: a restart forgets
  them. Only what you did by hand is among them (`:wo` and `:log` too),
  never what a script or a Claude session did over IPC, or what a sync
  brought. If one of those has changed the same thing since, it stays as
  it is and the toast says so. An order hung and taken back goes the way
  of a scrapped one: its words are in the [archive](#shift-log-archive).
  A picture or a file taken off, or a file scrapped with its order, stays
  on the disk for as long as Ctrl+Z could bring it back (their names are in
  `$XDG_STATE_HOME/criticality/shiftlog-loose.json`): until 50 changes
  later, or the shell's next start. Then the file goes to the trash, and
  the picture [30 days after](#shift-log-pictures).

  A dot on the clock panel's month
  marks a day with notes; a right click there opens its page. In the
  shift calendar the picked day's notes are listed under its entries
  (SHIFT LOG), and a click on one opens the log on that day. Kept in
  `$XDG_STATE_HOME/criticality/shiftlog.json`, which the log follows: change
  the file (an editor, a script) and the window shows it within a moment.

  <a id="shift-log-sync"></a>**Carrying the work orders between machines
  (SYNC):** there are two ways, both under Settings, Panels, Dashboard,
  Shift log. With either set, a **SYNC** key shows at the end of the
  window's header (`shiftlog sync` from a terminal, `shiftlog synced`
  for how the last one went). The merge is the same in both, by order
  and by ID, described under the second.

  <a id="shift-log-sync-folder"></a>*Through a shared folder
  (`shiftlog.syncFolder`, Sync folder)*, one that Syncthing or the like
  keeps the same on each machine, `~/Sync/shiftlog` say. Nothing needs
  pressing: a second or so after an order changes here it is in the
  folder, and what another machine changed is in the log here as soon as
  the folder has it, as long as the shell runs. The key does the same at
  once.
  - Each machine writes only its own file there, `shiftlog-<hostname>.json`
    (so give each machine a name of its own), and reads the others'. No
    file is written by two machines, so changing the log on both while
    they are apart leaves no conflict copies: both sets are merged when
    they meet.
  - The folder is not made for you: until it is there the key says **NOT
    SYNCED: no such folder**. It is looked for again every five minutes,
    or at once when you press SYNC.
  - The key can say what is in the folder, not whether Syncthing is
    connected. Its tip, and `shiftlog synced`, name each other machine
    with the time of its last change to reach this one (`SYNCED: laptop
    as of 29 Dec 02:14`).
  - A file there that is not a shift log is left out and named under the
    title; the rest is merged all the same.
  - A card you have open to be changed stays as you have it; saving it
    writes only what you changed, over what came in meanwhile.
  - <a id="shift-log-sync-pictures"></a>The orders' **pictures** go along,
    as WebP files in `shots/` there (made for you), which is then where
    they are kept: one goes in a moment after it is put on an order. Orders
    travel faster than pictures, so a card may say **NOT HERE YET** in a
    picture's place; it is drawn as soon as it comes. An older version of
    the shell on another machine shows MISSING, and leaves the picture as
    it is. While the folder is not there a new picture waits in
    `shiftlog-shots`; with the setting emptied, or another folder in it,
    the pictures are copied there, and the old folder's stay.
  - A picture is only ever thrown away by the machine that put it in the
    folder, since that takes it from every machine: when you took it off
    its order there, 30 days after it was last named, and only when every
    machine's file in the folder can be read, has been written since, and
    names it in no order and not in its archive. With any doubt (a file that
    can't be read or has gone, a machine not heard from in that time or on
    an older version, an archive that is lost) it stays. A picture you take
    off on another machine than the one it came from is therefore never
    deleted: remove it from `shots/` by hand if it must go.
  - Syncthing should be told to leave the shell's half-written files
    alone: `(?d)/.shiftlog-sync.*` in its ignore patterns.
  - The files of an order scrapped on another machine stay here until the
    shell next starts, so Ctrl+Z over there brings them back too.
  - An order changed in `shiftlog.json` itself, by an editor or a script,
    is carried as a change made then. One deleted from that file comes
    back from the other machines: scrap it instead (`shiftlog scrap`).
  - The files are plain text and pictures: anyone who can read the folder
    can read the orders. The dated log, the notes page, the archive's words
    (each machine has its own) and the orders' files are not carried.
  - With both settings filled in, the folder is used and the git checkout
    is left alone.

  *Through a file in a git checkout (`shiftlog.sync`, Sync file)* you keep
  on each machine, `~/notes/shiftlog.json` say. This one goes only when
  the key is pressed. It:
  - refuses when the setting is empty, the file's directory is not in a
    git checkout, the file is locked by git-crypt (it starts with
    `\0GITCRYPT`: run `git-crypt unlock` there first), or the checkout is
    in the middle of a rebase or a merge or has git busy in it
    (`.git/index.lock`): finish or abort that there first;
  - pulls the checkout, fetch and fast-forward only, and only when
    nothing in it but that file has changed (files git does not track
    do not count). With other changes there it is not pulled, and the
    file is read as it is: nothing of yours is touched, stashed or
    rebased;
  - merges the orders by ID: each order keeps when it was last changed
    (every edit, clearing or hanging again sets it; an older log's
    orders are given their latest time), and the newer version wins.
    A scrapped order leaves its ID and when in the file's `scrapped`,
    so a scrap made on one machine takes the order away on the others
    instead of the order coming back from them (an edit made after the
    scrap wins over it). The newer version replaces the older whole, its
    pictures too: a picture attached to an order on one machine is lost
    from it when the order is then changed on another machine that had
    not synced the picture yet (the picture's file stays where it is,
    in `shiftlog-shots` or the shared folder's `shots/`: attach it again),
    and the same goes for its files. Its time
    to clear and its files are kept from the
    older version where the newer one was written by a version of the
    shell that knows none. Sync before working on the same order
    elsewhere. An order written into the file by hand without an ID is
    given one made of its title and when it was hung, the same on every
    machine, so it is not hung twice;
  - writes the merged set into the log here, and into the file there,
    in the log's own format with its keys in a fixed order, so a diff
    shows only what changed (whatever else that file holds, a dated log
    copied in by hand, is kept as it was; the dated log and the notes
    page are not synced, nor is the [archive](#shift-log-archive));
  - commits that file alone, `shift log: sync from <hostname>` (what
    else was staged stays staged), and pushes it. It pushes only its own
    commits: with a commit of yours not pushed yet on that branch it
    commits the file there and pushes nothing (**NOT SYNCED: local
    commits not pushed**): push them yourself, or sync again once they
    are pushed. A push refused
    because the remote moved on is fetched and rebased once (only when
    the commits not pushed are the sync's own and nothing else has
    changed) and pushed again; when the other machine had changed the
    file meanwhile, the shell's merge is kept over git's and theirs is
    merged in and pushed too.

  The key then says how it went: **SYNCED**, **UP TO DATE** (nothing to
  carry either way) or **NOT SYNCED**, with why under the title (its tip
  says when). git runs off the window's thread with no prompt for a
  password or passphrase (`GIT_TERMINAL_PROMPT=0`, ssh in batch mode),
  so the remote must be reachable by a key or a credential helper; after
  two minutes it is given up, and the git it started is stopped with
  it. This way pictures stay on the machine they were
  taken on: their names travel, and a card elsewhere shows **MISSING**
  in their place. A git-crypt checkout works as any other once
  unlocked: git encrypts the file as it is committed.
- **Fuel handling** (`crit-shell ipc call files toggle | open [dir] |
  close`): the shell's own file manager, two panes side by side with a
  right-click menu, the trash, and copies that ask before they replace
  anything. All of it is in [Fuel handling](#fuel-handling) below.
  `files.folders` says where a folder opens wherever the shell opens one.
- **Mimic panel** (`criticality:mimic`, Super+Tab; `crit-shell ipc call
  mimic toggle | open | close`): every workspace at once as a board of live
  window pictures. Click a board to go to it, a window to focus it; drag a
  window onto another board to move it there.
- **Clock panel**: world clocks (`clock.zones`) and wake alarms under the
  month (`crit-shell ipc call alarm add 07:30 mon-fri Wake`, or `list`,
  `remove <id|time>`, `enable`, `disable`, `stop`, `snooze`; kept in
  `$XDG_STATE_HOME/criticality/wake-alarms.json`).
- **Simulator**: the dashboard's sixth page, a training reactor to hold at
  power through pump trips, stuck rods, feedwater loss and sensor drift.
  The best time held in band is kept in
  `$XDG_STATE_HOME/criticality/simulator.json`.
- **SCRAM dry run**: `crit-shell ipc call session scramTest` plays the trip
  alarm and shuts the doors, then opens them again without powering off.

### Fuel handling

The shell's file manager (`crit-shell ipc call files toggle | open [dir] |
close`, or wherever the shell opens a folder: see [where folders
open](#where-folders-open)). Down
the left are the places: the **Station** (home, root, **Spent fuel**, which
is the trash with a count, and your home folders, Desktop, Documents,
Downloads and the rest, those that are there and by the names
`~/.config/user-dirs.dirs` gives them; or [your own
choice](#the-station)), the drives (**Casks**: every USB volume; a click on an unmounted
one mounts it and goes there, the eject key at the right of a mounted one
unmounts it), GTK bookmarks (**Marked**, less those in the station) and the
last folders visited (**Recent**). Then two panes, each a folder as a list or a grid (Ctrl+G).
Drag the edge between the places and the panes to make them wider or narrower
(a double click there puts them back); the width is kept.
Under about 1000 (text-sized) pixels the places shrink to icons (rest the
pointer on one for its name, and where it is: `Documents (~/Documents)`), and under
about 640 only the pane the keys are in shows (Tab swaps). The window
remembers each pane's folder, list or grid, the sort, hidden files and that width
(`$XDG_STATE_HOME/criticality/files.json`).

A pane reads its folder off the shell's main thread, so a folder of tens of
thousands of files opens without the shell stopping, and a mount that has
stopped answering holds up nothing but itself. Names sort in natural order
(`file2` before `file10`), folders first. Every entry is listed: dot files
with Ctrl+H, a link with an arrow to what it points at, a broken link in
red, names that are not UTF-8 with a mark where the bad bytes are. A name too
long for its row or cell is cut short (in the middle in the list, at the
end of its second line in the grid); rest the pointer on it and a tip
shows it whole (with a link's target), and goes as the pointer leaves, a
button is pressed or the list scrolls. A name shown whole has none. The pane
follows the disk: a file put in or taken out elsewhere comes and goes
without the list jumping, and the cursor stays on its file. A folder that
cannot be read says so in the middle of the pane; one that goes away under
the pane (deleted, a drive pulled) leaves it for the nearest folder above,
with a toast. The foot counts what is there and what is picked (with the
size of the picked files) and the room left on the volume.

The path along the top is crumbs: a click goes to that folder (the cursor
lands on the one you came from), a click on the bare part or Ctrl+L types a
path (`~` works, Tab completes folders, one after another); one that is not
there stays in the field, marked. Before the crumbs are two keys, back and
forward; right-click or hold one for the whole way there. (The crumbs go up a
folder, and so do Backspace and Alt+Up.)

**The menu.** A right click (a long press with a finger; the Menu key or
Shift+F10 from the keys, `m` with vim keys) opens a menu of what can be done
there, each row with its key:

- on a file: Open, Open with…, Open in the editor, Compare with git HEAD (in
  the [channel check](#channel-check-the-diff-window)), Open VTY here (the
  docked terminal, up in the folder shown; one with a program running in it
  is left alone), Terminal here (a terminal window there), Cut, Copy, Paste
  (into the folder shown; grey when there is nothing to paste), Copy path,
  Copy or Move to the other pane, Rename, Compress…, Extract here and to the
  other pane (an archive, when `bsdtar` or `tar`/`unzip`/`7z` and
  `zip`/`zstd` are on the PATH), Move to trash, Delete permanently,
  Properties;
- on a folder: the same (less Compare), with Open in the other pane, Paste
  into, Open VTY here and Terminal here (in that folder), Bookmark this
  folder and Add to the station;
- on several picked: what applies to all, with the count ("Move 5 to
  trash"), and with exactly two picked, Compare the two;
- on the folder's empty space or the margins round its entries: Open VTY
  here, Terminal here, Paste (grey when there is nothing to paste), Copy
  path, New (file, folder), Undo,
  Select all, Invert the selection, Search subfolders, Sort by (name, size,
  changed, type, reversed, folders first), View (grid, hidden files), Read
  again, Bookmark, Add to the station, Properties;
- in the trash: Restore, Delete permanently, Empty the trash;
- on a place: Open, Open in the other pane, Open VTY here, Terminal here,
  Copy path and Properties, and what fits its kind: Rename its label and
  Remove from the station on one of the station's, Empty the trash on Spent
  fuel (grey when nothing is in it), Mount, Unmount and Eject the drive on a
  volume, Remove the bookmark on a bookmark, Forget this folder on a recent
  one, and Add to the station on all but the station's own.

A right click on a row that is not picked picks it alone; one inside what
is picked keeps it all. A right button held down opens it as well, and a
right click elsewhere while it is open moves it there. From the keys it is
for what the keys act on: what is picked, wherever the cursor is, or the
row under the cursor. The menu keeps inside the window, goes on Escape, a
click elsewhere or a row taken, and takes the keys: Up/Down or `j`/`k`,
Right/`l` into a submenu and Left/`h` out, Home/End or `g`/`G`, Enter, and a
letter goes to the next row starting with it (and takes it when it is the
only one). Opened under a finger, the finger's lifting takes no row.

**The header** is the editor's own, part for part, one slim row: the menu
key at the left, which slides a menu bar out beside it (and back in at a second
press): **File**, **Edit**, **View**, **Go** and **Help**, every action of
the window in a fixed place, each row with its key. A row acts on what is
picked in the pane the keys are in, or on its folder (View and Go always
on the folder); one that does nothing there is grey rather than gone, so a
menu keeps its shape. Taking a row puts the bar away and gives the keys
back to the pane; Escape takes an open menu down. The name stands small
beside the key and gives way to the bar. At the right is the job line
(what is running and how far, what is on the clipboard, or how the last
job went) beside a lamp, amber while a job runs; a job that went well is
said dimly, without the lamp, and with nothing to say the right end is
empty. Left of the line, keys for the job come and go: **CANCEL** while one runs, **UNDO** after one,
**JOBS** once there have been any.

**Settings** (Settings… in the Edit menu, or Ctrl+comma) lays the file
manager's own settings over the panes: every `files.` key, with the settings
window's controls, set at once and kept in `shell.json`. Ctrl+Z takes a change
back, a right click on a row resets it, and Escape or DONE gives the panes
back. Beside the older ones (vim keys, the preview, folders opened here,
other applications' dialogs) they are the folder it opens in, how many recent
folders are listed, folders first, compact or roomy rows, and whole dates.
The settings window has the same ones, under Panels, Drives and network.

**Keys.** F1 (`?` with vim keys) lists them all, for the mode you are in.

- Moving: arrows, Home/End, PgUp/PgDn, Enter opens, Backspace or Alt+Up up
  a folder, Alt+Left/Right back and forward, Tab the other pane, Ctrl+L the
  path, Alt+PgDn/PgUp the pages of a PDF's preview.
- Picking: a click picks a row, Ctrl+click adds one, Shift+click or
  Shift+arrows take exactly the rows from where it started, a box drawn from
  the margins what it touches; Space picks the
  row under the cursor, Ctrl+A all, Ctrl+I the others. With nothing picked,
  a key acts on the row under the cursor.
- Files: Ctrl+C/X/V (Ctrl+Shift+C copies the path as text), F5/F6 copy or
  move to the other pane, F2 renames in place (the name without its ending
  is picked, `.tar.gz` kept whole), Ctrl+N a new file, Ctrl+Shift+N a new
  folder; the field says as you type why a name will not do (taken, empty,
  a `/`, over 255 bytes) and Enter waits until it will. Delete moves
  to the trash; Shift+Delete deletes for good, after asking (below); Ctrl+Z
  undo, Shift+Enter open with, Alt+Enter
  properties, Ctrl+E the editor, Ctrl+Shift+T a terminal window there,
  Ctrl+T (or F4, Ctrl+`) the docked terminal, Ctrl+D bookmark the folder
  (with vim keys Ctrl+D is half a page down; the menu still bookmarks),
  Ctrl+Shift+A compress, Ctrl+Shift+X extract an archive here.
- The view: Ctrl+1 to Ctrl+4 sort by name, size, time changed or type,
  Ctrl+0 reverses the order, Ctrl+G grid or list, Ctrl+H dot files, Ctrl+R
  reads the folder again, Ctrl+comma the settings.
- Search: typing leaves only the names that match on show (Ctrl+F, or `/`
  with vim keys, or a click on the search field, in either pane), at each
  key, with the cursor on a match; Escape brings
  the rest back. Ctrl+Shift+F searches the
  folders under this one by name, whatever the case, as a list of what was
  found with the folder each is in; Enter on one goes to it. Escape stops.
- Search inside files: Ctrl+Alt+F (or Search inside files in the Go menu
  and the folder's right-click menu) turns the pane's search field to the text of the files
  here and in every folder under, searched by ripgrep (so what a
  `.gitignore` leaves out, and hidden files, are left out). The lines
  found are listed over the pane under the file each is in, with their
  number and the match lit; a click on a line, or Down into the list and
  Enter, opens the file in the editor at that line (with the editor off,
  in the desktop's program). A search stops at 500 lines (the strip over
  them says `500+`), the one running is stopped as you type on, and none
  runs while the pane or the window is away. Escape ends it and gives the
  folder back.
- Escape backs out one thing at a time (a menu, a prompt, the search, a
  range, what is picked) and never closes the window: Ctrl+W or Ctrl+Q
  does (`q` with vim keys).
- With `files.vimKeys`: `j k` down and up, `h` up a folder and `l` in (or
  open), `gg G`, Ctrl+D/Ctrl+U half a page, `/` to search (it jumps, it does
  not narrow) and `n N` through the matches, `yy` copy, `dd` cut, `p` paste,
  `yp` the path, `v` a range (moving extends it, Escape ends it), `V` all,
  `r` rename, `a` new file, `A` new folder, `D` trash, `u` undo (restore in
  the trash), `.` hidden files, `o` open with, `i` properties, `e` editor,
  `t` terminal, `H L` back and forward, `g/` search the tree, `q` close.
  The foot shows a chord half typed (`d…`). The plain keys above still work.

**With the pointer and a finger.** The keys go with the pointer: the pane it
comes into has them, and its edge glows cyan, and so with the docked terminal.
They stay where they are while a name, a path or a search is half typed, a
menu, a sheet or a question is up, or a button is held; Tab still moves them
on. The column of places has them too while the pointer is in it, and its
edge glows the same: Up and Down (`k` and `j` with the Vim keys) walk the
places, Home and End go to the first and the last, Enter or Space opens the
one they are on as a click does, and Right or Escape gives the keys back
without opening any. The
preview and the deck under the places take no keys: the pointer on them
leaves the keys where they were. A pane only crossed gives them back, so from the right
pane, over the left one, to a place opens it in the right one: the pane that
was lit before the places is the one a place opens in, and it has the keys
again once the place is open. The preview and the deck go by the pane you last used or
stayed in for most of a second; the docked terminal follows only one you use
(a press, a key, a place opened). A press anywhere in a pane
(its path bar, a column's head, the foot, the bare part) gives it the keys too,
whatever else it does. A double click opens, as the second press goes down; a middle click on a
folder opens a terminal there. Drag what is picked, or the row pressed, onto
a folder in either pane to move it into that folder (Ctrl as you let go
copies it); the folder lights as it is come over, and the list scrolls while
the drag is held at its top or bottom edge. A folder does not light for
itself, for one inside it, or for what it has already. The folders of the
path along the top of a pane take a drag the same way: let go on one of them
(on the `~` for home, say, from anywhere below it) and what is carried is
moved into that folder, or copied with Ctrl; the folder of the path lights as
a row does, and the one that holds it already does not. Dragged onto the bare
part of the other pane, or onto a place, it is copied there (Shift as you let
go moves it; onto Spent fuel trashes it). Ctrl+Z takes a move back, and a name
that is taken is asked about (see Jobs and Undo below).

The entries have a margin round them that is the folder's own: at both sides,
between the grid's cells and under the last row, in a list longer than the
pane too. Drag from there to draw a box, which picks every entry it touches
(with Ctrl or Shift held, as well as what was picked), and held at the top or
bottom edge scrolls the list; a click there clears what is picked, and a right
click opens the folder's menu (Paste, New, and the rest). A pull on an entry
drags it.

A finger scrolls the list (it never drags files),
a tap moves the cursor (or picks, once something is picked), a double tap
opens, a long press picks the row and opens the menu. On a touchpad, two
fingers to the right go back and to the left forward, a step a swipe, as they
lift: a sign at the side says where it leads and lights once they have come
far enough, so going back the way they came takes it back. A scroll up or down
that wanders sideways is never one (`files.swipe` turns it off). The [file
picker](#file-picker) has it too.

**Opening.** Enter opens a folder, and a file with the desktop's own app
(its default for that kind, as `gio mime` has it, started at once; where
there is none, by `xdg-open`), or in [Procedures](#procedures-text-editor) when
`editor.openText` is on and the file is text (found out off the main
thread). A `.procedure` file opens there as a [workspace](#workspaces)
either way. A file with its run bit asks: RUN, IN A TERMINAL, or EDIT.
**Open with…** lists the shell's own first: its PDF reader for a PDF
([Records room](#records-room-the-pdf-reader)), its picture viewer for a
picture ([Radiography](#radiography-the-picture-viewer)), its editor (when it is on)
and, for a Markdown file, [Document
control](#document-control-markdown-reader), for a CSV, TSV or Excel file [Heat
balance](#heat-balance-spreadsheet). Then come the applications that
say they take the file's type (the default first, as `gio mime` has it), then
the rest; type to narrow, Enter opens, Ctrl+Enter (ALWAYS) makes it the
default for the type.

**Jobs.** Copies, moves, trashing, deleting, extracting and compressing are
done by the shell itself, one after another, off its main thread, and keep
going when the window closes. Each is counted first; the line at the
header's right says what is running and how far (items and bytes, with a bar), with
a **CANCEL** key that stops it between files or between 1 MiB pieces of
one. What is being written goes under a hidden `.name.crit-part-…` name
(with the shell's process id and a random tag, so it is never the name of
a file of yours) and is renamed into place only when whole, so a cancel, a failure, a full disk
or the shell dying never leaves half a file under the real name. Links are
copied as links, never followed. A folder cannot go inside itself. A copy
into the folder a thing is already in keeps both, as `name (2).ext`.

When a name is taken where a copy, a move or a restore is going, it asks,
both sides shown: **REPLACE** (`r`; the copy is made first and swapped in
after, so a copy that fails leaves the old file as it was, and a folder
that could not all be copied never replaces the one there: what came
across is kept beside it as `name (2)`, and the toast says so), **SKIP** (`s`),
**KEEP BOTH** (`b`, lit to start with: `name (2).ext`), **MERGE** (`m`, a
folder into a folder), **THE SAME FOR THE REST** (`a`), and Escape cancels
the job. The job waits; the rest of the shell does not, and a question left
when the window closes is there again when it opens.

A job that could not do everything says so in one toast, naming the first
thing and why (permission denied, no space left, name too long, gone), and
the **JOBS** key lists the last jobs with every item that failed. What was
cut stays on the clipboard until it has moved; a paste that fails keeps it.

**Undo** (Ctrl+Z, `u`, the UNDO key after a job) takes back the last rename,
move, trash, or new file or folder that is still empty, through the same
questions if the old name has been taken since. Copies that replaced
something and deletions are not undone.

**Deleting for good.** Shift+Delete (Delete permanently in the menu) deletes what
is picked for good, one thing or many, and asks first: a box over the window
names what would go (the first six by name, the rest counted), where it is,
how many things and how much ("12 items · 3.4 GB", counted as you read), and
says that none of it goes to the trash and that it cannot be undone. CANCEL
is the key that is lit when it comes up, so Enter, Space, Escape, `n` or
the key pressed again all leave everything where it is. To delete, press Tab
(or an arrow) to light DELETE FOR GOOD and then Enter, or click it. Nothing
else in the window takes a key or the pointer while it asks.

**The trash.** Delete (Move to trash in the menu, `D` with vim keys, or
a drag onto Spent fuel) moves things to the freedesktop.org trash (the home
one, or a `.Trash-<uid>` at the top of another volume), so the desktop's
own trash can give them back too, and Ctrl+Z does. Spent fuel lists
everything in the trash of home and of every mounted volume, with where each
thing was and when it went: Enter (`u`) restores to where it was, Shift+Delete
deletes for good (asked as above), and EMPTY THE TRASH empties every one. A
volume that cannot hold a trash offers to delete for good instead. Emptying
the trash and that offer are a held key along the foot (hold the button, or
Enter or Space on it): the prompt counts what goes and how much and says it
cannot be undone; Escape or `n` backs out.

**Properties** (Alt+Enter, `i`): kind and type, where a link points, the
size (a folder's is counted as you watch, links not followed), the dates,
owner and group, and the mode, which the nine keys change (on your own
files). For several things picked, their count and total size.

**The sample deck.** With a sound file under the cursor (wav, mp3, flac,
ogg, opus, m4a and the other kinds the sound trimmer reads), the foot of
the places shows it: its name, **PLAY** (**STOP** while it plays; PLAY
again goes on from there), where it is and how long it runs, and a bar to
click to play from a point of it. **TRIM** opens it in the
[sound trimmer](#sound-trimmer). With a video under the cursor (mp4, mkv,
webm, mov, m4v, avi) the deck holds only **TRIM**, which opens it in
[TRIM VIDEO](#trim-video). The keys stay with the directory after a click on the
deck, and moving the cursor off the file stops it. The deck is away on any
other file, in the trash, while the places are icons, and where it would
leave the places under some four rows (a short window with the terminal
docked).

**The preview.** With a picture (png, jpg, gif, webp, svg, bmp, tif and
the other kinds Qt reads) or a video under the cursor, a screen over the
sample deck shows it: the picture fitted inside, read at the size it is
shown (a large photo is scaled as it is read, never held whole), and for
a video a poster frame from three seconds in (the first frame of a shorter
one), made by ffmpeg away from the panel and kept in
`~/.cache/criticality/files-preview`, named for the video's path, size and
time, so a changed video gets a new one; posters not looked at in a month
are thrown away. ffmpeg reads only the video file itself: a file named as a
video that is really a playlist, a concat list or a stream description
gets no poster rather than one made from what it names. A click on its head (**PREVIEW**, **POSTER**, or for a PDF **PAGE n/N**) folds it
to that head, and again opens it; the choice is kept (`files.preview`).
Folded, while the window is away, or on any other file, it reads nothing
and runs no ffmpeg. A PDF shows its first page, drawn by poppler's
`pdftocairo` away from the panel (no more than 1,024 px a side, whatever
size the page claims) into the same folder, named for the PDF's path,
size and time, the page and the size; the newest 200 pages are kept. Its
head reads the page and the count (**PAGE 1/12**), and **Alt+PgDown** and
**Alt+PgUp** turn the pages while the cursor is on it. A PDF that cannot be
read says so in a line on the screen instead of a picture: **NOT A
READABLE PDF** (broken or not a PDF at all), **LOCKED: IT NEEDS A
PASSWORD**, **TOO SLOW TO READ** (pdfinfo gave up after 10 seconds) or
**POPPLER'S TOOLS ARE NOT INSTALLED**. A sound has the deck, not a picture of its wave: the
deck's **TRIM** opens the sound trimmer, which would make the manager heavy
if it were built in. Like the deck, the preview is away while the places
are icons, and where it would leave them under some four rows.

**Storage.** While the terminal is docked (F4, Ctrl+`), the room under the
places beside it reads out the disk the folder shown is on: where it is
mounted, its device and filesystem (ext4, btrfs...), its size, a bar of ten
cells, and what is used (with the percentage) and free. Under it, the
disks: every mounted filesystem, the fullest first, with how full it is
(the bar amber from `alarms.diskPercent`) and what is free, as the pane's
foot counts it. The one the pane the keys are in is on is outlined. A click
opens the [spent fuel pool](#units-storage-and-processes) on it, to see
what fills it. It is read as it shows, every half a minute while it does,
and as each job ends; reading it starts no scan.

#### The station

The plus at the right of the word **STATION** lays its places over the panes
(so does The station's places… in the Edit menu or a place's own). There, a
place is dragged by its handle, or moved with its arrows, to where you want
it; its name is typed in its field (left empty, it has its own again); the
cross takes it out, and leaves the folder alone. To add one, type a folder,
pick one with the folder key, or take the one on show; a usual place taken out is a
key there to put back, and **THE USUAL PLACES** puts them all as they came.
Every change is kept at once, in `files.json`. DONE, Escape or the plus again
gives the panes back. The [file picker](#file-picker) has the same station and
the same plus.

A place is put in order in the side bar itself too: press one of the
station's and take it up or down, and it goes with the pointer while the
ones it passes step aside; let go, it stays there, and the order is kept (in
the file picker as well, which shows the same station). A click that goes
nowhere still opens the place. With a finger, rest on the place until it
lifts, then move it: a finger that moves at once scrolls the places, and a
hold let go where it began brings up the place's menu as it did. It is
heard up and down (`lift`, `drop`; or `station-carry`, a sound of yours that
goes round while it is in hand).

#### Where folders open

A folder opened from elsewhere in the shell (a link in the assistant, a
drive, the spent fuel pool, the launcher's file search) goes where
**Folders open in** says (Settings, Panels, Drives and network; `files.folders`):

- **Automatic** (`auto`, the default): the desktop's default application
  for folders when it is a file manager, else another installed file
  manager, else this one. An editor that made itself the default for
  folders is passed over: what counts is `FileManager` among the
  `Categories` of the application's desktop entry.
- **The desktop's default** (`system`): whatever `xdg-open` picks.
- **The shell's file manager** (`shell`): this one, always.

### File picker

Where the shell wants a file, a folder or a place to save, it asks in a
window of its own: the file manager's list, places, search, sorting, previews
and [keys](#fuel-handling) (Vim's too, with `files.vimKeys` on), with a key to
take what you picked. Asking are the editor (Save as, Open files, Open a
folder), the darkroom's SAVE AS, the assistant (Attach, and a code tab's
folder), the PDF reader, the Markdown reader, the channel check, the git
console, the checksum, both trimmers, a calendar to subscribe to, IMPORT VPN,
and the folder key beside every setting that is a path. A path can still be
typed in each of their fields.

- **To open**: Enter or a double click takes the file under the cursor, and
  goes into a folder. Where several may be taken, mark them as in the file
  manager (Space, Shift, Ctrl+A, a box). The line at the foot says what will be taken.
- **A folder**: only folders are listed. Enter goes into one; Ctrl+Enter, or
  PICK, takes the one marked, or the one on show.
- **To save**: the name is in the field at the foot, picked up to its ending.
  A name typed with no ending gets the one it had, and the line under the
  field says where that comes to; a file picked in the list keeps the name it
  has. A click on a folder, or on the same file again, leaves a name you
  typed. A file of that name is asked about first: REPLACE, or BACK (which is
  what Enter does). The old file goes only once the new one is written whole.
- **The places** are the file manager's: home, your home folders (Desktop,
  Documents, Downloads and the rest), the drives, bookmarks and recent folders.
- **Recent files**, among the places as you open a file, are the last ones
  opened by whatever is asking, and by nothing else: Document control has its
  own, the editor its own, and so has each application that asks through the
  portal and says who it is (those that don't share one list). For Document
  control, the PDF reader and the editor, files opened there in any other way
  count too. A click goes to the file, a double click takes it, and resting
  on it says where it is. Only the kinds listed are shown, and none that is
  gone. Right-click one to take it off, or press the key beside the heading
  to clear the list; the files stay where they are. `files.recent` says how
  many are shown (8; 0 keeps none).
- **NEW FOLDER** (Ctrl+Shift+N) makes one where you are.
- **Move to trash**, in the right-click menu (or Delete), sends what is picked
  to the trash as the file manager does. **UNDO** (Ctrl+Z) fetches it back as
  long as nothing else has been done with files since, and asks if the name has
  been taken. A file on its way to the trash is faint and out of what is
  picked, and one that has gone by the time you take it is not handed over:
  the line at the foot says so. On a volume with no trash nothing happens to
  it.
- **Ctrl+L** takes a path typed or pasted; so does the name field (from `/`
  or `~`, or with a `/` in it).
- The kinds of file it lists are a key at the foot, with *Any file* among
  them. Files are told by their ending or, with none, by what is in them.
- **CANCEL**, Ctrl+W or closing the window takes nothing. Escape never closes
  it: it puts away what is up and gives the list the keys. F1 lists the keys.

The edge of the places is dragged as in the file manager, to a width the picker
keeps for itself.

It opens in the folder last taken from for the same purpose (a shot saved in
one folder leaves the editor's alone), kept with its sort and size in
`$XDG_STATE_HOME/criticality/picker.json`; the recent files, twenty for each
of the last forty that asked, are in `recent-files.json` beside it. It floats, whatever
`windows.tile` says. If what asked is closed meanwhile, the picker goes
with it.

#### Other applications' file dialogs

Applications that open and save through xdg-desktop-portal (Flatpaks, and
others where they are told to: Firefox with
`widget.use-xdg-desktop-portal.file-picker` at 1, GTK apps with
`GTK_USE_PORTAL=1`) can have this picker as their dialog too. It is off by
default, and takes two things:

1. `files.portal` on, in the settings (Panels, Drives and network, *Other
   applications' file dialogs*).
2. xdg-desktop-portal told to ask the shell. On NixOS, with its portals (the
   usual case with `programs.hyprland`), that is
   `programs.criticality-shell.filePortal.enable = true;` of the
   shell's NixOS module; where Home Manager has the portals
   (`xdg.portal.enable`), the same option of its module, which also sets
   `files.portal` if `settings` is used. Elsewhere, the package has the files
   in place, and `~/.config/xdg-desktop-portal/hyprland-portals.conf` says it:

   ```ini
   [preferred]
   default=hyprland;gtk
   org.freedesktop.impl.portal.FileChooser=criticality;gtk
   ```

Then `systemctl --user restart xdg-desktop-portal`.

The picker says which application asks, when it says who it is, and lists
the kinds of file it wants; what else it wants answered (an encoding, say) is
under the list. Each application has its own last folder, unless it names one.
With the shell stopped or `files.portal` off, nothing is lost: D-Bus starts
a small relay (`libexec/crit-portal`) that hands the request to the next
portal installed (GTK's, KDE's, LXQt's, GNOME's or XApp's, in that order), and
the shell takes over again as it comes up. A request on show when the shell
stops is a failed dialog in the application: ask again. The picker is a
window of its own, not fixed to the application's.

### Web links and the link window

A web link clicked anywhere in the shell (a notification, a reply, a note
of the shift log, the editor's cards, a QR code read) and what the shell
looks up on the web for you (the launcher's web search, LOOKUP on an
address, a place on openstreetmap.org) opens in the default browser, or in
the **link window**: [`links.open`](config.md#links), or Settings, Panels,
Drives and network, Web links. **Ctrl** held on the click, or on Enter in the
launcher, goes the other way for that link, and so do the row under
**Open** in the menu of a link in the assistant and

```bash
crit-shell ipc call links other https://example.com
```

(`links open URL` is a plain click.) The shell only hears of Ctrl while one
of its windows or plates has the keyboard, so on a notification's popup it
may count for nothing.

The link window is the Firefox you have, in a window the shape of a phone
(`links.width` by `links.height`, 480 by 860, and never more than nine
tenths of the screen), so pages that can lay themselves out for a phone do.
It floats in the middle of the workspace in front of you. The next link
opens in the same window as a new tab, and brings the window to where you
are. The frame is one row: the address with its padlock, back and reload,
the extensions and the menu; the tabs show once there are two. The frame, its
menus and the empty page are in the colours of the shell's
[scheme](config.md#appearance), and pages that have a dark and a light dress
wear the one that goes with it. A Firefox reads its colours as it starts, so
after a change of scheme an open window has the new ones once it was closed.

It has a **profile of its own**, in
`~/.local/state/criticality/links/firefox` (yours alone to read), so:

- You are not logged in anywhere there, and none of your bookmarks,
  history or passwords are in it. A link from a stranger cannot do anything
  in your name.
- Your own Firefox is never touched, running or not: Firefox tells the two
  apart by the profile. It is a second Firefox all the same, with the
  memory that takes, until its window is closed.
- **Closed, it forgets**: cookies, site data, history and the cache are
  cleared, so nothing follows you from one link to the next, and a login
  you did make there does not lie in wait for the next link. What that
  costs is the cookie banners, which ask anew. For a site to be remembered,
  give it an exception there (Settings, Privacy and security, the
  exceptions of "Delete cookies and site data when Firefox is closed").
  If you log out or shut down with the window open, the cookies are cleared
  before the next link opens instead, and that once a site with an exception
  is forgotten too.
- Tracking protection is on Strict and https is tried first. Nothing that
  keeps Firefox safe is turned off, its updates are your Firefox's own, and
  policies of your system (an ad blocker it installs, say) hold there too.
  An extension installed so may open its own welcome page in the window, the
  first time alone.
- Its settings are the shell's (`assets/links/user.js`, `userChrome.css`,
  `userContent.css`, and the scheme's colours beside them), written again at each link: change one in `about:config` and it is back
  the next time that Firefox starts.

A page that wants more room, or your logins: copy its address, or open the
link again with Ctrl. The window can be tiled, sized and moved like any
other; its size there is the setting's the next time it opens.

Only an address that begins with `http://` or `https://` and names a host
is ever handed to a browser, as one argument of its own; anything else is
refused, with a line in the shell's log. With no `firefox` on the PATH (a
Flatpak is not, and could not read the profile) links open in the default
browser, and a toast says so once.

With a Lua config the shell's rule for the window comes with
[`setup()`](#hyprland). With a `hyprland.conf`, write it yourself, for the
class `criticality-links`: `float`, `center` and `size`.

### Night light

The screen warms toward `nightLight.night` (3400 K) in the evening and back
to neutral in the morning, on the sun's own timetable where you are: the
weather's location (`dashboard.weather.location`, or found by IP), so it
moves with the seasons. The evening ramp starts `nightLight.evening` minutes
(150) before sunset and is full `nightLight.dusk` minutes (30) after it; the
morning's is the same turned round. `nightLight.schedule` set to
`"21:00-07:00"` uses fixed times instead, with half-hour ramps outside them.
Before the weather has found you, it goes by 07:00 and 19:00.

On the control panel, AUTO follows that schedule. ON and OFF hold the
screen warm or neutral until the sun next rises or sets, then it is AUTO
again; the panel's head says until when. The rod sets the night's warmth
(further right is warmer; the screen shows it for a moment, even by day).
The mode, the warmth and the last place are kept in
`$XDG_STATE_HOME/criticality/nightlight.json`.

It is Hyprland's colour transform that warms the screen: the shell runs
`hyprsunset` while the night light is on (`nightLight.enabled`) and sets it
over `hyprctl hyprsunset`, and the screen is neutral again when the shell
stops. Hyprland takes one hyprsunset at a time, so the shell stops any
other as it starts its own (one left by a shell that crashed, say). Don't run gammastep, wlsunset or redshift as well (the log warns
when one is running): the screen would be warmed twice.

```bash
crit-shell ipc call nightlight status   # the mode, the temperature, the sun's times
crit-shell ipc call nightlight on       # or off, auto, toggle
crit-shell ipc call nightlight warmth 3000   # the night's temperature, K
```

## Update status

On NixOS, a lamp on the bar (`bar.status.updates`) lights amber when the
running system is behind its flake. Hover it for the panel:

- **The verdict**: REBUILD PENDING, RESTART PENDING or UP TO DATE, with the
  running generation, when it was switched to, and the NixOS version. A
  rebuild is pending when a file the build reads has changed since the switch
  (tracked under the flake's directory, less docs and live-linked configs;
  a submodule counts once it has a new commit), or when `flake.lock` pins
  a different nixpkgs from the one the system was built with. A restart
  is pending when the running kernel, initrd or modules aren't the
  switched-to system's.
- **What changed**, on the dark readout under the verdict: the reasons,
  then the changed files, the newest first. A submodule is listed by
  the commits it has come to since the switch: how many, and the titles
  of the newest forty, the newest first, with a merge of a branch in
  teal. Where it stood at the switch is read from its reflog, so a
  branch fast-forwarded to or pulled since counts whole, however old
  its commits; a clone newer than the switch goes by the commits' own
  times, and a submodule that is not checked out is left out. The
  readout is six lines tall and scrolls when there is more (the wheel,
  or a drag); a mark at its edge says how far down it is. `crit-shell
  ipc call updates status` prints the same list.
- **The flake's inputs**, oldest first, with their revision, where they come
  from and how long ago they were updated: amber past half of
  `alarms.flakeDays`, red past it (as FUEL BURNUP HI on the annunciator).
- **REBUILD** and **UPDATE INPUTS** slide a terminal out of the panel's
  far side, 80 letters wide, or as wide as the screen leaves room for
  beside the panel where that is less (longer lines wrap), and run
  `updates.rebuild` (`sudo nixos-rebuild switch --flake {flake}`) or
  `updates.update` (`nix flake update --flake {flake}`) in it: type the
  sudo password there. The panel takes the keyboard while it runs, and goes
  as the other bar panels do (a click elsewhere, Escape, the close-window
  key, another panel; a locked one stays): the command goes on, and the
  terminal is back, with all it has printed, when you open the panel again.
  The terminal slides into the bar with the panel, as one piece, and out
  with it.
  Brought back by a hover, the panel leaves the keyboard where it was (the
  launcher's line, say) and stays while the pointer is on it, the terminal
  too; click the terminal to type in it, which keeps the panel out as a
  click on the lamp does. The terminal is on the screen the command started
  on: the panel on another screen says which. One runs at a time, so the
  two keys wait while it does. Once it has
  finished, Enter closes the terminal and the panel, and the status is
  checked again. `{flake}` is the flake's directory,
  `updates.flake` or else where `alarms.flakeLock` is.
- **EDIT** opens the flake file in your default editor: the shell's own
  when it opens text files (`editor.openText`), else the desktop's app for
  the file. It is `flake.nix` in the flake's directory, or the one
  `updates.flakeFile` names (Settings, *Update status*, *Flake file*).
- The last key checks again now.

- **Plant room…** opens the plant room (below).

It checks every `updates.interval` minutes (10), when `flake.lock` changes,
and when the panel opens. The check counts files by when they were last
written, so a file Home Manager links live (a `mkOutOfStoreSymlink`, like
shell.json can be) shows as a change too, though it needs no rebuild.

```bash
crit-shell ipc call updates status      # the verdict, the changed files, the inputs
crit-shell ipc call updates check
crit-shell ipc call updates rebuild     # or update: the terminal, as the keys do
crit-shell ipc call updates edit        # the flake file, in your editor
```

### Plant room

A window for the system's generations and the store, from the update panel,
the launcher's `:plant` or `crit-shell ipc call plant-room toggle`:

- **Generations**, newest first, with when each was built, its NixOS version
  and kernel, and which is RUNNING and which BOOTED. Pick one (a click, or
  the arrow keys) to see what changed between it and the running one
  (`nix store diff-closures`: packages added, removed, their versions and
  the size each change makes); on the running one, what it changed from the
  one before. SWITCH TO rolls the system to it (`updates.switchGeneration`),
  and DELETE, pressed twice, deletes it (`updates.deleteGenerations`; never
  the running one).
- **Flake inputs**, each with an UPDATE key that updates that input alone
  (`updates.updateInput`), beside REBUILD and UPDATE INPUTS for all of them.
- **Waste disposal**: the store's size and how full its disk is, SURVEY to
  count what a garbage collection would free (`nix-store --gc --print-dead`,
  a minute or so), COLLECT (`updates.collect`) and PURGE, which deletes the
  generations older than `updates.keepDays` days first (`updates.purge`).

Every key runs its command in a terminal, as REBUILD does, so sudo can ask
for your password there; the window reads everything again when it closes.

```bash
crit-shell ipc call plant-room toggle   # or open, close
crit-shell ipc call nix generations     # the generations, * running, b booted
crit-shell ipc call nix survey          # what a collection would free
```

## Scrolling

Two fingers on the touchpad move every list in the shell as far as the
fingers go (`scroll.speed` times that), and the list coasts on when they
lift, slowing to a stop (`scroll.coast`); fingers back on the pad catch it.
Fast fingers move a list further than they travel (`scroll.accel`): slow
ones, reading line by line, move it exactly as far as they go, a fast
stroke up to two and a half times as far, and each flick that follows
another the same way within 0.7 s goes half as far again, up to four in a
row, so a long list or file is crossed in a few flicks. The coast starts
from the speed the list had, so it carries further too. A pause, or a
flick the other way, starts from the plain speed again; `0` turns it off.
While a plate holds the keyboard (the launcher, a pinned bar panel, the
emoji picker and the like), Hyprland hands every wheel tick to the shell,
wherever the pointer is: a tick over a plate goes to it as ever, and one
beside every plate on that screen counts as a click there, once a stroke.
The rest of that stroke does nothing (nor do keys typed meanwhile), and
the next one goes to the window under the pointer. On another screen the
wheel does nothing then; a click there puts the plate away.
Hyprland scales touchpad scrolling before the shell gets it, by
`input:touchpad:scroll_factor` on the shell's panels and by a window rule's
`scroll_touchpad` in its windows (the settings window, the alarm history,
the network and Bluetooth windows); both are usually set for the apps. The
shell reads them from Hyprland at the start, after each config reload and
when one of its windows opens, and divides them back out
(`scroll.followHyprland`), so they don't slow it down. A list inside
another takes the fingers while it can move that way, then the outer one
does from the next scroll. A mouse wheel keeps its own steps.

```bash
crit-shell ipc call scroll status       # the factors read, and what the shell multiplies by
crit-shell ipc call scroll refresh
```

## Notifications

The shell is a notification daemon. A notification slides out of the right
frame edge at the top right of the focused screen, on an annunciator card:
the app and when, the summary and body, the app's picture, and its actions
as keys. A rod along the bottom runs down until it goes back in
(`notifications.timeout`, or as long as the app asks); the pointer on it
holds it. Click it for the app's default action (opening the chat, say); the
cross, a right-click or a two-finger swipe to the right dismisses it. Critical ones come under hazard
striping and stay until dismissed.

A notification is written by whatever sent it, so the card takes little on
trust: the body keeps its bold, italics, underlining, line breaks and
links, and every other mark in it is shown as written, so a picture named
in it is never fetched; a picture or icon is only ever a file on this
machine (a regular file of at most 16 MiB, read off the shell's own
thread: a path that names a pipe or a device is not opened at all), and a
link opens only if it is a web or mail address. The summary, like every
other text the shell shows from outside (window titles, network names,
tracks, calendar entries), is shown as plain text.

Everything goes in the **event log** too, a tall plate out of the top right
corner of the frame, joined to its top edge and its side: open it with the
notification lamp on the bar, the lit slot at the top of the right frame, the global
shortcut `criticality:sidebar` or `crit-shell ipc call notifs toggle`.
Opening it marks everything read. It keeps the last
`notifications.history` notifications (100 by default, 1000 at most),
the oldest going first; a long log costs no more to add to or open than
a short one, as only the cards in view are made. SILENCE there (or right-clicking the lamp,
or the ALERTS lever on the control panel) holds popups back, though critical
ones still come through; it stays set across restarts. CLEAR ALL, Delete or
`criticality:clearNotifs` clears the log.

Only one notification daemon can run. With another already up (Caelestia,
mako, dunst), the shell stands aside; set `notifications.enabled` to `false`
to leave notifications to it for good.

```bash
crit-shell ipc call notifs toggle       # or open, close
crit-shell ipc call notifs clear
crit-shell ipc call notifs silence      # silence, or unsilence
```

### Toasts

Smaller news comes as a **toast**: a plate that rises out of the bottom
frame edge beside the bar and drops back a few seconds later, its lamp strip
in the level's colour (blue for news, green for done, amber for a warning,
red under hazard striping for an alarm). The shell raises them when the
charger goes in or out, the audio device changes, popups are silenced,
keep-awake is switched, or a Wi-Fi network connects or fails. Hover one to
hold it, click to put it away. A toast with a small arrow in its corner
came from somewhere a click can take you: a left click opens that as the
toast goes (the annunciator panel for an alarm, the power supply panel for
the battery and the power mode, the app for an app's own news, such as a
file job that failed or a language server that would not start). A panel
that is out already stays out, and a toast raised from where a click would
take you away (the editor on a bench, a list on the dashboard) has no
arrow. A right click only puts the toast away. A toast from the
[annunciator](#annunciator) has an **ACK** key as well, which acknowledges
that alarm alone and sends the toast away. It stays six times as long as
the others (30 seconds, unless you changed `toasts.timeout`), to give you
time to reach the key; acknowledge the alarm some other way (the board, the
bar's lamp) and the key goes, and the toast soon after. Four toasts are up
at most: when another comes, one without a key makes way first. Turn kinds off
under `toasts`; raise your own from a script:

```bash
crit-shell ipc call toast post "Backup" "Finished in 4 min" backup ok   # level: info, ok, warn, error
crit-shell ipc call toast clear
```

### Battery warnings

On battery, a toast comes up as the charge falls past each of
`battery.warnLevels` (20, 10 and 5% unless you say otherwise), with the time
left; the lowest two are alarms. At `battery.criticalLevel` (3%) an alarm
stays up and counts down a minute to hibernating (`battery.criticalAction`:
or suspend, shut down, or nothing; suspending where `session.hibernate` is
empty); plugging in calls it off.

## Calculator

A keypad on a small plate out of the right side of the frame, below the
volume and brightness gauges: click the lit slot there, press the
calculator key (the global shortcut `criticality:calculator`) or run
`crit-shell ipc call calc toggle`. `bc -l` does the sums, so anything it
understands can be typed as well as keyed: brackets, `2^64`, `sqrt(2)`,
`s(1)`. The f(x) key in its header folds out a second bank of keys for
bc's functions, named the way a calculator names them: sin, cos, tan, tan⁻¹,
ln, log, √, x², xʸ, eˣ, Jₙ (Bessel), mod, π, and DEG to work the angles in
degrees. Those names can be typed too (`sin(30)`, `log(1000)`,
`mod(7,3)`), as can `pow(x,y)` for powers that aren't whole, which bc's `^`
doesn't take. Answers are rounded to ten places. Enter or `=` works it out, and an operator after that carries on
from the answer. Backspace rubs out, Delete or C clears, Escape clears and
then puts it away. Ctrl+C, or a click on the display, copies the answer.
The lock key in its header keeps it out: a click elsewhere then only takes
the keyboard from it, and a click on it gives the keyboard back.

Its slot, like the event log's, puts out a tiny plate with its symbol while
the pointer is on it, to say which is which.

### Graphing calculator

The graph key beside f(x) (or `crit-shell ipc call grapher toggle`) opens
graph paper in a floating window of its own, with the keyboard: a sheet of
lines down the left, the paper on the right.

A line is typed where it is set, as it is written on paper. `/` puts what
is before it over a new bottom (`1/2` is a half, and the cursor is under
the bar), `^` opens a power, `_` a subscript, `sqrt` a root, and brackets
come in pairs. **Tab** (or Right at the end) steps out of the part the
cursor is in, so `1/2` Tab `x` is ½x and `1/2x` is 1 over 2x; Shift+Tab
steps back, Up and Down go between a fraction's top and bottom. Words turn
to symbols as they are typed: `pi` π, `tau` τ, `theta` θ, `phi`, `alpha`,
`beta`, `gamma`, `delta`, `lambda`, `sigma`, `rho`, `omega`, `infinity` ∞,
`<=` ≤, `>=` ≥, `*` ·, and `sum`, `prod` and `int` their signs with places
for their ends. Shift and the arrows pick out a stretch (which `/` then
puts on top, and a bracket goes round); Ctrl+C, X and V copy, cut and
paste a line as text.

| Line | What it is |
| --- | --- |
| `y = sin 2x`, or just `sin 2x` | a curve |
| `x = y^2` | a curve along the other axis |
| `x^2 + y^2 = 9` | any equation in x and y |
| `y < x/2`, `x^2 + y^2 >= 4` | an inequality: its side shaded, the edge dashed when strict |
| `(cos 3t, sin 2t)` | a curve drawn by t (0 to 2π unless set) |
| `r = 1 + cos theta` | a polar curve (θ from 0 to 12π unless set) |
| `y = x^2 {x > 0}`, `{x < 0: -x, x^2}` | a condition on a curve, or a value by cases |
| `f(x) = x^3 - ax`, `g(x, y) = x^2 + y` | a function, usable on other lines; one of x alone is drawn |
| `f'(x)`, `d/dx sin x` | a slope (typed `d/dx`, then Tab) |
| `int` 0 Tab x Tab `t^2 dt`, `sum`, `prod` | an integral, a sum, a product |
| `a = 2` | a value with a slider; `b = a + 1` follows it |
| `L = [1, 2, 3]`, `[1...10]`, `[0, 0.5...3]` | a list: `y = Lx` draws a curve for each, `(L, L^2)` a point for each, `L[2]` is its second |
| `(1, a)` | a point |
| `2 + 2`, `3!`, `nCr(5, 2)`, `total(L)` | a sum, worked out |

Multiplication needs no sign (`2x`, `x(x+1)`, `3sin x`), `sin 2x` is
sin(2x), `|x|` is abs(x), and names are single letters, with a subscript if
wanted (`a_1`). The functions are sin, cos, tan, sec, csc, cot, their arc-
and hyperbolic forms, ln, log, exp, sqrt, cbrt, abs, floor, ceil, round,
sign, mod, nCr and nPr, and of a list total, length, mean, median, min,
max and sort; the constants π, τ, e and ∞. Slopes and integrals are worked
out by number, not by algebra. A name nothing defines gets a key that adds
its slider.

Enter adds a line, Backspace on an empty one takes it away, Up and Down
move between them; the lamp beside a line hides it. The key at a line's
end opens how it is drawn: its colour, three weights, solid, dashed or
dotted, the span of t or θ, and a slider's ends (sums will do: `2pi`).
Drag the paper to move it, scroll (or pinch) to zoom about the pointer (a
pinch beside the paper magnifies the window instead), double click to go
back to the origin. Near a curve y = f(x) the pointer reads its coordinates
off. The sheet and the view are kept in
`$XDG_STATE_HOME/criticality/grapher.json`.

The folder key in the header opens the shelf. Type a name and press Enter
(or the save key) to keep the sheet, its styles and its view as
`Graphs/<name>.json` in your documents folder (`$XDG_DOCUMENTS_DIR`, else
`~/Documents`); the picture key beside it writes the paper as it stands to
`Graphs/<name>.png`. The sheets kept are listed underneath, newest first:
click one to open it in place of the sheet you have.

The mathematics is set in STIX Two Math, which the Nix package brings
(`CRITICALITY_MATH_FONT` points at `STIXTwoMath-Regular.otf`; elsewhere
install the font, or the grapher falls back to a slanted serif).

## Assistant

Claude, on a tall plate out of the right frame: click its slot (between the
event log's and the gauges), bind the global shortcut `criticality:assistant`,
or run `crit-shell ipc call assistant toggle` (no key is bound by default:
`keys = { assistant = "SUPER + C" }` in the shell's Hyprland module binds
one). Each of these opens it on the tab that wants you, one asking leave
or with a reply you haven't read, if there is one (with the plate out on
another tab, the shortcut goes over to it rather than putting the plate
away). With neither, it opens on the tab it was last on, with that tab's
conversation as you left it: the tab is kept with the conversations, so
it is the same after the shell restarts or the machine does, and the
plate and the window share it. It goes through the
[Claude Code](https://claude.com/claude-code) CLI (`claude`, which must be
installed) and whatever account that is signed in to, so there is no API
key to set: sign in once with `claude auth login` in a terminal. What it
uses comes out of that account's allowance, the same as Claude Code in a
terminal does. The header shows how much of it is used, whether or not
Claude is at work: `7D` the whole week's (the figure the plan's page on
the web shows), `5H` the five hours', when the plan has such a limit and
its five hours have begun, and, when a model has a weekly limit of its
own, that one too, which may run out first: `FABLE 80%` (the fullest, if
there are more). The CLI tells it with each reply; and it is asked, which
is no message to Claude and uses nothing, when the assistant comes on
show and every ten minutes while it stays there. (A CLI too old to be
asked tells it only with a reply, and names a model's limit only by an
id: it then reads `LIMIT`, and only while it is fuller than the week's,
until a request on that model has counted toward it. The name learned is
kept with the conversations.) Each is in the colour of whether it will last
until it starts over, at the pace it has been used at since it last did:
teal when there is no way it runs out, green when it should last, amber
when it more likely than not runs out first, red when it very likely
does, or is out. Hover one for when it starts over and what the pace
comes to by then. (A limit that has only just started over is not judged
by its first few per cent; one that was set back with its week still
running is paced from then; and a figure whose time to start over has
passed is taken off until the CLI has told of the new one.) Nothing is read from a browser's claude.ai session. The
same assistant also stands in
[a window of its own](#in-a-window-of-its-own). Claude is who answers
unless you pick another: [Codex, or an open model of your
own](#codex-and-open-models).

Each message has the time it was said beside its name (with the day, when
that wasn't today). A tool Claude uses has a row of its own: a lamp
(amber while it runs, green done, red failed), the tool's name, and what
it ran. Where Claude says what a command is for, as it does with every
shell command, that is what the row reads, at the size of the
conversation, with the command itself under it in the smaller print of
commands. A row shows two lines of a command at the most: the key at its
right end lays the whole of it out, line for line, and folds it back
(the conversation stays where it is as the row grows). With the pointer
on a row, a copy key at its end takes all of the command (or the path a
tool worked on), however much of it is on show; a block of code in a
reply has one of its own in its corner. A tool with a
long name, as a connector's are, has what it was called with under the
name and not squeezed in beside it. A short word on how the work is
going, which Claude sends between one tool and the next in a long turn,
is a message where it was said, headed CLAUDE · UPDATE, with UPDATE in
cyan; the rest of
what Claude says, the reply that ends the turn among it, is headed
CLAUDE.

**A closer look.** A two-finger pinch on the touchpad over the plate
magnifies what is on it about the pointer, up to 500%, as it does in the
[window](#windows-of-the-apps): no line wraps anew and the plate keeps its
size, two fingers then move about in the picture, and what you click is
where you see it. Drawing the fingers together or Ctrl+0 ends it, and so
does putting the plate away. (Ctrl+plus and minus are the window's only.)

**Focus mode** (FOCUS MODE on the plate the header's more key drops, on
a Claude Code tab, or `assistant.focus`, off by default) keeps
the conversation to what Claude says while it works. Each stretch of
tool calls, the calls between two of anything else, is one summary row
headed TOOLS with how many calls there were and what they did, counted
from the calls themselves and not by asking a model: "Read 4 files, ran
3 commands, edited 2 files" (a file read twice counts once). Its lamp
blinks while the stretch is still going. A click on the row opens it to
the calls as they are shown without focus mode, and folds it again. A
failed or refused call and Claude's questions stand as rows of their
own under the summary; what Claude says, the panel's notes, leave asked
for and the final reply always show. It is only a way of drawing the
conversation: nothing kept changes, and turning it off draws every row
again. The key turns the setting itself, so it holds on every code tab
and across restarts.

What is said can be selected with the mouse and copied with Ctrl+C, as
plain text. One selection runs over a whole message: headings, paragraphs,
lists and blocks of code, from any place in it to any other. Hold the drag
over the top of the conversation or under its end and the rest of a long
message comes into view; two clicks take a word, three a paragraph, Shift
and a click carries the selection on to there, and Ctrl+A takes the whole
message. A selection stays in the one message. The rest of what is read
on the plate can be selected too, a line at a time: a message's time, a
tool's row (as much of the command as the row shows), the panel's own
notes, what leave is asked for, the status line, a queued
message, and an agent's lines in the agents list. Not the legends: the
header, the keys and the lists you pick from. A click that selects
nothing, on any of them, puts the keys back in the box; after a
selection, click the box to go on typing.

Words selected in one of Claude's replies bring up a small plate of keys
by them, when the mouse lets go. **REPLY** puts them in the
box as a quote (`> ` before each line) under what is written there, with
the cursor under the quote, so you answer that part of the reply and no
other; select another part and REPLY again, and one message answers
several parts of a reply, each under the words it is about. **COPY**
copies the words. **PASS ON** sends them to another Claude Code tab, as
the key on the reply does. The plate goes with the words as the
conversation scrolls, and away when they are let go of.

The faces and sizes of what is read are settings: `assistant.messageFont`
and `messageFontSize` for what you and Claude say and the box you type
in, `codeFont` and `codeFontSize` for the code in a reply, `commandFont`
and `commandFontSize` for a tool's row and what leave is asked for, and
`summaryFont` and `summaryFontSize` for the panel's notes, queued
messages and an agent's line. An empty font is the panel font, a size of
0 the shell's own; sizes go through the text size setting like every
other.

Replies are coloured by Markdown element, as a console reads: `#`
headings cyan (coolant), `##` magenta (pink), `###` and smaller amber,
strong words bright, emphasis lavender, links sky, inline code green,
list bullets and numbers amber, tables teal and quotes dimmed; the body
keeps the plate's ink. Each is a setting under `assistant.markdown`
(`heading1`, `heading2`, `heading3`, `strong`, `emphasis`, `link`,
`code`, `quote`, `bullet`, `number`, `table`): a `#rrggbb` colour or a
colour name of the scheme (`accent`, `hazard`, `mauve`, ...), empty for the
scheme's own; what is neither is taken as empty. The same colours are
used by Document control and by the shift log's NOTES page and work
orders, which lay Markdown out with the same renderer
(`components/Markdown.qml`).

The boxes of a task list in a reply (`- [ ]`) are pressed to tick them, to
go down a list as you work through it. The ticks are for your eye alone:
the reply stays as Claude wrote it, Claude is told nothing, and they last
as long as the panel or window they were made in.

The conversation is set as a column of text, not from edge to edge: room
is left either side of it (`assistant.margin`, 24 px), and it grows no
wider than `assistant.measure` (760 px) however wide the plate or the
window is made, keeping to the middle, as a page of an article does. Set
the margin to 0 and the measure to 0 for text that fills the plate (but
for the sliver at its far edge, where the mark that says how far down the
conversation you are runs).

Only the rows in sight are laid out (and a little either side), and a row
scrolled away is given to the next one that comes in, so a conversation of
hundreds of rows opens at once, and dragging the plate's edge lays out
again only what is on show: about 30 ms to switch to a tab of 300 rows
and be at its end, and 2 ms for a change of the plate's width with them,
where it was 700 and 80. A reply being written changes only its last
paragraph at each step, however long it is (MarkdownBlocks cuts again
only from the part before the change). The mark that says how far down
you are is reckoned from the words of every row, made or not, so it keeps
its length as you scroll, and is at the very top and the very end when
you are.

The end of the conversation is marked: under the last message a thin lit
rule with a tag on it, **END** (orange) once the last reply is in and
**LIVE** (amber) while one is coming, so a scroll down shows plainly that
there is no more. Scrolled up away from the end, a key in the middle of
a narrow lane between the conversation and the box reads **END** (or
**LIVE**, its lamp lit, while a reply comes in below) with an arrow down;
the lane is the conversation's while the key is not there, and the key
covers none of it (no copy key under it). Click it to go back to the
end, where the conversation follows the reply again, and the key goes. Nothing on
either moves while the conversation is idle.

At its end the conversation follows all that comes in: your message, tool
calls, a reply as it is written, an agent's report, also over the plate
shut and opened, another tab looked at or the window made another size.
Scroll up (the wheel, two fingers, a finger on the screen, Page Up) and it
stays on the words you scrolled to, whatever comes in under them, until
you are back at the end: scrolled down there, by Page Down, by the key, or
by sending a message.

The panel's keys are drawn to be found at a glance: their legends in the
text colour, their rims a step stronger than the shell's other keys, and
a key that can't be pressed (on the CLAUDE tab, the commands, agents and
mode) dimmed less. They follow the text size. On the narrowest plate or
window the AGENTS and mode keys keep only a glyph (a robot, which shows
how many are at work in its place; a hand for MANUAL, a bolt for AUTO, a
page for EDITS, a list for PLAN, a barred circle on the CLAUDE tab,
which has no tools; the name in the tip, also where the key can't be
pressed), so the model key keeps room for its name.

Tabs, each a conversation of its own:

- **CLAUDE** only talks. It has no tools: it can't read a file, run a
  command or browse, and it gets none of the machine's Claude Code set-up
  (settings, MCP servers, CLAUDE.md, skills).
- **CLAUDE CODE** is Claude Code as it is in a terminal, working in
  `assistant.directory` (the home directory unless you say otherwise), with
  your own settings, MCP servers and skills. It reads files in that
  directory without asking. Before anything it would stop and ask about in
  a terminal (a command, a write, a file somewhere else), the plate asks
  LEAVE TO USE with what it is about to do: ALLOW (Enter) lets that one go,
  ALWAYS lets that tool go for the rest of the conversation, REFUSE
  (Escape) tells it no. The slot in the frame flashes red while leave is
  waited on with the plate away. Each tool it uses is listed with a lamp:
  amber while it runs, green done, red failed.

There can be up to five CLAUDE CODE tabs: the first, always there, and
CLAUDE CODE 2 to 5, opened when you want them. Each is a conversation of
its own, with its own Claude Code session and its own `claude`, so two
or more can be at work at once, each asking its own leave. The second
key of the tab row names the code tab on show (or the one you were last
on) and has a caret: from CLAUDE it goes to that tab, and on a code tab
it opens the list of them, each with what it is doing (WORKING, ASKS
LEAVE, AGENTS AT WORK, NEW MESSAGE) and its first message. Pick one to go
to it, NEW CLAUDE CODE TAB for another, or the bin on its row to close
it. Closing a tab puts its conversation away in the history, as a new
conversation would. A tab at work asks ARE YOU SURE? first: STOP AND
CLOSE stops it and then closes it, KEEP WORKING (or Escape) leaves it.
The first code tab and CLAUDE can't be closed. The key's lamp is for
all the code tabs: red while one asks leave, amber while one works,
orange with a reply unread. Its caret is for the code tabs it does not
name, so you see one wanting you while you are on another: red while
one of them asks leave, orange with a reply unread there, amber while
one works. On a narrow plate (or at a big text size) the key reads CODE
2 and so on, to keep the caret clear of the name. The tabs open are kept with the
conversations, so they are there after a restart.

A code tab can have **a name of your own** in place of CLAUDE CODE 2:
the pencil on its row of the list of tabs turns the name into a field.
Type one (20 characters at the most) and press Enter; Escape leaves it
as it was, and a name emptied gives the tab its number back. The name
is on the tab's key and its row, in its notifications, and it is what
its Claude, and the other tabs' Claudes, are told the tab is called. No
two tabs open can go by one name, nor a tab by a name the tabs have of
themselves (Claude Code 3): the list's heading says NOT NAMED and why.
The name is kept with the tab through a restart, and goes when the tab
is closed. `crit-shell ipc call assistant rename codeb "Shell work"`
does the same (`""` for its number again).

The conversation on a tab with a name has the name too, from when you
give it or from the end of its first turn there, and keeps it wherever
its transcript goes: the shell writes it in a small file beside the
transcript (`~/.claude/projects/<the folder>/<id>.name.json`; nothing is
put in the transcript itself, which a `claude` elsewhere may be writing).
With `~/.claude/projects` synced, the history on your other laptop lists
the conversation by that name, and a tab that takes it back goes by it
(cut to 20 characters, and not if another open tab is called that). The
name goes with the conversation: a new one on that tab has the tab's own
name again. Changed on one machine, it is changed on a tab that has the
conversation on the other as that tab next comes on show.

Each code tab works in `assistant.directory` unless you give it a folder
of its own: the folder key on its row of the list of tabs opens a list
of folders (hidden ones too), starting from the one it works in. The key
by its title puts the folders in order of name (hidden ones first, case
passed over, and `run 9` before `run 10`), and pressed again in the order
the system lists them in; it stays as you leave it, on every tab and after
a restart. Go through them and pick WORK IN THIS FOLDER for the one on show, FILE
PICKER… to pick it in the [file picker](#file-picker), or THE
SETTINGS' FOLDER to go back to `assistant.directory`. It takes effect
from the tab's next message: a conversation under way goes on in a new
Claude Code session there (a session can only be resumed in the folder
it was made in), and a note on the conversation says so. A folder can't
be changed while its tab is at work, and one that isn't there is
refused; if a folder picked earlier has gone since, the message is not
sent and a note asks for another. Picking the settings' folder itself is
the same as THE SETTINGS' FOLDER: the tab goes on following
`assistant.directory`. The folder is kept with the tab's model and mode.

Each folder has a colour of its own, from the scheme, wherever a tab's
folder is named: in the list of tabs, in the wide window's left column
and at its top. Tabs in one colour work in one folder (however it is
spelt, through a link too), and share its files and its git index; an
empty conversation there says who else works in it. Two folders of one
git repository are in two colours and still share an index, so those
tabs say SAME REPOSITORY AS CLAUDE CODE 2 (or AS 2 OTHER TABS) in amber.

A Claude Code session begun outside the panel (`claude` in a terminal,
or one carried over from another machine in a synced `~/.claude`) can
be taken up on a code tab by its id: `crit-shell ipc call assistant
resume code <session-id>` (the id is the session file's name, and what
`claude --resume` takes). Only one made in the tab's folder is taken,
since claude resumes a session only where it began (it looks for
`~/.claude/projects/<the folder, each character not a letter or digit a
dash>/<id>.jsonl`, the folder with its links resolved): give the tab that
folder first. A folder whose path is over 200 characters is not
found (claude shortens those names with a hash). Not while the tab
is at work, and not a session another tab has. What was on the plate
goes to the history, as for a new conversation, and a note says what
was taken up. Claude remembers everything said in that session, and the
plate shows the last 300 rows of it, read from its transcript. Close the
other copy first
(leave the terminal's `claude`): two claudes writing one session at
once each lose the other's turns.

A past conversation taken back out of the history (whose rows name the
tab and the folder it was had in) takes the code tab it is taken onto
back to that folder, where alone its session can go on; a note says so.
`crit-shell ipc call assistant folder codeb ~/Dev/project` does the same
from a script (an empty path for `assistant.directory` again), and
`assistant tabs` lists each code tab's folder.

Each code tab's Claude Code is told, beside its own system prompt, which
tab it is (Claude Code 2 and so on), the folder it works in, and the
other code tabs open with their folders, so it can tell you which tab
to ask, or a Claude Code in a terminal can be pointed at one. Nothing
is sent between tabs by itself: you pass things on. The key beside a
reply's copy key (shown with the pointer on the reply) passes it on to
another code tab, or a new one, picked from a list: just what is
selected in the reply, if you have selected some of it (a paragraph or
a block of code at a time), or else the whole reply. It goes as that
tab's next message, saying which tab it was passed on from. An idle tab
starts on it at once, as does one whose reply is done with agents still
at work; a tab in the middle of a turn has it queued, as a message you
send during a turn is. A tab whose folder has gone takes nothing, and
the list says so.

A reply that finishes (or fails) while you aren't looking at its tab, the
plate away or on another tab, waits as a new message: the slot in the
frame lights orange and stays lit (in `"dark"` too), the bay's ASSISTANT key
turns orange and reads NEW MESSAGE, and on the plate that tab's lamp
is orange (for another code tab than the one on show, the code key's
caret). Opening the plate on that tab, which the slot, the key, the
shortcut and `assistant toggle` / `open` go straight to, clears it. The
bay's flag shows the reply itself under a resting pointer, and that does
not clear it (the service bay, above). Leave being asked comes first; a new turn
on that tab clears it too. It is kept across a restart of the shell: a
reply you had not read is still a new message afterwards, and is notified
once more (the first notification went with the shell that posted it).

Such a reply also comes as a desktop notification (`assistant.notify`,
on by default), from Criticality: "Claude replied" or "Claude Code
replied" for the tab, the first 200 or so characters of the reply as
plain text under it ("Claude: the reply failed" and the error, for one
that failed; "Claude Code 2 replied" for the second code tab, and so
on). Clicking it brings the plate out on that tab with the start
of the reply at the top. With its window open on the workspace in front of
you, the window shows it instead; a window open on another workspace stays
where it is, and the plate comes out (the window is brought to you only
over a fullscreen window, where no plate can come out).
Each tab has one notification at most: a newer
reply takes the old one's place, and the reply looked at some other way
(the slot, the key, a new message) takes it back, out of the event log
too. Nothing comes for a reply on the tab you are looking at, or for one
you stopped. Leave asked on a tab that isn't in view comes the same way,
as "Claude Code asks leave" with the tool and what it is for; clicking
it opens the plate on the question, and it goes once leave is given or
refused. The notification's sound is the event log's own: the assistant
adds none.

Under the conversation is a row of keys (in a window [wide enough to be a
desk](#in-a-window-of-its-own) they are inside the box, and in a
[low one](#in-a-window-of-its-own) in a menu behind a chevron):

- **Attach** (the paperclip) puts a small file picker in the
  conversation's place, on the tab's working directory: the folder named
  along the top with a key to go up, then its folders first and its files,
  each with the file manager's icon for its kind (hidden ones are left
  out). Click a folder to go into it, `..` to come out, a file to attach
  it; in a low pane's menu the arrow keys step through the rows, from the
  one the pointer is on, and Enter takes one. FILE PICKER… at the top
  opens the [file picker](#file-picker) itself, which takes several from
  anywhere. Pictures (PNG, JPEG,
  GIF, WebP, up to 4.5 MB) and PDFs go to Claude as they are, and so do
  text files on the CLAUDE tab (up to 300 kB); on the CLAUDE CODE tab any
  other file is named by its path, for Claude Code to read itself. What is
  attached shows as a tag over the keys until the message is sent; its ✕
  takes it off. **Ctrl+V** with a picture on the clipboard (a screenshot,
  a copied image) attaches it, and so do files copied in a file manager;
  words are pasted as words. A file or a picture **dragged onto** the
  assistant (from a file manager, say) is attached as well; words dragged
  in are typed. **Click a tag's name** to give it another: type it (the
  name is selected, its ending left), Enter or a click elsewhere keeps
  it, Escape doesn't. Claude is told the new name with the file, which
  is how to tell two pasted screenshots apart ("before", "after"); the
  file on the disk keeps its own.
- **Pictures sent** show on the conversation over the words of the
  message they went with: a row of thumbnails in cut-corner frames.
  **Click one** to hold it up larger over the pane, with its name and
  path; **Escape** or a click anywhere puts it down (the plate or window
  stays). They are read from their files each time, by path: the state
  file keeps the path and never the picture, so a conversation still
  shows them after a restart, or taken back out of the past ones. A
  picture pasted with Ctrl+V is kept for this in
  `~/.cache/criticality/assistant` (it was removed at send before);
  pasted pictures over 30 days old are removed at each start. A file that
  has gone (moved, deleted, pruned) shows a **GONE** tile in its place.
- **/**, **model**, **effort** and **mode** open menus that rise from
  their key over the conversation, drawn as a plate: the row under the
  pointer or the keys is lit, the one chosen now has a lit lamp. Up and
  Down move, Enter or a click takes the row, Escape (or a click outside,
  or the key again) puts the menu away and nothing else. The menu stays
  inside the plate or the window; a long one scrolls.
- **/** lists Claude Code's slash commands (its own, and your skills and
  plugins' once a turn has run); picking one puts it in what you are
  typing. The CLAUDE tab has none. At its head are the panel's own:
  **/btw** (see below), **/effort**, **/engine** and **/model**, which
  work on both kinds of tab. /model, /engine and /effort alone put their
  menu up; with a name ("/model opus", "/effort high", "/effort
  ultracode", "/engine codex") they pick it.
  A command typed at the head of a message is lit as you type it: green
  for one you can use on this tab, red for one that only Claude Code in a
  terminal has (/resume, /config, and any of Claude Code's on the CLAUDE
  tab). Anything else, a path too, stays the colour of the rest. A red one
  can still be sent, and Claude Code says what it makes of it.
- **AGENTS** (on the CLAUDE CODE tab) raises a plate over the
  conversation, which stays on show under it, with the agents Claude has
  set going in this conversation, those at work first: what each is doing,
  its type (general-purpose, Explore, a workflow, ...), whether it runs in
  the background, RUNNING with its time ticking, then DONE, FAILED or
  STOPPED with the time it took, and under it the model, how many tools
  it has used and tokens it has spent, the last tool and what for while
  it runs, and its report once it is done. The eye key on a row puts the
  plate down and brings the call that set that agent going to the top of
  the conversation. The key again, Escape or a click anywhere else puts
  the plate down. The key reads AGENTS 2 (and its
  lamp is amber) while two are at work. An agent sent to the background
  works on after the reply: the status line says AGENTS AT WORK (BACKGROUND
  TASKS AT WORK for a command left running in the background), the bay's
  key reads AGENTS 1 or AT WORK in teal. A message sent meanwhile (or
  while a reply is coming: with something typed the send key sends, and
  only stops with the box empty) goes to Claude Code at once and waits its
  turn, shown as QUEUED over the box: it is read between two steps of the
  turn under way, or in a turn of its own after it, and goes on the
  conversation when it is. Stopping the turn drops what is still queued
  (left as a "not sent" note to send again). Leave they ask for meanwhile is asked on the plate as in
  a turn (WAITING FOR LEAVE). When they are done Claude Code reads their
  reports and replies by itself, a reply like any other (NEW MESSAGE if
  you aren't looking). Until then the stop key (or Ctrl+C) ends them, once
  you have said so: with agents at work it first asks ARE YOU SURE? over
  the box, and STOP (or a second Ctrl+C) stops, KEEP WORKING (or Escape)
  leaves them be. The question goes by itself when the agents finish. The
  list starts afresh with each new conversation; the rows are only to
  read, but for their eye keys.
- The **model** key lists who can answer (ENGINE: Claude, Codex or an open
  model, [below](#codex-and-open-models)), the models (default, fable,
  opus, sonnet, haiku) and ULTRACODE; the **effort** key the efforts (default, low to max).
  Where the bank is too narrow for both (the floated window at its
  usual size) there is no effort key: the efforts are in the model menu,
  and the model key reads the effort after the model. Each tab keeps its own
  choice; "default" is `assistant.model` / `assistant.codeModel`, then the
  CLI's. ULTRACODE on (the CLAUDE CODE tab only: the other has no tools)
  lets Claude run workflows of many agents at once, at whatever effort,
  the way `/effort ultracode` does in a terminal; the key then begins
  ULTRA ·. It goes with each turn (and changes over at once during one),
  and is kept like the model. Turned off while agents are at work, it asks
  ARE YOU SURE? first, as the stop key does. Claude Code offers it only with dynamic
  workflows turned on and a model that has it, which the plate asks the
  CLI (nothing spent) when the list is opened or a model picked. When it
  can't be had the row says so and it can't be turned on; if it was on
  already, the key leaves ULTRA off and the row reads "asked for, not to
  be had here".
- The **mode** key is Claude Code's permission mode, picked from its
  menu: MANUAL (it asks leave, as above), AUTO (Claude Code's own auto
  mode decides what needs asking), EDITS (file edits go through unasked;
  commands are still asked), PLAN (it only plans, and asks leave to leave
  the plan). Pressed during a turn, it changes over at once.
- A **switch** of the model, the mode or ULTRACODE is said on the
  conversation once it took effect, in a small row: SWITCHED TO MODEL
  OPUS, SWITCHED TO AUTO MODE, ULTRACODE ON. With nothing running that is
  as you pick it, and the next message goes with it. During a turn (or
  with agents still at work) the Claude that is up is asked to change
  over there and then, and the row comes when it has; if it won't, the row
  says so and why, and the mode key goes back to the mode it is in.
  Several picked one after another leave one row, on the last. The rows
  are only for you: Claude doesn't read them.
- The **microphone** starts dictation; press it again (or Ctrl+D) and what
  you said is typed in where the cursor is. The sound is recorded with
  `parecord` and written out on this machine by `assistant.dictation`, by
  default [whisper.cpp](https://github.com/ggml-org/whisper.cpp)'s
  `whisper-cli` with the model at
  `~/.local/share/whisper/ggml-base.en.bin`, which you fetch yourself
  (`whisper-cpp-download-ggml-model base.en`); nothing is sent anywhere.

**/btw and a question** asks Claude something beside the conversation:
"/btw what does that flag do?", typed and sent like a message. Claude
answers from what has been said so far, using no tools, on a card headed BY
THE WAY at the foot of the conversation. Neither the question nor the
answer goes into the conversation, and a turn under way carries on: the
answer comes in the middle of it. With nothing under way a Claude is started
for the question alone, which takes a second or two longer. While the card is
up, another /btw asks more, and Claude knows what was asked before it; one at
a time (sent too soon, it stays in the box). The card stands over the last
lines of the conversation until **Escape** or its ✕ puts it away; a long
answer scrolls in it, and the key at its top copies the answer. **/btw**
alone brings the last card back, and a new question after it was put away
starts afresh. What is attached stays for your next message. Each tab has a
card of its own; a new conversation clears it, and it is not kept over a
restart of the shell.

A workflow at work has a line of its own under the status line, on the
plate and in the window alike (three at most, then +2 MORE · AGENTS for
the rest): its name (the pointer on it says which stage it is in), a rod
that fills as its phases go by, the tokens all its agents have spent so far (41.2K TOK,
then 412K TOK, 1.24M TOK), and about how long it has left, ABOUT 4 MIN
LEFT or UNDER A MINUTE LEFT. Claude Code says how far a workflow has got, but not how
long it will take, so the time is the panel's own guess: the time so
far, spread over the share done, as if the rest goes at the same pace.
It reads ESTIMATING until an agent is through, five seconds have gone
and a phase's worth is done (or a quarter of it all, with fewer than
four phases); between steps it counts down, and at each step it moves
only half way to the new figure, so one quick or slow agent does not
throw it about. Run out with the workflow still at work, it reads PAST
ITS ESTIMATE until the next step makes it again. Take it as rough: each
phase counts the same however long it takes, a phase's agents are only
known once it begins, and an agent can work for minutes without a word.
A phase whose agents come one at a time gives no time at all (how many
more will come is anyone's guess), only how many of its agents so far
are through (2/3 AGENTS DONE). A workflow whose script declares no
phases (or a long run Claude Code no longer lists in full) gets no rod
and no time: a light sweeps along the track, beside that count; so does
any workflow until Claude Code first says how far it has got, beside
how long it has run (RUNNING 0:03). With animation off
(`appearance.animationSpeed` 0) the track stands dimly lit instead. The
line goes when the workflow is done, fails or is stopped, or when Claude
Code exits. In the agents list a workflow's row also has the stage it
is in while it runs, and how many of its agents are through.

The tabs stand between square keys as tall as they are, each with a large
glyph and its name in a tip: on the left the [editor's](#the-bench) (a
page with a pencil), on the right the past conversations (a clock) and a
new conversation (a balloon with a plus; grey while this one is empty).
The two on the right are for the tab on show.

The header has the lock key (on the plate) left of ASSISTANT, and on the
right only a small arrow, the more key. The arrow (or Ctrl+O) drops a
small plate of keys under it with the rest: FOCUS MODE on a Claude Code
tab, and INTO A WINDOW (ONTO THE PLATE in the window). Up and Down (or
Tab) go from key to key, Enter or Space presses the ringed one, and
Escape, the arrow again or a click anywhere else puts the plate up and
does nothing else: the assistant stays where it is.

The clock key right of the tabs (Ctrl+H) lists the tab's past conversations:
starting a new one (the key beside it, Ctrl+N) puts the one on the plate
away there, picking one brings it back to carry on, and the bin on a row
forgets it. The code tabs share one history: each row says which tab it
was on, and any code tab can take any of them back. The last 40 are kept
for CLAUDE, and 40 for the code tabs. A conversation put away is
listed by its first message at first, after the name you gave it if it
has one, then by a few words from Claude on
what it was about: one short turn of `assistant.nameModel` (Haiku by
default) on your account, with no tools. `""` keeps the first message.

The history also lists the conversations Claude Code keeps itself, so
one had in a terminal, in VS Code or on your other laptop (with
`~/.claude/projects` synced between them, by Syncthing say) is there
too: a transcript each under `~/.claude/projects` (`$CLAUDE_CONFIG_DIR`
if set), newest first by when the file last changed, titled by the name
it was given (`/rename`) or Claude Code's own few words on it when those
are near the start or the end of the file, else by your first message,
after the name you gave its tab if it has one, with where
it was had and its folder under it. The CLAUDE tab lists those of its own
folder (on any machine), the code tabs every other; one the panel put
away is listed once, by the panel's name for it, at the time it was put
away or, carried on elsewhere since, at the time it last was; and one
open on a tab is not listed. Left out: Syncthing's conflict copies (`*.sync-conflict-*`),
the transcripts of subagents, a session that was only a slash command
(`/config`), and scratch folders under `/tmp`. They are looked for only
while the list is on show (each time it is), reading no more than the
first and last parts of each file, and at most `assistant.outsideSessions` (40;
`0` lists only the panel's own). Picking one reads its transcript then:
what is on the plate is put away, the conversation is shown as the
transcript has it (the last 300 rows: what was said, each tool and how it
went, a note where it was compacted; no pictures), a code tab goes to the
folder it was had in, and the next message goes on with its session
(`claude --resume`). Under `~/.claude/projects` the shell only ever
writes the names you give (above), never in a transcript:
the bin on such a row only leaves it out of the list from then on (the
sessions binned are kept in `assistant-archive.json`, and a conversation
the panel put away that is binned stays out too). As with `assistant
resume`, leave a `claude` still at work on that session elsewhere first.

A conversation carried on elsewhere (in a terminal, or on the other laptop
once its transcript is synced here) is filled in: what was said there comes
in at the end of the tab's, under a note that says where it is from. It is
looked for as the shell starts, as the tab comes on show, as the transcript
changes while the tab is on show and idle, and as one put away is taken
back; never while a turn runs (it comes in after it). What the tab has of
its own stays, as do what is typed and what waits to be sent, and where its
last message is not in the transcript the note says so. A restart brings
back the last 300 rows, so where more was said elsewhere than fits there
under the note and the last twenty rows over it, only the end of it is
shown, and the note says that too: the transcript has the rest. (It is read
from the last 64 MB of the file at most; where that does not reach back to
the tab's last message, the note says it could not be told whether that is
in it.) Scrolled up, you stay at what you were reading.

The past conversations have a file of their own,
`~/.local/state/criticality/assistant-archive.json`, written only when
one is put away, taken back, forgotten or named, so the shell's save at
each turn stays as quick with 40 of them as with none. A state file from
before keeps them in `assistant.json`: they move over at the first start.
Edited by another program, the file is taken as it is. One that can't be
read (garbled, half written) is never written over: the history shows
what `assistant.json` still had, a toast says so, and putting a
conversation away (a new one, closing a tab, taking one back) is refused
with the conversation left where it is, as is forgetting one, until the
file is mended (or holds `{}` to start afresh). One that reads but can't
be written (no room, no permission) loses nothing: what was put away
meanwhile is kept in `assistant.json` too, and taken from there at the
next start, until the file is written.

Type and press Enter; Shift+Enter starts a new line. After a reply, what
Claude Code thinks you may say next stands dim in the empty box
(`assistant.suggestions`; from a conversation's second reply on, on
Claude's own tabs): Tab puts it in the box, to send or change, and typing
anything else leaves it. It is a small request more of your plan for each
reply. What is typed is each
tab's own: go to another tab and it waits where you left it, and sent into
its window or back onto the plate, the assistant takes every tab's along.
The reply is written
out as it comes, code on glass with a key to copy it (coloured by the
language its fence names: Rust, Python, JavaScript and TypeScript, QML,
C and C++, Go, Java and its kin, Lua, Nix, shell, SQL, JSON, YAML, TOML,
HTML and XML, CSS and diffs; a `text` block, or `txt`, `plain`,
`plaintext`, `output` or `log`, or one whose fence names no language, is
shown as written, uncoloured; any other name gets strings, numbers, comments
and the common keywords), and a key on each
message (under the pointer) copies the whole of it. Under the last
reply, once it is in, there is a little more room and a row of small
keys: COPY puts on the clipboard every message headed CLAUDE since your
last message, in order and a blank line between them (not the ones
headed CLAUDE · UPDATE, its word on how the work went, nor the tools'
calls and what they gave back), and RETRY sends
that message again for another reply, after the one there is (what was
attached to it is not sent again, and Claude sees its first answer: the
CLI has no way to take a reply back). There are no thumbs up or down:
Claude Code has no documented way to rate one reply from outside its own
terminal screen (its `/feedback` sends a report with the whole session,
which is not a rating). Links open in the
browser or the [link window](#web-links-and-the-link-window); pictures in a reply are shown as links and never fetched, and
HTML in a reply is shown as written (Qt's own parser is asked what is a
picture, and takes no HTML: a reply cannot talk its way round that).

Paths in a reply are links too, once the shell has found them there: an
absolute path, a `~/` one, or (on a Claude Code tab) one relative to the
tab's folder, with a line or without (`src/foo.cpp:42`). A click opens the
file in the desktop's own app (in the shell's editor instead with
`editor.openText`), and a text file given a line in the shell's editor at that line, on the
bench if the editor is there; a folder opens in the file manager (the
one [`files.folders`](#where-folders-open) says). A path that is not there stays words,
and is looked for again a few seconds later while it is on screen: a file
Claude makes after naming it becomes a link. Inline
code that is a path is a link, and so is a block of code that is nothing
but one; a path among other code is not. A link Claude wrote to a path
(`[foo](src/foo.cpp#L3)`) opens the same way. The pointer on any link shows
where it leads, whole. Whether a path is there is asked off the GUI thread
(so a mount that has stopped answering holds up nothing on screen) and
kept a while: the same path again asks nothing. `assistant.fileLinks`
turns this off.

A web address in a message of your own is a link too, underlined where it
stands; the text stays as you typed it.

A right click on a link brings up its menu: **Open** (what a click does),
for a web page **Open in the link window** (or **in the default browser**,
where a click goes to the link window),
**Open with…**, the same list as [Fuel handling](#fuel-handling)'s (for a
web page the browsers first), and **Copy link** or **Copy path**. A path
also has **Show in the file manager**, and, where it suits, **Open in the
shell's editor** (text, a folder) and **Open in the shell's reader**
(Markdown) or **PDF reader**. Nothing in it runs a file, a script
included.

| Key | Does |
|---|---|
| Enter | Send (or, while leave is asked and nothing is typed, ALLOW) |
| Shift+Enter | A new line |
| Tab | With the box empty and a suggestion in it, puts the suggestion in the box |
| Escape | KEEP WORKING while ARE YOU SURE? is asked; put a list away; REFUSE while leave is asked; else clear what is typed, then put the plate away (the window stays) |
| Ctrl+C | Stop the reply (with nothing selected); with agents at work it asks first, and a second Ctrl+C is the yes |
| Ctrl+N | Start a new conversation on this tab (this one is kept in the history) |
| Ctrl+H | The past conversations (on a desk, the search line over them) |
| Ctrl+O | The header's more key: its plate of keys (FOCUS MODE, the other place) |
| Ctrl+B | On a desk: fold the left column to a rail, or out again |
| Ctrl+M | In a low window: the menu of keys, up or down |
| Ctrl+V | Paste: a picture or copied files as attachments, words as words |
| Ctrl+D | Dictate; again to stop and have it typed in |
| Ctrl+Tab | The next tab (CLAUDE, then each code tab open, round again) |
| Ctrl+Shift+Tab | The tab before |
| Page Up / Page Down | Scroll the conversation |

The lock key, left of ASSISTANT in the header, keeps the plate out, as on the calculator: a
click elsewhere then only takes the keyboard away. A plate that is out when
the shell restarts (an update, a crash) is out again at once on the same
screen, on its tab, locked or not as it was. Conversations are kept
across restarts
(`~/.local/state/criticality/assistant.json`, with what is under way and
what is unread in `assistant-live.json` beside it, the past
conversations in `assistant-archive.json`, and Claude Code's own
sessions), and a turn runs as one `claude -p` process that is gone when
its reply is in (or, with agents in the background, when they are done
and Claude has read their reports), so nothing idles in between.

### Codex and open models

A tab can have another than Claude answer it:

| Engine | Who | What it needs |
|---|---|---|
| `claude` | Claude, as everything above says | Claude Code, signed in |
| `codex` | OpenAI's models | the [Codex CLI](https://github.com/openai/codex) (`codex`), signed in with `codex login` in a terminal |
| `local` | an open model (Qwen, GLM, gpt-oss, ...) on this machine or another of yours | a server that speaks Anthropic's `/v1/messages`, and Claude Code, which it is run through (no Claude account) |

`assistant.engine` is who answers on the talking tab and
`assistant.codeEngine` on the tabs with tools; both are in the settings
window (Assistant). One tab alone changes over at the head of its **model**
menu (ENGINE), with `/engine codex`, or by `crit-shell ipc call assistant
engine <tab> <engine>`, and keeps that until you pick what the setting says
again.

A conversation stays with whoever it was begun with. So picking another
engine on a tab with something said puts that conversation away, as a new
one does, and the tab begins empty; it can't be picked while the tab is at
work. A changed setting is for a tab's next conversation. Taken back from
the past ones, a conversation goes on with its own engine, whatever the tab
had; in that list a row says CODEX or LOCAL where it is not Claude's.

The tabs are named for who is on them: CODEX CHAT, CODEX, CODEX 2; LOCAL,
LOCAL CODE, LOCAL CODE 2. Asking leave, the permission modes, queued
messages, attached files, the tabs' folders, passing a reply on and turns
that outlive the shell are the same with each. The model menu lists the
engine's own models, and each engine's model and effort are kept apart on a
tab. What only Claude has is not there with the others: the plan's figures,
ULTRACODE, and the past conversations Claude Code keeps itself.

**Codex.** `assistant.codexCommand` is the CLI, `assistant.codexModel` and
`assistant.codexCodeModel` the models ("default" is Codex's own). The efforts
are those the model picked has. On the talking tab it has no tools, whatever
`~/.codex/config.toml` gives it elsewhere. It has no slash commands here, no
agents to list and no `/btw` (the card says so), takes no PDF on the talking
tab, and a conversation put away keeps its first message as its name. (Your
own `~/.codex/AGENTS.md` is read on both kinds of tab: Codex has no setting to
leave it out.)

Its commands run in Codex's sandbox, which lets them write in the tab's
folder and the temporary ones and keeps them off the network. In manual mode
and with edits accepted it asks before a command; in auto mode only before one
that is to run outside that sandbox. Such a one is asked for as BASH OUTSIDE
THE SANDBOX, in any mode, with Codex's reason, if it gives one, under the
command. Where that can't be told for sure (OpenAI's newer models run commands
from within scripts of their own, and one of those can be too involved to read)
the card says BASH, MAYBE OUTSIDE THE SANDBOX: take it as one that is. ALWAYS given to BASH covers
neither. A command that is to run in another folder than the tab's is shown
with a `cd` to it at its head.

With edits accepted, two kinds of change are still asked about, in every mode
by a name of their own that ALWAYS for an ordinary change does not cover: EDIT
OUTSIDE THE FOLDER, and EDIT IN A GUARDED PLACE, which is what can run
something later or let somebody in: `.git`, `.claude`, `.mcp.json`, `.vscode`,
`.husky`, `.ssh`, `.config`, the shells' startup files and their like, and on a
tab whose folder is your home directory everything hidden in it.

The tools of your MCP servers are asked for by name, but for a server (or
tool) your own `~/.codex/config.toml` approves of beforehand
(`default_tools_approval_mode = "approve"`): Codex runs those unasked, in plan
mode too. Refused a command, Codex often ends its turn there, with nothing
more said.

A conversation Codex can't open for now, its configuration broken say, is
kept: the note says what is wrong, and the next message after that is put
right goes on with it.

**An open model.** Start a server and give its address as
`assistant.localUrl` (`http://127.0.0.1:8080` as it comes), for example:

```sh
llama-server -m model.gguf --jinja -c 32768 --port 8080
ollama serve          # then assistant.localUrl = "http://127.0.0.1:11434"
```

`assistant.localModel` and `assistant.localCodeModel` name a model as the
server lists it; empty is the first it lists. With no server there, an empty
conversation says so and how to start one, and a message sent fails with the
same words. A server that wants a key gets it from a file you name in
`assistant.localKeyFile` (the file, never the key itself: `shell.json` is
often in a repository others can read). On a tab with tools the model has the
six in `assistant.localTools`; that is a prompt of about 5,000 tokens, and
Claude Code's whole list (`[]`) one of about 13,000, so give the server a
context to match (`-c`; 32,000 or more is comfortable, 8,000 soon full). A
long conversation is summed up before it outgrows that context, if the server
says how large it is in its list of models (llama-server and vLLM do; Ollama
does not, so begin a new conversation there in good time). There
is no effort to pick, and AGENTS is grey unless `Agent` is among the tools.

Nothing of it goes to Anthropic: Claude Code runs with a configuration of its
own there (`~/.local/state/criticality/assistant/local`), without your
sign-in, settings, skills or any key in the environment, it does not ask
Anthropic about the pages it reads, and a conversation put away is named by
the open model itself. (Go back to a shell from before there were engines, and
that one takes every conversation it finds for Claude's: it begins a new
session for its next message, but sends the text to `assistant.nameModel` for
a name when it is put away. Empty that setting first if that matters.)

### A turn outlives the shell

That `claude` is not the shell's child (`assistant.detached`, on by
default). A small host of the shell's own (`services/assistant-host.py`)
starts it apart from the shell: in a systemd scope of its own under your
user manager, `criticality-assistant-chat-<id>.scope`,
`criticality-assistant-code-<id>.scope` (`codeb` and so on for the other
code tabs), with the shell's environment,
directory and umask as they are; where no user manager can be asked, as a
daemon in a session of its own. The host writes every line Claude prints
to a journal in `$XDG_RUNTIME_DIR/criticality/assistant` (yours alone to
read), and the shell reads the journal.

So the shell can be restarted, can crash, or can be rebuilt and switched
to (a `nixos-rebuild switch` or a Home Manager switch included) while
Claude works, also when the restart is one Claude was asked for from the
plate. Claude never notices. The shell that comes up finds the job, takes
the conversation back to where it stood when the job began, and reads the
journal from its first line, so it ends up as if it had never gone:

- the reply so far, the tools used and how each came out, and the rest of
  the reply as it arrives;
- the agents, also the ones at work in the background after the reply,
  and their report when they are done;
- leave that was being asked: it is asked again and can be given. Leave
  already given or refused is not asked twice, and ALWAYS still holds;
- messages that were waiting their turn (QUEUED), and one sent in the
  moment Claude was leaving;
- a message sent in the last instant before the shell went, which had not
  reached Claude: it is QUEUED again, and sent once Claude has finished
  and left. That can take a while with agents at work in the background:
  the shell waits until it is certain that Claude did not get it after
  all, so that nothing is sent twice. One with a large picture (over
  about 190 kB) is not kept whole on disk: the conversation then says
  "may not have been sent", with its words, for you to look and send it
  again. The same is said of any message where the shell could not read
  the job's journal to its end, or it was stopped before it had;
- a reply that finished while no shell was there: it is on the
  conversation, as a new message with its notification;
- what was unread: a reply you had not looked at is still a new message,
  job or no job, and one you had read stays read.

The notifications of the shell that went are gone with it (the shell
keeps them itself). So the shell that comes back posts one of its own for
what is still open: leave being asked, or a reply not read yet. A
conversation comes back with its last 300 rows, as after any restart: of
a job that wrote more than that while the shell was away, the last 300.
Catching up takes a moment for a long job: about a second for 800 rows,
two and a half for 4 000, six for 16 000 (a journal of 54 MB), as
measured in the test rig.

A shell of a newer build takes up a job an older build's host is keeping:
the two speak a small versioned protocol, and the old build's files stay
in the Nix store while the host runs (a running program holds them from
the garbage collector).

What does not come back:

- **A logout or a reboot.** The user manager stops the scope and Claude
  with it, and the journal is in `$XDG_RUNTIME_DIR`, which goes too. So
  does a host that is killed outright (`kill -9`, the out-of-memory
  killer): Claude is told to go with it. The shell then says "the turn
  under way when the shell went did not outlive it" and keeps the
  conversation as it was last written down: up to the last reply that
  finished, with your last message. A message Claude had not taken up yet
  is noted as not sent.
- **A journal that cannot be written** (the runtime directory is full).
  The host tries again for ten seconds while Claude waits, then stops
  Claude and gives the job up; the conversation says why.
- **What was only on the plate**: words typed and not sent, files attached
  and not sent, a dictation under way.
- **The agents list of earlier turns**, as before.
- Where the host is a daemon and not a scope (no user manager, or
  `systemd-run` fails or is not to be found) and the shell runs in a
  systemd unit, a restart of that unit stops the host with everything
  else in it. With a user manager there the shell's log says so when it
  happens: "claude's host has no unit of its own".
- **A turn begun as the shell's child**: by a shell from before this, or
  with `assistant.detached` off. So the restart that first brings this
  in still ends the turn under way.

The journal is in memory (`$XDG_RUNTIME_DIR` is a tmpfs): a very long job
with a great deal of output takes that much of it until the shell has
read the job to its end.

STOP on the plate, and a new conversation, end the job for good: Claude,
every program it started that is still its descendant (the shells of its
tools too, each of which the CLI puts in a session of its own), what is
left of its session, and the host. They are asked to go and given two
seconds. A program that made itself a daemon is no descendant of Claude's
any more and is left alone: a shell that Claude restarted from the code
tab is one. Claude leaving by itself ends nothing it started, as before.

The bar and the frame are drawn by the thread that reads the journal and
keeps the conversations. When one piece of that work holds it for more
than 50 ms, the shell's log has a line that says so, how long and at
what, with none of the conversation's words ("held the shell 120 ms:
catching up (code)"):

```sh
grep "held the shell" "$(crit-shell ipc call log path)"
```

To see what is running, and to stop a job that no shell is looking after:

```sh
crit-shell ipc call assistant jobs            # code-mb2x9k3f1a  running  since 2026-12-22 10:52  this shell's  criticality-assistant-code-mb2x9k3f1a.scope
crit-shell ipc call assistant stopJob code    # that tab's job (codeb, ... for the others); or the name from the list, or all
systemctl --user list-units 'criticality-assistant-*'   # the scopes, as systemd sees them
```

`assistant jobs` is what says whether a job runs. A scope stays listed
for as long as anything Claude started still runs in it, long after its
job is over: a build daemon, a tmux server, and the shell itself after
Claude restarted it from the code tab (`crit-shell-restart` starts the new
shell where it was called, so in the job's scope, with Claude's
environment). `systemctl --user stop` of such a scope stops those programs
too, the shell among them. Look at what is in one before you stop it:
`systemd-cgls --user-unit criticality-assistant-code-<id>.scope`.

A job listed as `stray` belongs to no conversation of this shell (its
state file was lost, say). A new turn on a tab stops any other job of that
tab, and what is left of a finished job nobody came back for is cleared
by the first job started a week or more after it.

`assistant.detached: false` runs Claude as the shell's own child, as it
was: it stops when the shell does and the turn is lost. The shell also
falls back to that, with a line in its log, when no host can be started.

A question can be put from a script or a keybind:

```sh
crit-shell ipc call assistant ask "what does EAGAIN mean?"
crit-shell ipc call assistant askCode "why did the last nixos-rebuild fail?"
crit-shell ipc call assistant attach ~/Pictures/shot.png   # with the next message; attachCode for the first code tab
crit-shell ipc call assistant dictate                      # start, or stop and type it in
```

Each brings the plate out, or the assistant's window to you when that is
open. The Claude Code tabs can be worked the same way, by their keys
(`code`, then `codeb` to `codee`):

```sh
crit-shell ipc call assistant tabs                  # the tabs open: key, name, what it is doing, folder
crit-shell ipc call assistant folder codeb ~/Dev/project   # the folder it works in; "" for the setting's
crit-shell ipc call assistant rename codeb "Shell work"    # a name of your own for it; "" for its number again
crit-shell ipc call assistant newTab                # another code tab, the plate out on it; says its key
crit-shell ipc call assistant askTab codeb "run the tests"
crit-shell ipc call assistant tab codeb             # the plate on that tab
crit-shell ipc call assistant engine codeb codex    # who answers there: claude, codex or local; begins a new conversation
crit-shell ipc call assistant closeTab codeb        # only while it is idle; says closed, or why not
```

`assistant.model` and `assistant.codeModel` are each tab's model while the
model key is on "default" (`sonnet`, `opus`, `haiku`, or a full name);
empty leaves it to the CLI.

The key left of the tabs, a page with a pencil (there on every tab, locked
or not, lit teal while it is out), slides the text editor out from under
the plate: the [procedures bench](#the-bench), a little lower than the
plate and about two thirds of the way across the rest of the screen;
`editor.bench` takes the key away.
The bench goes back in with the plate, and a click on the plate gives the
keys back to the box to type in.

### From another machine

`crit-remote` is the assistant of the shell on another machine, in a
terminal here, over ssh. Name the machine once, as `ssh` knows it:

```json
{ "assistant": { "remoteHost": "desktop" } }
```

```sh
crit-remote                   # the tab there that wants you, or the one shown last
crit-remote codeb             # that tab
crit-remote --tabs            # the tabs open there and what each is doing
crit-remote --host laptop     # another machine than the setting's
```

The last few rows of the conversation come first, then the rest as it is
said: a reply once it is whole, a tool's call as a line, and a word more if
it fails. What you type is sent to the tab, and while a turn is under way
Claude takes it up at its next step, as on the plate; Alt+Enter makes a new
line. The line at the bottom says which tab it is and what it is doing, and
which others want you. The screen over there stays as it is: no plate comes
out.

When leave is asked, all that it is asked for is shown (a long part cut
after 24 lines, with a word on how much more there is; `/ask` shows it
whole). `/yes` and `/no` answer it, `/always` gives leave for that tool from
then on in that conversation. An answer goes to what you were shown: if that
was answered over there meanwhile and something else is being asked, nothing
is given and it says so.

`/tabs` lists the tabs, `/tab codeb` goes to one, `/help` has the list,
`/quit` or Ctrl+D leaves, and so does Ctrl+C twice on an empty line (one
Ctrl+C clears what is typed); whatever runs there carries on. Any other word
with a slash is a command for Claude.

Both machines need this version of the shell, running (after a rebuild,
`crit-shell-restart` there; a turn outlives it), and ssh has to let you in
from here. If your key has a passphrase it is asked for first. Whoever can
log in there as you can answer for you: the calls it uses, `assistant
follow`, `askFile` and `answer`, are open to every program of yours, as the
rest of the shell's IPC is.

### In a window of its own

The assistant also stands in a window, for a conversation you want beside
your work rather than over it: the same tabs, the same conversations
(what is said in one place is there in the other), the same keys. Open it
with INTO A WINDOW, behind the more key in the plate's header (the plate goes away,
and what you were typing goes with you), `:assistant` in the launcher, the
ASSISTANT key on the [apparatus rack](#apparatus-rack), the global shortcut
`criticality:assistantWindow` (no key by default: `keys = { assistantWindow
= "SUPER + SHIFT + C" }` in the shell's Hyprland module binds one), or IPC:

```sh
crit-shell ipc call assistant-window toggle   # or open, close, chat, code
```

It is a normal window, tiled as it opens or floating with `windows.tile`
off ([Hyprland](#hyprland)): move it, size it, float or tile it, pin it or
send it to another workspace as any other. There is one of it,
and it follows you as every [window of an app](#windows-of-the-apps) does:
asked for
while it is open on another workspace, it comes to the one in front of you
and takes the keyboard; its key and `toggle` put it away only once it is in
front of you (and with a reply waiting on another tab they go over to
that tab instead). `chat` and `code` turn it to that tab, `tab KEY` to
any tab open.

**Wide, it is a desk** (from about 730 px at the usual text size; a low
window from about 930). The plate's layout is made for a narrow strip; a
window with the room is laid out for it instead:

- **The left column** has NEW CONVERSATION; the tabs open, each with what
  it is doing (a pencil, a folder key and a bin with the pointer on it, as
  on the list of tabs) and a line to open another; the tab's past
  conversations under the day each was had on, with a search line over
  them (Ctrl+H goes to it: type, Down and Up, Enter takes the one ringed
  or the first, Escape goes back; a pointer that rests on one a moment has
  its whole title, where it was had and when); and at its foot the plan's use, on
  rods. In a window too low for that list, a line PAST CONVERSATIONS
  stands for it and brings it up in the conversation's place (so does
  Ctrl+H), and the tabs scroll if they must. The column's fold key, or
  **Ctrl+B**, folds it to a rail of small keys with the same in reach. A
  window too narrow for the column has the rail by itself, and so has one
  with the editor out beside the conversation. Were you typing in the
  column as it goes, the keys are back in the box, and a tab's name half
  typed is there again with the column.
- **The middle** is the conversation, no wider than `assistant.measure`,
  under a line with the tab, its folder (press it to pick another) and
  the keys FOCUS, EDITOR and PLATE. The box is as wide as the words over
  it and is one piece, with its keys along its foot at their own width.
- **The right column**, UNDER WAY, is there from about 1,210 px on a
  Claude Code tab: the workflows at work, each with its stage, rod,
  tokens and time left; the agents, whose eye keys go to the call that
  set each going; and the files Claude has changed in this conversation,
  the last changed first, with how many times (a press opens one, a right
  click has a link's menu). Its fold key puts it away, and a key by the
  edge it went to, UNDER WAY after PLATE with how many agents are at work,
  brings it back. The AGENTS key brings it out too, and with it out goes
  to the agents in it and lights their heading a moment (AGENTS NONE YET
  where Claude has sent none); in a window with no room for
  the column, that key raises the agents' plate as ever.

What you fold stays folded, through a restart too. Dragged from one
layout to the other the window keeps the line you were reading, what you
had typed, what was selected and the list that was up, and the change has
some give, so a window's edge held at that width does not throw it back
and forth. The plate keeps its own layout however wide you make it.

**Low** (tiled with another window over or under it), most of the
height is for reading: the tabs go up into the header where they fit, one
workflow has a line, with how many more there are beside the status, and
the row of keys over the box is gone. In its place is one key at the left
of the box, a chevron to the right. Press it (or **Ctrl+M**) and it turns
up, with a menu over the conversation: ATTACH, COMMANDS, AGENTS, MODEL,
EFFORT, MODE and DICTATE as words, left to right, the last few with what
they are at now. One with something to choose from turns the menu into
its choices, with BACK at the top left. The arrows and Tab go along it,
Enter presses, Escape goes back a page and then puts the menu down, as do
the chevron and a press anywhere else. In a mode that is not MANUAL, the
mode's name stands in its colour on the status line (AUTO in red) and the
chevron has a lit strip, so it is seen with the menu down; a press on the
name goes to the modes. The plate has the same menu while it is that low.

PLATE on a desk, or ONTO THE PLATE behind the more key in its header,
where the plate has the one that sent it out, sends it back: the plate comes out on the same tab with what you were typing, and
the window shuts (it stays where no plate can come out: over a fullscreen
window). Either way the conversation stays on the words you were reading:
the line at the top of the one is at the top of the other, however wide
each is, and stays there while a reply comes in below, until you scroll.
Read at its end, it stays at its end. Each tab keeps its own place, also
when you shut the one and open the other by its key. Escape does what it does on the plate but never shuts the window.
It has no lock key, being a window, and its editor's key (EDITOR on a wide one) lays the editor
[beside the conversation](#in-the-assistants-window) and not on the
plate's bench.

The plate's own slot, key, shortcut and `assistant toggle` still work the
plate, and the two can be up at once. What is about a conversation rather
than about one of the two goes to the window while it is open, and brings
it to you: a question put with `assistant ask`, a file attached, dictation,
a notification clicked. With both up, what is dictated is typed into
whichever of the two last had the keyboard.

A conversation showing in the window is looked at, so a reply there is no
new message, while the window is where you can see it: on a workspace that
is showing, or pinned, and not under another window gone fullscreen. With
the window on some other workspace, or behind a fullscreen one, the reply
waits like any other (the orange slot, NEW MESSAGE, the notification) and
is read once you come to it.

The first time in a login session the window floats (it opens
floating), it is the size of an iPhone 16 Pro Max's screen: 440 x 956, in
the screen's logical pixels, whatever the shell's UI scale. On a screen
too short for that, it is held to what the bar and the frame leave, in
the same portrait shape. From then on it opens at the size you last gave
it, as the other windows do: tiled and floated again, Hyprland puts it
back at the size it last floated at, and shut while tiled it opens at that
size again. Restarting the shell does not start a new session, so the
size you gave holds through an update or a crash. Logging out does: in
the next session it is a phone's size again, whatever size you left it
at, while every other window but the shift log's (a clipboard's
again) keeps the size you gave it from one session to the next. (A
session is told by a file in `$XDG_RUNTIME_DIR`, which the system makes
anew at each login, holding the Hyprland instance's name, so a new
Hyprland is a new session too, in which no window left open under the
one before comes back.)
One you never resized keeps to a phone's size, and so
fits a changed screen. Open
when the shell restarts
(an update, a crash), it is open again on its tab, as
[every window is](#windows-after-a-restart) (this one with
`windows.comeBack` off too), and on Hyprland
it goes back where it was: its workspace, its place if it floated or back
among the tiles if it didn't, pinned if it was. With a Lua config it maps
there: just before it puts the window up, the shell makes a window rule
over `hyprctl eval` for the shell's own window of that title, and turns it
off once Hyprland lists the window. So it does not show floating in the
middle of the screen in front of you for a moment first (which
`hypr/criticality.lua`'s rule for the shell's windows does to every new
one), and one left on another workspace never shows on yours. A window of
another program with that title is not touched. If Hyprland takes more
than a second to make the rule, the window is put up without it, and sent
back once it is listed. With a hyprland.conf the
window still comes up floating in front of you, and is sent back a moment
later. Hyprland says nothing of a window dragged about, so where it is
gets asked when it is floated, tiled, pinned, sent to a workspace or let
go of, and every few seconds while it has the keyboard: one moved a moment
before the shell went may come back where it was just before. A place that is on no screen any more is not
gone back to.

## Document control (Markdown reader)

DOCUMENT CONTROL (MARKDOWN READER on the apparatus rack, `:md` in the launcher) is
a bare reader for Markdown files. The page is laid out by the same
renderer as the assistant's replies (`components/Markdown.qml`): headings,
lists, emphasis, links (only http and https ones open, as any
[web link](#web-links-and-the-link-window)),
and fenced code on the display glass in its language's colours, with a
key to copy it.

Unlike the assistant, the reader takes the common HTML a README carries
as what it means, since the file is your own:

- `<b>`/`<strong>`, `<i>`/`<em>`, `<u>`, `<s>`/`<del>`, `<code>`, `<kbd>`,
  `<sup>`, `<sub>`, `<a href>` and `<br>`; `<h1>` to `<h6>`, `<p>`,
  `<div>` and `<center>` with `align="center"`, `right` or `justify`;
  `<blockquote>`, `<hr>`, and a `<table>` of `<tr>`, `<th>` and `<td>`
  (one with anything outside its cells keeps its words, without the
  table). `<details>` is shown open, its `<summary>` in bold under a ▾.
  HTML comments are hidden.
- Pictures (`<img src>` and Markdown's `![alt](path)`) are drawn from
  files on this machine: a path from the Markdown file's folder, one
  starting with `/`, or a `file://` URL. Only a regular file of at most
  16 MiB and 8192 pixels a side, in PNG, JPEG, GIF, WebP or BMP, read at
  most 2048 pixels a side. One on the web, a missing file or an SVG shows
  its alt text instead (a link when its address is http or https):
  nothing is fetched. A page draws at most 64 pictures, and 8192 by 8192
  pixels of them in all (counted at each file's own size), the first in
  the file first; the rest show their alt text, so a file of hundreds of
  pictures still opens at once.
- Anything else (`<script>`, `<style>`, `<svg>`, `<iframe>`, a tag this
  does not know) is shown as written, and so is a tag inside code. A tag
  left open where that means nothing (`<b>` with no `</b>`) is shown as
  written too; `<p>`, `<td>` and `<tr>` may go unclosed. Nothing in the
  file is ever run.
- HTML is read a paragraph at a time: a `<div align="center">` around a
  fenced code block centres what is on each side of the code, not the
  code.

- **EDIT** (Ctrl+E) swaps the page for its plain text in a box on the
  glass; **READ** (Ctrl+E again) swaps back and lays out what you typed,
  saved or not. The header's lamp and line go amber with UNSAVED while
  what is here differs from the file.
- **SAVE** (Ctrl+S) writes it to the file, whole. A file that is not
  there yet (NEW FILE on the header) is made by the first save.
  **REVERT** drops what you typed for the file's own text.
- The boxes of a task list (`- [ ] rods in`) are pressed on the page to
  tick and clear them. It is typing as any other: the `x` goes between the
  brackets in the text, the header says UNSAVED, and SAVE writes it.
- When the file was changed elsewhere since you began, the header says so,
  and SAVE stops once: pressed again it writes over that change, and
  REVERT takes it.
- What you typed is kept until one of those two: through READ and EDIT,
  through the window shut and opened again (not through a restart of the
  shell), and when the file is changed elsewhere, which is read again
  only for the comparison. Another file asked for meanwhile (the path
  line, Open with, the IPC call) is not opened: the header says UNSAVED:
  SAVE OR REVERT BEFORE ANOTHER FILE.
- The line under the header is the file's path: pick another with the
  folder key beside it ([file picker](#file-picker)), or type one and press
  Enter to open it (`~` is your home folder, and a path that does not
  start with `/` is taken from there). Only Enter opens: a path half
  typed waits, marked amber at its end, and Escape takes it back.
- From Fuel handling: **Open with…** on a `.md` or `.markdown` file lists
  Document control near the top, after the shell's editor.
- Only a regular file of at most 4 MiB is read: the page is laid out
  whole, and a path can name a pipe or a device that never ends. Anything
  else is not opened, and the header says why (NOT A FILE TO READ, TOO
  LARGE TO READ HERE). A file that is not there is still a new one.
- What is read can be selected from any place on the page to any other and
  copied with Ctrl+C, as in the [assistant](#assistant)'s replies; so it is
  on the shift log's NOTES page and in a work order's description.
- Escape does nothing here; the window shuts by its close or the IPC call.

A colour for a kind of Markdown is set under `assistant.markdown`
([Assistant](#assistant)); the reader has no settings of its own. The
edit box is a plain one: no undo beyond the box's own, no search, and a
file's CRLF line ends become LF once you type in it. For more than
that, open the file in [Procedures](#procedures-text-editor).

```
crit-shell ipc call reader toggle | open | close
crit-shell ipc call reader file ~/notes/plan.md
crit-shell read notes/plan.md       # from your folder, as other programs open a file
```

### The default app for Markdown

The package installs `criticality-reader.desktop` (Document control,
hidden from application menus) for `text/markdown` and
`text/x-markdown`. Its `Exec` is `crit-shell read %f`, which opens the
file in the running shell's reader: a relative path is taken from the
folder it was called in, unlike the IPC call. Make it the default with
`xdg-mime default criticality-reader.desktop text/markdown text/x-markdown`,
or in Home Manager:

```nix
xdg.mimeApps = {
  enable = true;
  defaultApplications = {
    "text/markdown" = [ "criticality-reader.desktop" ];
    "text/x-markdown" = [ "criticality-reader.desktop" ];
  };
};
```

Then `xdg-open notes.md` and a file manager's double click open it in
DOCUMENT CONTROL. Without a running shell, nothing opens.

## Heat balance (spreadsheet)

HEAT BALANCE (SPREADSHEET on the apparatus rack, `:sheet` in the launcher)
is a basic spreadsheet. A sheet is a CSV or TSV file and nothing else: what
is in the file is what was typed in the cells, a formula as the formula.
There is one sheet to a file, and no colours, number formats or charts.
An [Excel file](#excel-files) can be looked at and copied from, not changed.

Open one with the path line (Enter), the key beside it, or **Open with** in
the file manager; NEW starts an empty one, and its first SAVE asks where.

```bash
crit-shell ipc call spreadsheet toggle | open | close
crit-shell ipc call spreadsheet file ~/notes/pumps.csv
```

**Typing.** Type on a cell to replace it; F2, a double click or the line
over the grid change what is there. Enter takes it and goes down, Tab goes
right (and the next Enter comes back under where the Tabs began), Shift
turns either round, Escape gives it up. Text stands left, numbers right.
What you typed is shown as you typed it: `007` stays `007` and `1.50` stays
`1.50`, in the cell and in the file. `12`, `-1.5e3`, `1,234.50`, `$12` and
`8%` count as numbers. A `'` first keeps what looks like a number or a
formula as text. There are no dates: they are text.

The keys go with the pointer: over the line above the grid they are in it
(nothing is begun until you type or click), and back in the grid as it leaves.
A cell being typed in keeps them wherever the pointer goes.

**Picking.** Arrows, or the mouse; Shift with either picks a block. Ctrl
and an arrow goes to the end of what is filled, Home and End along the row,
Ctrl+Home and Ctrl+End to the corners, Ctrl+A picks all. Click a letter or
a number for a whole column or row. The box at the left says what is
picked: type `B12` or `A1:C9` there to go to it. The foot has the block's
sum, average, least, most and count.

| Keys | |
| --- | --- |
| Ctrl+C, Ctrl+X, Ctrl+V | copy, cut, paste. In the sheet a formula is pasted as a formula, its references moved along (after a cut, as they were); other programs get what the cells show, tabs between. A block pasted on a larger one fills it |
| Delete | clear the block |
| Ctrl+D, Ctrl+R | fill the block down from its first row, or right from its first column (one row alone: from the row above) |
| Ctrl+Z, Ctrl+Y | undo, and do it again (200 steps) |
| Ctrl+S, Ctrl+Shift+S | save, and save under another name |

A right click has these too, and puts rows and columns in or takes them
out, as many as are picked; formulas follow their cells, and one whose
cell is gone shows `#REF!`. Drag the edge between two letters for a
column's width, double click it to fit the text. Widths are not in the
file: they last as long as it is open.

**Formulas** start with `=`: `=B2*1.2`, `=SUM(B2:B40)`, `=B:B` for a whole
column inside a function. A click on a cell (or a drag over some) while you
type one writes its name. `$` holds a reference where it is when it is
copied. The signs are `+ - * / ^ & %` and `= <> < <= > >=`, arguments are
parted by `,` or `;`, text is in `"`. As in other spreadsheets `-2^2` is 4.
The functions:

- `SUM` `AVERAGE` `MIN` `MAX` `COUNT` `COUNTA` `COUNTBLANK` `MEDIAN` `STDEV`
  `PRODUCT`
- `ROUND` `ROUNDUP` `ROUNDDOWN` `INT` `ABS` `SIGN` `SQRT` `POWER` `MOD` `EXP`
  `LN` `LOG` `LOG10` `SIN` `COS` `TAN` `PI`
- `IF` `AND` `OR` `NOT` `IFERROR` `ISBLANK` `ISNUMBER` `ISERROR`
- `SUMIF` `COUNTIF` `AVERAGEIF` (`">5"`, `"<>rod"`, `"pump*"`), `VLOOKUP`
  `INDEX` `MATCH`
- `LEN` `UPPER` `LOWER` `TRIM` `LEFT` `RIGHT` `MID` `CONCAT` `VALUE`

A cell that can't be worked out says why: `#DIV/0!`, `#VALUE!` (text where a
number was wanted), `#NAME?` (no such function), `#REF!`, `#NUM!`, `#N/A`
(not found), `#CYCLE!` (it reads itself), `#SYNTAX!`, `#LIMIT!` (more than a
formula may do here). Long work is done a little at a time, with `…` in the
cells not done yet, so a heavy sheet does not hold up the desktop.

**The file** keeps its separator (comma, semicolon, tab or bar, found as it
is read), its line ends and its encoding; quotes that are not needed go. It
holds up to 8 MiB, two million cells (blank ones before a row's last count)
and 200,000 formulas; more is refused, not cut short, and a file that could
not be read is never written over. What you change stays until SAVE or
REVERT: another file is not opened over it, and it is there after the
window was shut or, with the window open, after a restart of the shell. A
file changed by another program is read again; with changes of your own
here the header says so, and SAVE asks for a second press before it writes
over it.

### Excel files

An `.xlsx`, `.xlsm`, `.xltx` or `.xltm` file opens **read only**, and a card
says so each time one is opened. Heat balance can't keep all that such a
file holds (colours, charts, macros, its other sheets), so it never writes
to one. The card, and the keys in the header after it, give the ways on:

- **OPEN IN LIBREOFFICE** starts that on the file, to change the file
  itself. Without LibreOffice the key is for ONLYOFFICE, WPS or Gnumeric,
  and names the one it found; with none of them there is no key.
- **EDIT A COPY** makes a new sheet of the one on show. It is saved as CSV,
  or exported (below). The Excel file stays as it is.
- **JUST LOOK** (Enter, Escape) puts the card away.

A file with several sheets has a box to pick one, left of the cell's name.
What is shown is what Excel last saved. Dates are shown as `2026-12-28 07:40`
and are text in a copy. A formula that would not come to the same here (a
function that is not below, another sheet, a sum on dates) is not drawn as
one; the foot says so when it is picked, and in a copy it is the value Excel
saved. In a file whose program saved no values the formulas are worked out
here. Files over 32 MiB, wider than 1,024 columns, with a password, or of
the old `.xls` or the binary `.xlsb` kind are not read.

The **export** key (before undo) puts the sheet in a new Excel file: values,
formulas, the columns' widths, and numbers as they were typed (`1.50`,
`007`, `$1,200`, `8%`). It is never written over a file that is there, and
the sheet here stays the CSV it was. A formula Excel would not take goes in
as text.

## Site survey (maps)

SITE SURVEY (MAPS on the apparatus rack, `:maps` in the launcher) is a map of
the world, [OpenStreetMap](https://www.openstreetmap.org)'s, with places
looked up by name and a list of your own. It has no routes, no satellite
pictures, and does not follow where you are.

```bash
crit-shell ipc call maps toggle | open | close
```

Drag the map, or move it with two fingers on the touchpad; let go of it
moving and it coasts. The mouse wheel, a pinch, a double click and the + and
- keys zoom about the pointer. A pinch zooms the map and never magnifies the
window, as it does in most others; Ctrl and plus still make the window's
text and controls larger. At the foot are the scale and the coordinates
under the pointer (of the middle, with the pointer elsewhere).

**Finding a place.** Type its name in the line at the left and press Enter,
then pick from the hits (Enter again takes the first): the map goes there
and marks it. A pair of coordinates (`51.5, -0.12`) works too. A right click
marks any other spot. The house key goes to where the
[weather](#dashboard) is for.

**Saved places.** SAVE PLACE keeps the mark, or the middle of the map where
there is none, and waits for a name. A click goes to a saved place; the
pencil renames it, the bin takes it off the list, and the arrow by the
heading puts the last one back.

| Keys | |
| --- | --- |
| Arrows, or H J K L | move the map |
| + and - | nearer, farther |
| Home | where the weather is for |
| / or Ctrl+F | look for a place |
| M | mark the middle of the map |
| S | save the mark, or the middle |
| Y | copy its coordinates |
| O | open it on openstreetmap.org, as any [web link](#web-links-and-the-link-window) |
| C | the map's own colours, or the scheme's |
| Escape | take the mark off |
| In a list | Up and Down, Enter to go there, F2 to rename, Delete to remove |

The saved places, the last view and the choice of colours are in
`~/.local/state/criticality/maps.json`.

**What goes over the network.** Nothing until the window is open, and
nothing while it is out of sight (another workspace, a locked or dark
screen).

- *The tile server* (`tile.openstreetmap.org`, or the one in
  [`maps.tiles`](config.md#maps)) is asked for the pictures of what is in
  view and one ring round it, so it learns your address and roughly where
  you look. The shell calls itself `desktop-map-viewer/1.0` there, asks for
  two pictures at a time, and sends no cookies.
- *Open-Meteo's geocoder* gets the name you look for, on Enter and never as
  you type. Home sends it the weather's place name, where the weather has
  not found it yet. Coordinates are sent to nobody.
- The openstreetmap.org link is opened only when you ask for it.

Pictures are kept in `~/.cache/criticality/maps` as long as the server says
(a week where it doesn't), up to 200 MB, the longest unused going first.
Without a network those are shown, older ones too, a quiet grid stands where
there are none, and a line on the map says so. Deleting the folder does no
harm.

## Procedures (text editor)

PROCEDURES is the shell's text editor: a file tree down the left, the open
files as tabs, and a shell along the bottom, like VS Code's layout, with
syntax colours from the shell's scheme, language servers and formatters.
It opens in a window of its own from `:edit` in the launcher, the
TEXT EDITOR key on the [apparatus rack](#apparatus-rack), Ctrl+E or the EDIT
key in [Fuel handling](#shift-log-file-manager-and-the-mimic-panel), the
global shortcut `criticality:editor` (no key by default), or IPC:

```bash
crit-shell ipc call editor toggle            # the window; or close
crit-shell ipc call editor open ~/src/thing  # on a folder (the tree's root) or a file ("" as it was)
crit-shell ipc call editor openAt ~/src/thing/lib.nix 42 # a file at a line (from 1)
crit-shell ipc call editor bench ~/src/thing # on the bench out of the assistant plate; "" in or out
crit-shell ipc call editor unsaved           # files with unsaved edits, one per line
```

Paths start from `/` or `~`: the shell runs in its own folder, not yours,
so a relative path is refused with a message (`"$PWD/lib.nix"` gives it
yours).

The tabs are all one width, narrower the more files are open, and past a
least width they scroll sideways. Close one with its × and the rest hold
their width and place until the pointer leaves the strip, so the next
tab's × comes under the pointer: click on the same spot to close one after
another (past the last one, the tabs before it come along).

Closing the window puts the editor away without losing anything: its
tabs, their unsaved edits and undo, and the vty's shell are all there when
it comes back.

**The keys go with the pointer.** Move it into the left column, the text
(either pane of a [split](#split-view)) or the vty and that part has the
keys, with no click, and is lit in cyan round its edge. Keys you send on
with a key (F4, F6, Ctrl+1 and the rest) stay there until the pointer goes
over an edge again. They don't leave what is half done: a name or an answer
typed along the foot, find, a path or a search in the tree, a commit's
message, Vim's command line or half a Vim command, a list of completions, a
menu, or a selection dragged out of the part it is in (it can still be
copied from there). Finish it, press Escape, or click where you want them.

### Pictures

An image file (PNG, JPEG, GIF, WebP, BMP, TIFF, ICO, PBM, PGM, PPM) opens in
a tab of its own, to be looked at and never changed, also with
`editor.engine` set. It fits the page, and is never shown larger than its
own pixels until you zoom. The strip under it says its size in pixels, the
zoom and the size of the file, and has keys for the same as these:

| Key | What it does |
|---|---|
| a pinch, Ctrl and the wheel, `+` and `-` | zoom |
| `0` | all of it |
| `1` | pixel for pixel |
| a double click | between those two |
| a drag, two fingers, the arrows | move it |
| `B` | a light ground under one that is see-through |

It is read again when the file changes, so a plot a script writes stays
current. An animated picture shows its first frame. HEIC, AVIF and JPEG XL
are not read, nor is a picture that would take more than 256 MB of memory.

An SVG opens as its text. Ctrl+Shift+V, or the key at the end of the tabs,
shows it drawn, as it was last saved, and the same goes back to the text.

A picture takes the whole page: a split is put away while one is shown and
is there again when you go back to the text. The last session's pictures
come back with its files. Opening a picture from Fuel handling or the
launcher still goes to the desktop's app for it; Ctrl+E there brings it here.

### Split view

Two files side by side: **Ctrl+\\** puts the next tab (or the one
before it, at the end) beside the file you are in, and **Ctrl+Shift+\\**
puts it below (with one file open, that same file: see below); the same
key again closes the split, the other one turns it. The View menu has both, and "The other pane". The pane with the keys
is lit round its edge, and its file is the lit tab; the other pane's tab
has a dim rule along its foot. **F6**, or the pointer going into the other
pane, moves the keys over. With the keys in the tree or the vty a dim bar
stays on the pane you were in. The tabs, the status strip, find, the faults, the language
server's cards and Ctrl+S all follow the pane with the keys. Picking a tab
opens that file in the focused pane, except the other pane's own file,
which moves the keys there instead. Closing either pane's file (Ctrl+W, or
its tab's cross) leaves the other file alone in one pane. The split, its
direction and its two files come back with the session.

One file can be in both panes: View, "This file in both panes", or
Ctrl+\\ with only that file open (with Vim's keys, `:vsplit` or Ctrl+W v
with no file, as in Vim). The new pane comes in beside the first with the
keys, where the first was in the file; from then on each pane has its own
cursor, selection and scroll (and Vim mode), over the one text: what you
type in one shows in the other as you type it. There is one undo history,
whichever pane the changes were made in: Ctrl+Z (or `u`) in either takes
back the last change made in either, in the same steps from either pane
(a run of typing one, each Vim edit, indent or paste one of its own).
Ctrl+S in either writes the file
once, and the unsaved dot, the file changing on disk and the recovery copy
are the file's, not a pane's. The file keeps one tab, lit while it fills
both panes. Closing either pane (Ctrl+W or the tab's cross, `:q` or
Ctrl+W c with Vim's keys) leaves the file open in the other, as that pane
showed it; picking another tab puts that file in the focused pane and
leaves this one in the other. The language server sees the file once:
its faults are drawn in both panes and its completion and cards come up
in the pane you asked from. The split comes back with the session, the
keys in the pane that had them.

With the editor on the bench the split works the same, in the bench's
narrower space.

With Vim's keys on, `:vsplit file` (`:vs`) and `:split file` (`:sp`) open
a file in a new pane (with no file, the file you are in, in both panes),
`:only` (`:on`) and Ctrl+W o leave one pane, Ctrl+W v and s split, Ctrl+W h j k l move to the
pane that way (past the panes, h is the tree and j the vty, as before),
Ctrl+W w (or W, p) goes to the other pane, and `:q`, `:close`, Ctrl+W c
and q close the focused pane while it is split, keeping its file open as
a tab.

### Workspaces

Several folders in one tree, kept in a file. *New workspace…* in the FILE
menu asks where to keep it and under what name (`NAME.procedure`), and
opens it blank: no folders, and the files you had open still in their
tabs. Put folders in it with *Add a folder to it…*, the key at the right of
the tree's head (where UP is without a workspace), or the workspace's name
at the head: click it (or Ctrl+L) and type the folder's path, or click the
icon before it and pick the folder in the file picker. Each is a root
in the tree, in bold, and opens and shuts like any folder. *Take it out of
the workspace* in a root's right-click menu, or *Take NAME out of it* in the
FILE menu for the folder worked in, only takes it off the list: the folder
stays on the disk as it is, and a root can't be renamed, moved or deleted from
the tree. *Close the workspace* leaves you in the folder worked in; so does
opening a folder that isn't one of its own.

The search and git work in one folder of the workspace at a time: the one
the file shown is in, or the one you pick from the names above them (or
with *Work in it* in its menu). The folder is written at the top right,
after the workspace's name. The vty goes only to a folder you pick, so
changing tabs doesn't move it. A file from outside every folder opens in a
tab and changes nothing else.

Open a workspace with *Open a workspace…*, from the tree, from
[Fuel handling](#shift-log-file-manager-and-the-mimic-panel) (whatever
`editor.openText` says) or with `crit-shell ipc call editor open
~/src/unit.procedure`. The session keeps it, and `editor.restore` brings it
back. The file is a little JSON:

```json
{
  "folders": ["reactor", "/srv/turbine", "~/notes"]
}
```

A folder beside the file or under it is written from there, so the lot can be
moved together; `.` is the file's own folder. Anything else you put in the
file is kept. It holds at most 64 folders, and one inside another is left
out, with a message. A folder that is gone stays on the list, empty. The paths are only
places to look: a workspace runs nothing and trusts nothing, and each folder
is trusted by itself, as without one. A file that can't be read as a workspace opens as
text, with why; *Open to the side* always shows it as text.

### Resizing the window

A long file lags behind the pointer when you drag the window's edge: its
text is laid out again at every step Hyprland sends. With
`windows.holdTextOnResize` on (Settings, Window resizing, "Hold text while
resizing"; off by default while it is tried out) the text keeps the width
it had while the size keeps changing, and re-wraps once, a moment after
you stop (`Tokens.anim.slow`, about 0.4 s; at once with animations off),
the glass as it was fading into the text laid out again. The tree, the tabs, the strips and the frame
still follow the drag. While you shrink the window, the text past the new
edge is cut until you let go. The editor holds its text in its window and
beside the conversation in the assistant's; on the bench it follows every
step. The assistant's conversation, the shift log's page and the
grapher's paper hold the same way ([Windows of the apps](#windows-of-the-apps)).

### The bench

The same editor also slides out from under the [assistant](#assistant)'s
plate, on its far side: a plate about three quarters of the assistant's
height, level with its middle, and about two thirds as wide as the room
left across the screen. Both have a steel bezel, as the settings' tablet
has, edged in their own colour. On a small screen, or beside an assistant dragged
wide or low, it takes more of that room, up to all of it, so there is
still room to work in. It comes out with the key left of the assistant
plate's tabs, the
global shortcut `criticality:editorBench` (no key by default; in the
shell's Hyprland module `keys = { editorBench = "..." }`), or
`crit-shell ipc call editor bench <path>` on the focused screen, which
brings the assistant plate out too if it was away. With a path, that file
or folder opens on it; with `""` it comes out, or goes back in if it was
out. It slides out whole, the editor on it, like a monitor on a rail. It
takes its time about it, nearly twice what a smaller plate does
(`appearance.animationSpeed` still scales it). On a bar on the right it
comes from the left frame, mirrored like the plate. It needs the assistant
(`assistant.enabled`): with that off, the shortcut and `editor bench` use
the window instead, as they do with the editor
[in a process of its own](#the-editor-in-a-process-of-its-own). It goes
back in when the launcher, the emoji picker, the dashboard, the control panel, the
apparatus rack or a bar panel opened with a click comes out, and puts
those away when it comes out.

There is one editor, so the window and the bench share it: whichever
opened last has it, and the other shows PROCEDURES ARE ON THE BENCH (or IN
THE WINDOW, or ON THE BENCH ON the other screen's name) with a TAKE key
that brings it over, with its files, undo and vty as they were.
`editor bench <path>` with the bench already out brings the editor over
to it. When the bench goes back in, the editor goes back to an
open window by itself.

#### In the assistant's window

The assistant's [own window](#in-a-window-of-its-own) has the same EDITOR
key beside its tabs (over the conversation on a desk), and it lays the
same editor beside the conversation inside the window: the conversation
keeps a column on the left (with the desk's rail) and the editor takes
the rest, behind a coolant seam. In a window too narrow for
both side by side (the phone's size it first floats at) the editor goes
under the conversation instead. The key again, or the window shutting,
puts it away; a window put up again opens without it.

`editor bench` and `criticality:editorBench` go to the window rather than
the plate while the window is where the assistant is: Hyprland says it
has the keyboard, or no assistant plate is out. With a plate out and the
keyboard elsewhere they work the plate's bench as above.

It is still the one editor: of the editor's window, the plate's bench and
the assistant's window, the last one opened holds it, and the others show
where it is (PROCEDURES ARE IN THE ASSISTANT WINDOW, ON THE BENCH, IN THE
WINDOW) with TAKE. When the holder lets go, a host still showing its
editor space takes it back by itself. The keys work as on the bench: the
editor's own shortcuts only after a click in it, never while you type to
Claude. `editor bench <path>` sent to the window takes the editor there
before opening the path.

It goes back in with the assistant plate (Escape there, a click elsewhere,
the plate's slot), with its own key, slot or shortcut, and when the dashboard,
the control panel, the apparatus rack or a bar panel opened
with a click comes out over it; it puts those away as it comes out. A
locked plate stays out through a click elsewhere, and the bench with it;
the click only takes the keyboard away. Nothing in it is lost: the editor
is put away as the window puts it away.

The keys go to the bench while you work in it, and back to the assistant
when you click its plate; a click anywhere on the bench brings them back
(the pointer alone doesn't take them from Claude's box, only from one part
of the editor to another).
The editor's own keys work there as in the window, F4, Ctrl+`,
Ctrl+Shift+E and Ctrl+1 included, but only while the bench has the keys,
so they never go off while you type to Claude. Escape inside it puts
away the editor's own lists and questions, never the bench.

On a narrow bench (a small screen or a big text size), the menu bar
takes what room the title leaves it and the title's folder is shortened
in the middle, the tree gives way to keep the text wide enough,
find's switches move under the field, the keys of the notice about an
untrusted folder go under its words, and the status strip drops the
encoding, the line endings, the indentation, the language and the
server's lamp, in that order, as it needs the room.

**Colours.** The syntax colours come from the shell's scheme. The names of
functions and methods have one of their own, where they are defined and
where they are called, in C and C++, Python, Go, Rust, Java, C#, Kotlin,
Swift, Zig, JavaScript, TypeScript, QML, Lua, PHP, Ruby, SQL and most
other languages that call with brackets, and in Nix. The colour goes by
the shape of the line, a name before a bracket, not by what the code
means: `QString s(x)` is coloured as a call. Languages that index with the same
brackets (Fortran, MATLAB) or call without any (Haskell, Lisp) have only
the colours of their syntax definition.

A long file's colours come in pieces, so that the window never stands
still for them: as much as a few milliseconds colour as the file is read
in (some 50 KB), then the rest from the top down between frames, the
lines in view first wherever in the file they are. A change of scheme or
of `editor.highlight` colours every open file again the same way, and a
string or comment opened over a long file runs down it in the same
pieces. Text typed meanwhile is coloured as ever.

**Layout.** The header is one slim row with the menu key (☰) at its
left. The key slides the menu bar out to its right: FILE (new
file and folder, open from the tree, open files or a folder in the
[file picker](#file-picker), the [workspace](#workspaces)'s rows, save,
save as, close the tab), EDIT
(find, replace, go to a line, format, and *Format on save*, ticked while
files are formatted as they are saved: it flips `editor.formatOnSave` in
shell.json), VIEW (the file tree, the terminal (VTY) and the faults list,
each ticked while it is out, with the faults' count; and the text's size)
and HELP (this manual, online). Each drops down and writes the key that
does the same; taking a row puts the bar away again, and so does the
menu key. Beside the key are the name, PROCEDURES, small, and after a dot
the workspace and the project folder, which give way to the menu bar
while it is out. The right end is empty until files have unsaved edits:
then it says how many (`3 UNSAVED`) beside a peach lamp. The tree's folder is the project: a file opened from outside
it moves the root to the file's project (the nearest folder with `.git`,
`flake.nix`, `CMakeLists.txt`, `Cargo.toml`, `go.mod`, `package.json`,
`pyproject.toml`, `meson.build` or a `Makefile`), else its folder. A file
in a project under a root that is no project itself (home, where it
starts) moves the root to that project too, unless you picked the root:
opened that folder, gave it with Ctrl+L, or went UP to it. The tree's
UP key goes a folder higher, and the key beside it collapses every open
folder at once. Under the text the status strip shows what is
wrong on the cursor's line (or, with nothing wrong there, with the file's
language server: why it failed, or which header it can't find), flags (GONE FROM DISK, CHANGED ON DISK,
RECOVERED, READ ONLY, NEW FILE, and NO COLOURS: LARGE for a file too big
to colour), the line and column, the language, the indentation, line
endings, the encoding, the language server's lamp and the fault counts.
A click on the lamp starts a failed or stopped server again, and for a
running one says where it runs and what it found there; a right click
starts a running one afresh. The window, floating, goes down to about a
quarter of a screen: the tree gives way first, and the tab of the file
shown stays in sight. Drag the tree's edge or the vty's
top to size them. The tree goes as wide as you drag it, in a narrow or
tiled window too, wider than the text if you like: it stops only where the
text would be left too narrow to read. The width you dragged is kept: in a
window too narrow for it the tree gives way by itself, to under half the
window and so that the text stays wide, and has it again once there is
room. Drag the edge in that narrow window and the width is the narrow
window's own, kept as well: the wide window's is not lost by it, unless you
dragged the tree wider than it was there, which a wide window then has too.
While you drag the tree's edge the text keeps the lines
it is wrapped into, cut off at the far edge as the tree grows, and is
wrapped to its new width once you let go (a file behind another tab when
you go to it), so the edge stays with the pointer in a long file too.

**The code's face.** The code is set in `editor.font`, at `editor.fontSize`
(Ctrl+= and Ctrl+- zoom it, with everything else in the editor). Left empty, it is the panel font
(`appearance.font`) when that font's letters are all one width, as the
default Hack Nerd Font Propo's are, and the system's `monospace` (as
fontconfig names it) when they are not: the same choice the terminal
makes, so a sans panel font doesn't pull code that lines up in columns
out of line. The line numbers (a fifth smaller than the code), the completions, the find and replace
fields, the Vim command line and an nvim or Vim tab are in the same face,
and so is the code in the hover card: a fenced block, inline code, and
what a server sends as plain text (a signature, mostly); the card's
prose stays in the panel font. The vty keeps the terminal's face. Any
face can be named, a proportional one too: the cursor, the tab stops and
Vim's block cursor are measured in the face that is drawn, the block as
wide as the character under it.

**Faults.** What a language server finds wrong is drawn as a wavy line
under the text in its severity's colour, with a lamp in the gutter on its
line. Rest the pointer on a squiggle, or on a gutter lamp, and it lights
(the range tinted, a ring round the lamp) and a card comes up beside it
with each fault there, the worst first: its severity, what is wrong, and
who says so with its code (`WARNING · clangd · unused-variable`). Under a
rule the card goes on with what the word itself is (below). F8 and
Shift+F8 show the card for the fault they land on. A server that sends its faults again while you read keeps the card
up as long as a fault is still there. The status strip still names the
fault on the cursor's line.

**What a word is.** Rest the pointer on a name, or press Ctrl+I with the
cursor on it (`K` with Vim's keys), and a card says what it is: how it is
written, in the code's colours, then its documentation, with where that is
from in small print. The language server is asked first. What it leaves out
comes from docs that are on the machine already, and nothing is fetched
from the network:

- the keywords, basic types and constants of C, C++, Go, Java, JavaScript,
  Lua, Nix, Python and Rust (`nullptr`, `None`, `match`, `defer`,
  `inherit`), which the servers mostly say nothing about;
- in Rust, the standard library's macros (`println!`, `vec!`) and, inside a
  `macro_rules!`, where rust-analyzer says nothing at all, each of its parts:
  a fragment and what it takes (`$x:expr`), a metavariable where it is put in
  and how deep its repetition is, `$crate`, a repetition with its separator
  and operator from any of its marks (`$( ),+`), the `=>` and the brackets on
  both sides of it. `#[macro_export]` and the `#[proc_macro]` attributes too;
- in C# and Visual Basic, the language's words and .NET's types and members
  (`Console.WriteLine`, `List<T>.Add`), written as the language writes
  them. A variable's type is read from where the file declares it.
  Visual Basic has no server in the table below: its functions (`MsgBox`,
  `Mid`) are here too;
- SQL's words and commonest functions, in capitals or not. SQL has no
  server in the table below, so these are all it has;
- in a shell script, the words of loops and conditions, the shell's own
  commands, the tests in `[ ]` and `[[ ]]` (`-f`, `-gt`) and the variables
  (`$?`, `"$@"`, `IFS`). A word counts only where the shell would take it
  so: `if` in `echo if` has no card;
- in CMake, the commonest commands, the words of a condition
  (`VERSION_LESS`), of a target (`PRIVATE`) and the commonest variables;
- in QML, Qt's types with their properties, signals, methods and values,
  JavaScript's built-ins, and what the file itself declares. A method that
  QML's JavaScript engine lacks is marked as not in QML;
- in Python, the standard library, asked of the `python3` on `PATH`. It
  runs apart from your project and loads only modules of its own, never
  yours.

These show with no server too, and while the folder waits to be trusted. A
language whose server isn't installed has it named on the card, with the
package it is in: once, and after that only when you ask with the key for
something nothing else here knows. A server that is still starting,
reading the project or slow to answer is waited for, and its answer comes
onto the card; what is known without it shows meanwhile.

The card never takes the keys. Move the pointer onto it to keep it and
scroll it; Ctrl+I or `K` again turns a page of a long one. Links are clicked:
a web address opens [as any other](#web-links-and-the-link-window), whether it is a link in the words, only
written there, in the code or in what a fault says; a file opens in a tab at
its line, and a path in the words is a link once it is known to be there
(relative ones are from the file's folder); a folder becomes the project
folder. Nothing is ever run for a link: a script opens as text, and a
server's own commands (`command:`, `vscode:`) and mail addresses do nothing.
rust-analyzer's links into the standard library's docs are put right on the
way: it makes them from where a thing is written, not where it is
documented, so about one in six led to no page (`derive`'s link to the
Reference went to `core/macros/reference/...`). The card has the page that
is there: the books at the top, a crate named inside another, a macro at
its crate's root.
The card goes when the pointer leaves, when you type, when the text scrolls,
or on Escape.

A word in the card's own code may need a card too. Rest the pointer on it and
one comes up over the first (a parameter's type in a signature, a field's in
a struct, a keyword), and on a word in that one another, up to four over the
first. Code between the words counts (`nullptr`), the words themselves do not.
The cards stay while the pointer is on the topmost. Back on a lower one, those
over it go; off them all, they all go. Escape puts away the topmost only, and
the rest stay until the pointer moves.

A word there is looked up where the card's own name is declared, so what comes
up is that word and not another of the same name. Where that can't be told
there is no card: a name declared in several places, one the declaration
doesn't have, the name the card is about, or a parameter's name. Names in an
example further down a card are only looked for among the keywords and docs
above, as they all are on a card that came from those docs.

**Markdown.** The key at the right end of the tabs, there for a Markdown file
alone, lays it out to be read in place of its text, and brings the text back;
so do Ctrl+Shift+V and Markdown laid out in the VIEW menu. It is what is
typed, saved or not, laid out as [document
control](#document-control-markdown-reader) does it: pictures from beside the
file, links to its other files, and the boxes of a task list, which a press
ticks in the text (one step for Ctrl+Z, and SAVE still to come). The arrows,
Page Up and Down, Space, Home and End scroll it. Escape, find and going to a
line show the text. With this file in both panes of a [split](#split-view)
(VIEW menu) one can be the page and the other its text: the page follows the
typing. A file of 200,000 letters or more has only its text (it would hold the editor up for seconds).

**The line numbers.** A click on one selects its line, and a drag over more
of them, down or up, all of those: whole lines, with the line break after the
last, so a cut takes them out and leaves no gap. Past the top or the foot the
text comes along as you move. Shift+click adds the lines to what is selected.
With Vim's keys on, it is visual line mode (`V`), but in insert mode a plain
selection, which typing replaces.

**The vty** is Fuel handling's docked terminal, in the project folder. It
keeps running while it is down, so a build or a REPL in it carries on. Its
keys go to the shell in it (Ctrl+B, Ctrl+W, Ctrl+S included) apart from the
few below that work from anywhere.

**Keys.** From the text or the tree:

| Key | What it does |
|---|---|
| Ctrl+S / Ctrl+Shift+S | Save / save as, in the [file picker](#file-picker) |
| Ctrl+Shift+O | Open files, in the file picker |
| Ctrl+N / Ctrl+O | A new file (named in the tree's current folder) / the keys to the tree |
| Ctrl+W | Close the tab (asks first when it has unsaved edits: SAVE, CANCEL, or hold DISCARD) |
| Ctrl+Tab / Ctrl+Shift+Tab, Ctrl+PgDn / Ctrl+PgUp | The next / previous tab |
| Ctrl+B | The left column (the tree, the search, git) out or away; the key at the right of its tabs folds it too, and one at the start of the files' tabs brings it back |
| Ctrl+= / Ctrl+- / Ctrl+0 | Everything in the editor larger / smaller / back to 100%: the code, the tree, the tabs, the strips, the vty, the menus and the tips. It is the [zoom every app window has](#windows-of-the-apps), the same on the bench and in the assistant's window, and is kept over a restart; `editor.fontSize` sizes the code alone and is not changed |
| Ctrl+F / Ctrl+H | Find / replace (a selection fills it in); Aa, `.*` and `\b` for case, regular expressions and whole words |
| F3 / Shift+F3, Enter / Shift+Enter in the find field | The next / previous match |
| Ctrl+G | Go to a line |
| Ctrl+Z / Ctrl+Shift+Z, Ctrl+Y | Undo / redo |
| Ctrl+C / Ctrl+X / Ctrl+V | Copy, cut, paste (through `wl-copy` and `wl-paste`) |
| Ctrl+/ | Comment or uncomment the lines |
| Tab / Shift+Tab | Indent / outdent (with a completion up: take it) |
| Enter | A new line, indented like the last (with a completion up: take it) |
| Ctrl+Space | Completion; it also comes up as you type after a `.` and the like |
| Ctrl+I | A card over the cursor: the faults there (severity, what is wrong, who says so and its code), then what the name is, with its docs (also when the pointer rests on one; on a word of a card's code, a card over that). Again: the next page of a long card |
| F12, Ctrl+click | Go to the definition (below) |
| Alt+Left / Alt+Right | Back to where the last jump was made / there again |
| Ctrl+Shift+I | Format |
| Ctrl+Shift+V | A Markdown file laid out to be read, or its text again (below) |
| Ctrl+Shift+M | The fault list |
| F8 / Shift+F8 | The next / previous fault, with its card |
| Escape | Puts away the completion, the list of definitions, the card, find or the question, in that order |
| Right click, Menu, Shift+F10 | The text's menu, or the tree's (below) |
| Ctrl+Shift+F | Search the project folder's files (below); Ctrl+Shift+E the tree back |
| Ctrl+Shift+G | Git: what changed, a commit, sync (below) |

**Go to the definition.** F12 on a name, Ctrl+click on one (the pointer
is a hand while Ctrl is held) or the row in the text's menu opens the file
it is defined in, at its place, as the file's language server says; `gd`
does with the [Vim keys](#vim-keys). When the server names several places (a
declaration and its body, two methods of one name) they are listed under the
cursor, each with its file, its line's number and the line: Up, Down and
Enter or a click picks one, Escape, or typing on, puts the list away.
Alt+Left, or *Back* in the menu, comes back to the name, as many times as
you jumped. A definition outside the folders you trust opens like any other
file: to be read, with its own language server held until you trust that
folder. Without a server to ask, a message says why: there is none for
the language, it isn't installed, it is held, or it is still starting.

**The text's menu.** A right click in the text opens a menu of what can
be done there: cut, copy, paste, select all, find (the selection fills
the find field) and replace, comment the lines, indent, outdent, format,
go to the definition, back, and what is this (the card). A right click on the
selection keeps it, so the rows act on what you picked; a right click
anywhere else puts the cursor there first, so a paste lands where you
clicked. The Menu key or Shift+F10 opens it at the cursor, Vim's normal
mode too. Each row is written with the key that does the same; rows
that cannot act (cut with nothing picked, anything that edits a read only
file, the definition with no language server) are dimmed. It is for the
built-in editor: an `editor.engine` tab (nvim, vim) has its own.

**The tree's menu.** A right click in the file tree, or the Menu key or
Shift+F10 with the keys there, opens a menu for the row: open (a folder
opens or shuts), open to the side (the file beside the one you are in, or in
the split's other pane), make it the project folder (a folder); a new file
or folder in that folder, or in the file's; cut, copy and paste; copy the
path (Ctrl+Shift+C) or the path relative to the project folder; rename, move
to the trash, delete for good (asked, and held); show it in the file manager
(`files.folders` says which), and a terminal in the folder. With several rows
picked, a right click on one of them is for them all, and on any other row
for that one alone. On the empty part under the rows it is for the project
folder. A row that can't act on what is picked is dimmed. On a folder of a
[workspace](#workspaces) it takes the folder out of the workspace, and
doesn't rename, move or delete it.

**The left column's tabs.** Three square keys over the left column say
what it shows: the file tree (Ctrl+Shift+E), the search across the folder
(Ctrl+Shift+F) and git (Ctrl+Shift+G).

**Search in the folder.** Ctrl+Shift+F (or Search the folder in the EDIT
menu or the text's menu) turns the left column from the tree to a search
across the files of the project folder, a selection on one line filling
the query. It searches as you type; Aa matches case, `.*` takes the query
as a regular expression and `\b` finds whole words only. The lines that
match come under the file each is in, with the count beside it and the
match lit; a click on a file folds it, a click on a line opens the file
with the cursor there. In the query, Up and Down pick a row and Enter
opens it (or searches again when none is picked); Escape gives the keys
back to the text. ripgrep does the search when it is installed, leaving
out what `.gitignore` names and hidden files; otherwise grep does it,
leaving out `.git` and `node_modules`. Either way a long line is cut
to its first few hundred characters before it reaches the window. At most 2,000 lines are shown (the
count then ends in +), and a regular expression that cannot be read says
what is wrong with it where the count is. Ctrl+Shift+E or Ctrl+O brings
the tree back; Ctrl+B, or the key at the right of the column's tabs, puts
the column away, and Ctrl+B or the key that then stands before the files'
tabs brings it out again as it was.

**Git.** Ctrl+Shift+G (or Git in the VIEW menu, or its tab) turns the left
column to the repository the project folder is in: the branch, how many
commits it is ahead (↑) and behind (↓) of its upstream, and the changed
files under STAGED, CHANGED and UNTRACKED, each with its letter as in the
[git console](#configuration-control-the-git-console). A click on a file
opens it; its + stages it and its − takes it out again (the file itself is
not touched), and STAGE ALL stages everything. In the list Up and Down (or
J and K) pick a file, Enter opens it and Space stages or unstages it; F5
reads it all again and Escape gives the keys back to the text. Write the
message in the field and press COMMIT or Ctrl+Enter to commit what is
staged; the message stays if git refuses.

SYNC fetches the branch's upstream, then pulls or pushes. Behind, it takes
the new commits in if that is a fast forward; ahead, it pushes that one
branch. Where both sides have commits the other lacks it says NOT A FAST
FORWARD, with how many each, and changes nothing: merge or rebase in the vty.
A branch with no upstream is pushed the first time by hand
(`git push -u origin NAME`). While it waits on the network the key is STOP.
Nothing here forces, discards, resets a file, rebases or merges anything
but a fast forward.

It is the git console's own git, under the same rules: a repository that
names programs of its own (a filter, a hook, `core.hooksPath`) is held with
the list of them and nothing run, until you trust it in the git console (the
key there opens it). COMMIT and SYNC also want the folder trusted, as its
language servers do: hold TRUST FOLDER under the branch. It is read when
the tab comes to be seen, when you come back to the window, on a save or a
file job of the editor's and after its own actions; never on a timer, and
not while another tab is showing.

From anywhere in it, the vty too: F4 or Ctrl+` brings the vty up or puts it
down, Ctrl+Shift+E, F and G bring out the tree, the search and git with the
keys, Ctrl+1 gives the keys back to the text.

In the tree a click puts the keys on a row (the cyan frame, which stays,
dimmer, while the keys are in the text) and a double click opens the file,
or opens and shuts the folder, as in Fuel handling; a folder's chevron
takes a single click. With `editor.treeSingleClick` one click opens.
Ctrl+click and Shift+click pick several. A name longer than the tree is wide
runs off its edge, and the tree scrolls sideways to it: with two fingers, the
wheel with Shift held, or the bar along its foot. `editor.treeFontSize`
sizes the names, and the rows and icons with them (12 by default, before the
text size setting; the code has its own, `editor.fontSize`). The tree keeps its place, its open
folders and the row the keys are on when files come and go under it. The
arrows, Home, End and the page keys move; Right and Left
open and close folders; Enter opens; F2 renames; Ctrl+N a new file and
Ctrl+Shift+N a new folder; Delete trashes and Shift+Delete deletes for good
(held); Ctrl+C/X/V copy and move as in Fuel handling and Ctrl+Shift+C
copies the path; Ctrl+H shows dot files. Click the folder's name at the head
(or Ctrl+L) and it is a field with its path, to type another over: Tab puts in
the folders that begin with what is typed, one after another, Enter goes there
and Escape leaves it. `~` works, and a path with no `/` before it starts from
the folder shown; one that isn't there stays in the field, marked. Click the
folder icon before the name and the file picker asks which folder the tree is
to show instead (it opens on the one shown; the pointer resting on the icon
says so). Drag
files onto a folder to copy them (Shift to move), as in Fuel handling. A tab follows its file when the tree (or Fuel handling) renames
or moves it, and is marked gone when it is trashed or deleted.

**Language servers and formatters.** A file gets the server for its
language when that server is installed (on `PATH`); one that isn't is
skipped, named once on the card for a word, and the file is edited without
it. One server runs
per language and project folder, shared by its files, and stops 30 s after
its last file closes. One that doesn't start, crashes or never answers is
said once in a toast, with why, and its lamp reads FAILED with the reason
beside it; it isn't started again until you click its lamp.
`editor.servers` changes the command for a language or, with `""`, turns it
off; `editor.lsp` turns them all off. A server's project folder is the
nearest folder above the file with one of its markers, else the nearest
with a `.git`, else the nearest with one of its looser markers (files a
project has one of in every subfolder), else the editor's project folder.
The built-in table:

| Language | Server | Project marker | Looser, after `.git` |
|---|---|---|---|
| nix | `nil` | `flake.nix` | |
| c, cpp | `clangd` | `compile_commands.json` (also in `build/`), `compile_flags.txt`, `.clangd` | `CMakeLists.txt`, `meson.build`, `Makefile` |
| qml | `qmlls` | `.qmlls.ini`, `shell.qml` | `CMakeLists.txt` |
| lua | `lua-language-server` | `.luarc.json`, `.luarc.jsonc` | |
| go | `gopls` | `go.work`, `go.mod` | |
| rust | `rust-analyzer` | `Cargo.toml` (the workspace's, for a member crate), `rust-project.json` | |
| java | `jdtls` | `settings.gradle`, `settings.gradle.kts`, `gradlew`, `mvnw`, `.mvn` | `pom.xml`, `build.gradle`, `build.gradle.kts`, `.classpath` |
| csharp | `csharp-ls` | `*.sln`, `*.slnx` | `*.csproj` |
| python | `pylsp` | `pyproject.toml`, `setup.py`, `setup.cfg` | `requirements.txt` |
| javascript, typescript (and their React kinds) | `deno lsp` | `deno.json`, `deno.jsonc`, `package.json`, `tsconfig.json` | |
| shellscript | `bash-language-server start` | | |
| markdown | `marksman server` | `.marksman.toml` | |
| yaml | `yaml-language-server --stdio` | | |
| toml | `taplo lsp stdio` | | |
| cmake | `neocmakelsp stdio` | | `CMakeLists.txt` |

Some servers get more than their command, whichever command runs them:

- **clangd** finds a `compile_commands.json` in the project folder or its
  `build/` by itself; one in another folder a level down (`build-debug`,
  `out`, `cmake-build-*`; the newest of several) is given with
  `--compile-commands-dir`. A database CMake wrote inside a Nix shell names
  a compiler that learns its include folders from that shell's
  environment, which clangd never sees, so every header of a dependency
  would be "not found": the folders CMake noted in the build folder
  (`CMAKE_CXX_IMPLICIT_INCLUDE_DIRECTORIES`) go to clangd in `CPATH`. A
  build folder made before a dependency was added doesn't know it:
  configure again. For a project whose flags clangd can only get from
  inside its shell, run it there: `"cpp": "nix develop -c clangd"` in
  `editor.servers`. Without a database or a `compile_flags.txt` clangd
  guesses: the standard headers are found, the project's own may not be.
- When a header isn't found, the errors that follow from it (unknown
  types down the whole file) are left out: the missing header's error
  stays, the count shows the rest as `+19`, the lamp reads LIMITED and
  the strip says what is missing. clang's "too many errors emitted,
  stopping now" on line 1 is never shown.
- **rust-analyzer** from rustup is only there once
  `rustup component add rust-analyzer` has run for the toolchain in use;
  until then the lamp reads FAILED and says so. Outside a Cargo project
  it reads each `.rs` file of the folder on its own: syntax faults,
  completion and hover with the standard library, no crates and no type
  errors.
- **qmlls** is told where the shell itself finds its QML modules (QtQuick,
  Quickshell, Criticality). In a Quickshell configuration (a folder with a
  `shell.qml`) the `qs.<folder>` imports resolve too: a tree of `qmldir`
  files naming the configuration's types is written under
  `$XDG_CACHE_HOME/criticality/qmlls` as the server starts (start it
  afresh after adding a file). It runs with `--no-cmake-calls`, so it
  never builds a project behind your back.
- **jdtls** keeps what it works out of a project in a folder for each under
  `$XDG_CACHE_HOME/criticality/jdtls`, not in the project. Its first start
  takes several seconds.
- **csharp-ls** knows only what a `.csproj` or `.sln` holds. It runs with
  the `dotnet` on `PATH`, which must have the runtime it was built for
  (.NET 11 for 0.30), so an older SDK alone there keeps it from starting.
- **deno** is switched on for every JavaScript and TypeScript file, with
  or without a `deno.json`.
- **pylsp** is told which Python the project's is, since it looks names up
  in the one it runs in itself, which has the standard library and none of
  what the project installed: the virtual environment in the project folder
  (`.venv`, `venv`, `env` or `.env`, with a `pyvenv.cfg`), else the
  `python3` on `PATH`. The strip says which. One made after the server
  started is seen when it starts afresh. An environment kept elsewhere
  (poetry's and pipenv's by default) is not found: keep it in the project
  (`poetry config virtualenvs.in-project true`), or run the server inside
  it: `"python": "poetry run pylsp"` in `editor.servers`.

**Imported libraries.** A name from a library has a card, a definition to
go to and completions when the language's server can find the library,
which is a matter of how the project is set up, not of the editor:

| | A library's names are known when |
|---|---|
| Rust | the file is in a Cargo project (a `Cargo.toml` above it) whose crates are fetched (`cargo fetch`, or one build). rust-analyzer reads them all when it starts: seconds for a small project, minutes for a large one, and the card says what it waits for meanwhile |
| Python | the library is in the project's virtual environment, or installed for the `python3` on `PATH` (see pylsp above). The standard library always |
| Go | the file is in a module (`go.mod`) and the module's dependencies are downloaded (`go mod download`). The standard library always |
| JavaScript, TypeScript | the package is in the project's `node_modules` and named in its `package.json`, or imported as deno does (`npm:`, `jsr:`, a URL, once cached). Node's own modules (`node:fs`) always |
| C, C++ | clangd knows the project's flags (see clangd above). The standard headers always |
| QML | the module is among those the shell itself imports from, or the project's own `qs.` folders (see qmlls above) |
| Lua | the library's folder is named in the project's `.luarc.json` (`workspace.library`). Lua's own (`string`, `table`) always |
| Nix | never in full: nil does not evaluate nixpkgs, so `lib.mkIf` gets a guessed type and no documentation. The builtins (`builtins.map`) are documented. Another server can be set (`"nix": "nixd"` in `editor.servers`) |
| Shell | a function of a file brought in with `source` has its comment; a command has its man page |

In every case the folder must be trusted first (below): until it is, no
server runs there, and only the shell's own words for keywords show.

**LANGUAGE SERVER HELD.** A server or a formatter runs the code of the
folder it works in, not just its text: rust-analyzer runs cargo, and so
the crate's `build.rs` and proc macros, and rustup picks the binary itself
from the folder's `rust-toolchain.toml` (rustfmt too); csharp-ls has
MSBuild read the project, whose targets are code; gopls follows
`go.mod`'s toolchain, lua-language-server loads the plugins `.luarc.json`
names, a formatter such as prettier loads the project's own plugins. A tree
unpacked from somewhere else and opened only to read one file would run
all that as you. So no server and no formatter is started for a file until
the folder it would run in (the server's project folder, above) is
trusted, whichever way the file was opened: the tree, `editor open`, the
file manager, a file restored at startup, the split and the bench. Until
then a slim line over the text says what is held and why, with the
folder: TRUST FOLDER (hold it; a click is not enough) starts the server
for the files already open there, and NOT NOW puts the line away for that
folder until the editor is opened again. Held, the file opens, edits,
highlights and saves as ever, only without a server and without
formatting: *Format on save* writes the file as it is, which the line
says.

Those tools also read files in the folders above their own: cargo's
`.cargo/config.toml` (which can name a program to wrap the compiler),
rustup's `rust-toolchain.toml`, a `Cargo.toml` (cargo looks above a
crate for the workspace it belongs to, and builds its other members too),
`go.work`, `node_modules` and `package.json`, `.prettierrc`, `.clangd`,
`compile_commands.json` (and `build/compile_commands.json`), `.luarc.json`,
`pyproject.toml`, `Directory.Build.props` and MSBuild's and NuGet's other
files of that kind, `flake.nix`, `.envrc` and the like. A trusted folder is
held too while one of them lies in a folder above it that is not trusted
itself (your home folder, and folders only root can write to such as
`/usr` and `/nix/store`, do not count): the line names the files. Remove
them, or trust the folder they are in. This is looked at again before
every start, every format and every save: a server already running
stops at a save once a file has been put above its folder, or the folder
made again in its place, and the line comes back.

Trust is kept in `editortrust.json` in the state folder, as a list of
folders by their real paths (links resolved), their inode numbers and
when they were made (a folder made again at once is often given the same
inode number; the time tells them apart where the filesystem keeps it). A
folder covers every folder in it, now and later, and a file is looked at
where it really is, so a link out of a trusted folder brings no trust with
it. Trust is for the folder as it is: one deleted and made again in the
same place (another archive unpacked to the same name) asks again. Never
trusted whole: `/`, your home folder, the folders your home is in
(`/home`), and a folder anyone can write to (`/tmp`, `/var/tmp`,
`/dev/shm`); a lone file there opens without a server or a formatter, and
the line says so instead of offering TRUST. A lone file's own folder
elsewhere (`~/Downloads`) may be trusted, and the line says plainly that it
has no project file and that trusting it covers whatever is put in it
later. The folders you already work in are not trusted beforehand: each
asks once. The gate is the built-in editor's: with `editor.engine` set to
Vim or nvim, and in the editor's terminal, your own program runs and
starts what it likes.

FORMAT (Ctrl+Shift+I) asks the server first and, when it can't, runs the
language's formatter over the text: as one undo step, the cursor kept on
its word and the view on the lines it showed. The text goes
to the formatter on stdin unless its command has `{temp}` (a temporary
copy of the text with the file's suffix); `{file}`, `{ext}` and `{dir}` are
the file's path, suffix and folder, and `{edition}` the Rust edition its
crate's `Cargo.toml` names (2021 without one). It runs in the file's real folder (once trusted) and has
10 s. `editor.formatters` overrides the table, `""` turns one off.

With `editor.formatOnSave` (*Format on save* in the EDIT menu) every save formats first.
The save never waits more than 4 s for it and never fails for it: a file
the formatter rejects (a syntax error), a formatter that hangs, or text
typed while it ran, and the file is written as it is with a short
"Saved unformatted" note saying why. Read-only files, files too big for
colours (over 1 MiB) and languages with nothing to format them are saved
as they are. The table:

| Language | Formatter |
|---|---|
| nix | `nixfmt -` |
| python | `black -q -` |
| c, cpp | `clang-format --assume-filename={file}` |
| go | `gofmt` |
| rust | `rustfmt --emit stdout --edition {edition}` |
| qml | `qmlformat {temp}` |
| javascript, typescript (and their React kinds), json, jsonc, markdown, css, scss, yaml | `deno fmt --ext={ext} -` |
| lua | `stylua -` |
| shellscript | `shfmt` |

**Sessions and recovery.** With `editor.restore`, the next start reopens
the last session's folder or workspace, files, tree and vty. The window
comes first, with every tab: the text of the file shown follows a moment
after, coloured, and the files behind other tabs after that, one at a time
(a tab picked before its turn has its text at once). With `editor.recovery`,
unsaved edits are copied to `$XDG_STATE_HOME/criticality/procedures` as you
type (two seconds after the last change, and as the shell is stopped).
A restart or a crash of the shell with the window open
[brings it back](#windows-after-a-restart) with them as they were;
otherwise the file comes back with them and the
prompt offers KEEP (the edits stay, still unsaved) or DISCARD (back to the
file on disk). A new file not saved yet (NEW FILE) is kept the same way.
A file changed on disk while it has no edits here is read again; with
edits, the prompt offers RELOAD or KEEP MINE, after a restart too if it
changed before or during one: edits are never dropped for it unasked, and
those of a file deleted meanwhile are there as a new file. A save checks the file is
still what was read, so a change the editor wasn't told of (a network
mount) brings up the same prompt rather than being overwritten. A file
that grows past `editor.maxFileMiB` on disk isn't read back: it is
marked CHANGED ON DISK. A file renamed or moved in the tree or in Fuel
handling keeps its tab, with its edits and undo.

**Limits.** Files over `editor.maxFileMiB` (4 MiB) and binary files are not
opened. Big files open without colours or a server. A link into the Nix
store opens read only: it can be read and copied but not typed in (SAVE
AS makes a copy you can edit). Files are saved as they came (UTF-8 or Latin-1, a
byte order mark and CRLF line endings kept, through a symlink to the file
it points to, the mode kept), by writing a copy and moving it over. There
is no multi-cursor.

### Vim keys

With `editor.vim` the text has Vim's modes. It starts in normal mode with
a block cursor; `i a I A o O s S c` and the rest go to insert mode, with a
bar cursor, and Escape or Ctrl+[ come back (they never put the editor, the
window or the bench away). The status strip's left end shows the mode
(NORMAL, INSERT, REPLACE, VISUAL, V-LINE), what you have typed of a command
so far (`2d`, `"a`) and `recording @q`; its messages (`"lib.nix" written`,
`E37: No write since last change`, `search hit BOTTOM`) show beside them.
A `:`, `/` or `?` line opens over the status strip, with the match count
as you type a search. What it has, checked key for key against nvim:

- **Motions:** `h j k l`, `w W b B e E ge gE`, `0 ^ $ g_ |`, `+ - _`,
  `gg G`, `{ }`, `%`, `f t F T ; ,`, `H M L`, `/ ? n N * # g* g#`, marks
  (`m`, then `'` or `` ` ``), all with counts.
- **Operators** with a motion, a text object or doubled for lines:
  `d y c > < = gu gU g~` and `gc` (comment); and `x X s S D C Y r R J gJ
  ~ p P gp gP`, `Ctrl+A`/`Ctrl+X` on numbers.
- **Text objects:** `iw aw iW aW`, quotes `i" a" i' a'` and `` i` a` ``,
  brackets `i( a( ib ab i[ a[ i{ a{ iB aB i< a<`, `it at` (tags) and `ip
  ap`; `gn gN` for the next match.
- **Visual mode:** `v` and `V` (or a drag over the line numbers), `o` to
  the other end, `gv`, then an operator or `I A r J ~ u U p`, or `:` for the
  lines.
- **Registers:** `"a`–`"z` (`"A` appends), `"0` the last yank, `"1`–`"9`
  deletes, `"_` none, `"+` and `"*` the system clipboard; the unnamed
  register is not the clipboard. Ctrl+R in insert mode and on the `:`
  line puts one in.
- **Undo and repeat:** `u` and Ctrl+R, each normal-mode change one step
  (a change and what you typed after it are one); `.` repeats the last
  change, with a new count if given. Macros: `qa`…`q`, `@a`, `@@`, `@:`.
- **Insert mode:** Ctrl+W and Ctrl+U delete a word or to where typing
  started, Ctrl+T and Ctrl+D indent and outdent, Ctrl+O one normal-mode
  command, Ctrl+N and Ctrl+P the completion list (Ctrl+Y takes, Ctrl+E
  puts it away). Auto-indent is taken back off a line left empty.
- **Scrolling:** Ctrl+D Ctrl+U Ctrl+F Ctrl+B Ctrl+E Ctrl+Y, `zz zt zb`
  (`z. z<CR> z-`).
- **The editor:** `gt gT` (and `3gt`) the tabs, `gd` (or Ctrl+]) the
  definition, `K` the card for the word, `gl` the faults' card, `]d [d`
  the next and previous fault, Ctrl+O and Ctrl+I (Tab) back and forward
  through the jumps (a search, `G`, `%`, a definition), Ctrl+W h / l / j
  the tree, the text and the vty, `ZZ ZQ`; the split's windows (Ctrl+W
  v s o w c, `:vs :sp :on`) in [Split view](#split-view).
- **`:` commands:** `:w` (`:w name` to save as), `:wa :q :q! :qa :wq :x
  :wqa`, `:e file` (relative to the project), `:e!`, `:bn :bp :bd`,
  `:tabe`, `:<line>`, `:s/pat/rep/flags` on any range (`%`, `'<,'>`,
  `.,+3`, marks; flags `g i I e n &`, a `c` is taken as yes to all), `:&`
  and `:&&`, `:d :y
  :j :> :< :sort :norm`, `:noh`, `:set nu wrap ts=4 sw=4 et ic scs hls`
  (and `no…`, `…?`), `:format`, `:term`, `:tree`, `:reg`, `:marks`. Up
  and Down on the `:` line go through what you ran before. Patterns are
  Vim's (`\<word\>`, `\(…\)`, `\v` very magic, `\c`); `ignorecase` and
  `smartcase` are on.

Ctrl+S and Ctrl+/ still save and comment in normal mode, and the keys Vim
has no use for (F3, F8, Alt+Left) keep their meaning. Not there: visual
block mode (Ctrl+V), `:g`, folds in the text, and replace with confirm
(`c`).

`editor.vimMaps` adds maps, Vim's notation on both sides, the modes
first: `{ "i jk": "<Esc>", "nv H": "^", "<Space>w": ":w<CR>" }`. A key that
starts a map waits a second for the rest (then it is typed as itself).
Maps aren't recursive.

In the tree the keys are a file manager's: `j k` (and counts), `h` shuts
a folder or goes to its parent, `l`, `o` or Enter do what a double click
does (a folder opens or shuts, a file opens), `gg G`, Ctrl+D
Ctrl+U Ctrl+F Ctrl+B, `/` finds a name as you type it (`n N` the next and
the one before; Enter keeps it, Escape goes back), `a` a new file, `A` a
new folder, `r` renames, `dd` deletes for good (it asks), `D` trashes,
`yy x p` copy, cut and paste, `zo zc za` open, shut and flip a folder, `zM`
shut them all, `-` (or Backspace) the folder above, `R` reads it again, `.`
the dot files, Space picks rows, `q` or Ctrl+W l back to the text, Ctrl+W
j the vty. The arrow keys work as always.

### nvim or Vim instead

With `editor.engine` set to `"nvim"`, `"vim"` or a command of your own
(`"nvim -u ~/.config/nvim/lean.lua"`, `"hx"`), files open in that editor
instead, with your own config, plugins and keys: a terminal tab (marked
with a terminal glyph) in the project folder, sized to the page and
coloured by the shell's terminal palette, beside the tree and the vty.

- **nvim** runs with a socket of its own in `$XDG_RUNTIME_DIR`
  (`--listen`), and every file opened after the first goes into it
  (`:drop`, at the line asked for), so there is one tab, as there is one
  nvim. Its title names the tab and says how many of its buffers are
  unsaved, which the header, the tree's dots and `editor unsaved` count.
  Closing the tab asks nvim for its unsaved buffers: with none it quits,
  with some the editor's question comes up (SAVE writes them all and
  quits, hold DISCARD quits without). When nvim can't answer (a plugin's
  prompt is up, or a plain quit is refused, as by a terminal buffer), the
  editor gives up after a few seconds and nvim's own `:confirm qall` asks
  in the tab instead. The files nvim has open are the session's, and come
  back into one nvim at the next start.
- **Vim** (and `vi`) get a tab a file. Its title says whether it has
  unsaved edits; closing the tab sends it `:confirm qall`, so Vim asks
  for itself.
- **Any other command** gets a tab a file, with `+<line>` and the file's
  path last on its command line; quit it from inside (its tab's close key
  says so).

The tab goes when the editor in it quits. Every key is the editor's,
Escape and Ctrl+W included, but for the editor's few that work from
anywhere: F4 or Ctrl+` (the vty), Ctrl+Shift+E, F and G (the tree, the
search, git), Ctrl+1 (back to the text), and Ctrl+Tab / Ctrl+Shift+Tab (Ctrl+PgDn / Ctrl+PgUp) to the
next and previous tab. A click on the screen gives it the keys; Ctrl+Shift+C
and Ctrl+Shift+V copy and paste as in the terminal tray. FIND, FORMAT,
FAULTS and the status strip are the built-in editor's and do nothing for
these tabs: nvim has its own. An engine that isn't installed (not on
`PATH`) is said once, and files open in the built-in editor instead.

### The editor in a process of its own

With `editor.ownProcess` on (Settings, Text editor, "In its own process";
off by default while it is new) the editor runs beside the shell instead
of in it. A big file, a slow language server's answer or a crash in the
editor then can't hold up or take down the bar, and its memory is given
back a while after you close it. The setting is read as the shell starts,
so turning it on or off waits for the next restart; the files, the session
and the trusted folders are the same either way.

Every way to open a file goes there: Fuel handling, the launcher, the
rack, links in the assistant's replies, the shortcuts and `crit-shell ipc
call editor`. What differs:

- There is no [bench](#the-bench), as another process's editor can't be
  shown inside the assistant's plate or window. The editor's keys there,
  `criticality:editorBench` and `editor bench` open the editor's window.
- The first opening is slower (the process starts: about 0.4 s against
  0.2 s), the next ones quicker (about 0.1 s). While it is loaded it takes
  about 180 MB, where the editor in the shell adds 80 to 100 MB.
- Closed, it is hidden with everything in it, as ever. After
  `windows.keepAlive` minutes (60) it ends, and the next opening brings the
  session back: the files, your place in them, the tree and the vty, but not
  the undo history or the vty's old shell. It never ends by itself with an
  unsaved edit, with a program running in the vty, with a file open in nvim
  or another engine, or while it is moving files.
- If it crashes with its window open it is started again, with its files
  and, with `editor.recovery`, the unsaved edits up to two seconds before.
- A restart of the shell ends it, and so does a crash of the shell: with
  `editor.recovery` it writes the recovery copies of your unsaved edits
  first. If its window was open the new shell starts it again, with its
  files and those edits; if not, the editor you open next has them.
- Open and Save as bring up the shell's [file picker](#file-picker), as
  ever. While one is out the editor does not end by itself, closed or not.
- Files copied, moved and trashed in its tree are its own jobs, not Fuel
  handling's: a name that is already taken is asked about in the editor's
  window, and the line under the tree says what the job is doing, with
  CANCEL while it runs and UNDO after. The keyboard then goes back to what
  had it, the text or the tree; and asked while you type, the question takes
  no letter for an answer until the keys have rested a moment. The
  jobs are not in Fuel handling's job list, and its UNDO does not take them
  back.

`crit-shell ipc call app-host status` says whether it is running and has
unsaved work, `crit-shell ipc call app-host stop editor` ends it (not with
unsaved work; `app-host kill editor` does, whatever it holds), and
`crit-shell app editor log` is its log. Only the shell can start it:
`crit-shell app editor` in a terminal says so and ends.

## Timer and stopwatch

A plate out of the right side of the frame, from a lit slot below the
calculator's (beside it in the top frame, along a bottom bar): click the slot, use the tool rack's TIMER or STOPWATCH key
(`:timer`, `:stopwatch` in the launcher), the global shortcuts
`criticality:timer` and `criticality:stopwatch` (no keys by default), or
`crit-shell ipc call timer toggle`. The hourglass and stopwatch keys in its
header switch between the two. Both run on whether the plate is out or
not, and through a restart of the shell; the slot glows while either runs.

- **Timer**: a preset key (`timer.presets`, 1, 5, 10 and 25 minutes unless
  you say otherwise) starts it at once. Or key a time in as on a microwave,
  from the right (5 0 0 is 5:00, 1 3 0 0 0 is 1:30:00), and START. PAUSE
  and RESUME; +1M adds a minute, running or not; RESET puts it back to what
  it was set to. When it goes off a bell rings (for `timer.ring` seconds;
  -1 until stopped), a toast says so and the slot flashes red until it is
  stopped: STOP, any key, a click on the plate or the slot. +1M on a timer
  that has gone off runs it a minute more.
- **Stopwatch**: START and STOP; LAP while it runs keeps a split; RESET
  while it is stopped. The laps are listed latest first, each with its
  split (that lap alone) and the total at the lap. Once there are two, the
  fastest lap's number shows green and the slowest's red, with a key
  saying so under the list.

On the keyboard: digits key a time in, Enter or Space start and stop, L
laps, R or Delete resets, + adds a minute, Tab turns to the other, Backspace
rubs a digit out, Escape clears what is keyed in and then puts it away. The
lock key in its header keeps it out, as on the calculator.

```bash
crit-shell ipc call timer start 25m     # set it and start it: 90s, 5m, 1h30m, 1:30, or minutes
crit-shell ipc call timer status        # or pause, resume, reset, stop (the bell), toggle, open, close
crit-shell ipc call stopwatch toggle    # the plate on the stopwatch; or start, stop, lap, reset, status
```

## Checklist

A list of things to do or to try, each ticked off when it is done, on a
plate out of the right side of the frame, from a lit slot below the
timer's (the CHECKLIST key of the service bay, where its legend says how
many items are left): click the slot or the key, use the global shortcut
`criticality:checklist` (no key by default), or run
`crit-shell ipc call checklist toggle`. Anybody can fill it: you, on the
line at its foot, or a script or the assistant over IPC. That is what it is
first of all for: what is to be tried by hand after a change waits on the
frame, not in a chat.

- A click on a line ticks it: its box is checked and its words struck
  out. A click again takes the tick off. The header says how many are
  ticked of how many, the foot how many are left.
- With the pointer on a line, the mark at its end takes it off the list.
  CLEAR TICKED at the foot takes off every ticked one.
- Under that mark is the key that writes a **discrepancy** on the item
  (its hint says ADD DISCREPANCY): what went wrong, or was not as it
  should be, when you tried it. A box slides out below the line and has
  the keyboard: type, and Enter or SAVE keeps it on the item, in amber
  under its words, ticked or not. Escape puts the box away with nothing
  kept (with `windows.vimFields` on, the first Escape leaves insert
  mode). The same key on an item that has one opens it to change; TAKE
  OFF, or saving it empty, removes it. What is typed stays in the box
  while the plate is away. A discrepancy goes with its item when that is
  taken off the list, so read them first: `checklist discrepancies`
  prints them all in full, which is how the assistant learns what you
  found.
- Type on the line at the foot and press Enter to add an item. Written
  `group: the item`, it goes under that group's heading if there is such
  a group already (whatever its case); otherwise the colon is part of the
  item. Escape empties the line, then puts the plate away.
- What is left to try by hand for a cleared work order comes here under
  the order's title (`shiftlog toTry`, [Shift log](#shift-log-file-manager-and-the-mimic-panel)).
- An item may belong to a group, which is the heading it stands under.
  Items of no group come first, then the groups in the order their first
  items were added. A heading goes with its last item.
- A long item is wrapped, never cut, and a list longer than the plate
  scrolls on it.

The lock key in its header keeps it out, as on the calculator: a click
elsewhere then only takes the keyboard from it. Locked, it also stays out
while another tool's plate is brought out (unlocked, it goes as they
come), so it can be read beside what is being tried; drag it along the
frame by its gussets to where it is out of the way
([Moving a plate](#moving-a-plate)).

```bash
crit-shell ipc call checklist add "the bar's menu opens" "After the rebuild"   # prints the item's id; "" for no group
crit-shell ipc call checklist list             # a line each: id, [x] or [ ], group, text
crit-shell ipc call checklist tick k3fq        # by id, or by words only one item holds: tick "menu opens"
crit-shell ipc call checklist untick k3fq      # or remove k3fq
crit-shell ipc call checklist clear            # takes off the ticked ones; clearAll empties the list
crit-shell ipc call checklist discrepancy k3fq "the menu opens under the bar"   # write one on an item, named as for tick; "" takes it off
crit-shell ipc call checklist discrepancies    # every item that has one: its line as in list, the discrepancy in full under it
```

`list` prints an item's discrepancy too, on a line of its own under the
item (`      discrepancy: ...`).

The list is kept in `$XDG_STATE_HOME/criticality/checklist.json`
(`{"items": [{"id", "text", "group", "done", "created"}]}`, and
`"discrepancy"` on an item that has one), through a
restart of the shell, and the file is read again when another program
changes it: an item written there with no `id` is given one, and what
else an item holds there is kept as it is. (A file
first made while the shell runs is seen at its next start, or at the next
change made through the shell.)

## Shift handover

What the shift before left, on one plate driven up out of the bottom
frame, in the middle, where the launcher comes out. Three lines:

- **Work orders**: how many hang open in the shift log and how many of
  them are urgent, with the titles of the first three, the most pressing
  first.
- **Checklist**: how many items are left of how many, with the first
  three of them.
- **Annunciator**: how many alarm windows tripped since the login before
  this one (the time is given), each counted once, with their legends;
  and how many are not acknowledged, or still standing. A window still
  lit from longer ago is said too.

A press on a line, or its number (1, 2, 3), leads to its place and puts
the plate away: the shift log's window on WORK ORDERS, the checklist's
plate, the annunciator on the bar. Any other key, DISMISS or a click
elsewhere puts it away and leads nowhere. It reads its lines while it is
out, and follows them (an alarm that trips a moment after login is on
its line); put away, it reads nothing.

The **lock key** at the right of its header keeps it out, as a tool
plate's does: a click elsewhere, a key or the close-window key then only
take the keyboard from it. DISMISS, the lock key again and then any of
those, `handover close` or toggle, the launcher or the emoji picker coming
out where it is, and a fullscreen window put it away.

At login it is off as it comes: with `handover.atLogin` on (Settings, Shift
handover), it comes by itself once as you log in, a few seconds after the
shell is up, and only if one of the lines has something to say. Once a
login means the first shell of a login session: a restart of the shell
inside it (a rebuild, the restart key) brings nothing
(`services/Login.qml` tells the two apart by a file in
`$XDG_RUNTIME_DIR`). Whatever the setting, it comes when asked for:

```bash
crit-shell ipc call handover open      # or toggle, close
crit-shell ipc call handover status    # the three lines, as text
```

Without it, a login says of all this only what each part says for itself:
the annunciator trips again (horn or chime, a toast with ACK, the bar's
lamp) every window that stands and was not acknowledged before, and
UNPLANNED SHUTDOWN after a hard power-off; the shift log and the checklist
say nothing until looked at (the service bay's LOG and CHECKLIST keys
read `3 OPEN` and `5 LEFT` once its rail is out).

When this login began and the one before it did are kept in
`$XDG_STATE_HOME/criticality/handover.json` (`{"began", "since"}`, epoch
ms); the alarms are read from the annunciator's own history.

### What is new since the last build

Under the three lines the same plate lists what changed in the shell
since the build that ran before: for each change its heading, its day
and a sentence or two on what is different. The things to go and try are
not on the plate: TRY puts them on the checklist.

- After a rebuild (any start of the shell that finds changes it has not
  shown yet) the plate comes by itself, headed AFTER A REBUILD, with NEW
  SINCE THE LAST BUILD and how many. `handover.news` off: it waits until
  asked for.
- A rebuild restarts the shell under whatever you are doing, so a plate
  that came this way does not take the keyboard: what you type goes on
  to your window. The pointer on the plate (or a press on it) gives it
  the keys; DISMISS and the close-window key put it away at any time.
- **TRY** on an entry puts its lines on the [checklist](#checklist), under
  the entry's heading, and then reads ON LIST. **ALL TO CHECKLIST**, or the
  A key, does it for every entry listed. A line there already is not
  added twice.
- Put away, the plate has shown them: the next rebuild lists only what
  comes after. With nothing new, the plate asked for lists the last five
  changes instead (NOTHING NEW · THE LATEST CHANGES).
- At most twelve entries are listed; the list is a few entries tall and
  scrolls for the rest.

```bash
crit-shell ipc call handover news           # what is new, as text: day, id, heading, what to try
crit-shell ipc call handover tryOut all     # every entry listed onto the checklist; or an entry's id
crit-shell ipc call handover open           # the plate again
```

An installed shell has no history to ask, so the changes are kept in a
file shipped with it, `assets/NEWS.md`, an entry added with each change,
the newest first (its form is said at its head, and a static check holds
it). The shell reads it once as it starts and remembers the newest entry
it has shown by its id in `$XDG_STATE_HOME/criticality/news.json`
(`{"seen": "an-id"}`). A machine with no such file has been shown nothing
and is shown nothing: the newest entry is written down, and what a later
build adds is new. To see an older stretch again, put the id of the entry
before it in that file and restart the shell.

## Emoji picker

The glyph register comes up out of the bottom frame where the launcher does,
with the global shortcut `criticality:emoji` or
`crit-shell ipc call emoji toggle`. It holds three tables, EMOJI, SYMBOLS and NF
(Ctrl+Tab switches), and opens on the one you used last;
`criticality:symbols` or `ipc call emoji symbols` opens it on the symbols,
`ipc call emoji nerd` on NF. NF is the glyphs
[Nerd Fonts](https://www.nerdfonts.com) adds to a font (logos, devicons,
Material Design, Font Awesome, ...), found by the class nerdfonts.com gives
them (`nf-linux-nixos`); they only show where the text's font is a Nerd Font.
Type to search by name or keyword (`lol`, `tada`, `us` for the flag,
`infinity`, `rightwards`); the arrows pick, Tab jumps a group, and Enter
puts the pick on the clipboard and pastes it into the window you were typing
in (Hyprland presses Ctrl+V for it, or Ctrl+Shift+V in a terminal). Shift+Enter (or Shift+click) only copies it. The keys along the
top jump to a group; the clock key, first, to the ones you used lately in
that table, which is where it opens. The swatches set the skin tone for
emoji that take one. Recent picks, the tone and the table are remembered.

The tables are built by scripts in `tools/` (run one to update its table;
it says how):

- `assets/emoji.tsv` (`gen-emoji.py`): every fully-qualified emoji in
  Unicode 17 with CLDR's English keywords, drawn in Noto Color Emoji.
- `assets/nerd.tsv` (`gen-nerd.py`): the 10,700 glyphs Nerd Fonts 3 adds,
  in 14 sets with the logos first, named from its `glyphnames.json` (MIT),
  and only those the bundled Hack Nerd Font has, which they're drawn in.
- `assets/symbols.tsv` (`gen-symbols.py`): about 1,800 Unicode symbols in
  13 groups (arrows, maths, Greek, Latin letters with accents, currency,
  punctuation, letterlike, numbers and fractions, technical, box drawing,
  shapes, miscellaneous symbols, dingbats), named from Unicode with CLDR's
  keywords, and only those DejaVu draws, which they're drawn in.

## Tool rack

The desk's small instruments on one plate, floating up in the middle of the
screen with the global shortcut `criticality:tools` (Super+G in
`criticality.lua`) or `crit-shell ipc call tools toggle`. Click a key,
press its number (0 for the tenth), or pick one with the arrows and Enter;
Escape or a click elsewhere puts it away.

1. **Screenshot**: the shutter ([Screenshots](#screenshots)).
2. **Text grab**: the shutter again, but the region you pick is read by
   `tesseract` and its text goes on the clipboard; a toast shows what was
   read. The shot itself is thrown away. `screenshot.textLanguages` sets the
   languages (`"eng+deu"`), each needing tesseract's data for it.
3. **Colour pick**: `hyprpicker`; click a pixel and its hex code goes on the
   clipboard.
4. **Emoji**: the [emoji picker](#emoji-picker).
5. **Clipboard**: the clipboard history, on the rack's own plate.
6. **Cheatsheet**: the [cheatsheet](#cheatsheet).
7. **Calculator**: the [calculator](#calculator).
8. **Timer** and 9. **Stopwatch**: the [timer and stopwatch](#timer-and-stopwatch).
0. **Key trace**: press a key and read what it is: its keysym and name, the
   XKB and evdev key codes, Qt's name for it, the modifiers held and the text
   it types, with the last few keys along the bottom. Keys the compositor
   has bound never reach it. Escape twice goes back. A key the kernel has no
   name for reads UNKNOWN (key code 248); `tools.keyNames` gives a key code
   a name of your own.

The rest, with no number keys:

- **QR read**: pick a region; `zbarimg` reads its QR code, shown with COPY
  and (for a link) OPEN.
- **QR make**: the clipboard's text as a QR code (`qrencode`); SAVE puts it
  beside your screenshots, COPY on the clipboard.
- **Ruler**: drag, or click both ends, for the distance and width × height
  in logical and physical pixels; C copies it.
- **Magnifier**: a 2× to 16× lens over a still of the screen (wheel or
  +/-).
- **Archive**: a picture viewer for every image under your pictures
  directory (xdg `PICTURES`, else `~/Pictures`; subfolders too, hidden
  ones left out), with your screenshots and recordings. ALL, PICTURES,
  SCREENSHOTS and RECORDINGS pick a view, FOLDER narrows it to one
  folder, and SORT orders it by DATE, NAME or SIZE (press the lit key
  again to turn the order round). Thumbnails are decoded small and only
  while in view. Double-click a picture (or press Space) to hold it up
  large on the light table: PREV and NEXT (Left, Right), FIT and 1:1
  (Z toggles), BACK (Escape; the window stays). OPEN hands the file to
  its app (Enter), DARKROOM takes a picture to the screenshot preview to
  mark up, COPY PATH, DELETE to the trash (pressed twice: the line
  names the whole path first; with no `gio`, it deletes for good). A
  picture reached through a link under the pictures folder is shown but
  never deleted from here: the line says so. TRIM takes a
  recording to [TRIM VIDEO](#trim-video). The list is read when the window opens and
  on RELOAD (at most 6,000 files, newest kept).
- **Checksum**: the MD5, SHA-1, SHA-256 and SHA-512 sums of a text you
  type or paste, or of a file (FILE, then its path, BROWSE for the
  [file picker](#file-picker), or drop the file on the window), each with a COPY key. Paste the sum it should have on the
  EXPECT line and the window says which one it matches, or NO MATCH (case,
  spaces and a file name after the sum don't count). Needs `md5sum` and
  the `sha*sum` tools (coreutils).
- **Scratch pad**: a text turned to or from base64 (the URL-safe letters
  and a missing padding are read too) and URL encoding, or a piece of JSON
  laid out or packed. Type or paste it above, press a key, and the result
  is below: COPY it, or OUT TO IN sends it back up for another turn. What
  can't be turned says why (NOT BASE64, NOT JSON and where).
  `crit-shell ipc call instruments convert <b64enc|b64dec|urlenc|urldec|pretty|minify> <text>`
  does a turn from the command line.
- **Regex**: a regular expression tried on a text as you type either. Its
  matches are lit in the text and listed with their place and their groups
  (a named group by its name). The keys beside the pattern are the flags:
  `g` every match and not only the first, `i` any case, `m` `^` and `$` at
  each line, `s` the dot takes a line end. The expressions are
  JavaScript's, the shell's own: lookbehind and named groups work, POSIX
  classes like `[[:alpha:]]` and PCRE's extras don't. The first 200
  matches are lit and listed.
- **Converter**: UNITS and TIME ZONES. Units: pick a family (length,
  mass, temperature, data in SI and binary sizes, area, volume, speed,
  time, pressure, energy), type a value (a comma for the point is fine),
  pick the unit from and to (the arrows key swaps them): the answer is in
  large, and the value in every other unit of the family is listed below
  it (click one to make it the unit to). The factors are the definitions
  (the inch 0.0254 m, the pound 0.45359237 kg, the US gallon 231 cubic
  inches) in `modules/tools/Measures.js`. Time zones: a time
  (`2027-03-28 14:30`, or empty for now) on the clock in one zone, shown in
  each zone of `tools.zones` with its abbreviation, its offset from UTC, a
  lamp when summer time is on there, and the day when it is another one.
  The rules come from the system's zone data through Qt (`ZoneClock`), so
  each zone is read with its rules on that day; a time that is skipped as
  summer time starts says so and is read as the time it comes to. The
  time is read on the clock of the zone it is in, whatever the machine's
  own zone. Add a
  zone below the list, take one off with its minus key.
  `crit-shell ipc call instruments unitconvert 3 mi km` converts from the
  command line, by the units' short names.
- **Trim video**: [TRIM VIDEO](#trim-video), the video trimmer (cuts, clips
  joined, crop, speed, a smaller file), on its list of your videos.
- **Trim sound**: the [sound trimmer](#sound-trimmer), on its list of your
  sound files.

Each can be run by itself: `crit-shell ipc call tools run <key>` (`shot`,
`text`, `colour`, `emoji`, `clipboard`, `cheatsheet`, `calc`, `timer`,
`stopwatch`, `keys`, `qrread`, `qrmake`, `ruler`, `magnifier`, `archive`,
`hash`, `scratch`, `regex`, `converter`, `trim`, `soundtrim`; and any other app of the apparatus
rack by its key, as `services/ShellApps.qml` names it: `files`,
`settings`, `grapher`, `units`, `term`, ...),
`crit-shell ipc call instruments <qrread|qrmake|ruler|magnifier|archive|hash|scratch|regex|converter|trim|soundtrim|close>`,
or as a [launcher command](#launcher). `instruments hashfile <path>` opens
the checksum window on a file, `instruments hashtext <text>` on a text,
and `instruments sums` prints what it worked out.

The clipboard history (`criticality:clipboard`, Super+V, or `ipc call tools
clipboard`) lists what `cliphist` has kept, newest first, with the one under
the cursor in full on the right (an image is shown). Type to search; the
arrows pick, Enter pastes it into the window you were in (`tools.paste`;
Shift+Enter only copies), Shift+Delete or its × erases it, and holding WIPE
LOG empties the history. The shell only reads the history: run cliphist's
watchers with your session, as most setups already do:

```bash
wl-paste --type text --watch cliphist store
wl-paste --type image --watch cliphist store
```

```bash
crit-shell ipc call tools toggle        # or open, close
crit-shell ipc call tools clipboard     # straight to the clipboard history
```

### Trim video

TRIM VIDEO, the video trimmer, is a small video editor too: it cuts the two
ends off a video and spans out of its middle, joins clips, crops, speeds up
and slows down, turns the sound down, and saves smaller. It has no timeline
of tracks, no titles and no effects. It opens by itself on a recording you
have just made (`recording.trimAfter`), from TRIM VIDEO on the tool rack or
the apps rack, from the archive's TRIM key, as `:trimvideo` in the launcher
(`:trim`, its old name, still finds it, and so do the words "edit video",
"join" and "crop"), or on any file. Its IPC calls and its key for
`tools run` kept the old name, `trim`, so binds made for them still work:

```bash
crit-shell ipc call instruments trim                  # the list of videos
crit-shell ipc call instruments trimfile ~/Videos/clip.mp4
```

With no file it lists your videos, newest first (the recordings directory,
then your XDG videos directory). Type to search them by name in the field
above the list, as in the [sound trimmer](#sound-trimmer)'s; it takes a
path typed or pasted in too, or pick a file with BROWSE beside it
([file picker](#file-picker)). Enter or a second click opens one, and so
does a file let go on the window.

The video plays over a strip of its frames with a green handle at each end.
What lies between the handles is kept, and plays round and round; the rest
is dimmed. Drag a handle and the picture follows it, or click the strip to
move the playhead and press SET IN or SET OUT.

**Cuts.** Drag along the strip to mark a span (with Shift, one more), or
press MARK where it begins and again where it ends; a click on a marked
span takes it back. CUT takes what is marked out and closes the clip up
over it, with a seam where it was. A span marked and not yet cut is left out
of what is saved all the same.

**Clips.** ADD CLIP brings the list back for one more, which goes in after
the one in front; a file let go on the window goes in at the end. With two or more a rail of them lies over
the strip, in the order they come out, each about as wide as it is long.
Click one to work on it, drag it along to put it elsewhere. The keys beside
the rail move it one place, add another, or take it out of the edit (its
file is never touched). Each has its own ends, cuts, crop, speed and sound.
The first gives the picture's size, its frame rate and the name of what is
saved. The others are made to fit whole on it, with black bars where they
have another shape, and one without sound is silent.

**Crop.** CROP lays the crop over the whole picture: drag its sides, its
corners or its middle, or pick a shape (16:9, 4:3, 1:1, 4:5, 9:16) that it
is then held to. WHOLE takes it off. CROP again, or Escape, goes back to
the picture as it comes out.

**Speed and sound.** SPEED goes from a quarter to four times; the sound
keeps its pitch. The slide beside the picture turns the clip's sound down,
from its own level to OFF, and the key with the speaker mutes it.

**Undo.** UNDO and REDO go through every one of these steps, up to 200 back.
A drag is a single one.

| Key | Does |
|---|---|
| Space, or a click on the picture | play, pause |
| I, O | the start, the end, at the playhead |
| ← → | a second back or on (with Shift, a tenth), and into the next clip |
| Home, End | to the start or the end of what is kept |
| M | mark from here, and to here |
| Delete, C | cut what is marked, unmark it |
| Ctrl+Z, Ctrl+Shift+Z | undo, redo |
| ↑ ↓, 0, V | the clip's sound up and down (Shift: further), its own level, mute |
| [ ] | slower, faster |
| B | crop; the arrows then move it (Shift: further) |
| R | the clip whole again, as it was |
| A | add a clip |
| PgUp, PgDn | the clip before, after (with Ctrl, move it there) |
| Ctrl+S | save |

PLAY shows what comes out: it goes over the cuts and from clip to clip at
the speed, the level and the crop of each. Two things it can't show, and
the line beside the save keys says so when they count: what a lower quality
costs the picture, and HDR as SDR. At a cut it may leave the last frame or
two of a stretch out, which the saved file does not. In a recording of a
screen on which nothing moved for a while there are no frames for that long,
and the playhead waits as well until something does.

**Saving.** SAVE COPY writes `<name>_trim` beside the video when only its
ends are off, and EXPORT writes `<name>_edit` for all else (`_edit2` if
there is one: nothing is ever written over). SAVE OVER, with one clip and
pressed twice, puts it in the video's place; the original goes to the trash.
If it can't, the original stays and what was made is saved beside it. The
bar shows how far it has come; CANCEL stops it and takes away what was half
made, as does a failure, whose reason in ffmpeg's words is shown. It goes on with the
window shut, but not over a restart of the shell.

With only its ends off (or its sound off) the video's streams are copied as
they are, which takes a moment even for hours of video and loses nothing. A
copy can only begin on a keyframe, though, so the start falls back to the
last one before your handle (up to a couple of seconds, by how the video was
encoded); the end is where you put it. EXACT encodes the video again
instead and begins on the very frame. Every other change encodes it too:
H.264 and AAC in the video's own kind of file (an .avi comes out as .mp4),
VP9 and Opus for a .webm.

- **SIZE**: ORIGINAL, 1080p, 720p or 480p, by the shorter side. A smaller
  video is never made larger.
- **QUALITY**: HIGH, MEDIUM or LOW, each a smaller file than the one before;
  or FIT IN a number of MB (a million bytes each), which encodes in two
  passes and is kept under that. It uses most of the room you give it, so a
  video that was well under it can come out larger than it was. Too few for
  its length is said at once.

A video that a phone turned by a label comes out upright. One whose frames come
unevenly, as screen recordings often do, comes out at a steady rate. HDR
comes out as SDR, and surround sound in stereo. Subtitles and chapters are
not kept when it is encoded again.

It needs `ffmpeg`, and Qt Multimedia with its FFmpeg backend to play the
video; the Nix package brings both. Without Qt Multimedia the window says
so, and the video can still be cut and saved.

### Sound trimmer

The twin of [TRIM VIDEO](#trim-video) for sound: a window that cuts the two ends off a sound
file, and spans out of its middle if you want, and nothing more. It opens from TRIM SOUND on the tool rack or the
[apparatus rack](#apparatus-rack), as
`:soundtrim` in the launcher, or on any file:

```bash
crit-shell ipc call instruments soundtrim             # the list of sound files
crit-shell ipc call instruments soundtrimfile ~/Music/take.wav
crit-shell soundtrim take.wav                        # from your folder
```

A path there starts from `/` or `~`; a relative one is taken from your home
folder, since the shell can't tell where you typed it (`"$PWD/take.wav"`
for the folder you are in).

With no file it lists your sound files, newest first: WAV, MP3, FLAC, Ogg,
Opus, M4A, AAC, AIFF, WavPack and MKA, from your XDG music directory, your
own sounds (`sounds.directory`) and your XDG downloads directory (a few
levels deep, hidden folders left out), and the screen recordings (MP4, MKV
and WebM from the recordings directory), whose sound it cuts. Enter
or a second click opens one; so do one picked with BROWSE
([file picker](#file-picker)) and a file dropped on the window.

Type in the field above the list to search it: at each key only the files
with those letters somewhere in their names stay, capitals or not, as in a
folder of [Fuel handling](#fuel-handling). Up and Down pick one, Enter
opens it, Escape empties the field, and the header counts what is found
(3 OF 120 SOUND FILES). The field takes a path typed or pasted in as well:
anything with a `/` in it, or a `~` first, is a path, and Enter opens it.

To have it open sound files from anywhere, a double click in a file
manager or `xdg-open`, turn on **Settings › Tools › Open sound files in
Trim sound** (`tools.soundTrimDefault`, off by default). It is then the
default for every kind of sound file above. Turned off, they open in
whatever they opened in before. The shell writes this in
`~/.config/hyprland-mimeapps.list`, a list of defaults for Hyprland alone
that goes before `mimeapps.list`; it changes only its own lines there and
never `mimeapps.list` itself, so it works beside Home Manager's
`xdg.mimeApps` too. While it is on, another default picked for a sound file
(ALWAYS in Open with) waits until it is off. The package installs the entry
it names, `criticality-soundtrim.desktop`, whose `Exec` is
`crit-shell soundtrim %f`, so after a restart onto a new build it needs the
shell of that build running. A file opened this way comes up in the trimmer
in place of the one it shows, and the window comes to the workspace you are
on.

The file shows as its waveform, with a handle at each end. What lies
between the handles is kept; the rest is dimmed. Drag a handle (press on
it, or outside the handles), or click and the nearer one comes there. The
handle that is lit is the one the arrow keys move; Tab, or a click on
START or END, lights the other. The readings give both ends, what is
kept and the whole length. PLAY plays what is kept, from the start
handle, and stops at the end handle. The playhead, the upright line that
crosses the waveform with the sound, moves at every frame of the screen,
so you can see what you hear.

The upright slide to the right of the waveform is the volume: at the top
the sound is at its own level, further down it is quieter, and at the
bottom (OFF) silent. Drag it, press where you want it, turn the wheel
over it or use the up and down arrows; a double click, or `0`, puts it
back at the top. LEVEL reads how far down it is, in decibels and as a
share (-6 dB · 50%). What plays is turned down at once, the waveform
sinks with it (its own level stays behind, dim), and SAVE and SAVE OVER
write the sound at that level, as finely as the file can hold. It only
turns a sound down: left at the top, the sound is written as it is.

To take something out of the middle as well, drag across it between the
handles: the span is marked, dimmed and struck through in amber. A plain
drag marks a span in place of the ones there
were; hold Shift as you drag to add one more. A click on a span takes its
mark off, C or UNMARK takes them all off, and MARKED reads how much they
come to. PLAY goes over the marked spans, and LOOP skips them every round.

CUT (or Delete) takes the marked spans out of the waveform and pulls the
two sides together, with a thin amber seam where they meet. Everything
then goes by the shorter sound: the clock, the handles, PLAY and LOOP, and
the next span you mark, so you can cut again and again. CUT OUT reads how
much has gone, KEPT what is left. UNDO (Ctrl+Z) puts the last cut back, its
span marked as it was, and REDO (Ctrl+Shift+Z) cuts it again, one step
for each cut. R (RESET) puts everything back at once, and that can be
undone too. None of this touches the file: only SAVE writes a copy, and
only SAVE OVER writes the file. Spans still marked when you save are cut
out as well, so CUT is there to see and hear the result first, not a step
you must take. CUT is dark while nothing is marked, or when less than a
tenth of a second would be left. Opening another file forgets the cuts.

On save the pieces either side of each cut are joined end
to end, with no crossfade, so the copy is exactly as long as KEPT says;
each side of a join fades over 5 ms, too short to hear as a gap, so that
the join does not click.

With LOOP lit PLAY goes round instead of stopping: back to the start handle
each time it reaches the end one, until you stop it. Move a handle while
it loops (drag it, or the arrows) and the loop follows; drag the start
handle past the playhead and it starts again from there. Put LOOP out
while it plays and it plays on to the end handle and stops.

| Key | Does |
|---|---|
| Space | play, stop |
| Tab | light the other handle |
| ← → | move the lit handle a tenth of a second (with Shift, a second) |
| L | LOOP on or off |
| F | FADE on or off |
| ↑ ↓ | the volume up, down by a decibel (three where it is faint; with Shift, six) |
| 0 | the volume back at the sound's own level |
| Delete | CUT: take the marked spans out and close the sound up |
| C | UNMARK: take the mark off every span |
| Ctrl+Z | UNDO the last cut |
| Ctrl+Shift+Z | REDO it |
| R | everything cut out back, both handles to the ends, no marks, and the sound's own level |
| Ctrl+S | SAVE |
| Escape | stop playing, or put the question away |

SAVE writes `<name>-trim` beside the file, in the same format, and never
touches the file itself. Only the sound is kept, so a video's sound, or a
file whose name has no sound file's ending, gets the ending of its sound's
own kind: a recording `take.mp4` gives `take-trim.m4a`. If there is a `<name>-trim` already, it asks
first: REPLACE IT, or KEEP BOTH (the new one is `<name>-trim2`). The cut is
where you put the handles: the sound is encoded again in the codec it was
in, so a WAV or FLAC stays lossless and exact to the sample, and an MP3,
Ogg, Opus or AAC file is encoded again at its own bit rate (its length
can come out a few milliseconds over, as those codecs work in frames). FADE fades the two ends in and out over
half a second (or a quarter of what is kept, when that is shorter), and
PLAY lets you hear it. With spans cut out, the ends it fades are those of
the joined copy.

SAVE OVER cuts the file itself, with no copy: what lies outside the
handles, and in the spans, is gone for good, so it asks first (SAVE OVER IT, or CANCEL). The
window then shows what is left, ready for another cut. Move a handle,
change FADE or the spans while it asks and the question goes away: it
was about the cut as it then was. A link stays a link, and the file it points at is
the one cut; a cover picture in the file is kept. Nothing but what you
cut off may be lost this way, so the key is there for sound files only,
and a file that is a video under a sound file's name, or that holds a
second track, is refused (a video would lose its picture: SAVE writes
its sound as a file of its own). So is a read-only file. Two things to
know: an MP3, Ogg, Opus or AAC
file loses a little each time it is encoded again, so cut those once
rather than over and over (a WAV or FLAC loses nothing); and a sound of
the shell's own, saved over in your sounds folder, is heard as it was
until the shell is next started, since the shell keeps the sounds it has
played.

The waveform is read once by `ffmpeg` in a process of its own, so even an
hour of sound takes only a few seconds and the shell does not wait for it.
PLAY needs Qt Multimedia, as TRIM VIDEO does; without it the rest of the
window works and says what is missing.

## On-screen keyboard

A keyboard for touchscreens (`osk.enabled`) that floats over the windows
instead of pushing them up: half the screen wide (`osk.width`), wherever you
leave it. It types through Wayland's input-method and virtual-keyboard
protocols, so no other program is needed, in apps that use text-input
(GTK, Qt 6, Firefox, foot, ...). XWayland apps don't ask for it: bring it up by
hand there.

- **Coming up.** For a tap on the touchscreen in a text field, and for
  nothing else: a finger anywhere else on the screen brings nothing,
  whether a field has focus already or not. A hardware key, the touchpad
  or a mouse puts it away again. Nothing new listens for this. The shell
  puts together two things it is told anyway, and wants them at the same
  moment (under a second apart):
  - the screen was tapped: a gesture daemon writes `touch` to
    `$XDG_RUNTIME_DIR/criticality-input` (`osk.inputFile`) at every tap,
    and `keys` at a hardware key or the pointer (the one in the author's
    dotfiles does), or calls `ipc call osk input touch`;
  - the field spoke: the compositor's input method says a field took
    focus, or that the one with focus sent its state again, which a tap
    in it makes it do (its cursor moves there; GTK asks for the keyboard
    anew).

  A text field of the shell's own needs no daemon: its touches come to the
  shell, which knows the field under the finger. What is not told apart: a
  field of another program that has focus already, is tapped and says
  nothing (an empty Qt field, where the cursor has nowhere to go) brings
  no keyboard: tap out of it and in again, or use the keyboard's key; and a
  stray tap at the very moment a field speaks by itself (a terminal
  printing) brings it. A daemon that writes `touch` only at the first tap
  after a key still works: a field taking focus while touch was last then
  counts as tapped, as before, until the daemon is seen to say every tap.
  `osk.show` set to `"always"` brings it up for every field, and `"never"`
  only by hand. Opened by hand, it stays until you close it.
- **Typing.** A key types when your finger lifts; a preview shows it above
  your finger (`osk.preview`, never in a password field). Backspace, Space,
  Return and the arrows repeat when held; the arrows run ← ↓ ↑ →, as h j k l
  do in vim. Shift, Ctrl and Alt hold for the next key (amber); tap one
  twice to lock it (teal). With a pointer, the key under it lights teal and
  turns amber while pressed.
- **Swipe typing** (`osk.swipe`). Put a finger on a word's first letter and
  draw through the rest without lifting; a trail follows it. When it lifts
  the likeliest word goes in, and the header shows it with up to three
  runners-up: tap one to swap it in. A word is picked by how closely your
  path follows the line through its letters and by how common it is, so
  cutting corners is fine and a doubled letter needs no loop. The space
  goes in ahead of the next word or tapped letter, not after this one, so
  a full stop or comma sits against the word. A word swiped after tapped
  letters gets one as well: tap *i*, swipe *am*, and it reads *i am*. Backspace straight after a
  swipe takes the whole word back. Shift capitalises the word (locked: all
  capitals). Letters page only, and never in a password field. The words
  are the 40,000 commonest English ones (`assets/words/en.txt`, made from
  the wordfreq lists by `tools/gen-words.py`, which makes one for another
  language too); `osk.words` names your own list, one word a line with an
  optional frequency, commonest first.
- **Pages.** Letters only on the first. 123 has the digits and the common
  symbols, and #+= (where Shift is) the rest, laid out roughly as on iOS; a
  field that asks for a number gets a keypad. The smiley key opens the
  [emoji picker](#emoji-picker), which pastes into the window you were in.
  Characters the layout (`osk.layout`) lacks, like € and £, go to the field
  as text, so they need a field with focus; the other keys reach whatever
  has focus.
- **Moving it.** Drag its header, put two fingers on the keys and move
  them, or swipe two fingers on the touchpad with the pointer over it: it
  follows the swipe until the fingers lift, even once it has left the
  pointer behind (it moves the way the swipe scrolls, so with natural
  scrolling under the fingers). Fingers on the keys type nothing while they
  move it. It stays where you leave it
  (`~/.local/state/criticality/osk.json`).
- **The header.** FIELD lights while a text field has focus and SECURE for
  a password. SEAT HELD means another input method has the seat (Wayland
  allows one: stop squeekboard, fcitx5 or ibus), so fields don't bring it
  up; it keeps trying. × or the keyboard key puts it away.

```bash
crit-shell ipc call osk toggle          # or open, close
crit-shell ipc call osk input touch     # the screen was tapped just now; or keys
crit-shell ipc call osk state           # what it knows, as JSON
```

## Sounds

The panels make the noises they look like they would (`sounds.enabled`,
`sounds.volume`): keys and lever switches click, drawers run out to their
stops, the dashboard and launch control run out on their rails and lock,
popouts crackle in,
and the lock's doors roll shut and seal. A key whose cap travels down on
its skirt ticks again as it comes back up; a flat button, which only
lights (the buttons of the settings, file and editor windows, the keys in
the apparatus rack's title line), clicks once. A popout's plate knocks home as it
shuts, and the key map, the mimic panel and the fuel map come and go with
the panels' own pair. A step of volume or brightness and a change of
workspace (a special one too) are a detent each, and so are a row picked in
a list (the file manager's and the file picker's are silent: there it is
the folder or the file that is heard, as it opens), a card passed in the window switcher or the fuel map, each
twentieth of a slider's way, a plate's edge or a colour wheel taken hold of,
and a click that keeps a popout the pointer brought out; sort headings and
tabs, copies, mutes and things removed have theirs. A lamp on the bar that
switches something (a mute, Bluetooth, silence) sounds like the lever it
is. The settings window's controls sound like the
panels' keys and levers.

The frame has its strokes too: a bar tucked into it sliding out and back,
the whole of it folding away for a fullscreen window and coming back, the
bar picked up, turned to another edge and set down, a popout sliding along
the bar or changing its panel, the SCRAM guard, a wallpaper coming up, the
lock's board coming back on as the machine wakes, the on-screen keyboard
moved, a hold let go early. One action makes one sound: a window going
fullscreen sounds the frame, not every panel that goes with it, and a panel
that brings the bar out speaks for both. What moves while you read, or
moves by itself, says nothing: hovering, scrolling, zooming, typing in an
app's text, a reply streaming in, gauges and needles.

 An alarm on the annunciator sounds
the horn until it's acknowledged or `sounds.horn` seconds pass; a warning
chimes once; LAMP TEST buzzes. Toasts and notifications have a note each
(none for held popups, unless critical), a USB device plugged in or pulled
has two notes up or down, the terminal bell is a ping (Hyprland reports
the bell and its own is turned off meanwhile), the radiation monitor clicks
at each count while the core monitor is open (`sounds.geiger`), and the
timer's bell rings when it goes off (`timer.ring`).

The audio panel in the bar has a switch for all of them, SHELL SOUNDS,
under the output and the input: off, the shell is silent and everything
else plays as before (the output's own MUTE silences the lot). It is
`sounds.enabled` itself, written to `shell.json`, so it is kept and the
settings window's Sounds switch says the same; beside it stands their
volume (`sounds.volume`), or OFF. While `sounds.source` is `"system"` the
shell is silent whatever the switch says, and the row says the desktop's
own sounds are in use.

Nothing is kept awake for them: the stream is paused when the panels are
quiet, and the speakers then sleep. Waking them can take most of a second,
so the shell starts as the pointer comes onto the bar. An announcement (a
toast, the charger, an alarm) that had to wait for them is played late; a
click that late is dropped.

The sounds are in `assets/sounds`. Most are recorded; the small clicks (the
keys, the tape deck, the Geiger counter) are synthesised by
`tools/gen-sounds.py`, whose `--list` says what most of them are for. Run
without `--list` it writes its own version of every sound it knows, over
the recorded ones too: `git restore assets/sounds` brings those back.
Leave any out with `sounds.muted` (`["geiger", "tick"]`), or put a `.wav`
of the same name in `sounds.directory` to replace one. They are mixed into
one PipeWire stream, opened at the first sound and paused when it's quiet,
so they wake the output no more than a notification would.

That pause has a price: an output that has slept takes a moment to wake, so
the first click after a quiet spell is often the one dropped. Pointing at
the bar wakes it ahead of time; `sounds.awake` holds it awake instead,
`"mains"` while plugged in or `"always"`, except while the session is
locked or the screens are off. Held awake, the sound card can't power
down, which costs a little battery.

Some panels share a sound in the bundled set but look for one of their own
in `sounds.directory` first: `launcher-out`/`-in`, `controls-`,
`calculator-`, `chrono-` (the timer and stopwatch), `checklist-` and `osd-` (the volume
and brightness gauges) are played in place of the shared `servo`,
`panel-out`, `panel-in` and `drawer-in` where that directory has them.
The service bay's EDIT RAIL page plays `bay-edit-out` and `bay-edit-in`
from there (the bundled `panel-out` and `panel-in` without them). The
service bay's rail of keys plays `bay-out` and `bay-in` from there,
or the bundled `slide` without them. It goes back in without a sound when
a key on it is what put it away: the key and the tool's own plate are
heard then. The others that look there first:

| In your folder | Played for | Without it |
|---|---|---|
| `bar-out`, `bar-in` | the bar sliding out of the frame, and back | `slide` |
| `bar-carry` | the bar in the hand, round and round while it is held | `lift` as it is picked up |
| `bar-swing` | the carried bar turning to lie along another edge | `servo` |
| `frame-in`, `frame-out` | the frame folding away for a fullscreen window, and coming back | `panel-in`, `panel-out` |
| `popout-move`, `popout-swap` | a popout sliding to another bar entry; another panel in its place | `tab` |
| `map-out`, `map-in` | the fuel map out of the screen, and back into it | `panel-out`, `panel-in` |
| `hold-drain` | a held key let go early | `key-up` |
| `scram-guard-open`, `scram-guard-close` | the SCRAM guard | `lift`, `drop` |
| `tree-out`, `tree-in` | the editor's left column (the tree, the search, git) | `tray-out`, `tray-in` |
| `faults-out`, `faults-in` | the editor's list of faults, up from its foot and back | `tray-out`, `tray-in` |
| `dock-out`, `dock-in` | the terminal at the foot of the editor and the file manager | `tray-out`, `tray-in` |
| `clip-rail-out`, `clip-rail-in` | TRIM VIDEO's rail of clips coming up as there is a second, and going | `slide` |
| `clip-chips-out`, `clip-chips-in` | the crop's shapes sliding out beside CROP, and the MB beside FIT IN | `tray-out`, `tray-in` |
| `clip-shift` | a clip dragged along the rail past another | `slide` |
| `bank-out`, `bank-in` | the calculator's f(x) keys folding out | `tray-out`, `tray-in` |
| `rack-grid`, `rack-list` | the apparatus rack going from its list to its grid, and back to its list | `servo` |
| `checklist-note-out`, `checklist-note-in` | the box a discrepancy is written in sliding out under a checklist item, and going | your `calculator-out` and `calculator-in`, else `panel-out`, `panel-in` |
| `archive-out` | the shift log's archive coming up over the log | `panel-out` |
| `settings-panels-out`, `settings-panels-in` | the settings window's side panels, out from under the tablet and back (once for the two) | `servo` |
| `open-folder`, `open-file` | the file manager and the file picker: a folder clicked open (or by Enter, or from the path or the places) that is now on show, and a folder unfolded in the editor's tree; a file handed to its application, or to whoever asked the picker | `tick` |
| `files-drop` | the file manager: what was dragged let go on a folder, on the other directory, on a place or on a folder of the path | `tab` |
| `osk-drag` | the on-screen keyboard being moved, round and round | `lift` and `drop` at either end |
| `station-carry` | a place of the station in hand, in the file manager or the file picker, round and round | `lift` and `drop` at either end |
| `board-wake` | the lock's board, as the machine wakes | `glitch` |
| `wallpaper-set` | a new wallpaper fading in | `flap` |

Those that go round want a file with no silence at its ends. The strokes
are silent with animations off, as all of them are.
`sounds.muted` goes by the name played, so muting `"panel"` leaves those.

### Your own sounds, sound by sound

Settings, SOUNDS, YOUR SOUNDS lists every sound the shell plays, a row
each: its key (`toast-error`) and the file it plays now, already filled in.
Change either:

- **The file.** Click it and type a path, or pick one of the shell's own
  sounds from the list under it (`alarm.wav`: a name alone is the
  shell's); the folder key looks for a file on disk.
- **The key.** Click it and pick another: the row's file then plays for
  that sound. A file of yours moves there, and the sound it was on goes
  back to its usual file; one of the shell's own plays for both.

Before anything changes the row asks **ARE YOU SURE?** and says what will
happen: what plays in place of what, and which other sounds play either
file. CHANGE IT does it, LEAVE IT does not. The play key sounds what the row
plays now, and the last key puts its usual file back (asked too). The line
over the list finds a sound by its name or its file. A row's tag says what
stands for the sound: BUNDLED, DIRECTORY (a file in `sounds.directory`),
YOUR FILE, MAKING (its WAV is being made), CAN'T READ, or NO FILE (a name
only you can give a sound to, above: a shared one plays in its place).

The page beside it, PANEL SOUNDS, has the same sounds in short: under
**Sound by sound** a table of them all with the file each plays, those with
a file of yours lit. Click one, or type its name to find it, then type a
file and SET; the bin puts its usual file back. **Muted sounds** offers
their names too, and the starts several share: `toast-…` silences every
toast.

Any format ffmpeg reads will do: the first 30 seconds
are made into a WAV under `$XDG_STATE_HOME/criticality/sounds-own`, made
again only when the file or the choice changes, and that WAV wins over
`sounds.directory` and the bundled sound. A choice is kept in shell.json
as `sounds.own` (`{ "toast-error": "~/Music/klaxon.ogg", "bell":
"alarm.wav" }`) and can be
undone like any setting. A file that can't be read leaves the bundled
sound playing. As the shell starts, the WAVs made the last time stand
until they have been looked over, so a file of your own for `power-on` is
heard at power-on; one chosen or changed while the shell was not running
is heard from the start after.

`sounds.source` says whose sounds you hear. `"shell"` (the default) is the
panel sounds, and the desktop's own event sounds stand down while the
shell runs, so a charger or a volume step doesn't sound twice: GTK's are
turned off (`gsettings set org.gnome.desktop.sound event-sounds false`),
Hyprland's bell is set to `none` (the shell rings its own),
and `$XDG_RUNTIME_DIR/criticality-sounds` holds `shell <pid>` for anything
else that plays event sounds to check. `"system"` is the reverse: the shell
is silent, the setting goes back on and the file reads `system <pid>`. A
script of yours that plays theme sounds can stand down with:

```sh
f=$XDG_RUNTIME_DIR/criticality-sounds
[ -r "$f" ] && read -r who pid < "$f" && [ "$who" = shell ] && kill -0 "$pid" 2>/dev/null && exit 0
```

The GTK setting stays as the shell last left it; turn it back on yourself
if you stop using the shell.

## Settings

Every key of `shell.json` in a window: `:settings` in the launcher, the
gear at the top of the [control panel](#control-panel), the
global shortcut `criticality:settings` (no key by default: give
`require("criticality").setup` a `keys = { settings = "SUPER + I" }`), or
`crit-shell ipc call settings toggle`. It is a normal window that always
floats as it opens, whatever `windows.tile` says ([Hyprland](#hyprland)):
tile it by hand if you like.

It is made as a **tablet**, the FIELD SLATE: a steel body with cut corners
round a screen with the settings on it, a bar with a lens and vents along
its top (for looks), a hand grip at either side, and one key in its foot.
The grips are the far ends of two panels, which slide out on rods with the
grip in front.

It opens on **Common**: the settings most often wanted, from every part of
the shell, on one page. Each is the same setting as in its own section,
where the search and the table of everything list it.

- **PANELS**, the key in the tablet's foot, sends both panels out at once,
  and back in; so does **F8**. Both are in as the window opens. The key is
  lit while they are out, and the light in each grip turns from red to
  teal. The tablet itself stays where it is.
- **The left panel** has a tab for each part of the shell, Common the
  first; **the right one** what the setting under the pointer does, the file
  as a tree and, at its foot, how much of it is off its default. A page
  that is another window's (Network, say) has no details, and only the left
  one comes out.
- **The menu key** at the screen's top left sends the menus (File, Edit,
  View, Help) and the tools (undo, redo, this page back to its defaults,
  read the file again, open it in an editor, every setting in one table)
  out to its right, and picking a row of a menu puts them away. The
  shortcuts the rows show work either way.
- **The magnifier** at the top right sends the search box out to its left
  (Ctrl+F, too). Escape clears it, and again puts it away; its cross does
  both.
- **The keys go with the pointer** between the tree in the right panel and
  what is on the screen, with no click, and the one that has them is lit
  along its edge: the tree (Up and Down, Right and Left to open and shut a
  branch, Enter to go to the setting), or the table of every setting (Up
  and Down, Enter). Over a page of settings the tree only loses them; a
  control there has them by a click or Tab, as before. They stay where
  they are while a setting is half typed, so it is not taken as it stands
  (Enter takes it, Escape puts it back), and while a menu or a list is up.
- Between the two is the section's name, which gives way to the menus and
  the search where they need its room, and under it the section's pages in
  a row. Beside the key in the foot is whether the file is live, saved or
  read-only, and where it is; at the other side the tablet's name, with
  your `plant.unitName`.

With the hyprshapes plugin the window is the shape of the tablet, its grips
and the panels that are out ([Window shapes](#window-shapes)): it has clear
room for both from the start, as much on either side, so the tablet stands
in the middle and stays as it is while they slide.
Without it, in a tile you made of it or fullscreen, the tablet fills the
window and gives a panel its room as it comes out. In a window with no room
for both panels the key goes through them: the sections, the details, then
neither. In one too narrow for either, picking a section puts the tabs away
again.
`settings.size` is the share of the screen the tablet opens at.

There is one of it, and it follows you, as every
[window of an app](#windows-of-the-apps) does: asked for while it is open on
another workspace (or on another screen), it moves to the workspace in
front of you and takes the keyboard, rather than sending you back to it.
Its key and `toggle` bring it the first time and put it away only once it
is in front of you; open on this workspace already, `open`, `:settings` and
the gear just give it the keyboard. With a scratchpad (a special
workspace) open, it comes into the scratchpad. Brought to another screen,
it is centred there; on the same screen it keeps where you left it.

- Each **tab** on the left panel has a count of what is off its default in
  that part of the shell; a part with a lot to it has pages, on tabs under
  its name (a row with more than fits scrolls sideways: two
  fingers, the mouse wheel a tab at a time, or a click on a tab half in
  view). The last tab is **every setting in one table**: click a header to
  sort by it, double-click a row to go to its control.
- The other settings windows are tabs here too, whole: **Network**,
  **Bluetooth**, the displays' **Arrangement** (the first page of Screens)
  and the **Plant room**. They still open as windows of their own from
  their panels and the launcher.
- The settings stand in bordered groups; the one the pointer is in has its
  border lit in teal, on every page.
- Each setting has the control that suits it: a switch or a tick box, a
  spin box, a slider or a dial, a text field (with a folder key beside one
  that takes a path: the [file picker](#file-picker), which sets it with
  `~` for your home directory), a combo box (the fonts are
  listed in their own faces), radio buttons, and for a list a list view with
  keys to add, remove and reorder. An amber diamond marks one that is off
  its default; right-click it to put it back, or to copy its key.
  A number typed in is set on Enter or as you leave the box. One out of
  range becomes the nearest there is, and a box left empty keeps the value
  it had.
- **Go back**, a page of the Panels tab, lists the copies of `shell.json`
  kept as it stood before it was changed
  ([Going back](#going-back-to-an-earlier-shelljson)).
- **To try**, the last tab before the table, is one page of the settings
  that were merged switched off until they had been tried on a real
  desktop (a real finger on the touchpad, a real screen-share portal):
  each in a box of its own with its switch and, under it, what to try once
  it is on. The tab counts the ones you have turned on. Where such a
  setting lives it carries a green **TRIAL** tag, and its details say what
  to try; the search finds it by those words too.
  `crit-shell ipc call settings section trials` opens the page.
- A teal **HOST** tag, lit, marks a setting this machine has a value of
  its own for ([one file, several machines](#one-file-several-machines)): a
  change to it is written for this machine alone. The tag is a key, **this
  machine only**: it shows unlit beside the name of the setting under the
  pointer (or the one with the keyboard). Clicked there, the value the
  setting has now is written to this machine's entry of `hosts`, and the
  shared value is left as it is. Clicked while lit, this machine's value is
  dropped and the shared one applies again; where the two differ you are
  asked first, with both shown: **Use the shared value** drops this
  machine's, **Use this machine's everywhere** makes it the shared one (a
  machine with a value of its own keeps that), and Cancel or Escape leaves
  both. Either is one step for Ctrl+Z. The same is in a setting's
  right-click menu and on the key under its details, which also show the
  value the other machines have.
  A setting that is a map (your sounds, say) or a list is this machine's
  whole: the map as it stands is written to the entry, where the keys you
  then change or take out are the machine's own; a list is replaced whole.
- **This machine**, a tab near the end, lists every setting this machine
  has a value of its own for, under the part each lives in, with its
  control, and counts them on the tab. In the table of every setting their
  keys are teal, and typing `host` in its filter leaves only them.
  Settings › Per machine has every machine's entry as JSON.
  `crit-shell ipc call settings section machine` opens the list.
- On the right panel, what the setting under the pointer does, over the file
  as a **tree**: click a leaf to go to its control. Drag the divider
  between the two to give one more room.
  The details stay as the pointer leaves the setting, so you can go to the
  keys under them; others it only crosses on the way don't take them. To
  keep them whatever you point at, **click the setting** beside its control
  (on its name, say): it is marked in teal, and the details say **HELD**.
  Click it again, or that tag, or press Escape, to let go; a click on
  another holds that one instead. Another page, or the panel put away, lets
  go too.
- **Find** (Ctrl+F) lists the settings whose name, key or description holds
  what you type.
- **Appearance › Colours** is the [scheme editor](#colours): every colour
  of the scheme that is on, with its contrast, set on a wheel and previewed
  live, then saved as a scheme of your own.

A change is written to `shell.json` at once and the shell follows it live.
Ctrl+Z takes it back (Ctrl+Shift+Z redoes it), and the Edit menu resets a
page, a section or everything. The file keeps its order and anything else
in it; a key that isn't in the file reads as its default. Where the file
can't be written (one that Home Manager generated into the Nix store, say)
the window shows the settings and says so.

```bash
crit-shell ipc call settings toggle        # or open, close (open elsewhere: brought here)
crit-shell ipc call settings section bar   # open on a tab: common, appearance, bar, plant, alarms, sounds, panels, launcher, fuelmap, terminal, editor, lock, capture, screens, network, bluetooth, osk, logging, nixos, all
```

### Going back to an earlier shell.json

Before `shell.json` is changed, the shell keeps a copy of it as it stood:
the whole file, named by its time, in
`$XDG_STATE_HOME/criticality/shell-snapshots`
(`shell-2026-12-31_14-05-09.123.json`), never beside `shell.json` itself,
which may be in a git repository. One copy a minute at the most, so a value
dragged, or a run of changes one after another, is one copy of how the
file stood before them. A change you make by hand in an editor counts too:
the shell sees the file change and keeps what it had read before; and a
file saved that is not JSON has the last one that was kept at once. The
last `settings.snapshots` are kept (12; `0` makes none), the oldest going
as new ones come. A copy is on the disk, whole, before the write it guards
begins.

**Go back**, a page of the Panels tab (File, *Go back to an earlier copy*
goes there), lists them, newest first: when each was made and how many
settings differ from now. **GO BACK** on a row first shows what will
change, key by key, as it is and as it was (a key of a machine's entry as
`hosts.<name>.<key>`); going through with it writes the whole file as the
copy has it. How the file stood is kept as a copy first, whatever the
minute, so going back can itself be gone back on, and Ctrl+Z undoes it as
it does any change. **Keep a copy now** makes one by hand, before an
experiment.

With the shell not running, copy one back yourself:
`cp ~/.local/state/criticality/shell-snapshots/shell-<time>.json ~/.config/criticality/shell.json`
(or to wherever that file is a link to).

## Keys that shut or remove

Every ✕ in the shell's windows and plates, the mark of a key that shuts,
removes or dismisses something (an editor tab's, a line of the checklist, a
notification's card, a file on a work order, a search put away, a sheet of
the assistant's), glows alarm red while the pointer is on its key, and is
its plain colour again as the pointer leaves. Nothing else about the keys
changes: what was pressed and held to remove is still held. The rows of a
menu light whole, as they did, and a window still has no ✕ of its own.

| check | what it holds |
| --- | --- |
| `check_static.check_every_cross_glows` | no ✕ is a bare `Icon`: each is a `Cross`, or the glyph of a key that lays a `CrossGlow` behind it |
| `check_cross.check_a_keys_cross_glows` | the mark at the end of a checklist line: no light with the pointer on the line, lit and red with it on the key, dark again after |
| `check_cross.check_a_cross_glows` | the same for a notification card's ✕ in the event log |

## The menu on a text field

A right click in any text field of the shell's windows and panels, or
beside the text in the box round it, brings up its menu: **Cut**, **Copy**,
**Paste** and **Select all**. The menu key and Shift+F10 bring it up at the
cursor. A right click on what is selected keeps the selection; anywhere
else it puts the cursor there first. The field keeps the keyboard: Up, Down
and Enter work the menu, Escape puts it away, and any other key does too
and is typed as usual. In the assistant's box **Paste** takes pictures and
files, as Ctrl+V there does.

In a password's field (a network's key, a drive's passphrase) nothing can
be cut or copied while it is hidden. The lock screen, authorisation, the
calculator, the grapher's line of mathematics and the terminals have no
such menu; the editor's text has [a larger one](#procedures-text-editor) of its
own.

## Vim keys in text fields

With `windows.vimFields` on (Settings, Appearance's "Text fields"; off by
default), every text field of the shell's windows and panels takes Vim's
basic keys: the settings and the other forms built from them (number boxes,
lists and the boxes with a list that can be typed in too), the shift log's
and the reader's boxes, the commit message, the assistant's box and the
names it lets you change, the calendar's entries, the tools (regular
expressions, hashes, the converter, scratch text), the darkroom's file
name, the grapher's numbers, and the lines of the launcher, the apparatus
rack, the clipboard log, the emoji picker, the cheatsheet and the window
switcher.

Left out: passwords (the lock screen, authorisation, a drive's passphrase,
a network's key), so that none of one ends up in the register the fields
share; the terminals; the grapher's line of mathematics, which is a
structure and no string of letters; and the editor, whose Vim is its own
and far larger (`editor.vim`). The launcher's own keys (`launcher.vimKeys`),
which also go down its list, stand in for these while they are on. The
file manager's (`files.vimKeys`) are for its lists.

A field starts in **insert** mode, where it is exactly as without the
setting. **Escape** goes to **normal** mode: a small `NORMAL` tag lights in
the field's top right corner (with the keys of a command half typed beside
it; in a small field only its first letter) and the character under the
cursor is picked, as Vim's block cursor.
The cursor goes one to the left of where it was typing, as in Vim.
In normal mode:

| Keys | What they do |
|---|---|
| `h l` (Backspace is `h`), `j k` | left and right on the line; down and up a line in a box of lines |
| `w b e` | the next word, back a word, the end of the word |
| `0 ^ $` | the start of the line, its first letter, its end |
| `gg G` | the first and the last line (`3G` the third) |
| `i a I A` | type before or after the cursor, at the line's first letter or its end |
| `o O` | type on a new line under or over this one (in a one-line field: at its end or start) |
| `x X` | take out the character under or before the cursor |
| `d` `c` `y` with a motion | delete, change (delete and type) or copy over it: `dw d$ cw ce yb dG` |
| `dd cc yy` | the same over whole lines; `D C` are `d$ c$`, `s S` are `cl cc` |
| `p P` | put what was deleted or copied after or before the cursor (lines under or over this one) |
| `u`, Ctrl+R | undo and redo; a whole insert is one step |
| `v V` | select by characters or lines; then a motion, and `d x c s y` on the selection, `o` to its other end |

A number in front repeats (`3x`, `2dd`, `d3w`, `3dw`). What is deleted or
copied is shared by every field, but is not the clipboard: Ctrl+C and
Ctrl+V still are. Enter, Tab, the arrows and the Ctrl and Alt keys do
what they always did in either mode, so Enter still sends or saves and Tab
still moves on. **Escape in normal mode** with nothing half typed does what
the field's Escape did before (puts back a setting being typed, clears a
search, puts away a plate); it never closes a window. A field put away
and shown again starts in insert mode. Escape that has something more
urgent to answer does it the first time: a question or a sheet over the
assistant's box, the rack's menu of orders, the launcher's colour selector,
and the window switcher while Alt is held.

## Window switcher

Alt+Tab brings up WINDOW CONTROL on the focused screen: a plate like the
launcher's with every window on it, the one last used first, each a live
picture of itself over its title, program and workspace. It opens on the
window you were in before this one, so a quick Alt+Tab goes back and
forth. Hold Alt and press Tab again to step on (Shift+Tab steps back),
and let go of Alt to go to the window picked, on whatever workspace it is.

Type to filter by title, program or workspace; the plate then waits for
Enter, as it does when opened over IPC. The arrows move over the tiles, a
click goes to a window, and Escape or a click off the plate leaves things
as they were. A window with no picture to give shows its icon.

The recorder uses the same plate to pick a window to record ([Recording a
window](#recording-a-window)): titled WINDOW CONTROL · RECORD, it opens on
the window you are in, and Enter or a click records that window instead of
going to it.

`criticality.lua` binds `criticality:switcher` to Alt+Tab and
`criticality:switcherBack` to Alt+Shift+Tab (`keys = { switcher = false }`
leaves Alt+Tab alone). The plate sees Alt come up itself; the file also
binds Alt's release to `criticality:switcherCommit` for when it doesn't.

```bash
crit-shell ipc call switcher toggle     # the window switcher; or open, close, next, prev
```

## SCRAM close

A window closed through the shell goes the way a control-room monitor does
when its feed is cut. Its last frame loses horizontal hold: bands slip
sideways, the picture jumps and splits into red and teal fringes, snow
rises, and a SCRAM plate flashes over it. Then the tube powers off: the
picture folds into a bright amber line, the line into a dot, and the dot
cools. Only the window itself does this: it folds away over whatever is
behind it (the wallpaper, the windows under a floating one), with no box,
border or shadow left round it, its blur and dimming kept as they were, and
under whatever was over it (a floating window over a tiled one, a special
workspace). Only then does the window close, so its tile stays put for the
whole burst and the neighbours move in under the afterglow. A fullscreen
window leaves fullscreen as the effect starts, so the windows it covered
come back in under the fold.

It is drawn by a Hyprland plugin that comes with the shell
(`hyprland-plugin/`, built and loaded as in [Hyprland](#hyprland)), and
set from `closeEffect` ([config](config.md#closeeffect)): the duration
(scaled by the animation speed, so `0` turns it off), how hard the picture
breaks up, the power-off, the plate's word and flash, and the sound.

Which closes play it:

- `require("criticality").close()`: the effect plays over the window while
  it is still there, and the close follows at the end. The window panel's
  CLOSE key closes this way, and so can your close key (`hyprctl eval
  'require("criticality").close()'` from a shell, or a selector such as
  `close("address:0x...")` for another window).
- Any other close (an app quitting, `hl.dsp.window.close()`, a pinch
  gesture): the window has already left its tile when the plugin hears of
  it, so the effect plays over where it was while the neighbours move in
  under it.
- If the plugin can't capture the window's last frame (a window on a
  workspace not on screen, an inactive group tab, one behind a fullscreen
  window), or the window lies across two monitors, it closes with
  Hyprland's own animation instead.
- Dialogs and other windows with a parent, file-chooser portals, windows
  under 80 px and windows with Hyprland's `no_anim` rule close plainly. So
  do the shell's own windows over a restart, where a stand-in holds each
  one's place ([how](#the-windows-over-a-restart)).

An app that asks first (unsaved changes) stays hidden behind the dot for
at most a second, then fades in again as the effect fades out (fullscreen
again if it was) and gets its own animations back. The plugin
also posts `scram>>ADDRESS,CLASS` on Hyprland's event socket as each
effect starts; that is what the shell plays `closeEffect.sound` on.

The plugin only loads into the Hyprland it was built against: after a
Hyprland update, rebuild, and it is swapped in at the next config reload.
`setup({ plugin = false })` stops loading it (and hyprshapes) without a
rebuild. Its own options (`plugin:crit_scram:*`, listed in `hyprland-plugin/README.md`)
can be set in your Hyprland config too; with `closeEffect.themed` the
shell's colours win.

## Window shapes

A window doesn't have to be a rectangle: it can draw itself as a cross, a
plate with cut or rounded corners, an outline of rectangles, a polygon, an
ellipse, and leave the rest of its box see-through. To Hyprland it is still
a box, with a rectangular border and corners that take the pointer. The
Hyprland plugin [hyprshapes](https://github.com/taksyon/hyprshapes), built
and loaded with the shell's own as in [Hyprland](#hyprland), tells Hyprland
the shape. Hyprland's rectangular
border is hidden for such a window and the plugin draws one along the
outline instead, in Hyprland's border colours (the frame's line colour
with `appearance.windowBorders`), turning from the inactive colour to the
active one as the window takes focus. With
"pointer passes through" on, the empty parts of a shape are empty for the
pointer too: hover, clicks and scrolling reach the window or desktop
underneath, and focus-follows-mouse moves on to it.

The first shaped window is the darkroom (the screenshot preview,
[Screenshots](#screenshots)), when it is not fullscreen: its window is the shape of its plate and its
trays, following them as they slide out and back. The plates keep their own
machined lines; the plugin draws nothing round it. With
`windows.shapes.darkroomBorder` on it does: the shell sends Hyprland the
plates' exact edges as one polygon (the plate's cut corners, each tray's
gussets, stepped cut and notch, as far as the tray is out), and the border
and shadow run along them with no gap. The key's name, the keys card and the
menu are rectangles of their own where they stand clear of the plates;
where one overlaps them, or while the plate arrives, the window takes its
input region's boxes for that moment.

The [settings window](#settings) is a tablet, and its body with the bar and
the chin that stand out of it, the grips at its sides and the panels, as far
as they are out, are sent to Hyprland as one polygon. It goes by `windows.shapes.plates`, as the windows below, and has the plugin's
border only where the darkroom has it (`windows.shapes.darkroomBorder`).

The shell's windows drawn as one cut-corner plate are shaped too: the
archive, the checksum, the converter, the QR code, the regex tester, the
scratch pad and the two trimmers. Each sends Hyprland its plate's
outline, the top right and bottom left corners cut where the plate cuts
them, at the shell's UI scale, and while Hyprland draws it so the window
is see-through round the plate (the margin and the cut corners show the
desktop, not a slab of the window's colour) and blur stays behind the
plate. The plate itself stays as solid as any other app window, whatever
`appearance.transparency` says. Meanwhile the window carries the tag
`criticality-plate`, and a rule `criticality.lua` makes when your config
loads takes Hyprland's own border, shadow and rounding off a window so
tagged, as `shaped_rule` does. The outline is along the plate's edges, so the window keeps its
size as you resize it and is sent again only when the UI scale changes.
Without hyprshapes, with `windows.shapes.plates` off, fullscreen or
maximised, grouped, or tiled with `windows.shapes.tiled` off, such a
window is drawn on its rectangle as it always was. The shell's windows
take a tile while `windows.tile` is on, so `windows.shapes.tiled` (on by
default, hyprshapes' `on_tiled`) keeps shapes in a tile. It is the
plugin's one option for every shaped window, not only the shell's: your
own `shaped_rule` windows keep their shape in a tile too while it is on,
and are tiled as rectangles (with no border, as `shaped_rule` hides it)
once it is off.

Shapes are a tool for windows made with one (a widget, a Quickshell
window, an app of your own), not a way to reshape ordinary apps. The
plugin never cuts a window's picture: an app that paints its whole
rectangle goes on painting it, with the outline drawn across it and its
corners still on screen outside the line. That is on purpose: a window
made as a rectangle is best left one.

**How to tell Hyprland a window's shape.** In your Hyprland config, after
`crit.setup()`:

```lua
local crit = require("criticality")
crit.setup({})

-- a plate that draws itself with its corners cut 14 px
crit.shaped_rule({ class = "^(org\\.example\\.Plate)$" }, "rect cut:14")
-- an L: a full-width strip along the top and a 240 px column down the left
crit.shaped_rule({ class = "^(org\\.example\\.Notes)$" }, "rects:0,0,100%,48;0,48,240,-0 round:10")
```

`shaped_rule` returns false and does nothing while hyprshapes isn't
loaded (as on the very first read of the config at login, before plugins
load), so the config stays valid without it. To see what a shape looks
like before your window draws it, try one on any open window from a
terminal (a terminal here: its picture stays a rectangle under the
outline):

```sh
hyprctl eval 'hl.plugin.hyprshapes.set("class:foot", "cross:60%,40% cut:12")'
hyprctl eval 'hl.plugin.hyprshapes.clear("class:foot")'
hyprctl eval 'error(hl.plugin.hyprshapes.status())'   # what has a shape, and why not
```

The shape language in short: parts `rect`, `rects:X,Y,W,H;...`,
`poly:X Y,X Y,...`, `ellipse`, `cross:W,H`, `hole:X,Y,W,H` and `input` (the
window's own input region, for apps that set one), joined with ` | `, then
`cut:N` (corners cut `N` px along each edge), `round:N` (corners rounded
with radius `N`, at any angle: a triangle or a hexagon gets true round
corners), `nodraw` (no border: pass-through only)
or `debug` (a thin magenta outline). Sizes take px, `%` of the window, or
`-N` for "to N from the far edge". The whole grammar, the limits and the
plugin's options (`plugin:hyprshapes:*`) are in
[its README](https://github.com/taksyon/hyprshapes#readme).

Window shapes used to be a part of the shell's own plugin, as
`crit_shape`. `shaped_rule` works as it did, and the `windows.shapes`
settings too. A config that used the old names itself needs the new ones:
the rule field `crit_shape` is now `hyprshapes`, the options
`plugin:crit_shape:*` are `plugin:hyprshapes:*`, and `hl.plugin.shape` is
`hl.plugin.hyprshapes`. Until you change it, a rule or an option with the
old name is a config error.

The border is as wide as Hyprland's own and sits where that would: at a
fractional scale its straight edges land on whole screen pixels, flush
with the window's picture, wherever the window stands. Ellipses and
rounded corners are smooth curves at any size, and the pointer follows the
same curve. With `general:border_size` 0 there is no border, as for any
window. With Hyprland's shadows on, a shaped window's shadow has its shape:
solid where the shape, moved by the shadow's offset, would lie, fading
round it over the shadow's range, in the shadow colour of an ordinary
window (`color`, and `color_inactive` when the window is not the focused
one), as bright as Hyprland draws it there.

Set from `windows.shapes` ([config](config.md#windows)): shapes on or off
altogether, the outline, the pointer passing through, the darkroom's
shape, the plate windows' shapes, and shapes in a tile.

Where windows stay rectangles: fullscreen, maximised, tiled, grouped and
X11 windows (only floating ones are shaped, and tiled ones with
`windows.shapes.tiled`; with `shaped_rule` they have no
border meanwhile), and in a screen-share of a single window. A window's own picture isn't
cut to the shape, nor is the blur behind it (draw your window see-through
where the shape is empty, and keep blur off it or, in a Quickshell window,
inside its `visibleMask`); the switcher, the fuel map and the window panel
show windows as rectangles. A window being dragged
crosses empty corners like anywhere else, but where it is dropped (into
a group, say) counts the shaped window's whole box, and a
button held down keeps going to the window it was pressed on. A spec with a
mistake leaves the window a rectangle; `status()` and Hyprland's log say
what was wrong. A shape larger than 8192 screen pixels a side (about 5100
px wide at scale 1.6) is drawn without its outline, with a warning in
Hyprland's log. A window drawn with its shape closes without the SCRAM
(one that is a rectangle for now, a tiled one say, closes with it), and
nothing is blurred behind it while it fades out. With
"Floating windows let go" on, the pointer in an empty part of the focused
window's shape hasn't left it: the window keeps the keyboard until the
pointer leaves its box for the desktop. If anything in
the plugin's pass-through fails, it turns itself off with a notification
and the pointer works as it always has; switching "Shaped windows" off in
the settings takes every shape away at once.

## Fuel map

A four-finger swipe up on the touchpad draws the focused screen out to
the FUEL MAP as the fingers go up: every workspace in a line of cards, the
one you were on in the middle. Three quarters of the way up
(`fuelmap.riseDistance`) it springs all the way out and stays there,
however the fingers wander on their way along the line, until they lift.
Short of that you have hold of it: bring the fingers back down and it
goes back into the screen with them. Each card is
the screen's work area in small (the bar and the frame left off) with its
windows at their places: a live picture on the card in hand and on the
one you're on, the program's icon and name on the rest. Under each card,
its number, its name and the screen it's on if that isn't this one, with
ON LINE on the one you're on; then the programs on it, one line each, in
a colour that stays theirs every time the map opens. A workspace asking
for attention flashes its number in the hazard colour, and its window
wears a hazard edge. The line fades out at the sides, where a small plate
of cells stands for the workspaces beyond, one cell each, lit when
something runs there: click one to go there.

The zoom into the card is the whole of the switch: Hyprland's own slide
between workspaces is left out for it (`fuelmap.instantSwitch`; with a Lua
config, the shell switches the `workspaces` animation off for that one
switch and puts it back as it was).

Keep the fingers down and carry on sideways to run along the line, a card
at a time, the way the fingers go (left towards the cards on the left): it rests on each and pulls gently towards it, so a card is easy
to land on, and stretches a little past either end. Let go and it zooms
into the card picked, which takes you to that workspace: to stay where
you were, run back to its card (ON LINE) and let go there. Before the map
has sprung out, letting go with the fingers under half way up puts it
back with nothing changed, and a quick flick decides as much as the
distance: up and you go, down and you stay. The footer says which, as
RELEASE · GO TO 04 or STAY ON 02. A swipe straight up and off lands you
back where you were too.

Opened any other way, the arrows (or `h`/`l`, Tab) pick a card, Home and
End the first and last, Enter or Space goes there, `1`-`9` go straight to
one (`0` the tenth; a number past the last card only flashes it), and a
click or a tap on a card or the programs under it goes there. The pointer
only marks a card under it; a mouse wheel steps a card a notch, and a
touchpad's sideways scroll runs along the line. On a touchscreen, drag the
line along with a finger and swipe down to put the map away. A
four-finger swipe on the touchpad steers an open map too, from the card in
hand, and it stays open when the fingers lift. Escape or a click off the
cards zooms back into the workspace you were on; going to a workspace on
another screen fades the map out instead of zooming into a card that
isn't on this one. The cards lie on the bare wallpaper, lightly dimmed,
not on your windows: it goes behind them as the map comes (held ready
while the fuel map is on, so a large picture shows at once) and stays
to its last frame. Every card, the one you were on too, is the
wallpaper with each window's own picture on it (a see-through terminal
shows the wallpaper through it; a window whose picture isn't in yet is
a tinted box with its icon). The card it zooms into comes up solid, its
windows whole on the wallpaper, until it is the screen. The map follows windows opening, closing and moving
while it's up.

The swipe comes from Hyprland, which writes it to
`$XDG_RUNTIME_DIR/criticality-fuelmap` as one line, `<id> live <x> <y>`
while the fingers are down and `<id> done <x> <y>` when they lift (`x` and
`y` the travel since they landed, left and up negative; a new `<id>` for
each swipe). `fuelmap.swipeDistance` is how far a workspace is across, and
`fuelmap.riseDistance` (80 units) up is all the way out (without `<y>`,
it's all the way out at once). In a Lua config:

```lua
local file, x, y, id, n = os.getenv("XDG_RUNTIME_DIR") .. "/criticality-fuelmap", 0, 0, "", 0
local function put(state)
    local f = io.open(file, "w")
    if f then f:write(("%s %s %d %d\n"):format(id, state, math.floor(x), math.floor(y))); f:close() end
end
hl.gesture({ fingers = 4, direction = "up", action = {
    start  = function() n = n + 1; id = os.time() .. "." .. n; x, y = 0, 0; put("live") end,
    update = function(e) x, y = x + e.delta.x, y + e.delta.y; put("live") end,
    finish = function() put("done") end,
} })
```

```bash
crit-shell ipc call fuelmap toggle      # or open, close
```

Closed over IPC, it zooms back into the workspace you were on as Escape
does; opened again while it's closing, it comes back out. Hyprland should
leave its layer (`criticality-fuelmap`) unanimated, as the shell's
`hypr/criticality.lua` does: a fade would show it late.

## Cheatsheet

OPERATING PROCEDURES, the card of key controls kept at the desk, comes up
over everything with the global shortcut `criticality:cheatsheet` or
`crit-shell ipc call cheatsheet toggle`. Each section of binds is a
control-board panel with its own coloured tab: keys are drawn as keycaps
(one line per alternative combo), and touchpad gestures as lit
annunciators (fingers, then the motion). Type to filter on any word of a
bind, its keys or its section; the arrows and Page Up/Down scroll.
Escape clears the filter, then closes; so does a click outside, or the
shortcut again.

The sections zoom from 60% to 300%: a two-finger pinch on the card (or a
pinch on a touchscreen), Ctrl + scroll, or Ctrl with `+` and `-`; Ctrl+0
is life size again. Like a browser's pinch, it magnifies round the pointer
and follows the fingers smoothly, without laying the card out again: the
columns stay put, no line rewraps, and zoomed in, the card scrolls both
ways. The type on it is drawn from its outlines, so it is sharp at any
size. The zoom lasts until the shell restarts.

Over an open launcher or panel the card goes first: a click outside it, or
`panels dismiss`, puts only the card away, and the next one the rest.

Tab turns the card to its second page, REMOTE OPERATIONS: every line
that `crit-shell ipc call` takes, as `crit-shell help` lists them. Each
target is a panel, tabbed in the colour of its group on that page, with
each call as it is typed and what it does under it. The filter, the
scrolling and the zoom work as on the keys, and Tab turns back.
`crit-shell ipc call ipcref toggle` (or `open`, `close`) and the global
shortcut `criticality:ipcref`, which has no key until you give it one,
bring the card up on that page at once; on a card that is up on the keys
they turn the page. Put away, the card is on its keys again. The list is
`assets/ipc.json`, made from the shell's own source with the `crit-shell`
page, so it is always the list of the build that is running.

It reads `$XDG_RUNTIME_DIR/hypr-cheatsheet.json`, and re-reads it whenever
it changes, so a Hyprland config that writes it on every reload keeps the
card in step with your binds:

```json
{ "sections": [
    { "title": "Windows", "kind": "keys",
      "items": [ { "keys": [["Super", "Q"], ["Alt", "F4"]], "desc": "Close window" } ] },
    { "title": "Touchpad", "kind": "gestures",
      "items": [ { "mods": ["Super"], "fingers": 3, "motion": "swipe", "desc": "Move window" } ] } ] }
```

`keys` lists the alternative combos for one action, each a list of key
names; a gesture gives `fingers`, `motion` and any held `mods`.

## Level gauges

A plate comes out of the right side of the frame with the output volume and
the screen backlight as rod tracks. Volume runs to 150%, the last third in
amber. It comes out by itself on the focused screen whenever either level
changes, whatever changed it (keys, a touchpad gesture, `wpctl`, another app),
and goes back in `osd.hideDelay` after the last change. It stays out while
the pointer is on it. Rest the pointer on the right edge a moment (about a
third of a second) to bring it out by hand: windows keep their scrollbars
there, so passing over it does nothing. Drag, click or scroll a rod to set
it; click the volume readout to mute. The wheel works a rod only once the
pointer has moved since the plate came out, so a scroll meant for the
window under it never changes a level.

The backlight is read from `/sys/class/backlight` and set with `brightnessctl`
(through logind, so no udev rule is needed). A machine with no backlight
sets its monitors instead, over DDC/CI (what that needs: [Displays](#displays)):
the rod, the keys and the control panel's slide move all of them together,
a key each from where it is, and a monitor's own level is in the displays
window. They follow a little behind, a write a time to each (most of a
second on some), and a change made with a monitor's own buttons is not
seen until the shell asks again (a screen plugged in, the displays window
opened). The idle dimmer dims backlights only. With a backlight, monitors
beside it keep to the displays window. For the brightness keys, bind the global shortcuts
`criticality:brightnessUp` and `criticality:brightnessDown`, or run
`crit-shell ipc call brightness set +5` (or `-5`, or `40` for a level).
Only the shell's own changes bring the level panel out: one made outside
it, by wluma (automatic brightness) or `brightnessctl` run by hand, moves
the gauge without the panel or its sound.

## Launcher

**Launch control** is run up out of the bottom of the frame on a rail, as
the dashboard is run down (and the emoji picker the same way): a command line over
the installed applications (desktop entries). Once enough of it is out to
show it, its picture tears for a few frames (a band or two of what is on
show drawn a few pixels to one side, a thin line of colour along the cut)
and once more as it locks; nothing on it fades or dims. Type to search: every word
has to match, a match at the start of the name or of a word in it ranks
first, and the apps you launch most come first among equals. With nothing
typed, the list is in order of use. The search and the list are kept in
C++ (`AppCatalogue`, `LauncherModel`): a keystroke over a catalogue of
1,500 apps takes about a millisecond, the rows it keeps stay where they
are drawn, and a package switch that brings in a thousand apps at once is
taken in with one sort, not one per app. The arrows, Tab or Ctrl+J/K pick, Enter
launches, Esc or a click elsewhere puts it away, and so does the wheel (or
two fingers on the touchpad) turned anywhere beside the plates on the
launcher's own screen, over a window, say (on another screen only a click
does): once a stroke, and the rest of that stroke scrolls nothing,
not the window under the pointer nor a launcher brought back meanwhile.
The wheel over the launcher's list scrolls it as ever. It takes the
keyboard while it's out.

It remembers what you typed. Put away by Esc, a click or the wheel elsewhere, its
shortcut, `launcher close` or the pointer leaving, it comes back with the
same line, selected: type and it is replaced, or press Enter or an arrow
and they work on the results for it at once. The line brings its mode back
with it (a command, a sum, a conversion) and the tab it was typed on. Once
something is launched, copied or picked from it (an app, a window, a file,
a web search, an answer, an apparatus key, a tool, a package, a password,
a note or a work order), the line is used up and the next opening starts
empty. Putting on a wallpaper or a scheme does not use it up: the
launcher stays out for the next try. `launcher command` puts its own line
in place of a kept one, on PROGRAMS. It is kept in memory only, for each
screen's launcher, and is gone when the shell restarts.

A row is marked only while it is yours: the pointer is on the plate (the
row under a moving pointer is the picked one, and the keys' row is picked
again when the pointer leaves), or you have typed something or moved with
the keys. Opened with the pointer elsewhere and nothing typed, no row is
marked; Enter still launches the first one.

The tabs in its header, PROGRAMS and APPARATUS, change what the line
searches (Ctrl+Tab, or a click on one). APPARATUS shows the
[apparatus rack](#apparatus-rack)'s keys, as many across as fit: type to
find one, the arrows (or Tab) move between them, Enter or a click starts
it. A command (`:`) works from either tab. The launcher opens on PROGRAMS,
unless it is bringing back a line typed on APPARATUS.

The lock key in its header keeps it up: an app launched leaves it there with
a fresh line for the next, and Esc or a click elsewhere only takes the
keyboard away (a click on the plate brings it back). Its own shortcut, the
slot and `launcher close` still put it away, and unlock it.

With `launcher.vimKeys` (without it, `windows.vimFields` gives the line
[the keys every field has](#vim-keys-in-text-fields)), Esc drops to normal mode instead (the corner says
NORMAL, as Vim's does, and Esc again puts it away). `j` steps off the
search line onto the first result and on down the list; `k` comes back up,
and past the first result onto the line. On the line, the usual motions and
edits work (`h l w b e 0 $`, `x D C dd cw`, `u`, counts). `i`, `a`, `I` or
`A` puts the cursor back on the line to type, from anywhere; `/` starts a
fresh search and `:` a command. Enter launches in either mode. Down in a
command's results, `h` and `l` step left and right through the wallpapers,
and in the lists of commands and schemes `l` chooses the row, as Enter does.

With the shell's own Hyprland Lua (`criticality.lua`), a tap of Super opens
it, and only a tap: Super held longer than 400 ms (`tap_ms` on the module,
set before `setup()`), as for a touchpad gesture bound with Super, is let
go without the launcher.

Open it with the global shortcut `criticality:launcher`,
`crit-shell ipc call launcher toggle`, or from the lit slot in the
bottom frame beneath it, which glows brighter under the pointer: click it, or
take hold and drag the plate up. Let go past a third of the way, or with a
flick, and it drives itself the rest of the way out; otherwise it drops back.
With `launcher.showOnHover` it also comes up when the pointer touches the
slot: the bottom edge from one of the slot's end stops to the other, and
no wider (beside the slot the edge brings nothing, or a tucked bar). It
goes again when the pointer leaves, unless you've
typed in it or clicked the slot. Two-finger scrolling on the touchpad
coasts on after your fingers lift.

A search finds more than apps. Above them:

- **Sums**: `2^10`, `sqrt 2 * pi`, `15% of 80`, worked out with the
  [graphing calculator](#graphing-calculator)'s mathematics.
- **Conversions**: `10 km in mi`, `100f to c`, `3 GiB to MB`,
  `90 km/h in mph`, and currencies (`$20 in eur`, `20 usd to gbp`) at the
  ECB's reference rates, fetched from frankfurter.app the first time one is
  asked for and kept a day (`launcher.currency`).

Enter on either copies the answer. Below the apps (at most 8 once something
is typed): **open windows** whose title, class or workspace has every word
(Enter goes to it); **files** in your home from the third letter typed,
from plocate's database or else fd (`launcher.files`; hidden folders only
when a word names them, so `dotfiles todo` finds `~/.dotfiles/…/TODO.md`),
Enter opens one and Shift+Enter its folder; and last, the words as a **web
search** (`launcher.webSearch`), as any [web link](#web-links-and-the-link-window),
the other way with Ctrl+Enter. Apps marked `Terminal=true` run
in `launcher.terminal`. Launches are counted in
`$XDG_STATE_HOME/criticality/launcher.json`, and the most used come first
with nothing typed. The key in the header beside the count of programs
says the order they stand in then, and a click on it or Ctrl+S steps to
the next: MOST USED, LAST USED, A TO Z, Z TO A
(`crit-shell ipc call launcher sort used`, or `recent`, `az`, `za`; kept
in `launcher-order.json` there, with when each was last launched). A
typed line is ranked by how well it matches, whatever the order. An app started another way counts too when the shell
is told (`crit-shell ipc call launcher launched <command or desktop id>`):
the dotfiles' Hyprland app keys (terminal, browser, editor, files, audio,
the star key) do so on the side as they start it. Without being told,
the shell also counts an app whose first window Hyprland opens, matched
to its desktop entry by the window's class (the entry's id, else its
`StartupWMClass`, whatever the case), so anything started by any key or from a terminal
counts once. A window of a launch already counted (from the launcher, or
told within the minute before) is that same launch, as is being told
within three seconds after its window was counted (a quick app's window
can beat its key's word), and a second window
or a dialog of an app that already has one is not counted; nor are the
shell's own windows, nor apps that are not installed as desktop entries.
Apps are started by the shell, so
if it runs as a systemd service, set `launcher.prefix` (for example
`["app2unit", "--"]`) to give each its own unit; otherwise restarting the
service stops them too.

### Commands

A line that starts with `:` is a command (the empty command line says so).
`:` alone lists them; Enter on one fills it in.

| Command | What it does |
|---|---|
| `:wallpaper [filter]` | The images in `wallpaper.directory` (and its subfolders) as plates, the one on marked ON, after a few flat colours: the scheme's background (it follows the scheme) and two more from the scheme. `:wallpaper #1a1b26` offers that colour, and the PICK A COLOUR plate (or `:wallpaper colour`) opens the [colour selector](#wallpaper). The arrows move a row, Tab a plate; Enter or a click puts it on. |
| `:scheme [filter]` | The colour schemes, each with swatches of its frame, plate, text and lamps. Enter or a click switches to it. |
| `:screenshot` `:text` `:colour` `:emoji` `:clipboard` `:cheatsheet` `:calc` `:timer` `:stopwatch` `:keys` | The [tool rack](#tool-rack)'s instruments, each by itself: Enter runs it and the launcher goes away. |
| `:settings` | The [settings window](#settings). |
| `:network` `:bluetooth` | The [network](#network-settings) and [Bluetooth](#bluetooth) settings windows. |
| `:alarms` | The [alarm history](#annunciator). |
| `:calendar` | The [shift calendar](#calendar)'s window. |
| `:term` | The dashboard's [terminal tray](#terminal-tray). |
| `:edit` | [Procedures](#procedures-text-editor), the text editor. |
| `:assistant` | The [assistant](#in-a-window-of-its-own) (Claude) in its window. |
| `:nix <words>` | Searches nixpkgs (`nix search`; `launcher.nixpkgs`, else the nixpkgs your flake pins, so it's already fetched). The first search reads the whole catalogue, a minute or so; after that it's quick. Enter opens a terminal in `nix shell` with the package, Shift+Enter runs it (`nix run`). |
| `:pass <words>` | Your password manager's entries: rbw (Bitwarden), pass, gopass or op (1Password), as `launcher.passwords` says or the first installed. Enter copies the password, Shift+Enter the user name, Ctrl+Enter the one-time code. A secret goes from the manager to `wl-copy --sensitive` without passing through the shell or any command line, is left out of clipboard history, and is cleared after `launcher.clearAfter` seconds unless something else was copied since. The manager may ask to be unlocked the first time. |
| `:plant` | The [plant room](#plant-room). |
| `:displays` | The [displays window](#displays). |

The launcher stays out after applying one, so you can try another; Esc puts
it away. `crit-shell ipc call launcher command wallpaper` opens it on a
command, for binding to a key.

## Wallpaper

The wallpaper is drawn on the background layer of every screen, cropped to
fill it, and a new one fades in over the old. Pick it with `:wallpaper` in the
launcher, or `crit-shell ipc call wallpaper set <path>`. The choice is kept
in `$XDG_STATE_HOME/criticality/wallpaper.json`; on the first run, the one
Caelestia had on is carried over. With none set, the background is the
scheme's background colour. Set `wallpaper.enabled` to `false` to leave the
background to another program (hyprpaper, swww, ...).

It can be one flat colour instead of an image: pick one of the colours ahead
of the images in `:wallpaper`, type one (`:wallpaper #1a1b26`), call
`crit-shell ipc call wallpaper colour '#1a1b26'`, or set `wallpaper.colour`.
`scheme` for the colour is the scheme's background, and changes with the
scheme. Picking an image puts the image back. Between `wallpaper.colour` and
a pick, whichever was set last is on: a pick wins over the key until the key
changes.

For any other colour there is the colour selector: the PICK A COLOUR plate
in `:wallpaper`, or `:wallpaper colour`. It is a wheel with the hue round
it and the saturation out from the hub, a rod beside it for the level
(brightness), and the result next to the colour that is on, with its hex.
Drag on the wheel and the rod, or turn the mouse wheel for the level; a
click on the colour that is on goes back to it. On the keys, Left and Right
turn the hue, Up and Down run the saturation, Shift with Up and Down (or
Page Up and Down) sets the level, and Ctrl makes any of them a fine step;
with `launcher.vimKeys`, `h j k l` do the same in normal mode. A hex typed
after the command (`:wallpaper colour #1a1b26`) moves it there. The
wallpaper shows the colour while you choose, and nothing is kept until
Enter; Esc goes back to the plates and leaves the wallpaper as it was.

A click or touch on the bare wallpaper lands on it and does nothing, where
on nothing at all Hyprland would take the keyboard from the focused window.
So a swipe in from a screen edge (for the launcher, say) leaves the text
field you were in focused.

## Lock screen

**Seal containment** locks the session (ext-session-lock, so the compositor
shows nothing else until it's unlocked). Blast doors close over every screen;
the operator console comes up on the focused one (or `lock.consoleScreen`) and
the core on the rest. Type your password anywhere: each character loads a fuel
rod, Enter checks it, Esc clears it. A good passkey opens the doors again.

Left alone, everything that moves on it (the core, the lamp by CONTAINMENT
SEALED, the open slot of the passkey field) steps once a second with its
clock, to spare the battery; a key, a touch or the pointer brings back the
full rate (`appearance.ambientFps`) for some seconds. With the screens off
nothing on it runs. Meanwhile, and whenever the screens are off, the plant's
readings are taken every fifth `plant.interval`: often enough for the
[annunciator](#annunciator)'s windows, which go by them, and at the full
pace again within 5 °C of the temperature limit.

It locks on:

- logind's Lock signal: `loginctl lock-session`, hypridle, anything that asks
  logind. The shell also sets the session's `LockedHint`.
- sleep and hibernation, if `lock.beforeSleep` is on. The doors slam shut in about 150 ms and
  the console stays off them until the machine wakes; the shell holds sleep back (a logind
  delay inhibitor) until the doors have met, so the last thing drawn is the sealed door.
- **Seal containment** in the plant power panel.
- `crit-shell ipc call lock lock`, or the Hyprland global shortcut
  `criticality:lock`.

Shutting down (SCRAM) and logging out (END SHIFT) shut the same doors on
the way out, without locking: they close over every screen, and the
command runs once they have met. If the session is still there a quarter
of a minute later (something held the shutdown back), they open again. A
restart goes at once.

`loginctl unlock-session` unlocks it from outside. If the shell crashes while
locked, Hyprland keeps the session locked; the shell locks again when it
restarts.

The password check uses PAM: `assets/pam.d/criticality` is the account
password alone (`pam_unix`). Set `lock.pamService` to use one of the system's
services instead.

With fprintd running and a finger enrolled (`fprintd-enroll`), a finger on
the reader unlocks too, while you can still type the passkey: the
fingerprint check is a PAM conversation of its own, run beside the password
one (`assets/pam.d/criticality-fingerprint`, `pam_fprintd`). A finger that
doesn't match lights the passkey fault lamp. Where `pam_fprintd.so` isn't in
PAM's module directory (NixOS), make a service that names it by path and set
`lock.fingerprintPamService`; on NixOS:

```nix
security.pam.services.criticality-fingerprint.text = ''
  auth required ${pkgs.fprintd}/lib/security/pam_fprintd.so max-tries=-1 timeout=-1
'';
```

With [Howdy](https://github.com/boltgolt/howdy) installed, your face
unlocks too (`lock.face`). It's a third conversation
(`assets/pam.d/criticality-face`, `pam_howdy`), and the camera isn't left
on: it takes one look when the lock goes up, when the machine wakes, and
when you press a key after a while without one. A face it doesn't know is
no fault; the passkey is still there. On NixOS, as for the finger:

```nix
security.pam.services.criticality-face.text = ''
  auth required ${config.services.howdy.package}/lib/security/pam_howdy.so
'';
```

Neither can be tried without end: after 5 fingers that don't match, or 5
looks of the camera that a key asked for, the reader and the camera stay
off for the rest of the lock (waking from sleep doesn't bring them back) and
the console says so (FINGERPRINT OFF · PASSKEY REQUIRED). The passkey opens
it, and the next lock starts afresh.

A reader that stops answering isn't left off: after three scans in a row
that fail at once it rests 40 seconds, then tries again, resting longer
each time up to two minutes. The console says FINGERPRINT READER NOT
ANSWERING and when the next try is.

The usual cause is fprintd: when the machine goes to sleep with a scan
running, fprintd is left holding the reader open and refuses every scan
after the wake until it exits, which it does once nothing has asked it
for 30 seconds (hence the 40). The shell lets go of the reader before a
sleep it starts itself (idle, SUSPEND, HIBERNATE), so that doesn't come
up; a sleep from outside (the lid, `systemctl suspend`) can still catch a
scan. To have the reader back at once after those too, stop fprintd on
resume and the next scan starts a fresh one. On NixOS:

```nix
powerManagement.resumeCommands = "${pkgs.systemd}/bin/systemctl stop fprintd.service || true";
```

The doors take a moment to shut, and the machine doesn't go to sleep until
Hyprland has said the lock is up. When the shell comes back up under a
locked session (after a crash), the doors are shut from the start, so the
desktop never shows through.

## Two-key authorisation

The shell is the session's polkit agent (`polkit.enabled`): when a program
asks for the system's leave (mounting a disk, `pkexec`, a printer, a
`systemctl` that needs it), a plate comes down over the focused screen with
what asks and why, the action's id, the operator it will check (Up and Down
pick another, where polkit offers more than one) and the lock's passkey
rods. Type the password, Enter authorises, Esc aborts, Ctrl+U clears. Where
the polkit PAM stack takes a finger, the reader works too. A wrong password
shakes the rods and asks again.

Only one agent can serve a session, so turn off any other (on NixOS with
Home Manager, `services.hyprpolkitagent.enable = false`), or set
`polkit.enabled` to `false` to keep it.

```bash
crit-shell ipc call polkit status       # registered, and what is asking
crit-shell ipc call polkit cancel
```

## Removable drives

**Cask handling**: a lamp on the bar (`bar.status.drives`) shows while a
removable drive is in and lights while one of its volumes is mounted, with
the count. Hover it for the panel: each drive with its size and bus, and
each volume with MOUNT or UNMOUNT, a key to open it in the file manager,
and how full it is. An encrypted volume asks for its passphrase in the
panel (handed to `udisksctl` on its stdin), then mounts. EJECT unmounts
everything on the drive, locks what was unlocked and powers it down; the
toast says when it's safe to pull. Everything goes through UDisks, so no
root is needed for removable drives.

A drive can't go out while something uses it, so UNMOUNT and EJECT, here
and in the file manager (whose eject key takes the whole drive out), first
get the drive free:

1. The editor's [language servers](#procedures-text-editor) on it are
   stopped (its files stay open), the file manager's panes go home, and
   terminals sitting at a prompt in one of its folders are closed.
2. What was written to it is waited for: the panel says WRITING, with the
   most that can be left.
3. It is unmounted, and for EJECT locked and powered off.

It stops to ask, in the panel, only where something could be lost. It goes
on by itself if that ends first:

| In the way | Keys |
|---|---|
| A file on it has edits not saved | SAVE AND EJECT, CANCEL |
| A program is using it, by name (a player with a film open, a terminal with something running in it) | CLOSE IT AND EJECT, CANCEL. One that doesn't close can then be killed |
| A copy to it is still going | STOP IT AND EJECT (the copy is left unfinished), CANCEL |
| Nobody to be seen: another user's program, or the system's | TRY AGAIN, CANCEL |

Nothing is ever forced out: a drive that only looks unmounted while
programs still write to it is how a copy gets broken. With the lamp off the
bar the question is a toast; `drives yes` and `drives cancel` answer it.

Other programs' unmounts can't ask the shell to let go, so with the text
editor closed its servers and its vty on a removable drive end by
themselves after 3 s. They start again when it is opened.

`drives.automount` mounts what's on a drive as it comes in (an encrypted
one waits for its passphrase), and `drives.openOnMount` opens it. Not while
a desktop's port calibration is at the empty ports, for the stick you carry
round.

```bash
crit-shell ipc call drives list         # drives and volumes, mounted where
crit-shell ipc call drives mount /dev/sdb1   # or unmount; eject takes a drive's volume too
crit-shell ipc call drives yes /dev/sdb1     # what it asks before it goes out: do it, or cancel
```

### Empty special workspaces

An open special workspace with no windows shows the workspace under it, so
it's easy to miss that you're still in it. While one is, a sign in its colour
hangs in the middle of the screen, naming it and the workspace showing
through, and a line in the same colour runs round the inside of the frame.
Click the sign to put the special workspace away. Turn it off with
`bar.workspaces.specialSign`.

If your Hyprland config puts a special workspace away on a click beside
its windows, a click on one of the shell's panels does it too: to Hyprland
that is a click beside them. A window of the shell's opened by such a click
still opens on the special workspace, which comes back with it, so you see
it go and return. To have it stay, let the panel have the click: with
`hypr/criticality.lua`, `panel_out()` says whether a panel that takes the
keyboard is out.

```lua
hl.bind("mouse:272", function()
    if require("criticality").panel_out() then return end
    -- ... put the special workspace away
end, { non_consuming = true })
```

### Cycling special workspaces

The bar's special cells are the ring a "next / previous special workspace"
binding should walk. On its own the bar shows the special workspaces with
windows, the open one, and, when all of those have windows, a spare named
`s1` (or the first free `s<n>`), which Hyprland creates when you switch to
it. Sort order: `bar.workspaces.specialOrder`, then other names
alphabetically, then `s1`, `s2`, ...

Hyprland drops a special workspace once it's empty and hidden, and won't make
one persistent at runtime. To keep them, your compositor config can keep the
ring itself and write it to `$XDG_RUNTIME_DIR/criticality-special-ring`: one
name per line in order (anything after the name is ignored), the spare as
`+name`. While that file exists the bar draws exactly those cells, so a
remembered workspace Hyprland has dropped still has its cell, and switching
to it makes it again.
[The author's gestures.lua](https://github.com/taksyon/dotfiles/blob/main/nix/home/main-user/programs/hyprland/conf/gestures.lua)
does this for a Hyprland Lua config: it remembers every special workspace
created, keeps at most one empty one (the open one, else the last open), and
walks the ring with a 3-finger swipe. It also sets
`misc.close_special_on_empty = false`, so closing a special workspace's last
window leaves it open.

## Screenshots

Press the shortcut (`criticality:screenshot`) and the shutter arms: every
screen is copied once and the copy laid over everything, so what you were
looking at holds still (a menu, a tooltip, a frame of video) while you pick
what to keep. Drag out a region, click a window (the one under the pointer is
sighted as you move), or press Enter for the whole screen; Space takes what's
sighted. Esc, a right click or the shortcut again puts the shutter away.

The shot is cut from the frozen copy at full resolution and held up in the
preview: **C** copies it (wl-copy), **S** saves it to `screenshot.directory`
as `Screenshot_<date>_<time>.png`, **E** brings out the retouching desk (below),
**Shift+W** (the WORK ORDER key) hands it, marks and all, to the shift log to
go on a work order ([Shift log](#shift-log-file-manager-and-the-mimic-panel)),
which comes up in front of the preview with the keyboard (floated if it
was, or opens, among the tiles); the preview stays open, its key lit while the shot as it
stands is the one that went. Enter copies and closes, Esc closes.

The preview opens **fullscreen**: the shot as large as fits, on a plain
dark ground from edge to edge. **F11**, or the WINDOW key in its header,
makes it a window, and back again. It goes to a window by itself while SAVE
AS asks where, and when the shot goes to the shift log, since either comes
up in front of it. Turn `screenshot.fullscreen` off (Settings, Capture)
to have it open as a window. As a window it is the one of the shell's that
always floats, whatever `windows.tile` says: centred. Either way it is on
the workspace the shot was taken on,
and it stays there when you switch away; your close-window key closes it too.
It stays up while another shot is taken, and can be in that shot: a shot for
the clipboard or for text leaves it as it is, one that opens the preview
takes its place.
With the hyprshapes plugin the preview, as a window, is the shape of its plate and
trays ([Window shapes](#window-shapes)): with "pointer passes through" on,
the clear room round them is clear for the pointer too.
Until you save it the
shot is only in memory (the runtime directory) and goes when the preview
closes; set `screenshot.autoSave` to save every shot as it's taken.

**Save as.** **Shift+S** (or the SAVE AS key) asks the
[file picker](#file-picker) where first: it opens at
`screenshot.directory`, or in the folder you last saved a shot to this way,
with a new shot's name in the field. A PNG is what is written, so `.png` is
added unless the name ends with it. The shot is saved with its marks, as it
is when you press SAVE. A shot with marks on it can't be saved over the
very file it was opened from. The key again, or Esc back on the preview,
puts the picker away and leaves the preview up.

**The retouching desk.** With **E** (or the EDIT key) two trays slide out of
the preview's sides: tools, undo, redo and CLEAR on the left; colours, line
weight (fine to start with) and FILL on the right. The tools stand in groups:
PICK, DRAW, SHAPE, TEXT, COVER and ERASE, under the keys of two rulers
(**G** and **Shift+G**, below). Draw on the shot with the pointer; copy and save
then take the shot with its marks, at full size. E or Esc puts the trays away
(the marks stay), Esc again closes. Rest the pointer on a key and its name and
shortcut come up beside the tray.

Tiled, or in any window smaller than it asks for, the preview fits what it
is given: the shot is scaled down further and the keys under it wrap onto a
second row, so all of them stay in view. The trays keep their size and
hang higher up the plate's side where the window is short, so their feet
(CLEAR, FILL) stay in view in any window as tall as a tray; in one shorter
than that they are cut off.

The plate prints no list of keys. Rest the pointer on the **KEYS** chip at
the right of the preview's header and a card comes up under it with every
key the preview takes: its own (copy, save, edit, work order, close) or,
with the desk out, the desk's, a key for each tool and the rest. It goes
when the pointer leaves the chip.

| Key | Tool | |
| --- | --- | --- |
| `P` | pen | freehand; held still at the end, it becomes the shape it was drawn as (below) |
| `L` | line | straight; Shift turns it in 15° steps |
| `G` | measure | a line with its length on it, in the shot's pixels (below) |
| `Shift+G` | stick ruler | a ruler laid over the shot, or taken off it, whatever tool is in hand (below) |
| `K` | dashed line | a line in dashes |
| `J` | dotted line | a line in round dots |
| `A` | arrow | the head at the end you drag to |
| `W` | object eraser | drag over marks to take them off whole (never the shot or a crop); Ctrl+Z puts back the whole stroke |
| `Shift+P` | pixel eraser | drag to rub out only what the pointer goes over (below) |
| `R` | rectangle | Shift: a square; `F` fills it |
| `O` | ellipse | Shift: a circle; `F` fills it |
| `Y` | triangle | fitted to the box dragged out, a corner up; Shift: equilateral; `F` fills it |
| `U` | pentagon | the same, five sides; Shift: regular |
| `Q` | hexagon | the same, six sides; Shift: regular |
| `T` | text | click, type, Enter (Shift+Enter: a new line, Esc: drop it); click a text already placed to type on it again |
| `Shift+T` | text box | drag out a box, type: the text wraps in it (below); `F` fills it |
| `N` | number | a numbered disc at each click: 1, 2, 3, ... |
| `H` | highlight | a see-through block of the colour |
| `B` | blur | what's under the rectangle, beyond reading |
| `M` | pixelate | the same, in coarse blocks |
| `D` | spotlight | everything outside the rectangle dimmed; with more than one, everything outside them all |
| `X` | crop | drag out what to keep |
| `V` | select | click a mark to pick it up (a line by the line itself, an outline by its edge): drag moves it, the handles round it resize it, Delete removes it (Ctrl+Z puts it back, still picked up), a colour, weight or FILL changes it (below); a double click on a text (or Enter with one picked up) edits it |
| `Z` | zoom | click to zoom in there, right click to zoom out, drag to move the shot about (below) |
| `I` | colour picker | click the shot (or drag over it) for the colour there; you are back on the tool you had. A lens round the pointer shows the shot's pixels there much larger, the one you would take boxed in the middle, its colour as the lens's rim and in figures |

**The rulers.** Both work inside the shot only and count its own pixels, at
any zoom. (The [tool rack](#tool-rack)'s ruler is the one for the whole
screen.)

- **Measure** (`G`): drag, and the line you draw has a stop at each end and
  its length on it. It is a mark like the others: it is copied and saved with
  the shot, takes the colour and weight in hand, and can be undone, erased,
  moved or, with the select tool, pulled by an end, and the figure follows.
  Shift turns it in 15° steps. The length stands in the line, or beside one
  too short to hold it.
- **Stick ruler** (`Shift+G`): a ruler lying on the shot, never part of what
  is copied or saved. Lines of four lengths mark every 10, 25, 50 and 100
  pixels (the short ones are left out where the shot is shown too small to
  tell them apart), and its length stands in its middle. Rest the pointer on
  it and a bright line runs across it there; the figure in the middle turns
  the same colour and says how far that is from the ruler's start. Click to
  leave the line there as a marker with its figure beside it, and again
  elsewhere for more; click a marker to take that one off. Drag the ruler to move it, or the point
  at either end to move that end alone (Shift: 15° steps), which makes it
  longer or shorter or turns it. The start is the end that was on the left
  when it was laid. The other tools go on working round it. `Shift+G` again
  takes it off; put back, it lies where it was, unless that is no longer on
  show.

**Editing placed text.** A text already on the shot opens again for typing:
click it with the text tool, double-click it with the select tool, or pick
it up and press Enter. The cursor is at its end: Backspace takes letters
off, typing adds them, and a weight key changes the whole text. A colour
picked while you type with either text tool is for the next text: the one
you are typing keeps its own. To recolour a text, pick it up with the select
tool (or double-click it with that) and then pick the colour.
Enter keeps it as one change for Ctrl+Z, Esc puts it back as it was, and
emptying it takes it off. Ctrl+Z while you type takes the text off (or puts
it back as it was), and Ctrl+Y brings back what you had typed.

**The text box** (Shift+T, or the dotted square with Aa in it, next to the
text tool). Drag out a box and type: the text wraps inside it, and the box
grows down to hold it all; at the foot of the picture it moves up instead,
as long as there is room above. A plain click makes a box of one line. With
FILL off only the text is drawn; with FILL lit the box is filled with the colour
in hand and its text is black or white, whichever reads on it (the FILL key
goes for the box you are typing in, too). Enter keeps it, Shift+Enter starts
a new line, Esc drops it, and in a box the arrows, Home, End, Delete and a
click move about in the text. Drag over the text to select some of it, double
click a word, hold Shift with those keys (or a click), or press Ctrl+A for all
of it: then Ctrl+C copies it, Ctrl+X cuts it, Delete takes it out, and typing
or Ctrl+V puts something else in its place. Ctrl+V takes text from anywhere,
and Ctrl+C gives it to any app. Ctrl+Z first brings back text taken out or
pasted over like that, one step at a time, and only then takes off the box.
(With nothing selected Ctrl+C copies the shot, as ever.) It stays editable: press on it with the text
box tool or the text tool (each opens the other's texts as well), or double
click it with the select tool. While you type, the handles round the box
resize it; the letters keep their size (that is the weight's) and wrap to
the new width. With the select tool it moves, resizes, recolours, fills and
empties, duplicates and copies like any other mark.

**The pixel eraser** (Shift+P, beside the object eraser) rubs out what you
drew where the pointer goes, a piece of a line or a corner of a blur, and
never the shot under it. The ring round the pointer is what it will take: the
weight keys (`[` `]`) make it smaller and larger, and it covers the same part
of the shot at any zoom. Ctrl+Z puts back one stroke at a
time. What is rubbed out of a mark stays out of it when it is moved, resized,
duplicated or recoloured; type on a text again and it is whole. A mark with
nothing left is gone. A crop and a spotlight's dimming are not ink, and stay.

**Smart shapes** (`screenshot.smartShapes`). Draw with the pen and, before
letting go, hold still for half a second: a tick, and the stroke becomes the
clean shape it was drawn as, in the pen's colour and weight.

- A roughly straight stroke becomes a straight line (level or plumb if it
  was within 4° of it). Keep the button down and its end follows the pointer,
  so it can still be aimed (Shift: in 15° steps).
- A straight stroke with a head scribbled at its end (out, then a short
  back-and-forth round the tip, all in one stroke) becomes an arrow pointing
  at the tip.
- The same with the shaft drawn as one even bend becomes a curved arrow: it
  runs through the middle of the stroke, and its head lies along the curve's
  end. An S or a wavy shaft is no bend and stays as drawn. With the select
  tool, dragging an end keeps the bend.
- A loop that ends near where it began, with three corners, becomes a
  triangle. It is always equilateral, as large as the one drawn and turned
  the way it was drawn (a point straight up, down or sideways if it was
  within 10° of it).
- A five-pointed star becomes a regular one, upright if it was nearly so.
  Draw it either way: in one line through itself (five sharp corners) or
  round its outline (ten).
- Any other loop becomes an ellipse or a rectangle, whichever its outline
  keeps closer to; one nearly as wide as it is tall becomes a circle or a
  square. Rectangles come out upright, not tilted.

Anything else stays as drawn, and so does a stroke let go without the hold.
The shape is a mark like one from its own tool: the select tool moves and
resizes it, and one undo takes it off.

A picked-up mark has a handle at each corner and side of its box, or at each
end of a line or arrow. Shift keeps a box's proportions and turns a line's end
in 15° steps; a text or a number has only corners, and grows or shrinks whole.

**Restyling a mark.** With a mark picked up, a colour (a swatch, `1`–`0`, a
kept colour, the wheel or one typed) recolours it: a line, an arrow, a pen
stroke or an outline its stroke, a filled shape its fill, a text its letters,
a number its disc, a highlight its wash. The same colour as the one in hand
does it too. A weight key (or `[` `]`) gives it that weight, a text or a
number that size: the weight's own size, so one resized with its handles
goes back to it, even for the weight in hand already (Ctrl+Z gives the size
back). `F` or FILL fills an outlined rectangle, polygon, ellipse or text box and
empties a filled one, whatever fill is in hand, and the fill it leaves goes
into hand. Each is one change for Ctrl+Z (a drag round the wheel is one, however many
colours it passes), Ctrl+Shift+Z or Ctrl+Y gives it back, the mark stays
picked up through them, and the colour or weight stays in hand for the next
mark. A blur, a pixelation and a spotlight have no colour or weight and are
left as they are, and a highlight has no weight. With nothing picked up a
colour, a weight or `F` is only for the marks drawn next.

`1`–`9` and `0` pick one of the scheme's colours. Under them is a wheel for one
of your own (hue round it, paler towards the middle, with the bar below for how
bright). Under the bar the colour in hand is written, as hex or as RGB (the two
keys over it, HEX and RGB; the choice is kept), to read off, copy or type over:
`#rrggbb` or `rrggbb`, `#rgb`, `r, g, b`, `r g b` or `rgb(r, g, b)`, whichever
of the two is lit. Enter takes it, and so does leaving the field: the wheel
turns to it and a mark picked up is recoloured, one change for Ctrl+Z. What is
no colour turns red and changes nothing; that goes for a fourth value too,
since the inks are not see-through. Escape gives it up and leaves the desk out (with
`windows.vimFields` on the first Escape is Vim's, the second gives it up). The
desk's letters are only letters while you type there. Then come
six places to keep colours in: a click on an empty place keeps the
colour in hand there, a click on a filled one takes it up, and a right click or
a held press replaces it. They are kept in
`$XDG_STATE_HOME/criticality/inks.json`. `[` and `]` set the weight (the text's
size too), Ctrl+Z undoes and Ctrl+Shift+Z or Ctrl+Y redoes; a crop undoes like
any other mark. **Shift+E** hands the shot, marks and all, to
`screenshot.editor` instead, if you have set one (satty, say).
`crit-shell ipc call screenshot open <file>` holds up any picture that is
already a file, to mark it up the same way; that file is left as it is and a
save writes a new one.

**The mark menu.** A right click on a mark picks it up (taking up the
select tool) and opens a menu on it: **Duplicate** (Ctrl+D) puts a copy a
little down and right, **Copy** (Ctrl+Shift+C) holds it, **Paste** (Ctrl+V)
puts what is held where you right clicked (at the pointer with the key),
on this shot or a later one, **Straighten** makes a pen stroke the line,
arrow, ellipse, rectangle, triangle or star it looks like, as holding the
pen still at the end of a stroke does (`screenshot.smartShapes`), and
**Delete** (Del) takes it off. A right click on nothing offers Paste. A
row that does not apply is greyed: Straighten for anything but a pen stroke
that a shape can be made of, Paste with nothing held. Each is one change
for Ctrl+Z, and the new or changed mark is left picked up. Ctrl+C still
copies the whole shot. Only the left button draws: a right click or a
middle drag leaves no mark of its own.

**Zoom.** To work on small things, look closer. The magnifier key over undo
in the tools' tray (**Z**) is a tool: with it in hand a click on the shot
zooms in there, a right click zooms out, and a drag moves the shot about.
With any tool, `+` and `-` zoom in and out
about the pointer (about the middle when it is off the shot), Ctrl+wheel
zooms about the pointer too, Ctrl+1 shows the shot at actual size (one of its
pixels to one of the screen's) and Ctrl+0 the whole of it again (the two
keys beside the magnifier). Zoomed in, the wheel pans
(Shift+wheel across), two fingers on a touchpad pan it both ways as far as
they move, and the middle button drags the shot about with any tool; a MAG
reading at the shot's corner says how large it is shown (100% is actual
size). Every tool works as before, and a mark lands under the pointer at
any zoom. A crop shows the cropped shot whole again, and so does putting
the desk away.

| Shortcut (global) | IPC | Takes | Then |
| --- | --- | --- | --- |
| `criticality:screenshot` | `screenshot freeze` | what you pick | preview |
| `criticality:screenshotScreen` | `screenshot screen` | the focused screen, at once | preview |
| `criticality:screenshotWindow` | `screenshot window` | the active window, at once | preview |
| `criticality:screenshotClip` | `screenshot clip` | what you pick | clipboard only |
| `criticality:screenshotText` | `screenshot text` | what you pick | its text (OCR) on the clipboard |

## The pick mode

Point at anything the shell draws and read what it is called in the code:
for writing a work order that names the thing, not a description of it.

Turn it on with `crit-shell ipc call pick toggle` (or `on`, `off`), or
with its shortcut, `criticality:pick`, which has no key by default. To
give it one in Hyprland's Lua config (Super+Shift+I is free in the shell
and in Hyprland's own defaults):

```lua
require("criticality").setup({ keys = { pick = "SUPER + SHIFT + I" } })
```

While it is on the pointer is a cross, and:

- A thin cyan outline follows the pointer over the shell's own surfaces:
  the bar, the frame, every plate and popout, and the windows of the
  shell's apps. Nothing under the pointer is pressed, hovered or scrolled
  meanwhile: a key is not pushed, a bar entry does not bring its panel out,
  a panel that goes when the pointer leaves it stays.
- A press holds the thing: its outline gets heavier, with ticks at its
  corners, and a card comes up beside the plate it is part of (at the
  screen's edge for a thing in an app's window; a press on the card's
  header moves it to the other edge). Another press holds another thing.
- A right press lets go of what is held, and with nothing held leaves the
  mode. So does the shortcut again, the card's LEAVE key, and Escape while
  a panel or window of the shell has the keyboard.

What the card says:

| | |
|---|---|
| Its first line | The thing's type as it is written in QML (`Key`, `Txt`, `Rectangle`), and its `id` if it has one |
| Written at | The file and line where this one is written, from the shell's root: `modules/checklist/ChecklistPlate.qml:599` |
| Its type | For a type of the shell's own, the file that type is: `components/Key.qml` |
| Name | Its `objectName`, if it has one (the checks find things by these) |
| Says | Its words, if it has any |
| Sounds | The sounds it is written to make, by their names in `assets/sounds`: what its own lines name (`Sounds.play("tick")`, `soundOut: "panel-out"`), what its `sound…` properties hold, and for a type of the shell's own what that type's file names. One that is not plainly played says how in brackets (`servo (move)`), and `a or b` is the second where the first is not there. A thing that makes none (a key's legend) has those of the nearest thing it lies in that does, said to be `of` it. Read from the files: a sound that a handler written somewhere else plays for it is not listed |
| Size | Its width and height, and where it is in its window |
| Inside | The named things it lies in, the nearest first, out to its window: a press on a line steps out to that thing, and the outline goes with it |

The card's keys: OUT steps out to the nearest thing it lies in, COPY puts
all of it on the clipboard as plain text, ORDER hangs a work order with
that text as its description and opens the shift log on the new card with
its title open, to be finished (the mode ends there; CANCEL on that card
takes the whole order back, with nothing left in the archive, and Ctrl+Z
hangs it again), LEAVE ends the mode. The log's page is scrolled to that
card wherever it hangs, far down a narrow window's single column too, and
stays on it while the window is still taking its place: one that ORDER
itself opened and that is tiled a moment later ends on the card, not at
the top of its page. Scrolling the page yourself in that moment
ends it: the page is not taken back to the card.
What COPY gives:

```text
Txt id legend (components/Key.qml:161) > Item id cap (components/Key.qml:98) > Key id clearKey (modules/checklist/ChecklistPlate.qml:599) > Item id foot (modules/checklist/ChecklistPlate.qml:583) > Column id content (components/SlotDrawer.qml:238) > Item id drawer (components/SlotDrawer.qml:187) > Item id clipper (components/SlotDrawer.qml:175) > ChecklistPlate id checklist (modules/drawers/ContentWindow.qml:1855) > ContentWindow
type: Txt (components/Txt.qml)
id: legend
objectName: keyLegend
says: "CLEAR TICKED"
sounds: key-down, key-up (of Key id clearKey)
size: 106 x 13 at 1664, 948 in ContentWindow
```

`crit-shell ipc call pick at <x> <y> <window>` prints the same for a point
without turning the mode on (`""` for the frame, where a point is the
screen's; else a window's title, as `"Shift Log"`), and `pick held` what
the mode holds.

What is picked is the topmost thing at the pointer that draws something
itself: a rectangle with a colour or a rim, words, an icon, a picture, a
shape. What only lays other things out or takes the pointer (an `Item`, a
`Row`, a `MouseArea`, a `Loader`) draws nothing and is looked through, so
the legend of a key is found under the area that takes its press. A
rectangle that is only a rim counts on its rim, a shape inside its
outline. On the bare ground of an app's window, where nothing draws, it is
the nearest named thing that holds others. The things under INSIDE are the
ones with a name of their own: a type from one of the shell's files, an
`id` or an `objectName`; unnamed layout between them is left out.

By default the keyboard is left alone, so you can go on typing in whatever
had it, and the card is worked with the pointer. With `tools.pickKeys` the
mode takes the keyboard: Escape then leaves it wherever the keyboard was,
C copies, W hangs the order, Up or Backspace steps out and Down back in,
and nothing can be typed elsewhere meanwhile. It is off until tried: on
Hyprland a layer that takes the keyboard ends the frame's hold on it, which
may shut a plate that had the keys (the launcher) as the mode comes on.

Not covered: other programs' windows, and an app of the shell's that runs
as a process of its own (the editor with `editor.ownProcess`), which this
process cannot look into. No tree to browse and no property to change
either: it names things.

Off, it costs nothing: the part that reads the names and takes the pointer
(`ItemNamer`, in the plugin) and the picker's windows are made as the mode
comes on and go with it. On, what the pointer is on is looked for once a
frame at the most, and the outline over the frame is drawn in a window of
the picker's own, so the frame is not drawn again as the pointer moves.
The line numbers come from a private part of Qt (where its debugger keeps
them): a build without Qt's private headers, or run on another version of
Qt than it was built for, names the file alone.

## Keybinds (IPC)

The Nix package's `crit-shell` command forwards to Quickshell, so it
also takes Quickshell's subcommands:

```bash
crit-shell ipc call bar toggle          # show/hide the bar
```

```bash
crit-shell ipc call bar open session    # open a panel
```

```bash
crit-shell ipc call bar close
```

```bash
crit-shell ipc call bar profile docked  # a bar profile, by name (bar.profiles)
```

```bash
crit-shell ipc call lock lock           # seal containment
```

```bash
crit-shell ipc call bay toggle               # the service bay's rail (border.tools "bay"); or open, close
crit-shell ipc call bay edit                 # EDIT RAIL beside it: which tools, in what order
```

```bash
crit-shell ipc call dashboard toggle         # lower/raise the dashboard
crit-shell ipc call dashboard open weather   # dashboard, media, performance, weather, operator, simulator
crit-shell ipc call dashboard close
crit-shell ipc call dashboard next           # or prev
```

```bash
crit-shell ipc call launcher toggle     # or open, close
crit-shell ipc call launcher sort recent   # the order with nothing typed: used, recent, az, za
crit-shell ipc call launcher command wallpaper   # open it on :wallpaper (or scheme)
crit-shell ipc call launcher command 'wallpaper colour'   # the colour selector
crit-shell ipc call wallpaper set ~/Pictures/Wallpapers/x.jpg   # or get
crit-shell ipc call wallpaper colour '#1a1b26'  # one flat colour; or scheme
crit-shell ipc call osd open            # bring out the level gauges
crit-shell ipc call brightness up       # or down, set 40 (percent)
crit-shell ipc call screenshot freeze   # pick, then the preview; or screen, window, clip, text, close
crit-shell ipc call screenshot open ~/Pictures/x.png   # any picture, in the preview, to mark up
crit-shell ipc call tools toggle        # the tool rack; or open, close, clipboard
crit-shell ipc call tools run keys      # one tool by itself: shot, text, colour, emoji, clipboard, cheatsheet, calc, timer, stopwatch, keys
crit-shell ipc call controls toggle     # the control panel
crit-shell ipc call apps toggle         # the apparatus rack: the shell's own apps; or open, close
crit-shell ipc call apps view list      # its keys as a list; or grid
crit-shell ipc call apps sort az        # their order: rack, az, za, used, recent
crit-shell ipc call record toggle       # start/stop a screen recording
crit-shell ipc call keepAwake set 60    # minutes; -1 until turned off, 0 off
crit-shell ipc call nightlight toggle   # the night light; or on, off, auto, warmth <K>, status
crit-shell ipc call updates status      # NixOS update status; or check, rebuild, update
crit-shell ipc call plant-room toggle   # the plant room; or open, close
crit-shell ipc call nix generations     # or survey, diff <from> <to>, search <words>
crit-shell ipc call media sources       # the tape deck's sources; or source <name>, next, prev, toggle
crit-shell ipc call media playlists     # the playlists of the source on the deck; playlist <name> plays one
crit-shell ipc call lyrics status       # the deck's lyrics; set <text> gives the track its own (plain or LRC), clear takes them away
crit-shell ipc call drives list         # removable drives; or mount, unmount, eject <device>, refresh
crit-shell ipc call polkit status       # the polkit agent; or cancel
crit-shell ipc call scroll status       # Hyprland's touchpad scroll factors, as the shell reads them
crit-shell ipc call emoji toggle        # the emoji picker
crit-shell ipc call calc toggle         # the calculator; or open, close
crit-shell ipc call assistant toggle    # the assistant (Claude); or open, close, chat, code, ask "…", askCode "…", attach FILE, attachCode FILE, dictate
crit-shell ipc call assistant tabs      # the tabs open; or newTab, tab KEY, askTab KEY "…", folder KEY PATH, rename KEY NAME, engine KEY claude|codex|local, closeTab KEY
crit-shell ipc call assistant askFile KEY PATH   # a message out of a text file, the plate left where it is; follow KEY FROM OPEN and answer KEY ID allow|always|refuse are what crit-remote uses
crit-shell ipc call assistant jobs      # the claudes kept running apart from the shell; stopJob TAB|NAME|all ends one
crit-shell ipc call assistant-window toggle   # the assistant in a window of its own; or open, close, chat, code
crit-shell ipc call editor toggle       # the text editor's window; or close, open <path>, openAt <path> <line>, bench <path> ("" in or out), unsaved
crit-shell ipc call timer toggle        # the timer; or open, close, start 5m, pause, resume, reset, stop, status
crit-shell ipc call stopwatch toggle    # the stopwatch; or open, start, stop, lap, reset, status
crit-shell ipc call checklist toggle    # the checklist; or open, close, add "text" "group", list, tick <id or words>, untick, remove, clear, clearAll, discrepancy <id or words> "text", discrepancies
crit-shell ipc call terminal toggle     # the dashboard's terminal tray; or open, close
crit-shell ipc call calendar toggle     # the calendar's window; or open, close, add <day> <time> <title>
crit-shell ipc call panels dismiss      # put away what's out (the window switcher first, then the cheatsheet, then panels, tool rack, screenshot preview), but not a locked plate; says closed or none
crit-shell ipc call emoji symbols       # the picker, on the Unicode symbols
crit-shell ipc call emoji nerd          # the picker, on the Nerd Fonts glyphs
crit-shell ipc call cheatsheet toggle   # the keybind cheatsheet; or open, close
crit-shell ipc call ipcref toggle       # the cheatsheet on its page of IPC calls; or open, close
crit-shell ipc call switcher toggle     # the window switcher; or open, close, next, prev
crit-shell ipc call settings toggle     # the settings window; or open, close, section <id>
crit-shell ipc call network-window toggle    # network settings; or open, close
crit-shell ipc call bluetooth-window toggle  # Bluetooth settings; or open, close
crit-shell ipc call alarm-history toggle     # the alarm history; or open, close
crit-shell ipc call grapher toggle      # the graphing calculator; or open, close
crit-shell ipc call osk toggle          # the on-screen keyboard; or open, close, input touch|keys
crit-shell ipc call notifs toggle       # the event log; or clear, silence
crit-shell ipc call alarms ack          # the annunciator; or reset, test, list, history [n]
crit-shell ipc call alarms trip <key> <legend> <text>   # a window for a script; or warn (amber), clear <key>
crit-shell ipc call lamps set <key> <icon> <level> <text>   # a lamp on the bar for a script; or clear <key>, list
crit-shell ipc call idle status         # the idle timeouts; or test (the count without the lock), cancel
crit-shell ipc call displays toggle     # the displays window; or open, close, list, set <output> <field> <value>, keep, revert, reset
crit-shell ipc call tablet status       # tablet mode and rotation; or lock, unlock, mode on|off, rotate left|right|normal
crit-shell ipc call touchtest toggle    # the touch test page; or open, close
crit-shell ipc call charge status       # the charge limit; or conservation on|off, limit <percent>
crit-shell ipc call toast post <title> <message> <icon> <level>   # a toast; or clear
crit-shell ipc call sounds recent      # the last 30 sounds and when (keys and strokes left out); `sounds last 80` for more
crit-shell ipc call log tail 40         # the log's last lines; or mark <text>, level debug, path
```

If you installed with CMake, use `qs -c criticality ipc …` instead.

The panels are `core`, `channels`, `alarms`, `audio`,
`network`, `bluetooth`, `battery`, `notifs`, `clock`, `session`,
`window`, `kblayout`, `updates` and `drives`. Bind them like any other command, e.g. in
`hyprland.conf`:

```ini
bind = SUPER, Escape, exec, crit-shell ipc call bar open session
bind = SUPER, B, exec, crit-shell ipc call bar toggle
bind = SUPER, L, global, criticality:lock
bind = SUPER, D, global, criticality:dashboard
bindr = SUPER, SUPER_L, global, criticality:launcher
bind = , Print, global, criticality:screenshot
bind = SUPER, Print, global, criticality:screenshotScreen
bind = SUPER SHIFT, S, global, criticality:screenshotWindow
bindel = , XF86MonBrightnessUp, global, criticality:brightnessUp
bindel = , XF86MonBrightnessDown, global, criticality:brightnessDown
bind = CTRL ALT, Delete, global, criticality:session
bindl = , XF86AudioPlay, global, criticality:mediaToggle
bindl = , XF86AudioNext, global, criticality:mediaNext
bindl = , XF86AudioPrev, global, criticality:mediaPrev
bindl = , XF86AudioStop, global, criticality:mediaStop
bind = CTRL ALT, R, global, criticality:record
bind = SUPER ALT, R, global, criticality:recordSound
bind = SUPER SHIFT ALT, R, global, criticality:recordRegion
bind = SUPER, period, global, criticality:emoji
bind = , XF86Calculator, global, criticality:calculator
bind = SUPER, G, global, criticality:tools
bind = SUPER, V, global, criticality:clipboard
bind = SUPER, N, global, criticality:sidebar
bindl = CTRL ALT, C, global, criticality:clearNotifs
```

To kill or restart the shell from a key, find it by its process rather than
with `crit-shell kill`: Quickshell picks instances by their config's path,
and on Nix a rebuild moves that, so the new `crit-shell` doesn't see the old
shell.

```bash
pkill -f '[q]uickshell.*/share/criticality-shell'                       # kill
pkill -f '[q]uickshell.*/share/criticality-shell'; sleep 1; crit-shell -d   # restart
```

On Hyprland with a Lua config, `crit-shell-restart` (the Nix package's; it
is `hypr/restart.sh`, which takes the command that starts the shell) does
the restart without the screen going bare. Hyprland fades a closing layer
out from a picture of it: the script turns that fade into a hold, so the
old bar, frame and wallpaper stay up while the new shell starts, and drops
the picture once the new one is drawn. The windows aren't touched: with a
Lua config the screen edges are reserved by Hyprland itself (the shell
asks it to, as part of each monitor's rule, in place of the invisible
layer surfaces it uses elsewhere), so the reservation outlasts the shell
and no window is resized. `criticality.lua` puts it back when the config
reloads, and its kill key gives the edges back. A toast says when the shell
is back. `criticality.lua`'s restart key uses it when it is on `PATH`;
anywhere it can't work (animations off, another compositor), it is the
plain stop and start above.

The shell's own app windows keep their places too:
[the windows over a restart](#the-windows-over-a-restart).

`criticality:controls` opens the control panel and `criticality:apps` the
apparatus rack (every app of the shell's, as keys). The control panel has
no default key; the apparatus rack has Super+A.
The media shortcuts act on the player the dashboard shows. The record
shortcuts start a recording, or stop the one running: of the screen, the
screen with sound, or a region (and `criticality:recordWindow`, with no
key, a window picked in the switcher).

In a Lua config, `hypr/criticality.lua` binds them for you ([Hyprland](#hyprland)).

### The windows over a restart

The shell's own app windows have to close and open again, and a tile that
closes has its neighbours grow into the gap and shrink back. So before the
old shell is stopped, `crit-shell-restart` starts `crit-shell standins`: a small
process that takes a picture of each open window of the shell's and, as
the window goes, puts one of its own with that picture in its very place
(tile, floating, pinned, fullscreen, in a group, on whichever workspace).
The new shell's window (every one [comes back](#windows-after-a-restart))
changes places with it as it opens, and the stand-in stays in front of it
until it has what it showed and has drawn itself. Nothing on
the screen moves, the other programs are told of nothing, and the keyboard
goes back to the window that had it; what you type meanwhile goes nowhere.
A place no window comes back to (the file picker's, a tool's, every one
but the assistant's with `windows.comeBack` off) is given up as soon as
the new shell says so, three seconds after it is on screen at the latest;
one whose window is late is kept ten seconds more. If the new shell never
comes, all are given up.

- `windows.standIns` turns it off (Settings, Appearance, "Places held over
  a restart"); `CRITICALITY_STAND_INS=0 crit-shell-restart` does for once.
- The pictures are of the windows alone, are held in that process's memory
  and go with it. None are taken while the screen is locked (a plain
  surface holds the place then), or where Hyprland would ask you about it
  (`ecosystem.enforce_permissions`).
- It makes the restart longer by the time the pictures take. Not ready
  after six seconds (`CRITICALITY_STAND_INS_WAIT`, whole seconds), the
  restart goes on without them.
- A window gets none where it could not wait out of sight
  (`misc.float_force_onscreen` set), and the darkroom never does.
- With animations off the bar and wallpaper are gone for a moment, but the
  windows' places are held all the same.
- Two restarts asked for at once are done one after the other, the second
  once the first one's windows are back (or 6 to 12 seconds later).
- What another program's fullscreen or maximised window hides stays hidden.
  Of floating windows some hidden under it and some over it, those over it
  may lie on top of the others once it is fullscreen no more, where one of
  the others was over them before.
- A pseudotiled window is known by not filling its tile, so one that just
  fills it comes back as a plain tile.
- Unlock in the middle of it, and the keyboard goes where Hyprland gives it
  after any lock: to the window under the pointer.
- Hyprland can't take back a setting of one animation: after a restart
  `fadeLayersOut` has the values it had from `fadeLayers`, `layers` or
  `global` for its own, so a change to one of those made with `hyprctl`
  does not reach it until the config is next reloaded.

How it is tried on a real Hyprland is in `hypr/tests/README.md`.

## Logs

The shell keeps a log on disk at `~/.local/state/criticality/shell.log`
(`$XDG_STATE_HOME`; `$CRITICALITY_LOG` names another file, or `off`), so it
outlives a crash or a hard reboot. Quickshell's and Hyprland's own logs live
in the runtime directory and are gone after one. It holds:

- Qt's and Quickshell's warnings and errors, QML's included (a `TypeError`,
  a binding loop), with where they came from;
- the shell's own lines: screens, sleep and wake, locking, Hyprland
  reloading or (un)plugging monitors, failures it can name;
- at debug, `action` (each panel, drawer or tool asked for) and `hypr`
  (each Hyprland event);
- a `heartbeat` every minute (load, free memory, the shell's size, how late
  its main thread ran). A gap in them dates a freeze;
- `watchdog` lines when the shell's main thread hangs, written while it
  hangs.

Each start writes a line with the kernel's boot id, the one
`journalctl --list-boots` shows, and each end a stop line: on quitting, and
on SIGTERM, SIGINT or SIGHUP (how a logout or shutdown ends the shell,
unless the compositor goes first: then there is no stop line, and what was
typed in the last two seconds is not kept). A
shell told to go first writes what was waiting to be written, the state of
its windows, the text typed that moment, a setting just changed, and logs
how long that took: a few milliseconds with every window open. One that
hangs is not waited for longer than a second and a half, and its log says
that nothing could be written. A crash on the way out is still a stop:
nothing starts the shell again. If the session before never wrote its
stop, the new one says so, when it last wrote, and whether the machine went down
with it (a new boot) or only the shell (killed or crashed).

A shell that crashes is nearly always started again by Quickshell. It is not
when it had been up for less than 10 seconds (so that a shell that can't
start doesn't go round for ever), or when the crash broke what the restart
needs. Then, start it with `crit-shell -d`. Quickshell's crash report
opens in a window, and its files are under `~/.cache/quickshell/crashes`.

```text
2026-12-15 05:03:41.902 I [log] ==== start pid=4451 boot=6f1d0c2a9b7e4c3f8a5d2e1b0c9f8a7d criticality-shell 0.10.0, quickshell, Qt 6.12.0
2026-12-15 05:03:41.904 W [log] the last session (pid 4310, boot 3b8e5f7a1c2d…) never logged its stop: the machine went down under it (power, a freeze, SysRq). Its last line was at 2026-12-15 05:03:40.117
```

It stays small: lines below the level are dropped before they're built,
writes are batched once a second (warnings and errors go at once), a line
that comes again within the second is written once with a count, and past
200 lines a second the rest are only counted. See [`logging`](config.md#logging)
for the settings.

```bash
crit-shell ipc call log tail 40         # the last lines written
crit-shell ipc call log mark "it froze here"   # a line of your own, to find later
crit-shell ipc call log level debug     # until the config changes
crit-shell ipc call log path
```

### State files

What the shell remembers (the work orders and the notes page, the
calendar, the alarms and their history, the windows' sizes, the rack, the
timer, the wallpaper and the like) is kept in `~/.local/state/criticality`
(`$XDG_STATE_HOME`). Each file is written whole, never half: a crash or a
power cut mid-write leaves the old file or the new one. Most are followed
as they change, so a file edited by hand, by a script or by a second
shell is taken in a moment, as it is; a few the shell alone keeps (the
display layouts, the file manager's panes, the editor's session, the
safety record, the alarm board and its history, the timer, the night
light) are read at the start only, though a change you make to one still
looks at the file first, so one garbled meanwhile is refused as below.

A file that can't be read (garbled or half written by something else,
holding JSON of the wrong kind such as `null` or a list for an object, or
moved away after it went bad) is left exactly as it is, and the shell
refuses changes to it until it reads again: the log has a warning, a
toast names the file, a change you make (a work order hung, an event
added, a wake alarm set, a rack order picked) does nothing and says so,
with a toast the first time and, over IPC, a reply such as
`shiftlog.json can't be read: fix it first`. Nothing is written to it and
nothing is kept for later. Fix the file (or write `{}` in it to start
afresh, `[]` for `lamps.json` and `alarm-history.json`): once it reads,
the shell takes it as it is, and changes are taken again. A file missing
at the start is an empty start; one garbled at the start leaves the shift
log and the calendar unread until it is fixed. What the shell keeps by
the way (an app launched, an emoji picked, a window's size, where the
keyboard was moved, the alarm board's acknowledged windows) still
happens while its file can't be read; it just isn't written down.

A change made in the shell looks at the file first, so one made just after
you edited the file is made on your edit. The notes page is the one
exception: it keeps its whole text, so what you had just typed when your
edit came is dropped (a toast says so) and the page shows your edit. If
your edit lands in the moment between a change and its write (the notes
page and the grapher's sheet wait 0.6 s and 0.7 s after the last key), your
file is kept, the change is dropped, and a toast says so: make it again.

## Previewing without Hyprland

`tools/fake-hyprland.py` serves enough of Hyprland's IPC socket for the bar to
run under any wlroots compositor. It's how the screenshots above were taken,
headless.

```bash
HYPRLAND_INSTANCE_SIGNATURE=fake python3 tools/fake-hyprland.py serve &
```

```bash
HYPRLAND_INSTANCE_SIGNATURE=fake QML_IMPORT_PATH=$PWD/build/qml quickshell -p .
```

```bash
HYPRLAND_INSTANCE_SIGNATURE=fake python3 tools/fake-hyprland.py ctl workspace 5
```

The `ctl` commands are `workspace <n>`, `special <name>`, `urgent <n>|<address>`,
`title <text>`, `submap <name>|reset`, `fullscreen 1|0 [<address>]` (with an address, that window
alone), `layout <name>`, `client <workspace> <class>
<title> [pid] [tiled] [new]` (one window more; prints its address; `new`:
it takes the keyboard, as a new window does), `shut <address>` (that
window closed), `where <address>`,
and for a window by its address `place <address> <x> <y> [<w> <h>]` (a
floating one dragged there), `float` and `pin <address> on|off|toggle`,
and `focus <address>` (the window clicked: raised too); `stack` prints the
windows on view as they are drawn, the front one last, as JSON; `rule` prints the window
rules the shell made to put its windows back after a restart (the last
one, and all by app), and every
eval that named one, as JSON; `evaldelay <seconds>` makes the eval that
makes those rules answer that much later (0 for at once), and `evalhold`
holds it after that too, until `evalgo` (a minute at most); `evals`
prints every `hyprctl eval` it was sent, refused or not, as JSON, and
`asked` how often each of its lists was asked for;
`group <address> on|off|into|outof` groups a window or takes it out, with
Hyprland's event for it (`togglegroup`, `moveintogroup`, `moveoutofgroup`);
`shapes on [<seconds>]` answers the shell's question whether hyprshapes
is loaded "ok" (that much later), `shapes off` refuses it again.
`FAKE_HYPRLAND_LUA=1` makes it a Hyprland with a Lua config, and
`FAKE_HYPRLAND_LOG=<file>` writes every dispatch it gets to the file;
`FAKE_HYPRLAND_MONITOR=<name>` names its one monitor (`HEADLESS-1`). A
dispatch that moves a window by its address (to a workspace, to a place,
to a size), floats, tiles or pins it, or gives it the keyboard is carried
out, in either syntax, and `hyprctl clients -j` says where each window is.
`hyprctl eval` is refused, but with a Lua config it takes those rules
(`Hypr.comeBackRule`): a window added over `ctl client` that one matches
comes up as it says. Linked as `hyprctl` somewhere on `PATH`, it answers `hyprctl` too,
including `hyprctl --batch "dispatch a; dispatch b"`.
It won't serve where a Hyprland already answers on the socket (run from inside
a real session, it would cut that session's IPC off until Hyprland restarts),
and any first argument but `serve` or `ctl` only prints its usage.

### The test rig

`tools/rig/run` puts all of this together and checks the shell by script.
A rig is a headless sway, a D-Bus of its own, the fake Hyprland and the
shell from the working tree, in a scratch directory with its own `XDG_*`
directories, so it can run beside a real session without touching it.

```bash
tools/rig/run                 # every check
tools/rig/run load            # the checks of tools/rig/checks/check_load.py
tools/rig/run 'windows.bar_*' # by name, with globs
tools/rig/run --list          # name them and do nothing
tools/rig/run -j 3            # three rigs side by side
tools/rig/run --changed       # only the checks your change can break
tools/rig/run --changed --list  # what it would run, and why
tools/rig/run --cpu           # what the shell costs in CPU, state by state
```

While you work, run `tools/rig/run --changed`: it looks at the files
changed since the merge-base with `origin/main` (staged, unstaged and
untracked ones too; `--changed BASE` compares with another branch or
commit) and runs only the checks those files can break, with the static
checks and the checks of the whole shell's start. A change to something
shared (`components/`, `config/`, the frame, the bar, `shell.qml`, the
plugin, `nix/`, the rig itself) or to a file it does not know runs the
whole suite, and it says so. Before a merge, run the whole suite
(`tools/rig/run`, rigs side by side): checks that share a rig can still meet each
other in ways no choice by file sees. `tools/rig/changed.py` says how
the choice is made.

Each check prints one line: `PASS`, `FAIL`, `SKIP`, or `XFAIL` for a check
that met a known bug of the shell exactly as it is written down (`XPASS`
once that bug is gone). A failed check leaves a screenshot, taken as it
failed, and a log; the run then exits with 1.

`tools/rig/run --cpu` is a run of its own: it measures the shell's main
thread in each of some forty states (the desktop idle, each dashboard
page, each app window open, a window being resized, the assistant
writing, the screens off, locked) against the budgets in
`tools/rig/checks/cpu_baseline.json`, and prints a table. A state over
its budget that is no worse than was recorded there is an `XFAIL`, and
those lines are the list of what is still to do; a state over its budget
with no such record fails. It needs the machine to itself, so no other
run holds these checks, it refuses `-j`, and it does not start while
another rig is up; it takes about ten minutes. A run in which some state
could not be judged (the machine was busy, nothing is recorded for this
power source) says so in its last line and exits with 2: that is not a
pass. `tools/rig/README.md` ("CPU per state") has the method, and how to
record a baseline.

It needs `nix`: the wrapper and the plugin are built from `nix/local.nix`
and kept in `~/.cache/criticality-rig`, and QML edits need no build. It
also needs sway, grim, wtype and dbus-daemon, which it builds
from `nix/rig.nix` when they are not on `PATH` (`nix develop .#rig` is a
shell that has them). Both builds use the registry's `nixpkgs`, so the
system's, not the one in `flake.lock`; `RIG_NIXPKGS` names another.

A check is a function named `check_*` in `tools/rig/checks/check_<name>.py`.
It gets the rig and fails by raising:

```python
# tools/rig/checks/check_clock.py
"""The clock's panel."""


def check_clock_panel(rig):
    """`bar open clock` hangs the clock's panel out of the bar."""
    mark = rig.mark()
    rig.ipc("bar", "open", "clock")
    rig.wait_plate("clock")
    assert rig.probe("Config.bar.clock.showSeconds") is True
    rig.ipc("bar", "close")
    rig.wait_plate("clock", False)
    assert not rig.log_errors(since=mark)
```

A check drives the shell over IPC, with keys (`rig.key`, `rig.type`), the
pointer (`rig.click`) and the fake Hyprland (`rig.ctl`), and reads the
result back from the shell's state (`rig.probe`), the dispatches the fake
Hyprland was sent, sway's windows, screenshots and the shell's log.
[`tools/rig/README.md`](../tools/rig/README.md) lists all of it.

What is checked of the apps' windows, and where:

| check | what it holds |
| --- | --- |
| `check_apps.check_app_windows_use_the_frame` | every window of an app and of the tool rack starts at `AppWindow`, says its key and no title, colour, size or `share` of its own, and never hides itself |
| `check_apps.check_windows_have_titles` | each window has a title, and no two the same |
| `check_apps.check_windows_open_through_their_entry` | no file sets a window's flag by hand |
| `check_windows.check_escape_leaves_*` | Escape leaves each of the 21 windows open, shown and its flag true |
| `check_windows.check_escape_keeps_its_own_jobs` | Escape still does its job inside a window |
| `check_windows.check_window_*_closed_by_you` | a window closed through the compositor is closed for the shell |
| `check_desktop.check_any_window_follows` | a window open on another workspace comes to you, by an app's own target, by `tools run` and by a service's target (five windows), and is raised to the top of the z order as it gets the keyboard |
| `check_shiftlog.check_work_order_comes_over_the_preview` | the preview's WORK ORDER brings the shift log in front of the preview with the keyboard, from wherever it was (shut and so opening as a tile, under the preview, tiled, on another workspace, in a scratchpad), by the fake Hyprland's z order |
| `check_desktop.check_shell_windows_tile` | `windows.tile`: the rule that tiles the shell's windows (and the ones that turn the config's float rule off and keep the darkroom, the file picker and the settings floating) is sent to Hyprland as the shell starts and again as the setting changes, and a window open as it changes is tiled or floated to match (the settings are let be), in both dispatch syntaxes |
| `check_apps.check_short_windows_stay_short` | the least height of every window stays at `Tokens.t(380)` or under (`Tokens.s(460)` in a window sized by the UI scale), so each fits a quarter of the screen at text scale 1.2 |
| `check_apps.check_short_panes_scroll` | at their window's least height the penetrations window's buses and the plant room's waste disposal box end inside the pane and scroll; at the network window's least width, text scale 1.2, its keys lie clear of its title |
| `check_network.check_key_survives_a_rescan` | a network key being typed keeps its place, its text, its cursor and the keyboard while scans bring networks, take them away and turn their order round |
| `check_network.check_key_outlives_its_network` | a network that goes for good while its key is tried leaves the field free to type in, its key kept |
| `check_network.check_saved_network_takes_a_password` | a saved network out of range takes a new password, which is on no command line, in no log and not in the toast when it is refused |
| `check_network.check_hidden_network_password_is_out_of_sight` | a hidden network's key is on no command line, in no history of nmcli's and in no log; a new network's profile goes again if it will not come up, one saved before takes the new key |
| `check_network.check_saved_network_is_forgotten` | FORGET asks once more before a saved network goes |
| `check_network.check_panel_leads_to_the_saved_network` | a saved network's key in the panel opens the window on its profile, its line in view |
| `check_apps.check_new_short_panes_scroll` | at text scale 1.2 and their window's least size the channel check, records room and sequence of events end their view inside the pane; the configuration control keeps three rows of changes over its commit box, its branch page and DELETE BRANCH stay in their place; the converter's page scrolls |
| `check_apps.check_units_journal_keeps_room_in_a_short_window` | at that least size, with a unit picked whose status is long, the status gives way and the journal keeps room for several lines |
| `check_units.check_the_keys_go_with_the_pointer` | the units window's keys go with the pointer between the list (lit, its arrows stepping from the unit picked) and the search line; a click on a unit gives the list the keys; units read again pick nothing; Up from the first unit is the search line |
| `check_pdf.check_pdf_keys_come_back_to_the_pages` | from the PDF reader's search line Escape, or a press on a page, gives the keys back to the pages, and what was searched for stays |
| `check_desktop.check_grapher_takes_the_keyboard` | the grapher's window takes the keyboard as it comes up, and only the shell's own |
| `check_windows.check_window_opens_at_its_size` | a window with no size kept opens at the frame's or its own first size |
| `check_windows.check_window_keeps_the_size_you_gave` | a resized window opens at that size, after a restart too |
| `check_windows.check_window_put_up_at_another_size_keeps_none` | a size the compositor gave is not kept |
| `check_windows.check_window_fullscreen_is_no_size_you_gave` | closed while fullscreen, a window keeps the size you gave it or none, never the screen's |
| `check_windows.check_window_left_open_keeps_its_size` | the size you gave is written down while the window is open, so a shell that goes with it open has it |
| `check_windows.check_window_kept_size_is_held_to_the_screen` | a size kept on a larger screen is held to this one; a size in the file that is none is not taken |
| `check_desktop.check_window_size_is_hyprlands_word` | on Hyprland the size kept is the one it last said the window floats at: not a fullscreen's, not a tile's |
| `check_assistant_focus.check_focus_folds_a_stretch_and_gives_it_back` | focus mode on a code tab: its FOCUS key (code tabs only) turns `assistant.focus` and writes it to shell.json; each stretch of tool rows is one summary row ("Read 2 files, ran 1 command, edited 1 file"), a failed call stays a row, a stretch opens to its calls and folds again, and off draws every row again from an unchanged log |
| `check_assistant.check_turned_off_while_open_still_comes_back` | the assistant turned off with its window open comes back with it once it is on again |
| `check_assistant.check_restart_restores_*` | the assistant's window is put back where it was |
| `check_windows_back.check_every_window_comes_back` | all 23 windows left open are open again after a restart with no error in the log; those shut stay shut, after a kill too |
| `check_windows_back.check_every_app_with_a_window_was_thought_of` | an app new in `ShellApps.qml` with a window and a title is in the check's list, or says it does not come back |
| `check_windows_back.check_windows_come_back_showing_what_they_showed`, `..._after_a_kill` | folders, files, pages, filters, picks, half-written words and how far down, after a stop and after a kill; a directory's sizes with no new scan |
| `check_windows_back.check_a_draft_in_the_reader_comes_back`, `check_the_editor_comes_back_with_an_unsaved_edit` | what was typed and not saved is there, still unsaved, and the file is as it was |
| `check_windows_back.check_a_draft_deleted_whole_comes_back`, `check_a_draft_too_long_is_said_to_be_lost` | a reader's draft with all of the text deleted is one; one over 256 KiB is not kept, and a toast says so, once |
| `check_windows_back.check_an_unsaved_edit_outlives_a_change_of_its_file` | a file changed on disk, or deleted, before or during the restart: the unsaved edits are back and which to keep is asked, till it is answered |
| `check_windows_back.check_a_log_entry_being_changed_comes_back` | an entry of the shift log half changed, and the time a done order took |
| `check_windows_back.check_what_is_gone_is_left_out` | the files deleted meanwhile: each window opens as with nothing to show, with no error and no toast |
| `check_windows_back.check_nothing_secret_is_kept` | a passphrase and a feed's address being typed are in none of the kept files |
| `check_windows_back.check_places_and_keyboard`, `check_places_with_the_classic_syntax` | floating, tiled and pinned on several workspaces: mapped where they were by one eval, with nothing sent after (sent back, in the classic syntax); the keyboard and the workspace in front as they were |
| `check_windows_back.check_the_keyboard_stays_with_another_programs_window` | no window that comes back takes the keyboard from the terminal that had it, by the rule and with the rule late |
| `check_windows_back.check_floating_windows_keep_their_order` | which floating window is over which, another program's among them |
| `check_windows_back.check_what_a_fullscreen_window_hides_stays_hidden` | after a kill, ours that another program's fullscreen window hid is hidden again, and the one that lay over it is not |
| `check_windows_back.check_windows_wait_for_the_bar_and_come_in_order` | no window before the bar is on the screen; then the workspace in front first, tiles from the left, floating ones from the lowest up |
| `check_windows_back.check_a_title_like_a_stand_ins_is_no_stand_in` | another program's title with the stand-ins' mark is a window as any other, in the switcher, the finder and the fuel map, and nothing is polled for it; a true stand-in is in none of the three |
| `check_windows_back.check_a_window_that_came_back_does_not_call` | one that comes back out of sight is not marked as calling, as the bar's cell and the fuel map's card draw it, till you have been to it |
| `check_windows_back.check_a_resize_is_written_once`, `check_the_windows_place_is_asked_for_once_at_a_time` | sixty steps of a resize write the kept file once, after; a maximised size is not kept; Hyprland is asked for the places once every four seconds |
| `check_windows_back.check_a_view_waits_for_what_it_scrolls` | how far down a view was is given back though its content comes seconds late |
| `check_last_call.check_stopped_it_writes_what_waits` | typed and changed that very moment, then SIGTERM, SIGINT, SIGHUP, `Qt.quit()` or `crit-shell kill`: windows, editor and state files have it, the log has the stop, and no crash or fall is counted |
| `check_last_call.check_a_stop_is_quick`, `check_a_stuck_shell_still_goes` | with every window open the shell is gone in well under 1.5 s; with its main thread stuck, in under 3 s and by the signal |
| `check_last_call.check_a_crash_on_the_way_out_is_no_crash` | a crash while it writes what waits ends the shell: Quickshell starts no other |
| `check_assistant.check_restart_restores_what_was_typed`, `check_restart_says_a_draft_was_too_long`, `check_restart_restores_the_editor_beside_the_conversation` | the words typed on each tab are back in the box and not sent; the editor beside them with its unsaved edit and no question, and the keys where they were |
| `check_windows_back.check_setting_off_brings_only_the_assistant` | `windows.comeBack` off: the assistant's alone, and nothing kept of the others |
| `check_windows_back.check_a_new_login_starts_with_none` | another Hyprland's name in the session file: no window comes, nor at the restart after |
| `check_windows_back.check_not_a_third_time_after_two_falls` | killed twice just after its windows came back, the shell starts with none and says so; stopped, or up a while, it counts anew |
| `check_assistant.check_window_size_is_its_keepers` | the assistant's size is its keeper's, taken once from where it was |
| `check_assistant.check_window_editor_beside_the_conversation` | the window's editor key lays the one editor beside (under, when narrow) the conversation; `editor bench` goes to the window when it has the keyboard or no plate is out, and to the plate's bench otherwise; the last host opened holds the editor and the other says where it is; the window shutting puts it away |
| `check_editor_gutter.check_numbers_are_smaller_than_the_code` | the editor's line numbers are lower than the code beside them, and the gutter narrower for it |
| `check_editor_gutter.check_a_drag_over_the_numbers_*` | a press on a line's number selects the line, a drag over more all of them, up, down, turned round and past the view's foot and top; with Vim's keys it is V-LINE, with the cursor on the line let go at |
| `check_assistant.check_window_first_floats_at_a_phone_size` | in a new login session the assistant's window first floats at 440 x 956, whatever windows.json had, at ui 1 and at ui 1.1; then at the size you gave it, through a tile, a float again where it is (the shell sends no resize) and a restart; the storage window keeps its size across sessions |
| `check_assistant.check_window_left_open_in_a_session_before_stays_shut` | left open under another Hyprland, the window stays shut, and opened it is 440 x 956 and keeps nothing of the old size |
| `check_assistant.check_window_size_holds_onto_the_first_build_with_a_session_file` | no session file but a window's kept file: the same session, and the size you gave holds |
| `check_assistant.check_window_first_size_fits_a_short_screen` | on a short screen that first size is held to the room left, in a phone's shape |
| `check_shiftlog.check_window_first_floats_at_a_clipboard` | at a scale of 1.6, in a new login session the shift log first floats in a clipboard's shape (width 0.72 of the height, within a pixel) in the room left, whatever windows.json had; then at the size you gave it, after a restart too; a clipboard again the next session and at text scale 1.2; the storage window keeps its size across sessions |
| `check_shiftlog.check_window_size_holds_onto_the_first_build_that_floats_a_clipboard` | no session file but the assistant's kept file: the same session, and the shift log's kept size holds |
| `check_shiftlog.check_window_first_size_fits_a_short_screen`, `..._a_768_screen`, `..._a_screen_on_end` | on a 1440 x 900 screen a clipboard of most of the height; on a 1366 x 768 one the same, and at text scale 1.2 the window's least width and the clipboard's height, on the screen; on a 900 x 1440 one held to the width left, in the same shape |
| `check_shiftlog.check_tabs_one_at_a_time` | WORK ORDERS, LOG and NOTES lie on one line in that order and one shows at a time, the work orders' boxes and the cards on WORK ORDERS alone, the entry line, the day's strip and the journal on LOG alone; a tab gives its box the keys, and another tab puts a search away |
| `check_shiftlog.check_card_layout` | at the clipboard size, at 1130 x 810, at 900 x 600 and at the least size, the WORK ORDERS tab over the log's place and never beside it, text scale 1 and 1.2, a card's text and keys lie as they should, a cleared card's three keys on one line, and its report's heading, the time it hung (whole, never cut) and the pencil one after another on a line of the readout |
| `check_shiftlog.check_log_and_notes_fill_the_window` | the entry line right under the tabs, over the day's notes, the strip and the journal under them (beside them lying down), and the notes page, down to the window's foot, at text scale 1 and 1.35; in the least window the log keeps its least heights and scrolls |
| `check_shiftlog.check_day_at_a_glance` | a mark for each note, order hung or cleared and trip of the day on show, at its time in its lane, with the counts; the one under the pointer named; a press brings the note into view, lit, or opens the order's card or the alarm history; the present time's line today only; another day's orders and trips as lines |
| `check_journal.check_shift_log_box_shares_the_follow` | one `journalctl` for the shift log's box and the journal window, running only while one of them is seen (not on another tab or day, hidden, or with the screens off), every line once in each; the window's filter and hold leave the box alone |
| `check_shiftlog.check_order_summary` | `done` clears an order with its summary, `summary` writes one on a cleared order, `report` prints the time it hung; the card's REPORT key opens the report, its pencil writes the summary (Ctrl+Enter keeps it, what is typed still goes on at the end after another order changed under it, Escape leaves it and the window) |
| `check_share_picker.*` | `crit-share-picker` run as the portal runs it: the plate comes up, nothing is picked at first, and a screen, a window, a workspace or a region drawn goes back in the portal's words, with the restore token or without; Escape refuses; Hyprland's picker comes instead with the setting off, a request up already, no shell, or one that has forgotten |
| `check_shiftlog_archive.*` | a scrapped order's words go into `shiftlog-archive.json` and out of the log, and nothing of that file is held after; the ARCHIVE key's page has them by day, newest first, is searched, and goes on Escape; an archive that can't be read refuses the scrap; `takeIn` brings an older log's orders in once and leaves the file as it was |
| `check_shiftlog_folder.*` | with a shared folder set, an order hung, changed or scrapped is in this machine's file there a moment later and what another machine's file says is in the log, with nothing pressed; the newer edit wins and a scrap stays gone; nothing is written while nothing changed; a missing folder is said, never made, and used once it is there; a garbled file is left out and the rest merged; a git file set beside it is not touched; an edit of the log's own file is not undone; a card open for changes saves only what was changed; the pictures of an order scrapped elsewhere stay; a half-sent file is never put in place |
| `check_shiftlog_shots.*` | a picture put on an order is a WebP a moment later (without loss for a screenshot, with it for a photograph) and the order not changed by it; without an encoder it stays a PNG, as does one a WebP can't hold whole (16 bits a colour, animated); a click opens the file it is in by then; one the folder has not brought yet keeps its place and is drawn when it comes; the PNGs of open, cleared and archived orders go into the folder once, and a shell killed on the way loses none; an archive that has gone is not told to the other machines as an empty one; one taken off stays while any machine's log or archive might name it, or a machine has not been heard from since, then goes to the trash; two shells over one folder, an order scrapped at one and changed at the other |
| `check_shiftlog_undo.*` | Ctrl+Z on the window takes back a tag cleared, an order hung and an entry struck out, each shown and named in a toast, and Ctrl+Shift+Z makes them again; typing in a box goes first only while it was done last; every kind of change goes back step by step to where it began and on again to where it was; what came in over IPC is no step and is never undone over; the notes page's typing is one step; a scrapped order's file stays while it could come back, newer than its scrap for a sync, and goes after 50 more changes or at the next start, its picture staying; one taken off is let go of only then |
| `check_shiftlog_try.*` | `shiftlog toTry` puts what is left to try by hand for an order, open or cleared by `done`, on the checklist under the order's title, an item for each line of the text, and leaves the order as it was |
| `check_shiftlog_timer.*` | a card's timer key starts its order's timer and counts from the stamp in the file, another card's stops it, a stop or a cleared tag adds the whole minutes to the time to clear; it runs on over a restart; `shiftlog timer` from a command line; a log from before timers gains nothing; a merge keeps a timer an older build knows nothing of, and of two started on two machines the later runs on |
| `check_shiftlog_hand.*` | a card's HAND TO ASSISTANT key brings the assistant's window up on a new tab named after the order, the order written out on its line and its picture attached, with nothing sent and no claude started until Enter there; with every tab open or the assistant off nothing is handed over, and it says why |
| `check_shiftlog.check_order_time_to_clear` | a cleared order's time to clear at the report's bottom right: written by a click, Enter or leaving the line (for another tab too, or by shutting the window) keeps it, Escape does not, through the cards being made again; in the file, over `spent` and in `report`, and one read from a file without it is none |
| `check_shiftlog.check_overview_groups` | the OVERVIEW tab has the orders in groups by their titles' start (OTHER last), a line with the title less that start; a heading's click folds a group; `shiftlog.groups` names the groups and their order, as typed (a colon after a name, capitals, one twice); a line's click shows its card on TAGS, a second one too while the card is still lit |
| `check_shiftlog.check_notes_page` | the notes are rendered as Markdown until EDIT, typed in and written to their file then, and rendered again after DONE or Escape (the window stays); the editor's cursor moving out of sight leaves the rendered page where it is |
| `check_shiftlog.check_one_page_and_groups_by_urgency` | WORK ORDERS is one page (a wheel over a card takes the header and the new order's boxes up with it, a sought card comes into view, from the LOG tab too); the boxes are one height at every window size; lying down the cards hang in groups by urgency one under another, each a heading the page's width and its cards in rows (four to a row at 1700 wide, three at 1130, a row's cards one height), each heading with how many hang, a cleared card last in its group; standing up one to a row with no headings; a card's description in the labels' grey |

A check that opens a window and looks at its size starts with
`rig.probe("Windows.forget('')")`, which drops every kept size (of the
windows that are shut), so a size left by an earlier check cannot be
taken for the window's own. `Windows.keeper('<key>')` is an app's
keeper: `.openW`, `.openH` (the size it opens at, 0 for its own),
`.place`, `.toplevel`, `.was`.

`rig.probe` works through a hook in the shell, `modules/rig/RigProbe.qml`:
an IPC target, `rig probe <expression>`, that evaluates any JavaScript
with the shell's rights. `shell.qml` makes it only when the shell runs
with `CRITICALITY_RIG=1` and on a fake Hyprland
(`HYPRLAND_INSTANCE_SIGNATURE=fake`) and in a rig's scratch runtime
directory. A normal session has no such target, and the variable alone
does not bring it. Never set it in a real session all the same.

What keeps a rig apart from your session:

- It starts from a clean environment: its own Wayland display, D-Bus
  (the system bus too), runtime, config, state, cache and data
  directories, and no X11.
- The shell runs in a network namespace with no interface, so nothing it
  asks for (the weather, exchange rates) leaves the machine.
- `shell.json` on a rig always has idle, the battery's critical action,
  polkit and the brightness keys off.
- Commands that would suspend, lock, power off, change the backlight or
  the radios, or open a browser are stand-ins that only write down the
  call. `claude` is a fake that answers canned turns.
- A rig stops only what it started, by process id or by its scratch
  runtime directory, never by name. It is torn down on Ctrl-C and on
  SIGTERM, and by a watchdog when the runner is killed.

It still reads the real `/proc`, `/sys`, journal and input devices, as
the shell always does.

What the rig cannot test: a real Hyprland (the fake one has no layout,
no animations and no real windows), touchpad and touchscreen gestures,
GPU effects and the shell's own screen capture (sway draws in software
there, so the magnifier and window previews show nothing), unlocking (a
rig can be locked, but never unlocked, and no key may be sent to a
locked rig: a passkey typed there would go to the real PAM for the real
account), the polkit plate, sound, and anything on the real system bus
or the network.

### Adding an app

The shell's own apps are listed once, in `services/ShellApps.qml`, in the
order they stand on the apparatus rack. A new one goes after the last, so
that no key moves from the place it had in RACK ORDER. An entry puts an app on the rack
and gives it a window, a launcher command and an IPC target, as far as
it names them:

```qml
ShellApp {
    key: "logbook"
    name: "LOGBOOK"
    icon: "book"
    words: "notes journal diary"
    about: "Notes, kept by the day"
    lamp: Colours.coolant
    window: "qs.modules.logbook.LogbookWindow"
    title: "Logbook"
    // the logbook: notes kept by the day
    ipc: "logbook"
    command: "logbook"
    detail: "Logbook: notes kept by the day"
}
```

That is a key on the rack, `:logbook` in the launcher,
`crit-shell ipc call logbook toggle` (and `open`, `close`) and `tools run
logbook`, each of which opens `modules/logbook/LogbookWindow.qml`. The
window is made when it opens and goes when it closes.

The window's file starts at the frame, `AppWindow`
(`components/AppWindow.qml`), and says which app it is and its smallest
size:

```qml
AppWindow {
    id: win

    app: "logbook"
    minimumSize: Qt.size(Tokens.t(860), Tokens.t(540))

    LogbookPane {
        anchors.fill: parent
    }
}
```

The frame takes the title from the entry, has the shell's colour and
opens at `settings.size` of the screen, or at the size you last gave the
window. A window with a first size of its own says `firstWidth` and
`firstHeight`, never `implicitWidth` or `implicitHeight`. Closing the
window goes through the entry, so it is closed for the rack and the IPC
target too. From inside it shuts with `win.dismiss()`, for a close key
of its own such as Ctrl+W. Escape is not one: it must never close or
hide a window (it is kept for what the window holds), and
`check_windows.py` presses it in every window. The window says no
`title`, no colour, no size and no `onClosed` of its own.

What outlives the window is kept by the app's keeper
(`services/WindowKeep.qml`; `services/Windows.qml` makes one for each
entry with a `title`), so a new app's window has all of
[this](#windows-of-the-apps) with no code of its own: it follows you,
and it opens at the size you gave it. To open an app's window from
code, ask its entry, and never set its flag:

```qml
ShellApps.find("logbook").open()    // open it, or bring it to you
ShellApps.find("logbook").toggle()  // a key that also puts it away
```

`Windows.summon(key, toggle)` is not the same: it sets the flag alone
and skips what the entry's `opens` does first (the folder the file
manager starts in, the page of the shift log). It is for the app's own
service, in the `show()` and `toggle` that `opens` calls, in place of
setting the flag there.

`check_apps.py` fails on a file that sets a window's flag by hand. A
service may name `Windows` only inside a function or a handler, never
in a binding or in `Component.onCompleted`: making `Windows` makes
`ShellApps`, which reads most services.

The keepers have two kinds of file. The sizes you gave are in
`$XDG_STATE_HOME/criticality/windows.json` (`{"logbook": [1200, 800]}`),
read as the shell starts and written a moment after a window is
resized and as it shuts. The
place of a window that is to come back after a restart is in
`$XDG_RUNTIME_DIR/criticality-window-<key>` (the assistant's is
`criticality-assistant-window`), with what the app carries, written as it
changes and `{}` while the window is shut; which floating window is over
which is in `criticality-windows-order` there, and how often the shell
went down as they came back in `criticality-windows-falls`. An entry that says `sessionSize` (the assistant's
and the shift log's) takes no size from `windows.json` in the first
shell of a login session, and its window opens at its first size (`firstWidth`, `firstHeight`;
`fitted(w, h)` holds a size of a fixed shape to what the bar and the frame
leave of the screen). The session is told by
`$XDG_RUNTIME_DIR/criticality-windows-session`, which holds the Hyprland
instance's name: a shell that finds it with this instance's is not the
first of its session (`services/Login.qml` reads and writes it, once, as
the shell starts: `Login.restarted`, `Login.before`; keep awake reads it
too). Nor is one that finds no such file but a window's
kept file there (`WindowKeep.kept()`), which a shell of this login session
left (one from before the session file came in). No window left open in a
session before comes back.

Besides the entry:

1. The window's file, and `import qs.modules.logbook` in `shell.qml`:
   the shell only has the modules some file imports.
2. Docs: the manual and the README's list of apps, and the target's line
   in `docs/crit-shell.txt`: the comment right over the entry's `ipc:` is
   its text, and the target takes its place in `GROUPS` in
   `tools/check-ipc.py`; then `tools/check-ipc.py --write`
   ([adding an IPC call](#adding-an-ipc-call)).
3. `tools/rig/run apps load`: `check_apps.py` opens and closes every
   app's window and holds the list together (a key each, a file for
   each window, its module imported, a title for each window of its
   own, each such window on the frame, and no flag set by hand).
   `check_windows.py` has the checks of the windows themselves: add
   the new window to its list for `check_window_*` and
   `check_escape_leaves_*`.

What else an entry can say is in `services/ShellApp.qml`: `on`, a
binding to the setting that turns its part of the shell on (off, it
leaves the rack and the launcher); `holder` and `flag`, for an app whose
"open" is kept elsewhere (`holder: ShellState; flag: "grapherOpen"`);
`opens`, for one that opens with more than that, and `closes`, for one
that closes with more than its flag set false; `title`, the title of
its window, which is one app's only (Hyprland, the keeper and the rig
find the window by it); `plate: true` for one the rack opens itself
rather than as a window through the frame's `toolRunRequested` (a plate
of the frame, listed in `ShellPlates`, or the on-screen keyboard's own
layer); `rack: false` for one kept off the rack on purpose (every app
stands on it otherwise, and `check_apparatus` fails on one left off
that its `OFF_RACK` doesn't name, with why). And for its
window: `follows: false` for one that stays on its workspace when asked
for; `grabs: true` for one that must take the keyboard through Hyprland
as it comes up (the grapher, opened from a plate); `keepsSize: false`
for one that always opens at its own size. An app with a window and a
title is [put up again](#windows-after-a-restart) after a restart of the
shell with nothing said (with a Lua config Hyprland maps it where it was,
by a rule from `Hypr.comeBackRule`); `comesBack: false` is for one where
that makes no sense, and then say why. What it shows has to come with it,
or a window that came back empty would be a surprise: `carries` gives an
object of what its service holds, kept with the window's place as it
changes, and `resumes` takes that back before the window is put up; what
its pane holds goes the same way through the window's `shows`
(`components/AppWindow.qml`), the pane, whose `leaves()` gives an object
and whose `takes(c)` takes it once it is made. (`ScrollBack` keeps how far
down a view is.) Carry only what is not on disk
already, nothing secret, and nothing whose return does again what you
did; and leave out a file that is gone (`FileFacts.exists`). Add the app
to `check_windows_back.py`: to its list, and to `_show` with what it
shows. `alwaysBack: true` is for one that comes back with
`windows.comeBack` off too (the assistant), and `keptAs` the name of its
file. Its own settings
are made as any setting is ([adding a setting](#adding-a-setting)).

A big app can have its window in a process of its own, so that it can't
hold up the frame: `process: "<name>"` in the entry, and a root for it in
`apps/<name>/` (`crit-shell app <name>`, which the shell starts itself).
Closed, such an app stays loaded for `windows.keepAlive` minutes so that
it opens again at once, then ends, but never with unsaved work. The text
editor can do this ([the editor in a process of its
own](#the-editor-in-a-process-of-its-own)); how it is done is in
`docs/dev/app-processes.md`.

A global shortcut isn't in the list: it is a `GlobalShortcut` in the QML
and a name in `hypr/criticality.lua`'s `M.keys`, and `check_apps.py`
holds the two to each other. Neither is an IPC target that does more
than toggle, open and close: that stays an `IpcHandler` in its service.

### Adding a plate

A plate is one of the drawers of the frame window
(`modules/drawers/ContentWindow.qml`, one for each screen): the bar's
panels, the dashboard, the launcher, the control panel, the apparatus
rack, the emoji picker, the event log, the tool rack, the calculator,
the timer, the editor's bench, the assistant plate, the service bay's
rail and the level gauges. They are all one layer surface, so the frame
stacks them, gives them the keyboard and puts them away itself. An app
with a window of its own is not a plate: that is [an
app](#adding-an-app). (`ShellApp`'s `plate: true` marks one the rack
opens itself rather than as a window through the frame's
`toolRunRequested`: a plate of the frame, listed in `ShellPlates`, or
the on-screen keyboard's own layer. It doesn't make a plate: a plate
gets that too only if the rack has it.)

The frame's plates are listed once, in `services/ShellPlates.qml`, in the
order the frame puts them away (keep it). An entry says what the frame
needs to know to go through all of them at once:

```qml
ShellPlate {
    key: "logbook"
    about: "the logbook"
    wantsKeys: p => p.isOpen
    dismissable: p => p.isOpen && !p.locked
    dismiss: p => p.close()
    clickedAway: p => p.close()
    fullscreenAway: p => p.close(true)
    mirror: "ShellState.logbookOpen"
    ipc: "logbook"
}
```

The plate is one item per screen, so each function is given the plate's
item (`p`) on the screen in question:

- `key`: its name in `services/Stacking.qml`, in the frame's
  `plateItems` and for the rig (`root.panel("logbook")`).
- `stacks` (true by default): it takes its z from `Stacking`, a press on
  it brings it up and goes no further down (its `Raise` lays a floor
  under all its parts, over its hitbox and each tray, that takes what
  none of them took), and it is one of the frame's `panels`, so it needs
  `isOpen` and a `hitbox` (its plate). `trays: p => [p.trayHitbox]` for
  what it puts out past its plate.
- `wantsKeys`: the frame takes the keyboard while it says true (and holds
  the focus grab, so a click elsewhere comes back as one, and a wheel
  beside every plate comes to the frame: `modules/drawers/WheelAway.qml`
  takes it as a click elsewhere).
- `dismissable` and `dismiss`, together: the close-window key's first
  step (`panels dismiss`, Super+Q) puts away what is dismissable; once
  any plate is, it calls every plate's `dismiss`. A locked plate is not
  dismissable and its `dismiss` only takes the keyboard from it, so with
  only locked plates out the key goes on to close the window.
- `clickedAway`: how a click elsewhere, or a wheel stroke beside every
  plate, puts it away; `fullscreenAway`:
  how a window going fullscreen on its screen does.
- `sizing`: the plate can be sized by dragging its edges (see [Sizing a
  plate](#sizing-a-plate)). `p => p.isOpen ? p.sizing : null`, where the
  item gives `{box, inset, edges, width, height, least, most}`: the drawn
  plate (a child of the item, as `hitbox` is), how far it sits inside that
  box at top and bottom (optional; or `margins: {left, top, right,
  bottom}`, the body within the box past its gussets), its free edges with a gain each
  (`{left: 1, top: 2, bottom: 2}`; 2 on an axis it is centred on), what
  it holds now and its least and most `[width, height]`, in px. The frame
  hangs `modules/drawers/PlateGrips.qml` on it, which writes
  `services/PlateSizes.qml`; the plate reads its size back with
  `PlateSizes.width(key, default)` and `.height(key, default)`. Left out,
  the plate keeps its own size.
- `placing`: the plate can be dragged along the edge of the frame it comes
  out of (see [Moving a plate](#moving-a-plate)). `p => p.isOpen ?
  p.placing : null`, where the item gives `{axis, edge, at, from, to,
  home}`: `"x"` or `"y"`, the edge it joins (`"top"`, `"bottom"` or
  `"right"`), where its `hitbox` starts along it now, the least and the
  most that may be, and where it starts by itself, in px; and, where they
  apply, `most` (as far as it goes just now), `corner` (it is in the corner
  at its start) and `press` (called as it is taken hold of). It needs a
  `gusset` as well. The frame hangs `modules/drawers/PlateMover.qml` on
  its `hitbox`, which writes `services/PlateSizes.qml`; the plate reads its
  place back with `PlateSizes.place(key, axis, from, to, default)`. Left
  out, the plate stays where it puts itself.
- `mirror`: the singleton's property that follows it; `ipc`: the IPC
  target whose `open` brings it out. These two only name what is there,
  for the rig and the docs: the flag is still set and the `IpcHandler`
  still written by hand (step 4 below), and the rig fails if the names
  don't match them.

Leave out what doesn't apply: the frame then leaves the plate alone for
that. A misspelt property in one of these functions (`p => p.pined`) is
not an error, only undefined, and the plate quietly never counts:
`check_plates.py` asks each function of every entry in the shell for a
real boolean, and asks the item for every property an entry reads of it
(`!p.lockd` would still give a boolean). A plate with a lock must have
`!p.locked` in its `dismissable`.

Besides the entry, in the frame:

1. The plate's item, with `z: win.layer("logbook")` and a `Raise { name:
   "logbook" }` (and one with `box:` for each tray), and its key and id
   in `plateItems`, in the registry's order.
2. Its `hitbox` (and trays) in the input mask's Regions, and its parts
   that cut the frame in `Frame { openings }`. A plate on the tool edge is
   mirrored along a bar on the right: give it `Flipped` twins and mask
   those. The hitbox and trays hold all it draws: the frame's
   `coveredAt` takes them for where it lies over another plate, which
   puts the dashboard's core back into the frame from its small window
   while a plate lies over it. Anything new drawn over every plate goes
   into `coveredAt` by hand, by what it draws: the toasts and the
   notification popups go in card by card, since a card going away
   slides on out after its list's box has let go of it.
3. `Stacking.raise("logbook")` in its `open()`.
4. A pair of signals in `ShellState` (`logbookRequested(bool toggle)`,
   `logbookCloseRequested`), its `IpcHandler` and `GlobalShortcut` there,
   and their handlers in the frame's `Connections`: the request decides
   what it puts away as the plate comes out (each one's choice, which is
   why it isn't in the entry), and asks `win.surface("logbook", toggle)`
   first.
5. Touch zones and an edge's wake (`EdgeWake.also`), if it has a slot on
   an edge.

Then the docs (this manual, `docs/crit-shell.txt` for its IPC target),
its shortcut's name in `hypr/criticality.lua`'s `M.keys`, a `_plate(...)`
line in `tools/rig/checks/check_windows.py` (with its `mirror=`), and a
row in each of the tables at the top of `tools/rig/checks/check_plates.py`
(how to bring it out, what the keyboard, a click elsewhere and
fullscreen do to it, and how it is locked, if it can be). A top-level
object of the frame that is no plate gets a reason there instead: its
type in `NOT_PLATE_TYPES` if the type is never a plate, or the object
itself in `NOT_PLATE_OBJECTS` if it is an `Item`, a `Loader` or any
other type a plate could be. Then run `tools/rig/run check_plates check_close_key
'check_windows.check_panel_*' load`.

| check | what it holds |
| --- | --- |
| `check_plates.check_registry_holds_together` | a key each; only fields `ShellPlate` declares, each a function of the plate; `dismissable` with `dismiss`; a mirror its singleton declares, an IPC target the shell has with an `open` |
| `check_plates.check_frame_names_every_plate` | `plateItems` names the registry's keys in its order; every object of the frame is in it, of a type that is never a plate, or one of the objects the check gives a reason for |
| `check_plates.check_registry_reads_what_it_should` | each plate with a lock has `!p.locked` in its `dismissable`, and no other entry reads a lock |
| `check_plates.check_stacking_names_are_the_registrys` | only stacked plates' names reach `Stacking`, each from one `z:` on its own item, with a `Raise` for its plate and each tray |
| `check_plates.check_no_plate_lets_a_press_through` | each stacked plate, out: a press (of any button) and a wheel anywhere on its hitbox and trays stop there, and none reaches what lies under the plates |
| `check_plates.check_the_rebuilds_terminal_is_wide` | at a large text size on a laptop's screen, off a bar on each edge: the update panel's terminal is 100 letters wide or more and whole on the screen; with letters too large for that, as wide as the room beside the panel |
| `check_plates.check_every_plate_is_in_the_mask` | every plate and tray (or its flipped twin) is in the input mask |
| `check_plates.check_rig_covers_every_plate` | every plate has a rig check that opens it over its IPC target and watches its mirror, and a row in the tables below |
| `check_plates.check_plates_where_the_registry_says` | in the shell: `plateItems`, `panels` and `root.plates()` agree with the registry, and every function answers a boolean for its real item, at rest and with each plate out; every property an entry reads is its item's |
| `check_plates.check_each_plate_takes_the_keys` | out, each plate makes the frame want the keyboard (but the gauges and the bay), and `panels dismiss` gives it back |
| `check_plates.check_locked_plates_stay_out` | each plate with a lock, locked: `panels dismiss` says none with only it out; with the event log out too it puts the log away, and the locked plate stays without the keyboard |
| `check_plates.check_click_elsewhere_puts_plates_away` | a click elsewhere puts each plate away (the gauges stay, the bench lets go of the keys, each locked plate stays and gives up the keyboard) |
| `check_vim_fields.check_escape_leaves_the_cursor_where_it_was` | Escape with the cursor in the middle of a line goes one to the left and never to its end, in the launcher (its own Vim keys and every field's), the apparatus rack, the clipboard log and the shift log's boxes |
| `check_settings_window.check_it_opens_on_the_common_settings` | with no section asked for it opens on Common: a row for each setting it lists, no two of one name; changed there it counts there and in its own section; the search has it once, and it is its own section that is gone to |
| `check_settings_window.check_one_key_sends_both_panels_out` | the key in the tablet's foot and F8 send both panels out and in, both in at first, and the grips' lights change; as a rectangle the tablet gives them their room; no details for a pane's page; kept over a restart |
| `check_settings_window.check_one_panel_at_a_time_in_a_narrow_window` | with no room for both panels the key goes through the sections, the details and neither; made narrower, the window keeps out what there is room for |
| `check_settings_window.check_the_title_gives_way` | the section's name is in one row with the menu key and the magnifier: gone under the menus, back after them, beside the search while there is room |
| `check_settings_window.check_the_menus_and_the_search_slide_out_of_their_keys` | the menus and tools to the right of their key, the search to the left of its own; the shortcuts with both in; Escape, the cross and Ctrl+F; no room for both |
| `check_settings_window.check_the_outline_is_the_tablet_and_its_panels` | with hyprshapes taken as there: one polygon of the tablet with its bar and chin, the grips and the panels that are out, sent once a slide, no border of the plugin's unless the darkroom has one; the tablet stays put; a pinch is cut to it; a tile |
| `check_settings_window.check_it_opens_with_room_for_its_panels` | the tablet opens at `settings.size` with the panels beside it, in the middle of the window, clear from its first picture; a size kept from before it had them is not used |
| `check_settings_window.check_the_details_fit_the_lowest_window` | at the least height, text scale 1 and 1.2, the file's tree ends over the line of what is off its default, inside the panel |
| `check_settings_window.check_the_details_wait_for_the_pointer` | the details stay for the pointer to reach their keys, past other settings; a click on a setting holds them, and it again, another, Escape or the tag lets go; the setting's own control still works; a long description scrolls; with both panels out and in a narrow window |
| `check_settings_window.check_the_group_under_the_pointer_is_lit` | a bordered group lights its frame while the pointer is in it, name, margins and controls alike, and only that one; the same in a page that is another window's pane |
| `check_settings_window.check_the_keys_go_with_the_pointer` | the keys go with the pointer between the outline's tree and the table of everything, each lit and walked by its arrows; the pages only take them off the tree; a filter line lets go; a setting half typed, or a field's menu up, keeps them, and nothing is written |
| `check_settings_window.check_table_tools_reflow` | on All settings the tick, the filter and the count stand clear of each other and inside the window from a wide one to the narrowest, at text scale 1 and 1.2 |
| `check_settings_window.check_tip_stays_while_the_pointer_rests` | a tip is up 14 s after it came and goes as the pointer leaves |
| `check_settings_window.check_your_sounds_*` | every sound is listed with its file; a file or a key changed is asked about first, with what else plays it, and is one undo; a row fits a narrow window |
| `check_editor_tree.*` | the key at the head of the editor's tree collapses every open folder, those inside others too, and the keys go to the folder at the top that they were in |
| `check_editor_colours.check_functions_are_coloured` | function names have their colour at definitions and calls in ten languages, and nothing else has it: keywords, comments, strings, indexes, Nix lists, the HTML round PHP |
| `check_editor_definition.*` | F12, Ctrl+click and the menu's row go to where a stand-in server says the name is defined, Alt+Left back; several places give a list; a file outside the trusted folder opens and starts no server; the message says why there is nothing to go to |
| `check_focus_edge.*` | the lit line round the part with the keys is never the window's last pixel (which Hyprland stretches as a window leaves fullscreen): one pixel in where the part reaches the window's edge, at each size, by where it is and by the pixels; nor is anything else lit, with the keys in the right pane of a split |
| `check_editor_edges.check_tree_edge_goes_as_wide_as_the_text_lets_it` | in a narrow window the tree's edge drags past any share of it, to where the text has its least; narrower the tree gives way, wider it has the dragged width again; a width dragged in a wide window gives way by itself in a narrow one, and a drag there is that window's own |
| `check_files_focus.check_the_places_take_the_keys_under_the_pointer` | the pointer coming into fuel handling's column of places lights its edge and no pane's; the arrows walk the places over their headings, Enter opens the one they are on in the pane the keys came from, which is lit again; Right gives them back; a menu up keeps them where they are |
| `check_files_focus.check_the_preview_under_the_places_takes_no_keys` | the pointer over the preview at the foot of the places leaves the keys in the pane, over the places above it takes them; Escape in the places shuts the jobs when they are open, and gives the keys back to the pane |
| `check_files_places.check_a_place_as_an_icon_says_what_it_is` | with the places as icons alone a pointer resting on one is told its name and where it is, in the file manager and in the file picker; a long path is left out, the trash is called that; wide again, a place has no hint |
| `check_files_station.check_a_place_is_carried_to_another_row` | a place of the station pressed and taken down goes with the pointer, the rows it passes step aside, and it stays where it is let go: kept in files.json and over the window, heard up and down, nothing opened; let go where it came from changes nothing; a click still opens; the file picker has the order, and one carried there goes past the trash it does not show |
| `check_editor_focus.*` | the pointer going into the editor's tree, text (a pane of a split, another editor's tab) or vty gives it the keys and lights it; a name, a path, find, Vim's command line or a selection dragged out keeps them; one that rests takes nothing; on the bench Claude's box gives them up to a press only |
| `check_markdown_tasks.*` | a press on a task's box ticks it in Document control, the notes and a reply: the file's own `[ ]` and no other, the page staying where it is |
| `check_editor_tabs.*` | the editor's tabs are one width, and the next tab's × comes under a still pointer after every close, in the middle, at the end and scrolled; the window goes down to its least size with the tab shown in sight and the scrollbar on its right edge |
| `check_field_menu.*` | a right click in a text field, or beside its text in the box round it, brings up cut, copy, paste and select all, in a window, on a plate of the frame and in the assistant's box; each does what it says, the keys drive it, Escape puts away the menu alone, a password is pasted and never copied |
| `check_assistant_links.check_links_in_a_sent_message` | a web address in your own message is a link like one in a reply, over a line's end too, and the text stays as it was typed |
| `check_audio_panel.check_devices_come_out_by_their_own_meter` | the audio panel's outputs and inputs (null ones, of a PipeWire of the rig's own) come out on a plate each past the drawer, which keeps its size, level with the chevron under their own level meter and as tall as their own list; the plate lets no press through; the one in the other's place with one sound; a click picks one; inputs with none in use can still be picked |
| `check_audio_panel.check_devices_leave_by_the_side_with_room` | off a bar on each edge, and off each half of one along the top or bottom: the plate of devices and both chevrons are on the side away from the screen's edge, the plate whole on the screen, and a device on it can be picked |
| `check_audio_panel.check_a_press_on_the_panel_is_not_the_checklists` | the audio panel out over the checklist: presses on the panel's words and rim are not felt by the checklist under it and tick nothing |
| `check_darkroom.check_opens_fullscreen` | the preview fills the screen, solid to its corners, F11 and its header's key make it a shaped window and back, SAVE AS and WORK ORDER get a window to stand in front of |
| `check_darkroom.check_shutter_covers_the_fullscreen_preview` | the shutter lies over a fullscreen preview: a click on one of its keys is the shutter's while the crosshair is up, and the preview's after |
| `check_darkroom_tools.check_delete_takes_off_what_is_picked_up` | Delete takes off a mark of each kind, also after a swatch, a weight key or the mark menu; Ctrl+Z puts it back picked up |
| `check_darkroom_textbox.check_a_colour_while_typing_is_for_the_next_text` | with either text tool a swatch leaves the text being typed as it is and colours the next; with the select tool it colours the text |
| `check_darkroom_textbox.check_text_in_the_box_is_selected_copied_and_pasted` | a drag, a double click, Shift with a key or a click and Ctrl+A select in a text box, and it shows; copy, cut and paste to and from other apps; Delete, and undo a step at a time |
| `check_darkroom_tools.check_the_dashed_and_dotted_keys_tell_apart` | the dashed line's key has a level line in dashes, the dotted one's a row of smaller dots, whole inside their caps, small and at large text |
| `check_darkroom_tools.check_the_zoom_tool` | one zoom key: a click with it in hand zooms in about the point clicked, a right click out, a drag moves the shot and is no click; no mark and no menu comes of them |
| `check_darkroom_tools.check_the_pixel_eraser` | a stroke through a line or a blur leaves the shot as it was there and the rest of the mark; one undo a stroke; the hole moves with the mark; nothing drawn there, no change; a mark all rubbed out is gone; the ring keeps to the pointer |
| `check_darkroom_tools.check_a_colour_is_typed` | the field under the wheel says the colour in hand as hex or RGB and takes either: one change for a mark picked up, the wheel turned to it; what is no colour is marked wrong and changes nothing; Escape leaves the desk out; the desk's letters are only letters there; its menu is in the window's shape |
| `check_darkroom_tools.check_a_colour_is_typed_with_vims_keys` | with `windows.vimFields` on the first Escape there is Vim's, the second gives the field up, and it types at once when come back to |
| `check_darkroom_tools.check_the_typed_colour_fits_large_text` | at text size 1.35 on a 1440x900 screen the longest RGB fits the field and the trays the window |
| `check_darkroom_tools.check_the_picker_has_a_lens` | with the colour picker a lens is round the pointer: the shot's own pixels, larger, the one under the pointer in its middle, its colour in figures and the one a click takes; it follows a drag, also to the shot's edge, and goes with the tool |
| `check_vim_fields.check_a_form_control_shows_the_value_it_has` | a number box cleared, or holding a lone minus sign, sets nothing; one out of range sets its limit; the box then shows the value it has, as do a list's rows and a box with a list |
| `check_plates.check_plates_move_along_their_edge` | the seven plates that can be moved, the calculator, the chronometer and the checklist out of the side and the top: a click moves none, a drag by a gusset or the strip takes each px for px and stops at both ends, near its own place it drops into it; kept over a restart, and a double click gives its own place back |
| `check_plates.check_a_moved_plate_is_still_sized` | a moved launcher and assistant sized by their edges, the edge across standing still, up to the end of the frame |
| `check_plates.check_a_moved_plate_takes_its_parts_along` | the bench stays level with a moved assistant and is not laid out anew; the dashboard at the right end makes way for its fuel channels' tray, its terminal under its middle; the launcher's slot goes with it, and one the pointer brought up stays while the pointer is on what moves it or holds it |
| `check_bar_tucked` | with the bar tucked into the top or bottom frame, the drawer's stretch of that edge brings the dashboard or the launcher alone and the rest the bar, each once and neither moving the other, also swept along the edge and out of the bar's pocket; the drawer comes out at the pocket's place with the bar in too; a drawer that stays lets the bar out under it; up a side the edge brings the bar alone |
| `check_window_panel` | the window panel's held key: another program's process is killed; a window of the shell's own is shut alone, its app knows, and the shell is the same one |
| `check_plates.check_plates_move_beside_other_bars` | the side's plates moved in the left frame, mirrored; the launcher and the dashboard moved along a bar, their strip left in its pocket |
| `check_plates.check_bench_takes_its_time` | the editor's bench comes out of the assistant plate and goes back in at its own slower stroke, at the animation speed set; its sound waits for it, and is not begun if the bench is put away first; going in with the plate it is never further out than the plate |
| `check_plates.check_bench_leaves_room` | the editor's bench is about two thirds of the room beside the assistant plate and three quarters of its height, against it and level with its middle; beside a plate dragged wide and low, it takes more of the room rather than be too small to work in |
| `check_plates.check_bench_keeps_the_text_under_a_notice` | on the bench the notice about an untrusted folder has its keys under its words and leaves most of the bench to the text |
| `check_plates.check_bench_slides_out_whole` | the editor's bench goes out and in as one piece with the editor on it, in whole px, never far enough past home to open the joint; put away, the editor keeps its size, so nothing is laid out anew |
| `check_plates.check_fullscreen_puts_plates_away` | fullscreen puts each plate away, each locked one too, and the gauges stay |
| `check_close_key.*` | a locked plate stays through `panels dismiss`, which then says none |

### Adding a setting

A setting is written in two places, and the rest is made from them:

1. `config/Config.qml`: the key in the adapter, with its type and default,
   and the comment right over it, which is its row in
   [docs/config.md](config.md), in Markdown. A key of a new section also
   gets its `readonly property alias` at the top, and docs/config.md a
   heading, its prose and a `<!-- keys section -->` mark with
   `<!-- /keys -->` after it, where the table goes.
2. `modules/settings/Schema.qml`: its field in the settings window, the
   control, label and help. A field has no default of its own: it takes
   the key's.

A setting that goes in switched off until it has been tried on the real
thing gets one more line: its key and what to try, in `trials` at the top
of Schema.qml. That puts it on the settings window's To try page and tags
it TRIAL where it lives; the line comes out again once it has been tried.

Then `tools/check-settings.py --write` makes `assets/shell.default.json`
and the tables of docs/config.md. Without `--write` it fails on anything
stale, a key with no field or comment, or a field of a kind that doesn't
fit the key's type; the rig's static checks run it. Taking a setting out
is the same: delete the key and its field, then `--write`.

### Adding a state file

What the shell remembers between runs (not settings: those are
`shell.json`) is a file in `$XDG_STATE_HOME/criticality`, and every one
of them but one of the assistant's (`assistant.json`, which moves over
later; `assistant-live.json` and `assistant-archive.json` already have)
is read and written through
`services/StateFile.qml`. A service
keeps its own state and its own format, and hands the file the value:

```qml
StateFile {
    id: store

    name: "apps.json"          // in the state dir; "a/b.json" makes the folder
    tag: "apps"                // the log's category
    indent: 0                  // JSON.stringify(value, null, indent)
    newline: false             // and "\n" after it, or not
    delay: 0                   // ms a save waits for more (0: the next turn)
    follow: true               // false: read at the start only
    shape: "object"            // what the JSON holds: "object", "array", "" (any)
    onTaken: (value, outside) => root.apply(value)
}

function setView(v) {
    if (!store.canChange())    // refused: store.refusal says why
        return false;
    view = v;
    store.save({ view: view, sort: sort });
    return true;
}
```

`taken(value, outside)` comes once a turn after the start (`value` null for
no file, or for one that can't be read), and again with `outside` true when
another program changes the file, or a file that couldn't be read reads
again. `canChange()` goes before every change: it looks at the file there
and then (an outside change not taken yet is taken first, inside the
call, so the change is made on it) and is false while the file can't be
read; the service then changes nothing, and gives `refusal`
("NAME can't be read: fix it first") as an IPC reply. `save(value)`
writes it after `delay` (each save starts the wait again) and returns
false before that first `taken` or while the file can't be read (refused:
nothing waits); `flush()` writes a waiting save now, and one waiting is
written when the component goes. `value`, `missing`, `broken`, `ready`,
`pending` and `refusal` say how it stands.

The rules it holds, so that no service has to:

- A missing file is an empty start; nothing is made until a save.
- A file that can't be read (garbled, empty, a directory, no permission,
  JSON of another `shape`: `"object"` by default, `"array"`, or `""` for
  any; or gone after it couldn't be read) is never written over: `broken`
  says why, the log and a toast say so, and changes are refused
  (canChange() and save() false, a toast at the first, nothing held). The
  service starts as if there were none (the shift log and the calendar
  stay unloaded instead); one that goes bad mid-session keeps what it had.
- Once it reads again it comes as `taken(value, true)`, for every file,
  `follow` or not, and changes are taken again. The service applies it as
  it would any outside change.
- Writes are whole: a temporary file in the same folder, renamed into
  place. A folder that isn't there is made. Reads and writes are done
  there and then (the files are small): nothing is in flight.
- An outside change is read again 200 ms after the file changes and taken
  as it is: nothing is merged. The shell's own write read back is not
  taken for one.
- A save still waiting when an outside change comes (inside `delay`, or
  before the reread) is dropped, with a warning and a toast, and the
  outside version is taken: each write looks at the file first, so it
  never writes over a change it hasn't seen. So a service debounces
  through `delay`, not a timer of its own: a change still in a timer of
  its own is lost unseen when an outside change is taken.
- Build the change after `canChange()`, from the state as it stands
  then: a list made before it was made from what may just have been
  replaced. A change that can't be made again on the file's version (the
  notes page's whole text) is dropped, with a toast, when the look took
  an outside change.

`follow: false` is for what only the shell keeps and applies (counters,
caches, a layout it lays out): the file isn't watched, and a save writes
over an edit made meanwhile. `canChange()` still looks at it (an edit that
reads is only noted), so one garbled under the running shell is refused
before the change is made. One that can't be read is refused, and
watched until it reads, then taken (`taken(value, true)`), so the service
must apply an outside `taken` too. Use it where taking an edit live would
do something under you (the display layouts, the file manager's panes).
Changes the user makes on purpose call `canChange()` first and do nothing
when it is false; what a service keeps by the way (a launch count, a
window's size, the alarm board's acknowledgements) may go on and only
lose its save; those call `canWrite()` before the save, which looks at
the file as `canChange()` does but raises no toast saying the change was
refused. Keep awake is of the second kind though you set it on
purpose: refusing it would leave you no way to keep the screen awake, so
it changes in memory and writes what you chose once the file reads again. Keep the file's name and format as they are when moving a
service over: users' files must load unchanged. `check_statefile.py`
checks the rules, each service's format, the refusals of the shift log,
the calendar, the wake alarms and the rack, and that no service has a
FileView of its own on a state file (`OWN_FILEVIEWS` lists the few that
may, with why).

### Adding an IPC call

An IPC call is a function of an `IpcHandler` in its service. The comment
right over the function (no blank line between) is its line in
[docs/crit-shell.txt](crit-shell.txt), in plain text, as `crit-shell help`
shows it. The line's call is made from the function's name and its
parameters' names (`shiftlog day <day>`), so a parameter is named as the
page should read. Where a name can't say it, the comment starts with one
`<...>` for each parameter: `// <grid|list> its keys as a grid or a list`
makes `apps view grid|list`; one with a `|` in it lists the words to type
and is shown bare, another is shown as written. A function with no comment
shares the line of the one above it (`toggle|open|close`) and must take
the same arguments. Write the comment as `//` lines (a `/* */` comment
over a function fails) and the signature as `function name(a: type, ...):
type {`. A note for readers of the code goes inside the function, or over
the `IpcHandler`, which is never read. A new target also takes its place
in `GROUPS` in `tools/check-ipc.py`, which are the page's sections in
order.

Then `tools/check-ipc.py --write` makes the page's COMMANDS list; the rest
of the page, COMMANDS's first paragraph too, is written by hand. Without
`--write` it fails on a stale page, a function that has no line, a target
in no group, a call too long for a line, a line of the page wider than 72
columns (made or written by hand: crit-shell(1) puts 5 more in front, and
it should fit an 80-column terminal), an `ipc call <target> <function>`
that names no real call (in the manual, docs/config.md, the README, the
page, the hypr/ files or any QML file), and a function named `show`,
`wait`, `listen`, `prop` or `call` whose comment
doesn't say `ipc call --`: Quickshell's command line takes those words for
its own (`ipc show`), so such a function is only reached as `crit-shell ipc
call -- <target> show ...`. The rig's static checks run it. Quickshell
refuses a call with too few arguments, so a function that can go without
one takes `""` (say what `""` does in its comment).

The assistant's two targets (`assistant`, `assistant-window`) are written
by hand on the page for now (`HAND_KEPT` in the tool): a new function of
theirs goes on the page itself, and the check fails until it is there; a
call on those lines that the handler no longer has fails as well.

## The plugin

`plugin/` is a Qt Quick module, `Criticality`, holding the pieces QML is slow or
awkward at:

| Type | What it does |
|---|---|
| `JournalModel` | The lines of the journal window, and of the shift log's box: a bounded buffer of `journalctl -o json` entries, made plain and filtered by unit, priority and text, with a hold. |
| `NotifHistory` | The event log's record: the notifications on record newest first, kept to `notifications.history`, as rows for the log's list (one more is a row inserted, not the list handed over again), with the unread count, the critical alarm and the first few popping up counted as each entry changes. |
| `LyricSheet` | A track's lyrics read into lines for the tape deck: plain text, LRC (several stamps to a line, tags, an offset, word stamps) and applesauce's JSON, each line with its times and where in it each word ends. |
| `ZoneClock` | Time zones for the converter: a wall time in one zone shown in others, from Qt's zone data, summer time included. |
| `FileFacts` | What a path is, asked without opening it: the size of a regular file, or that it is none (a pipe, a device, a folder), for paths another program chose. |
| `PlantMonitor` | Reads `/proc` and hwmon for CPU, memory, load, uptime and temperature. It picks a sensor itself (coretemp, k10temp, zenpower, cpu_thermal, then `x86_pkg_temp`). |
| `SystemMonitor` | The parameter display's reading: `/proc` and `/sys`, a tab at a time, on a worker thread, as plates of rows changed in place, with their histories. It reads a tree of files in place of the machine's when given one (`tree`). |
| `LaptopPorts` | The machine's sockets for the port map: found in `/sys`, placed by your layout, the shell's or the firmware's, with what is in each, on udev's and ALSA's events. It reads a tree of files in place of the machine's when given one (`root`). |
| `PortCalibration` | The steps of placing those sockets by plugging something into each. |
| `DeskCalibration` | The same for a desktop, by its parts, with nothing it needs unplugged. |
| `TraceChart` | The parameter display's charts: lines, or a heat map, drawn from `SystemMonitor`'s histories, with the readings under the pointer. |
| `LockKeys` | Caps/Num/Scroll Lock state from the keyboard LEDs in sysfs. It's shared with the SDDM theme. |
| `SevenSegment` | Glowing seven-segment digits (and letters, `:` `.` `°`). |
| `HexCell` | A hexagon with ring, inner core and glow. |
| `ArcGauge` | A 270° gauge with ticks, needle and warning band. |
| `StripChart` | A chart recorder with grid, nominal line and fill. |
| `LogindSession` | logind's Lock, Unlock and PrepareForSleep signals for this session, and its `LockedHint`. |
| `Snapshot` | Grabs the frozen screen at its own resolution, crops the shot and writes the PNG off the GUI thread. |
| `RetouchLens` | The darkroom's colour picker, looked at closer: a round patch of the shot's own pixels under the pointer, and the colour in the middle. |
| `LastCall` | Said once as the shell is told to go (a signal, Quickshell's quit or kill), with every window still there, for whatever waits on a timer to be written; nothing of it runs in the signal handler, and a hung main thread is not waited for. |
| `Logger` | The shell's log file: Qt's messages, the shell's lines, the heartbeat and a watchdog thread for a hung main thread, batched, folded and rotated. |
| `DriveHolders` | Who uses a mounted drive (open files, programs, working folders) and which of them is a shell at its prompt, read from `/proc` off the GUI's thread; signals for one of them, by pid and start time. |
| `ProcessMonitor` | The busiest processes by CPU or memory, from `/proc`, and SIGTERM or SIGKILL for one of the user's own. |
| `NetSockets` | The effluent monitor's reading: every TCP and UDP socket from the kernel's socket diagnostics (netlink `sock_diag`, as `ss` reads them), with TCP's byte counts, the owner of each of the user's own through `/proc/<pid>/fd`, and `/proc/net/dev`, read on a worker thread. |
| `PowerMeter` | Watts drawn: a discharging battery, RAPL's zones where they can be read, a GPU's power sensor. |
| `InputMethod` | The on-screen keyboard's link to the compositor: input-method-v2 for the focused field and text, virtual-keyboard-v1 and an XKB keymap for key presses. It says when the field with focus sends its state again (`spoke`), and when a finger taps a focused text field of the shell's own (`fieldTapped`). |
| `SoundBoard` | The panel sounds: WAV files read once and mixed into a single PipeWire playback stream, which is paused while nothing sounds. |
| `KeyInfo` | Names for XKB keysyms and Qt key codes, for the key trace. |
| `ItemNamer` | What an item on the screen is called in the code (type, file, line, id, what it lies in), and the pointer kept from what is under it meanwhile: [the pick mode](#the-pick-mode). |
| `WebLink` | A web address made safe to hand to a browser, or refused; and whether Ctrl is down, for a click on a link. |
| `MarkdownInk` | Colours a Markdown TextEdit's headings, lists, links, code, quotes and tables (`assistant.markdown`); for the document reader, takes its inline HTML and draws its local pictures (`markdownhtml.cpp`); for the assistant, makes the paths in a reply links (`pathlinks.cpp`). |
| `PathLinks`, `PathLink` | Paths in a reply's words found and made links once they are there, asked on two threads of their own and kept a while; what such a link leads to (`target`), and a block of code that is nothing but a path, as a link. |
| `PictureBudget` | The pictures one page of the document reader may draw between its paragraphs: 64 files and 8192 by 8192 pixels, taken by each `MarkdownInk` as it lays its paragraph out and given back when it does again. |
| `MarkdownBlocks` | Cuts Markdown into the paragraphs and blocks of code `components/Markdown.qml` lays out one by one; a new text is cut again only from the part before its first change, and only the parts that differ are changed, so a reply being written changes its last paragraph and nothing above it. |
| `Transcript` | An assistant conversation's rows (a channel's `log`), with a ListModel's calls (`count`, `get`, `setProperty`, `append`, `remove`, `clear`); a change to one field of one row tells the view only that. |
| `Terminal` | A terminal: a program on a pty, its screen kept by libvterm and painted as a grid, with scrollback, selection and mouse reporting. |
| `CodeFiles` | The text editor's look at a file before it opens it: there, text or binary, too big, writable (a link into the Nix store isn't), its language (KSyntaxHighlighting's definitions, by name then by MIME type) and LSP language id, and its project root (the nearest folder with a marker such as `flake.nix`). |
| `CodeDocument` | One editor buffer behind a `TextEdit`: loading and atomic saving (UTF-8 or Latin-1, BOM and CRLF kept, through symlinks, mode kept), a watch on the file (reload when untouched, a flag when edited), recovery copies of unsaved edits, syntax colours from the scheme (function names too: `codefunctions.h`; a long text in slices between frames, the view first: `codehighlighter.h`, `colouring`), find and replace, and the editing helpers (auto-indent, indent, comment, LSP edits, formatter output) as single undo steps. |
| `CodeGutter` | The editor's line numbers, fault lamps and current-line tint, read from the document's own layout; says which lines are pressed and dragged over. |
| `CodeMarks` | The editor's find matches and fault squiggles, painted under the text for the lines in view. |
| `LanguageClient` | One language server: its process (scrubbed environment, its own process group, a death signal tied to the shell's), Content-Length framed JSON-RPC, initialize and a polite shutdown, the server's own requests answered as a client with no settings, diagnostics and progress. |
| `LanguagePool` | The editor's built-in server and formatter tables with the user's overrides, the project folder a file belongs to, one running server per command and folder shared by its buffers, and idle shutdown. A server that isn't installed is skipped without a word; one that fails isn't retried until asked. |
| `CodeAssist` | One buffer's link to its server: the text kept in sync, diagnostics handed to the document, completion, hover (the server's words joined with the shell's own docs in `assets/docs` and Python's; `hoverWithin` for a word of a hover card's own code), go to definition, and formatting through the server or, failing that, the formatter command, as one undo step with the cursor kept on its token. |
| `Formatter` | Runs a formatter command over a buffer's text, through stdin or a temporary file (`{file}` `{ext}` `{dir}` `{temp}`), with a time limit. |
| `FolderTrust` | The folders the editor's servers and formatters may run in, by real path, set from `services/EditorTrust`; the language pool, the language client and the formatter start nothing outside them. |
| `WorkOrderRows` | The shift log's work orders as the rows of its window's list: searched, sorted, grouped by urgency (or, on the OVERVIEW, by what their titles start with, folded or not) and cut into rows of as many cards as fit, each change set against the rows before so that only the rows it touches change. |
| `AppCatalogue` | The launcher's search over the desktop entries: what each is searched by (name, generic name, keywords, id, comment), read once and again only when the entry changes, ranked word by word with the launches counted; a scan that brings many entries in is put in order once. |
| `LauncherModel` | The launcher's rows: the sums and conversions QML works out, the apps from the catalogue, then windows, files and the web, changed in place a keystroke at a time (rows moved, put in, taken out) so the list keeps its delegates. |
| `CellSheet` | A spreadsheet: its cells, their formulas worked out a slice at a time, undo, and the CSV file it is of, read on a worker thread; an Excel file to look at, and to export to. |
| `CellGrid` | A `CellSheet`'s cells in view, with the column letters, the row numbers and what is picked, drawn as one picture. |
| `MapView` | A map of a tile server's pictures: what is in view and one ring round it asked for, two at a time, kept on the disk as long as the server says, put in the scheme's colours on a worker thread and drawn. It asks for nothing while `live` is off. |
| `VideoFacts` | What a video file is, read with `ffprobe`: its length, size as shown, frame rate and whether it is steady, HDR, sound. |
| `VideoExport` | TRIM VIDEO's save: works out the ffmpeg run of an edit (`videoplan.cpp`: a copy, or one filter graph that cuts, crops, speeds and joins), runs it with its progress, and gives the finished file its name, over nothing. |
| `DiffModel` | The channel check's rows: `git diff` of two paths, or of a file against a revision, read, paired line to line and marked word by word on a worker thread, both the side-by-side and the unified layout, with change-to-change steps and a strip of where the changes are. |
| `Telemetry` | Network throughput (physical interfaces), disk use per volume, and GPU load, VRAM and temperature from sysfs (AMD), `nvidia-smi`, or `crit-gpu-sampler` (Intel xe, with `CAP_PERFMON`), without waking a suspended GPU. |

## Credits

- The core, ring, trefoil and fuel rod art and the colour scheme are from the
  [Criticality boot theme](https://github.com/taksyon/criticality-boot-theme).
- The layout and drawer design are after
  [Caelestia](https://github.com/caelestia-dots/shell). No code is copied.
- The editor's docs for a word are excerpts of Qt's documentation (GFDL
  1.3), TypeScript's library declarations (Apache 2.0), the Rust
  standard library's (MIT or Apache 2.0) and .NET's reference (MIT): see
  [assets/docs](../assets/docs/README.md).

## License

GNU General Public License v3.0 only (GPL-3.0-only). See [LICENSE](../LICENSE).
