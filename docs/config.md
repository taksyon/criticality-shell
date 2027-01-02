<!-- docs/config.md -->
<!-- The tables between the "keys" marks are made from config/Config.qml
by tools/check-settings.py --write: change the comment over a setting
there, not its row here. The rest of the page is written by hand. -->
# shell.json reference

Criticality Shell reads its settings from `$XDG_CONFIG_HOME/criticality/shell.json`
(usually `~/.config/criticality/shell.json`). Set `$CRITICALITY_CONFIG` to use
another file.

- **Every key is optional.** Anything you leave out keeps the default listed
  here, so a file holding only the keys you change is enough.
- **Edits apply live.** The shell watches the file and reloads it when it
  changes, with no restart. A key taken out of the file goes back to its
  default the same way, and so does every key when the file is taken
  away. A file that is empty or isn't JSON (one half written, say)
  changes nothing until it is whole again.
- **Sections nest.** A key written `bar.clock.showSeconds` here goes in the
  file as `{ "bar": { "clock": { "showSeconds": false } } }`.
- **Commands are lists.** Settings that run a program take the program and
  its arguments as separate strings, as in `["systemctl", "suspend"]`. There
  is no shell in between, so wrap shell syntax in `["sh", "-c", "..."]`.
- **One file, several machines.** [`hosts`](#hosts) gives a machine keys of
  its own, laid over the rest of the file when the shell runs there.

The sections:

- [appearance](#appearance): fonts, colours, animation
- [closeEffect](#closeeffect): the SCRAM window close (a Hyprland plugin)
- [windows](#windows): how windows take and lose focus (a Hyprland plugin)
- [scroll](#scroll): two-finger touchpad scrolling in the shell's lists
- [nightLight](#nightlight): the screen warmed for the evening
- [border](#border): the frame around the screen
- [bar](#bar): the left bar and what's on it
- [plant](#plant): the system readings behind the reactor gauges
- [session](#session): power and session commands
- [dashboard](#dashboard): the panel from the top edge
- [osd](#osd): the level gauges from the right edge
- [launcher](#launcher): the app launcher from the bottom edge
- [fuelmap](#fuelmap): the line of workspaces, zoomed out to
- [drives](#drives): removable drives (the bar's drive lamp)
- [polkit](#polkit): the polkit authentication agent
- [lock](#lock): the lock screen
- [idle](#idle): dim, lock, screens off and sleep when nobody is there
- [displays](#displays): the displays window
- [tablet](#tablet): a convertible's tablet mode and auto-rotate
- [touch](#touch): palm rejection on a touchscreen
- [screenshot](#screenshot): the screenshot tool and preview
- [controls](#controls): the control panel, in a hot corner
- [apps](#apps): the apparatus rack, the shell's own apps, in a hot corner
- [updates](#updates): NixOS update status (the bar's updates lamp) and the plant room
- [recording](#recording): screen recordings
- [notifications](#notifications): the notification daemon, popups and event log
- [calculator](#calculator): the keypad from the right edge
- [handover](#handover): the shift handover's plate at login
- [assistant](#assistant): Claude on a plate from the right edge
- [timer](#timer): the timer and stopwatch from the right edge
- [terminal](#terminal): the terminal tray under the dashboard
- [toasts](#toasts): short status messages from the bottom edge
- [battery](#battery): low-battery warnings and what happens at critical
- [emoji](#emoji): the emoji picker
- [tools](#tools): the tool rack and its clipboard history
- [osk](#osk): the on-screen keyboard
- [sounds](#sounds): panel sounds and their volume
- [wallpaper](#wallpaper): the wallpaper
- [logging](#logging): the shell's log file
- [alarms](#alarms): the annunciator board and what trips it

## appearance

<!-- keys appearance -->
| Key | Default | What it does |
|---|---|---|
| `scheme` | `"dark"` | The colour scheme: `"dark"`, `"light"`, `"dark-grey"` (gunmetal plates and chrome edges, lit like a hot cell: Corium, Yellowcake, Cherenkov, Tritium), `"light-grey"` (agate-grey cabinets with radiochemistry-lab legends: Trefoil magenta, Sodium-fire orange, Heavy water, Trinitite), `"dark-high-contrast"` and `"light-high-contrast"` (black or white plates, 7:1 lamps), `"dark-sanrio"` and `"light-sanrio"` (plum-black or strawberry-milk plates, lamps in bow pink, custard, cloud blue and mint), the eight of the shell's own; a well-known editor theme under its own name: `"tokyo-night"` and `"tokyo-night-day"`, `"github-dark"` and `"github-light"`, `"one-dark"` and `"one-light"`, `"gruvbox-dark"` and `"gruvbox-light"`, `"catppuccin-mocha"` and `"catppuccin-latte"` (see the manual's Colours for how their colours are placed); or a file of your own. A file can be a Caelestia `scheme.json` (for example `~/.local/state/caelestia/scheme.json`, and the shell recolours itself whenever you switch schemes there) or a `name hex` list in the format of `assets/scheme/criticality-dark.txt`. The scheme editor (the settings window's Appearance › Colours page) saves schemes of that kind to `$XDG_CONFIG_HOME/criticality/schemes/`. The launcher's `:scheme` switches too, and lists the ones saved there; a scheme picked there wins over this one until you pick another. |
| `look` | `"reactor"` | The shell's look: `"reactor"`, the control room it was drawn as, or `"plain"`: modern and quiet, with rounded corners, a sans face and everyday names, and the same controls in the same colour scheme. Changes at once. The plain look is unfinished: only the control panel follows it yet, and the rest of the shell stays as it is. It is set in `sansFont` if you have chosen one, else in the system's own sans. |
| `font` | `"Hack Nerd Font Propo"` | The main font. Every label, readout and number uses it. A font with digits of one width keeps the readouts from jumping as they change. Any installed font works, such as `"JetBrains Mono"`. |
| `sansFont` | `"Hack Nerd Font Propo"` | The font for app names in the launcher. |
| `fontScale` | `1` | Multiplies every text size. `1.15` makes text 15% larger. From `0.85` to `1.1` only the text changes size; beyond that the whole shell (bar, frame, panels, icons) grows or shrinks in step with it, as far as its largest panels still fit the smallest screen connected. Sizes are in logical pixels, so they already follow your monitor scale; `bar.width`, `border.thickness` and `border.rounding` are sizes at a scale of 1. |
| `iconFont` | `"Material Symbols Sharp"` | The icon font. The shell names icons by their Material Symbols names, so another font only works if it has the same names: `"Material Symbols Rounded"` and `"Material Symbols Outlined"` are the other two styles. |
| `animationSpeed` | `1` | Multiplies every animation's duration. `0.5` makes animations twice as fast, `2` twice as slow, and `0` turns animation off. |
| `transparency` | `0` | See-through panels, in every scheme. `0` is solid; `0.3` lets 30% of what's behind show through the frame, the bar, the drawers, popouts and menus, and the panels on them (at most `0.9`). Display windows (clocks, counters, chart traces) and instrument faces stay solid, so readouts stay legible. Hyprland blurs what shows through unless `blur` is off. |
| `blur` | `true` | While `transparency` is above `0`, Hyprland blurs what shows through the shell (frosted glass). The shell sets the layer rule itself over `hyprctl eval`, and again after each config reload, so this needs Hyprland's Lua config (0.57+). Blur costs GPU time; `false` leaves the panels clear. With a `hyprland.conf`, it does nothing: add `layerrule = blur, criticality-shell` and `layerrule = ignorealpha 0.05, criticality-shell` yourself. |
| `windowBorders` | `false` | Hyprland's window borders in the colour of the frame's line (the scheme's `surface1`): the focused window's border a brighter shade of it and the others in the line colour itself. Group borders follow; shadows are left as your config has them. It follows the scheme as it changes. Set over `hyprctl eval` like `blur`, and again after each config reload, so it needs Hyprland's Lua config; turning it off reloads Hyprland's config to put your own colours back. |
| `animateCore` | `true` | Spins the reactor core and its rings, in the bar and on larger views of the core. `false` holds them still. The dashboard's core has a key of its own, `dashboard.spinCore`. |
| `ambientFps` | `20` | The most frames per second for motion that never stops: the bar's core and the battery's charging sweep. Both are drawn in small windows of their own over the bar, so a frame redraws those few pixels and not the whole screen; even so this motion accounts for most of the shell's CPU use at idle. The rate follows the load: 5 a second while the machine idles and the core's rings only creep, up to this figure as they speed up (and while the battery's charging sweep runs). The live wallpaper (`wallpaper.live`) moves at this figure whatever the load: the whole screen behind your windows is then drawn this many times a second. `0` holds all of it still. The lock screen moves at this figure while somebody is at it, and one step a second while it is left alone. Larger views of the core (dashboard, core monitor) turn at 30 a second while they are open. |

<!-- /keys -->

## closeEffect

The SCRAM close: a closing window loses its picture like a monitor whose
feed is cut. It tears, snows and splits under a lit SCRAM plate, folds to a
bright line, the line to a dot that cools, and only then does the window
go. Drawn by the shell's Hyprland plugin (`hyprland-plugin/`), which the
Home Manager module builds and `criticality.lua` loads
(`programs.criticality-shell.hyprland.plugin.enable`); these keys reach it
over `hyprctl eval`, and again after each config reload. Without the plugin
(or with a `hyprland.conf`) they do nothing and windows close as before.
See [the manual](manual.md#scram-close) for which closes it plays on.

<!-- keys closeEffect -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false`: windows close as usual even with the plugin loaded. |
| `duration` | `650` | The burst in ms, from the first tear to the dot, before the window really closes. Multiplied by `appearance.animationSpeed`; at speed `0` windows close plainly. |
| `intensity` | `1` | How hard the picture breaks up, from `0` (it only folds away) to `3`. |
| `collapse` | `true` | The tube powers off at the end: the picture folds to a line, the line to a dot that cools while the window goes. `false`: the torn picture fades out instead. |
| `caption` | `"SCRAM"` | The annunciator plate lit over the picture until the tube folds. `""` for none. |
| `flash` | `true` | The plate flashes; `false` burns it steady. |
| `sound` | `"glitch"` | Played as an effect starts, a name from `assets/sounds` (or your own sounds directory). `""` for none. The window panel's CLOSE key then skips its own click. |
| `themed` | `true` | The scheme's colours: the phosphor in `tertiary` (amber), the split fringes in `red` and `teal`, a `red` plate lettered in `onPrimary`, and the dead screen in `background` (drawn only if you turn on the plugin's `backdrop_alpha`; by default nothing is drawn round the folding window). They follow the scheme as it changes. `false` leaves the plugin's own (or what your Hyprland config sets). |

<!-- /keys -->

## windows

How the shell's own windows are laid out, how windows take and lose
focus where Hyprland's own settings leave a gap, and windows of other
shapes than a rectangle.
`tile` is a window rule the shell makes itself over `hyprctl eval`, as it
starts and again after each config reload: it needs Hyprland's Lua config
and not the plugin ([the manual](manual.md#hyprland)).
The rest is done by the shell's Hyprland plugin, the same one as the
[SCRAM close](#closeeffect): these keys reach it over `hyprctl eval`, and
again after each config reload. Without the plugin (or with a
`hyprland.conf`) they do nothing.

<!-- keys windows -->
| Key | Default | What it does |
|---|---|---|
| `unfocusOnLeave` | `true` | A focused floating window loses keyboard focus, and shows as inactive, when the pointer leaves it for the bare desktop (the wallpaper, or no surface). Coming back over it focuses it again. Only a pointer that was over the window and then left counts: a window focused from the keyboard, the switcher, or by opening while the pointer was out on the desktop keeps focus until the pointer has been in and out, and a pointer that doesn't move never unfocuses. Passing over the bar, the frame or a popout on the way is not leaving, and moving onto another window is Hyprland's own follow-mouse. Never while a button is held, a window is dragged, a menu is open or the window is fullscreen, and not from touch. Needs Hyprland's `input:follow_mouse` at `1` (its default). `false`: focus stays until another window takes it. |
| `comeBack` | `true` | The shell's app windows that are open when the shell restarts (its restart key, a rebuild, a crash) are open again once it is back: where they were, tiled or floating as they were, showing what they showed. Not after a new login, and not one you closed. `false`: only the assistant's comes back. |
| `tile` | `true` | The shell's app windows (files, the editor, the assistant, the shift log and the rest) take a tile in Hyprland's layout as they open. `false`: they float instead, centred, at the size they ask for or the size you last gave them. Changed, the ones open now are tiled or floated to match. The darkroom, the file picker and the settings always float. Needs Hyprland's Lua config with the shell's `setup()`; with hyprland.conf, write the window rule for class `org.quickshell` yourself. |
| `standIns` | `true` | When the shell restarts (its key, `crit-shell-restart`, a rebuild), a stand-in with its picture holds the place of each app window that was open until the new shell has opened it again, so nothing beside it moves. `false`: the windows beside them grow into the gap and shrink back. Needs Hyprland's Lua config. |
| `holdTextOnResize` | `false` | While a heavy window (the editor, the assistant, the shift log, the grapher) is being resized, its text (the grapher's paper) keeps the size it had and is laid out again once, a moment after the size stops changing, instead of on every step the compositor sends; a picture of it as it was fades into the new. With animations off nothing is held. The keys, panels and frame still follow the drag; text grown past the edge is cut until you let go. `false`: the text follows every step. |
| `vimFields` | `false` | Vim's basic keys in every text field of the shell's windows and panels (the settings' fields, the shift log's boxes, the assistant's box, search lines) but the passwords: a field starts in insert mode, as it is without them, and Escape goes to normal mode (`h j k l w b e 0 ^ $ gg G`, `i a I A o O`, `x X D C s S`, `d c y` with a motion or doubled, `p P`, `u` and Ctrl+R, `v V`, counts); Escape again does what it did before. The mode shows in the field's corner. The editor has its own (`editor.vim`), and the launcher's (`launcher.vimKeys`) stand in for these while they are on. See [the manual](manual.md#vim-keys-in-text-fields). |
| `keepAlive` | `60` | How long an app of the shell that runs as a process of its own stays loaded once its window is closed, in minutes, so that it opens again at once: then it ends, and its memory with it. Never while it has unsaved work. `0` ends it as its window closes, `-1` never does. (Today that is the text editor, with `editor.ownProcess` on.) |
| `shapes.enabled` | `true` | Windows given a shape (`require("criticality").shaped_rule(...)`, a `hyprshapes` window rule, or `hl.plugin.hyprshapes.set`) have it, as their border and pointer area: [the manual](manual.md#window-shapes). It is for windows that draw themselves in that shape; a window's picture is never cut. `false`: every window is a rectangle again, at once. |
| `shapes.border` | `true` | A border along a shaped window's outline, `general:border_size` wide in Hyprland's border colours (the frame's line colour with `appearance.windowBorders`), and its shadow while Hyprland's `decoration:shadow:enabled` is on. `false`: no outline (the window has no border at all, since Hyprland's own is hidden for it). |
| `shapes.passThrough` | `false` | The pointer goes through the empty parts of a shaped window to what is underneath: hover, clicks, scrolling, touch and focus-follows-mouse reach the window or desktop below. Not while a button is held (it stays with the window it was pressed on), nor for where a dragged window is dropped (the shaped window's whole box counts). Sent again after every config reload; until then the empty parts take the pointer as a rectangle's would. With `unfocusOnLeave`, the pointer in an empty part of the focused window's own shape hasn't left it: the window keeps focus until the pointer leaves its box. |
| `shapes.darkroom` | `true` | The screenshot preview is the shape of its plate and trays (its input and visible regions follow them as they slide): with `passThrough`, the clear room round them doesn't take the pointer, and blur stays behind the plates. `false`: the whole window is its box again, and nothing is blurred behind it. |
| `shapes.darkroomBorder` | `false` | The darkroom's plates and trays get the outline too: the border and shadow along their exact edges (the plate's cut corners, the trays' gussets, cut ends and notches), following the trays as they slide. With `darkroom` and `border`. `false`: the plates keep only their own lines. The settings window's tablet and its panels go by it too. |
| `shapes.plates` | `true` | The shell's windows drawn as one cut-corner plate (the archive, the checksum, converter, QR code, regex, scratch pad and trimmers), and the settings' tablet, are that shape: see-through round it, with the border, shadow and pointer area along its cut corners. `false`: they are drawn on their rectangle, as without the plugin. |
| `shapes.tiled` | `true` | Shaped windows keep their shape in a tile too (hyprshapes' `on_tiled`), as the shell's own windows take a tile while `windows.tile` is on; your own `shaped_rule` windows as well, since it is one option for all. `false`: a tiled window is a rectangle, and only floating ones are shaped. |

<!-- /keys -->

## scroll

How far two fingers on the touchpad move a list in the shell: the
launcher, the settings window, the logs, the alarm history and the rest.
Hyprland scales a touchpad's scrolling before any program sees it, by
`input:touchpad:scroll_factor` on the shell's panels and by the
`scroll_touchpad` of the window rules that match on its windows. Those are
usually tuned for apps (a browser moves a long way per pixel), and turned
down they left the shell crawling. The shell reads them from Hyprland, at
the start and after each config reload, and divides them back out.
`crit-shell ipc call scroll status` shows what it read. A mouse wheel keeps
its own steps.

<!-- keys scroll -->
| Key | Default | What it does |
|---|---|---|
| `speed` | `1` | How far a list moves for how far the fingers go: `1` is as far, `1.5` half as far again. |
| `followHyprland` | `true` | Divide out Hyprland's scroll factors, so the shell keeps its own speed whatever they are set to for the apps. `false` takes the scroll as Hyprland sends it. |
| `coast` | `true` | A list carries on when the fingers lift, as fast as they were going, slowing to a stop. Fingers back on the pad catch it. |
| `accel` | `1` | Fast fingers move a list further than they travel, and more with each flick that follows another the same way; slow ones move it exactly as far, as before. `1` is up to two and a half times for a fast stroke, `0` none, `3` the most. |

<!-- /keys -->

## nightLight

The screen warms toward `night` in the evening and back to `day` in the
morning, by Hyprland's colour transform (the shell runs `hyprsunset` while
it's on and sets it over `hyprctl hyprsunset`; the screen goes back to
neutral when the shell stops). By default it follows the sun where the
[weather](#dashboardweather) is for, so it moves with the seasons. The
control panel holds it ON or OFF until the sun next rises or sets, and its
rod sets the night's warmth. See [Night light](../README.md#night-light).
Don't run gammastep, wlsunset or redshift alongside it: the screen would
be warmed twice.

<!-- keys nightLight -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves the screen's colour alone. Needs Hyprland. |
| `night` | `3400` | The night's colour temperature, in K; lower is warmer (2700 is very warm). The control panel's rod moves it too, and the rod's setting is kept until this changes. |
| `day` | `6500` | The day's, in K. `6500` is neutral. |
| `schedule` | `"sun"` | `"sun"`: by sunrise and sunset where you are. Or fixed times, `"21:00-07:00"`: warm between them, with half-hour ramps outside them. |
| `evening` | `150` | Minutes before sunset the warming starts. The morning ramp ends as long after sunrise. |
| `dusk` | `30` | Minutes after sunset it is fully warm. The morning ramp starts as long before sunrise. |

<!-- /keys -->

## border

The frame drawn around the edges of every screen.

<!-- keys border -->
| Key | Default | What it does |
|---|---|---|
| `thickness` | `8` | Width of the frame, in px. |
| `rounding` | `14` | Radius of the inner corners, and of the curved gusset where a panel meets the frame, in px. |
| `brackets` | `true` | Corner brackets with a red pip, as on the boot screens. |
| `tools` | `"slots"` | How the tools in the frame (event log, assistant, level gauges, calculator, timer, checklist, and the launcher's slot) show themselves. `"slots"`: a lit slot for each, shining softly at rest. `"dark"`: the same slots unlit at rest; the pointer resting against an edge wakes the slots in it, and a slot lights by itself only when it wants looking at (a timer ringing, a critical notification, Claude waiting for leave). `"bay"`: no slots; one service bay at mid-height of the tool edge, marked by two seam ticks, puts out a rail of labelled keys with their readouts, and only a tool that wants looking at shows in the frame. See [Frame tools](manual.md#frame-tools). |
| `toolsDwell` | `180` | How long the pointer rests against an edge before `"dark"` wakes its slots or the `"bay"` puts its rail out, in ms. |
| `toolsRelease` | `false` | On a touchpad, run a finger to the `"bay"`'s rail and on to a key: the key it is lifted from opens, with no tap. The pad is read for this while the rail is out, which takes the `input` group. `false`: a key is tapped or clicked. Off until it has been tried with a real finger. |
| `toolsOrder` | `["log", "assistant", "levels", "calc", "timer", "checklist"]` | The tools in the frame, in the order they stand in: down the service bay's rail, and the calculator's, timer's and checklist's slots under the gauges with `"slots"` and `"dark"` (the event log, the assistant and the gauges keep their places there). The names are `"log"`, `"assistant"`, `"levels"`, `"calc"`, `"timer"` and `"checklist"`; a name the shell does not know is passed over, and a tool not named here (one the shell gains later, or one you left out of the list) stands after those that are, so nothing goes missing by an old list. To take one out, name it in `toolsHidden`. EDIT RAIL (a right click on the rail) writes both. |
| `toolsHidden` | `[]` | Tools left out of the frame, by the same names: no key on the rail and no slot. They still open by their shortcuts and IPC calls, and the gauges still come out as the volume changes. |

<!-- /keys -->

## bar

The bar down the left (or right) side of the screen.

<!-- keys bar -->
| Key | Default | What it does |
|---|---|---|
| `persistent` | `true` | `true` keeps the bar out and reserves space for it. `false` hides it to a thin strip that slides out when the pointer touches its edge. On a top or bottom edge the stretch where the dashboard or the launcher comes out brings that alone. |
| `width` | `52` | Width of the bar, in px. The smallest allowed is 40. From about 90 the status lamps sit two abreast and tray icons side by side. Up a side the bar's pocket is a channel 32 px deep, whatever the width, cut at 45° in two steps with a ledge between, a fainter lip line inside the bar along it and a vent grille across its floor (on the bar beside it instead where the `activeWindow` name stands in the channel, from about 90). |
| `side` | `"left"` | The edge of the screen the bar stands on: `"left"`, `"right"`, `"top"` or `"bottom"`. Popouts come out of the bar, dropping down from a top bar and rising from a bottom one. The drawers on the bar's edge come out from under it as they would from the frame: the gauges, log, calculator and timer on the right (out of the left frame instead when the bar itself is on the right, the gauges over the log); the dashboard at the top. Standing up a bar on the right, the window's name reads downwards. The bar has a pocket cut in it where the `spacer` lies, its edge stepping in and back out (along the top or bottom as far as the frame): the dashboard comes down out of it under a top bar (rest the pointer on the screen's top edge there) and the launcher up out of it over a bottom one (its slot is in the bottom frame there). With no room for a pocket that drawer has no hover strip or slot. The control panel and apparatus rack live in hot corners away from the bar (see `controls`, `apps`). Dragging the bar off its edge and dropping it on another sets this. |
| `height` | `44` | Height of a top or bottom bar, in px (40 at the least). Its entries run left to right. The pocket's cut, in two steps with a ledge between, stands at 45° up to 44 and steepens as the bar thickens, square at 120 (the settings window's widest) and beyond. |
| `sideSizes` | `{"left": 0, "right": 0, "top": 0, "bottom": 0}` | The size the bar stood at when it was last on each edge: its width on the left or right, its height along the top or bottom. The shell keeps these as the bar moves: on going back to an edge it takes that edge's size again (into `width` or `height`), unless the size was changed along with the side. 0: never on that edge yet, so `width` or `height` stands as it is. |
| `clickToOpen` | `false` | `true`: the entries open their panels on a click only, never on hover, as on a wide bar. A lamp's own click (mute, the radio, the event log) moves to the middle or right button. |
| `entries` | `["logo", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"]` | What the bar shows, from top to bottom. Leave an entry out to remove it. Up a side, `"logo"` right before `"workspaces"` stands right after it. See the table after this one. |
| `excludedScreens` | `[]` | Outputs that get no bar, by name, such as `"HDMI-A-1"`. `hyprctl monitors` lists the names. |
| `screens` | `{}` | A screen's own bar, by output name: `{ "HDMI-A-1": { "entries": ["workspaces", "spacer", "clock"], "side": "bottom", "height": 60 } }`. `entries` gives that screen a list of its own in place of `entries` above; `side`, `width` and `height` give it an edge and a size of its own in place of the three above. Each is optional, and a screen not named, or a key it does not hold, goes by everyone's. The sizes kept for each edge (`sideSizes`) are everyone's bar's alone. The rest of the bar is the same on every screen. EDIT BAR in the bar's menu writes this (OWN LIST on its ENTRIES leaf, THIS SCREEN ONLY on its BAR leaf), and so does dragging the bar of such a screen to another edge. Screens go by output name, so with one `shell.json` on several machines two screens of one name (two laptops' `eDP-1`) share an entry, unless it is written under `hosts.<name>.bar.screens`. |
| `profiles` | `{}` | Named layouts of the bar, each a copy of some of the keys of `bar`, written as they are here: `{ "docked": { "outputs": ["DP-1"], "side": "left", "width": 90, "entries": ["logo", "workspaces", "spacer", "clock"], "status": { "battery": false } } }`. Putting a profile on the bar copies the keys it holds over the bar's own and leaves the rest; PROFILE on the EDIT BAR page of the bar's menu saves, picks, renames and removes them (saved there, one holds `side`, `width`, `height`, `persistent`, `entries`, `screens` and `status`), and `crit-shell ipc call bar profile <name>` picks one. `outputs` is optional: the profile is put on by itself when every output it names is connected (the connector, `"DP-1"`, or what `hyprctl monitors` calls the monitor's `description`); of several such, the one that names the most, then the first by name. With no `outputs` anywhere nothing switches by itself. See [Bar profiles](manual.md#bar-profiles). |
| `profile` | `""` | The profile last put on the bar, `""` for none. The shell writes this; the bar can have been changed since. |

<!-- /keys -->

Bar entries:

| Entry | What it is |
|---|---|
| `logo` | The reactor core, which spins faster as CPU load rises. Hover for the core monitor. |
| `workspaces` | One cell per workspace, plus cells for special workspaces. |
| `launcher` | Not in the default list. Up a side bar, where the core `logo` goes (it moves to this place). The launcher has no key on the bar: its slot is in the frame, or in the pocket of a bottom bar. (`dashboard`, a key that once was, is passed over.) |
| `activeWindow` | The focused app's name, reading up the bar right under the entry before it (downwards on a bar on the right). On a wide bar, stood up in the pocket's channel (the `spacer`), across the middle of its floor, instead. On a top or bottom bar, lying flat in the pocket like a tab, centred on it between the frame and the bar's edge (after the entry before it, where the bar has no room for a pocket). In the pocket its panel opens on a click. |
| `spacer` | Pushes everything after it to the bottom (or the right). The bar's pocket is cut where it lies. |
| `tray` | System tray icons. |
| `status` | Status lamps (alarms, lock keys, audio, network, Bluetooth, keyboard layout) and the battery. |
| `clock` | The time and date. |
| `power` | The SCRAM button, which opens the power and session panel. |
| `output` | Not in the default list. A small wattmeter: the power the machine draws, shown as the plant's output in MWe (1 W reads as 1 MWe). The battery's panel has the same reading, so this is for a machine with no battery lamp. Hover for that panel. Hidden where there is nothing to read. |

### bar.workspaces

<!-- keys bar.workspaces -->
| Key | Default | What it does |
|---|---|---|
| `shown` | `6` | How many workspace cells show at a time. Past that, the cells move in groups: 1 to 6, then 7 to 12, and so on. |
| `showEmpty` | `true` | Show cells for empty workspaces within the group. `false` shows only workspaces that exist. |
| `perMonitor` | `false` | Show only the workspaces on this bar's monitor. |
| `windowPips` | `true` | A pip under the number for each window on the workspace, up to 3. |
| `specials` | `true` | Give special workspaces (scratchpads) cells of their own under the normal ones. They are coloured yellow, blue and green in turn. |
| `spareSpecial` | `true` | Add one empty **+** cell after the special workspaces. Clicking it opens a new special workspace, named `s1`, `s2` and so on. |
| `tuckSpecials` | `true` | Keep the special cells (and the **+**) in a drawer under the numbered cells, out of the way. It slides out while a special workspace is open and back in when you leave it. `false` shows them all the time. |
| `specialOrder` | `["special"]` | The order of special workspace cells. Names in this list come first, in this order. Then other names follow alphabetically, then `s1`, `s2` and so on. If a gesture or keybind cycles through special workspaces, give it the same order. |
| `specialSign` | `true` | While an empty special workspace is open, hang a sign in its colour in the middle of the screen and run a line in that colour round the inside of the frame, so the workspace showing through doesn't pass for the one you're on. Click the sign to close the special workspace. |

<!-- /keys -->

### bar.tray

<!-- keys bar.tray -->
| Key | Default | What it does |
|---|---|---|
| `hidden` | `[]` | Tray items to leave out. Each string is matched, in any case, against part of an item's id or title. `["blueman"]` hides Blueman's applet, whose menu the Bluetooth panel covers, while the applet keeps running. |

<!-- /keys -->

### bar.activeWindow

<!-- keys bar.activeWindow -->
| Key | Default | What it does |
|---|---|---|
| `maxLength` | `180` | The longest the app's name is drawn, in px; longer names are cut short. Up the usual bar this much bar is kept for it under the entry before it, whatever the name, so the pocket's cut after it stays put as the focus moves. On a wide bar, or a top or bottom one, it stands in the pocket, as long as the name up to this (and the pocket's floor). On a top or bottom bar with `title`, the name and title share three times this. |
| `title` | `false` | Show the window's title as well: after the app's name on a top or bottom bar, under it (stood up in the pocket with the name, where the channel is deep enough for both lines) on a wide one. `false` shows the name alone. |

<!-- /keys -->

### bar.status

Each key turns one status lamp on or off.

<!-- keys bar.status | What it shows -->
| Key | Default | What it shows |
|---|---|---|
| `alarms` | `true` | The master alarm lamp for the [annunciator board](#alarms). It flashes while an alarm waits to be acknowledged, and stays lit amber while acknowledged alarms stand. Hover for the board, click to pin it, right-click to acknowledge. Hidden when `alarms.enabled` is `false`. |
| `lockKeys` | `true` | Caps Lock and Num Lock. |
| `audio` | `true` | Output volume and mute. Click mutes the output. Right- or middle-click mutes the mic. Scroll sets the volume. |
| `microphone` | `true` | A mic-off mark on the audio lamp while the microphone is muted. |
| `kbLayout` | `false` | The keyboard layout. |
| `submap` | `true` | Lit with the name of Hyprland's submap (its first four letters) while one is in force: a key layer you have locked on in your Hyprland config. Dark and out of the way otherwise. Click lets go of the submap. |
| `network` | `true` | Network connection. |
| `vpn` | `true` | The VPN on the network lamp: a padlocked link while one is up (amber while it switches), flashing red when one dropped. Hover for the network panel. |
| `bluetooth` | `true` | Bluetooth. |
| `battery` | `true` | The battery, drawn as a control rod. It is hidden on machines without a battery. |
| `notifications` | `true` | Notifications: lit while some wait unread, flashing red for a critical one. Hover for the latest seven and a CLEAR ALL key, click for the event log, right-click to silence popups. Hidden when `notifications.enabled` is `false`. |
| `updates` | `true` | NixOS [update status](#updates): lit amber while a rebuild (or a restart for a new kernel) is pending. Hover for the flake's inputs and the REBUILD key, click to pin it, right-click to check again. Hidden off NixOS, and when `updates.enabled` is `false`. |
| `drives` | `true` | [Removable drives](#drives): shown while one is in, lit while one of its volumes is mounted, with the count. Hover for the panel (mount, unmount, unlock, open, eject), click to pin it, right-click to read the drives again. Hidden when `drives.enabled` is `false`. |
| `lamps` | `true` | Lamps lit by scripts (`crit-shell ipc call lamps set <key> <icon> <level> <text>`), one each, coloured by level and flashing for `error`. Hover for the list, right-click one to put it out. See [Lamps for your scripts](../README.md#lamps-for-your-scripts). |

<!-- /keys -->

### bar.clock

<!-- keys bar.clock -->
| Key | Default | What it does |
|---|---|---|
| `twentyFourHour` | `true` | 24-hour time. `false` uses 12-hour time. |
| `showSeconds` | `true` | Show seconds. |
| `showDate` | `true` | Show the date under the time. |

<!-- /keys -->

### bar.scroll

<!-- keys bar.scroll -->
| Key | Default | What it does |
|---|---|---|
| `workspaces` | `true` | Scrolling over the workspace cells, or in the corner of the screen beside them, switches workspace. A touchpad swipe moves one workspace. A mouse wheel moves one per notch. While a special workspace is open, scrolling steps through the special workspaces. |
| `volume` | `true` | Scrolling over the audio lamp sets the volume. |

<!-- /keys -->

## plant

The system readings behind the reactor gauges. The plant service samples CPU,
memory and temperature, and the bar, dashboard, core monitor and lock screen
all read from it.

<!-- keys plant -->
| Key | Default | What it does |
|---|---|---|
| `interval` | `2000` | Time between samples, in ms. A shorter interval updates the gauges more often, at the cost of a little more CPU. With the screens off, or locked and left alone, every fifth is taken. |
| `sensor` | `""` | The CPU temperature sensor. `""` picks one: a known CPU chip (`coretemp`, `k10temp` and the like) if there is one, otherwise a CPU thermal zone. To choose one yourself, give a hwmon chip and label such as `"coretemp/Package id 0"` or `"k10temp/Tctl"`, or the full path of a `temp*_input` file. |
| `tempWarn` | `0` | CPU temperature, in °C, at which the temperature gauges go red, the core SCRAMs (dims, with a red trefoil) and CORE OUTLET TEMP HI trips. `0` takes it from the sensor: 5 °C under its critical limit (hwmon `temp*_crit`, the point where the CPU throttles; 100 °C on most Intel laptop chips, so 95), or 85 if the sensor reports none. |
| `tempMax` | `105` | The top of the temperature gauges' scale, in °C. |
| `loadWarn` | `0.85` | CPU load, from 0 to 1, at which the load gauges and per-core rods turn to the warning colour. |
| `unitName` | `"UNIT 01"` | The name stencilled on the dashboard, core monitor and lock screen. |
| `channels` | `8` | How many processes the fuel channel panel lists, from 3 to 16. |
| `hosts` | `{}` | A machine's own settings, for one shell.json shared between several: a host name (as in `/etc/hostname`) to the keys of this section that differ there. Only `tempWarn` and `sensor` are read from it, as in `{ "yoga9i": { "tempWarn": 98 } }`. |

<!-- /keys -->

## session

The commands behind the power panel, which the `power` entry's SCRAM button
opens.

<!-- keys session -->
| Key | Default | What it does |
|---|---|---|
| `lock` | `["loginctl", "lock-session"]` | Locks the session when the built-in lock screen is off (`lock.enabled: false`). While it's on, the shell locks with its own screen and this command isn't used. |
| `logout` | `["sh", "-c", "if uwsm check is-active 2>/dev/null; then exec uwsm stop; elif [ \"$(hyprctl dispatch 'hl.dsp.exit()')\" != ok ]; then hyprctl dispatch exit; fi"]` | Logs out, back to the login screen: `uwsm stop` under uwsm, else Hyprland's exit dispatcher (Lua config, then the legacy one). Not `loginctl terminate-session`: that kills the display manager's helper too, and SDDM reads the kill as a failed login and leaves the screen black. |
| `suspend` | `["systemctl", "suspend"]` | Suspends. |
| `hibernate` | `["systemctl", "hibernate"]` | Hibernates. Empty (`[]`): this machine never does, and the power panel has no COLD STANDBY key; an empty battery counts down to suspending instead. |
| `reboot` | `["systemctl", "reboot"]` | Reboots. |
| `shutdown` | `["systemctl", "poweroff"]` | Powers off. |
| `holdMs` | `900` | How long, in ms, to hold a power panel button before it acts, so a stray click doesn't shut the machine down. The lock button never needs longer than 400 ms. |

<!-- /keys -->

## dashboard

The panel that lowers from the top edge, with overview, media, performance and
weather pages.

<!-- keys dashboard -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` removes the dashboard. |
| `showOnHover` | `true` | Lower it when the pointer touches the top edge of the screen (under a top bar, the top edge in the bar's pocket). With `false`, open it with a keybind (`crit-shell ipc call dashboard toggle`). |
| `swipeDistance` | `45` | How far a two-finger sideways swipe on the touchpad has to go to turn the page, in px of scrolling. Smaller turns pages sooner. |
| `spinCore` | `true` | Turns the core on the first page as the bar's turns, faster as the load rises, whatever `appearance.animateCore` says. It turns only while that page is on screen: it stops as the dashboard goes back up, on the other pages, with the screens off and while the session is locked. It turns in a small window of its own laid over the page, so only those few pixels are redrawn, and holds still while the plate or the pages move and while another panel lies over it. `false` holds it still, and so does `appearance.animationSpeed` `0`. |

<!-- /keys -->

### dashboard.weather

<!-- keys dashboard.weather -->
| Key | Default | What it does |
|---|---|---|
| `location` | `""` | Where the weather is for. `""` locates you by IP address (ip-api.com). It also takes coordinates as `"lat,lon"`, or a place name, which Open-Meteo's geocoder looks up. |
| `fahrenheit` | `false` | Weather temperatures in °F. The performance page stays in °C. |
| `refreshMinutes` | `20` | The most often weather is fetched, in minutes, while the dashboard is in use. The smallest allowed is 5. Nothing is fetched until the dashboard first opens. |

<!-- /keys -->

### dashboard.media

The media page's tape deck and its sources (MPRIS players). A name in these
lists matches any part of a player's name, desktop entry or D-Bus name, case
ignored.

<!-- keys dashboard.media -->
| Key | Default | What it does |
|---|---|---|
| `preferred` | `[]` | Players in order of preference, as `["cider", "spotify"]`. Until you pick a source on the deck (the pick is kept across restarts), the first of these that is playing takes the deck, else the first running. |
| `apps` | `[]` | The music apps the SOURCE list offers to start when they aren't running, by desktop entry id or name. `[]` finds them: apps in the Music category, audio players that aren't video players, and the usual names (Cider, Spotify, Tidal, Strawberry, Rhythmbox, ...). |
| `hidden` | `[]` | Players left off the deck altogether, as `["chromium"]` for a browser's tabs. |
| `workspace` | `"music"` | The special workspace a music app opens on when the SOURCE list starts it (Hyprland): it comes up there without taking a tile on the workspace you are on, and without the view going to it. Its cell on the bar (MU) or `togglespecialworkspace music` shows it. `""` starts the app on the current workspace. An app that was already running stays where it is. Once the app's window is up it is moved there if it came up elsewhere (a wrapper, a hand-over to another process), and the view goes to it. |
| `ciderToken` | `"~/.config/criticality/cider-token"` | A file holding a Cider app token and nothing else, for the deck's playlist key when Cider is the source. The file is optional: without it the shell uses the first token Cider itself holds in its settings (`~/.config/sh.cider.genten/spa-config.yml`), so making one in Cider is enough (Settings > Connectivity > Manage External Application Access, with the library and playback scopes). Players with the standard MPRIS playlists interface need no token. Keep such a file out of any repository. |
| `lyrics` | `true` | Lyrics under the deck's cover art, when the source gives any: a player's own (the MPRIS field `xesam:asText`, plain text or LRC), applesauce's, or what `crit-shell ipc call lyrics set` was given. Lines with times follow the singing. `false` leaves the window out and asks nothing of any source. |
| `applesaucePort` | `10767` | The port of applesauce's control API (`port` in `~/.config/applesauce/config.toml`). With applesauce on the deck and the deck in view it is asked for the track's lyrics with the time of each word, and for what the favourite, library and autoplay keys show and do. It wants no token. |

<!-- /keys -->

## osd

The level gauges (volume, and brightness: a backlight or DDC/CI monitors) that slide
out of the right side of the frame when a level changes.

<!-- keys osd -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` removes the gauges. |
| `showOnHover` | `true` | Bring the gauges out when the pointer rests on the right edge of the screen for a moment (about a third of a second). |
| `hideDelay` | `900` | How long, in ms, the gauges stay out after the last change. |
| `brightness` | `true` | A gauge for screen brightness: the backlight's or, on a machine with none, the monitors' that take it over DDC/CI, all of them together. |
| `backlight` | `""` | Which device under `/sys/class/backlight` to read. `""` takes the first one. |

<!-- /keys -->

## launcher

The app launcher, which rises from the bottom edge (out of the bar's
pocket over a bottom bar). Its APPARATUS tab holds the apparatus rack's keys (`apps`).

<!-- keys launcher -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` removes the launcher. |
| `handle` | `true` | A lit slot in the bottom frame. Click it to open the launcher, or drag it up to pull the launcher out by hand. With `false`, open it with a keybind (`crit-shell ipc call launcher toggle`). Over a bottom bar it is in the bar's pocket (none with no room for a pocket, nor the `showOnHover` strip). |
| `showOnHover` | `false` | Brings the launcher up when the pointer touches its slot in the bottom frame (the edge from one of the slot's end stops to the other, no wider). It goes again when the pointer leaves the slot and the launcher, unless you've typed in it or clicked the slot; then it stays until Escape or a click elsewhere. Works with or without `handle` (without, the same stretch of the edge, unmarked). |
| `shown` | `7` | How many rows of apps show before the list scrolls. |
| `width` | `640` | How wide the launcher is, in px. Like every size, it's scaled with the shell (`appearance.fontScale`). |
| `terminal` | `["xdg-terminal-exec"]` | The terminal that runs apps marked `Terminal=true`. The app's command is appended. |
| `prefix` | `[]` | A command put in front of every launch. `["app2unit", "--"]` or `["uwsm", "app", "--"]` give each app its own systemd unit instead of running it under the shell's process. |
| `vimKeys` | `false` | Vim keys. Escape goes to normal mode instead of closing (Escape again closes): `j` goes down into the results and `k` back up, past the first onto the search line; `gg`/`G` the first and last; `h l w b e 0 ^ $` move and `x X D C s S dd cc dw cw` edit the line, `u` undoes, and counts work (`3j`). `i a I A` type again, `/` starts a new search, `:` a command. Enter launches in either mode; the mode shows in the corner, as in Vim. Down in a command's results, `h` and `l` step left and right through the wallpapers, and in the lists of commands and schemes `l` chooses the row, as Enter does. |
| `nixpkgs` | `""` | The flake `:nix` searches, as `"nixpkgs"` or `"github:NixOS/nixpkgs/nixos-unstable"`. `""` is the nixpkgs pinned by the flake `updates` watches, which is already fetched (and quick after the first search), else the registry's `nixpkgs`. |
| `files` | `true` | Search your files as well, from the third letter typed: plocate's database where it can be read, else fd. Only under your home, and not in hidden folders unless a word you typed is in the folder's name. |
| `currency` | `true` | Convert currencies too (`20 usd in eur`, `$20 to gbp`), at the European Central Bank's reference rates. They are fetched from frankfurter.app (no account) the first time a conversion asks for them, and kept for a day. With `false` nothing is fetched. |
| `webSearch` | `"https://duckduckgo.com/?q={}"` | The last row of every search: the words, searched on the web. `{}` is where they go. `""` leaves the row off. |
| `passwords` | `""` | The password manager `:pass` looks in: `"rbw"` (Bitwarden), `"pass"`, `"gopass"` or `"op"` (1Password's CLI). `""` takes the first of those installed. |
| `clearAfter` | `45` | Seconds before a password or code that `:pass` copied is cleared from the clipboard, unless something else was copied since. `0` leaves it there. |

<!-- /keys -->

## fuelmap

The fuel map: the line of workspaces, zoomed out to. A four-finger swipe up
on the touchpad draws it out of the screen as the fingers go up (Hyprland's
gestures write the swipe to `$XDG_RUNTIME_DIR/criticality-fuelmap`); carry
on sideways to run along the line, and let go to go to the workspace
picked (run back to the one you were on to change nothing).
`crit-shell ipc call fuelmap toggle` (or `open`, `close`) opens it from a
key.

<!-- keys fuelmap -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves the fuel map shut, whatever asks for it. |
| `swipeDistance` | `110` | How far the fingers go sideways, in touchpad units, to move one workspace along the line. Smaller runs further for the same swipe. |
| `riseDistance` | `80` | How far the fingers go up, in touchpad units, to draw the map all the way out of the screen. Smaller opens it with a shorter swipe; three quarters of it up, the map springs all the way out and stays out until the fingers lift, which goes to the card picked. Let go short of that and it goes back in (past half of it, or on a quick flick up, it goes to the card). |
| `instantSwitch` | `true` | Go to the workspace at once under the map as it zooms into the card: Hyprland's `workspaces` animation is switched off for that one switch and put back as it was a moment later. `false` lets it slide behind the map as any switch does. Needs a Lua config (Hyprland 0.57+) with the `workspaces` animation set by name with a bezier (and `workspacesIn`/`workspacesOut` left to follow it); otherwise it slides. |

<!-- /keys -->

## drives

Removable drives, through UDisks: the bar's drive lamp (`bar.status.drives`)
and its panel. See [Removable drives](../README.md#removable-drives).

<!-- keys drives -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` stops watching drives and hides the lamp. |
| `automount` | `false` | Mount what's on a drive as it is plugged in. An encrypted volume still waits for its passphrase in the panel. |
| `openOnMount` | `false` | Open the file manager (`files.folders`) on a volume once it is mounted. |
| `toast` | `true` | A toast when a drive comes in (a click on it opens the drive in the file manager, mounting it first), and when an ejected one is safe to pull. |

<!-- /keys -->

## files

The shell's own file manager, FUEL HANDLING (`crit-shell ipc call files
toggle | open [dir] | close`): two panes, places, drag to copy, a
right-click menu, the trash, jobs that ask before replacing anything
([manual](manual.md#fuel-handling)). What the window was showing (each
pane's folder, list or grid, the sort, hidden files), the recent folders,
the station's places and the side bar's width are kept in
`$XDG_STATE_HOME/criticality/files.json`, not here.

<!-- keys files -->
| Key | Default | What it does |
|---|---|---|
| `pictureDefault` | `false` | PNG, JPEG, WebP, GIF, SVG and BMP files (and AVIF, TIFF and ICO where Qt has the plugin) open in the shell's picture viewer, RADIOGRAPHY, from anywhere on the desktop (`xdg-open`, a file manager's double click). `false` gives them back to whatever opened them before. It writes `~/.config/hyprland-mimeapps.list`, never `mimeapps.list`. |
| `folders` | `"auto"` | Where a folder opens wherever the shell opens one (a link in the assistant, drives, the spent fuel pool, the launcher's file search). `"auto"`: the desktop's default application for folders when that is a file manager, else another installed file manager, else the shell's own. An editor that has made itself the default for folders is passed over. `"system"`: whatever `xdg-open` opens it in. `"shell"`: the shell's own. (`inShell: true`, as it was before, still means `"shell"`.) |
| `vimKeys` | `false` | Vim's keys in its panes, beside the usual ones: `j k` down and up, `h` up a folder and `l` into one (or open a file), `gg G` the ends, Ctrl+D/Ctrl+U half pages, `/` to search then `n N` through the matches, `yy` copy, `dd` cut, `p` paste, `yp` copy the path, `v` a range, Space picks a row, `V` all, `r` rename, `a` a new file, `A` a new folder, `D` to the trash, `u` undo (restore in the trash), `.` hidden files, `o` open with, `i` properties, `e` the editor, `t` a terminal, `m` the menu, `?` the list of keys, `q` closes. Typing then no longer starts a search. |
| `preview` | `true` | The preview at the foot of the places, over the sample deck: the picture under the cursor, or a video's poster frame (made by ffmpeg, kept under `~/.cache/criticality`). Its head folds it; `false` is folded, and reads nothing. |
| `portal` | `false` | Other applications' open and save dialogs in the shell's file picker, through xdg-desktop-portal. It needs the portal told as well, which the Home Manager and NixOS modules do (`filePortal.enable`): see [the manual](manual.md#other-applications-file-dialogs). With the shell stopped, or this off, they get another portal's. |
| `swipe` | `true` | Two fingers across the touchpad, over a directory, go back (to the right) and forward (to the left), in the file manager and the file picker: one step a swipe, as the fingers lift. |
| `startIn` | `""` | The folder the file manager opens in (its left pane), `~` for home. Empty: where each pane was left. |
| `recent` | `8` | How many of the folders last visited the places list under Recent, 0 to 20, and of the files last opened for whoever asks the file picker, among its places. 0 lists and keeps none. |
| `foldersFirst` | `true` | Folders before files, whatever the sort (Sort by, Folders first, in the menus sets it too). |
| `rows` | `"normal"` | How tall the rows of the list are: `"compact"`, `"normal"` or `"roomy"` (easier under a finger). |
| `fullDates` | `false` | The Changed column with the whole date and time (`2026-03-14 15:09`). `false`: the time for today, the day for this year, the date before that. |

<!-- /keys -->

## editor

PROCEDURES, the shell's text editor: a file tree, tabs, a vty along the
bottom, syntax colours, language servers and formatters (`:edit` in the
launcher, `criticality:editor`, or `crit-shell ipc call editor toggle |
open <path> | openAt <path> <line> | close | unsaved`), or on the bench
out of the assistant plate (the key left of its tabs, `criticality:editorBench`, or
`crit-shell ipc call editor bench <path>`, `""` to bring it out or put it
back). IPC paths start from `/` or `~`. See the
[manual](manual.md#procedures-text-editor) for its keys and the built-in
server and formatter tables. The vty follows `terminal.fontSize`,
`terminal.shell` and `terminal.scrollback`.

<!-- keys editor -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves it out: no launcher or rack entry, no EDIT key in Fuel handling, and the shortcut and IPC do nothing. |
| `ownProcess` | `false` | The editor runs as a process of its own, started the first time it is opened: what it does can't hold the bar up, and its memory goes when it ends (`windows.keepAlive`). Read once, as the shell starts: a change waits for the next start. The bench can't hold it then: the editor's keys, the bench's shortcut and its IPC call open the window instead. Off while it is new. See [the manual](manual.md#the-editor-in-a-process-of-its-own). |
| `bench` | `true` | The editor's key left of the assistant plate's tabs, which slides the editor out from under it, a little lower than the plate and part of the way across the screen ([the bench](manual.md#the-bench)), and the same key in the assistant's window, which lays the editor beside the conversation there. `false` takes both keys away; the shortcut and IPC still bring it out. The bench needs the assistant (`assistant.enabled`): with that off, the shortcut and IPC open the window instead. |
| `font` | `""` | The code's face, and that of a tab of nvim or Vim. Empty is the panel font (`appearance.font`) when its letters are all one width, as the default's are, else the system's monospace: a sans panel font leaves the code in columns, as the terminal does. |
| `fontSize` | `13` | The code's size in px, before `appearance.fontScale`. |
| `tabWidth` | `4` | Columns to a tab stop and to an indent (1 to 16). |
| `insertSpaces` | `true` | Indent with spaces; `false` with tabs. A file's own indentation wins with `detectIndent`. |
| `detectIndent` | `true` | Follow the indentation a file already has (tabs or spaces, and how many). |
| `wrap` | `false` | Wrap long lines at the edge. |
| `lineNumbers` | `true` | Line numbers in the gutter. The fault marks show either way. |
| `highlight` | `true` | Syntax colours (KDE's KSyntaxHighlighting definitions, coloured from the scheme). |
| `maxFileMiB` | `4` | Files bigger than this many MiB aren't opened (1 to 64). |
| `tree` | `true` | The file tree is out when the editor first opens; TREE and Ctrl+B change it after. |
| `vty` | `false` | The vty is up when the editor first opens; VTY and F4 change it after. |
| `hidden` | `true` | Dot files in the tree (Ctrl+H there flips it for now). |
| `treeFontSize` | `12` | The size of the names in the tree in px, before `appearance.fontScale` (6 to 40); its rows and icons go with it. |
| `ignore` | `[".git", "node_modules", "result", ".direnv", "__pycache__"]` | Names left out of the tree. |
| `treeSingleClick` | `false` | A click in the tree opens the file, or opens and shuts the folder. `false`: a click picks the row and a double click opens, as in Fuel handling (a folder's chevron takes one click either way). |
| `directory` | `""` | The folder it opens on with nothing else to go on. Empty is the home directory; `~` works. |
| `lsp` | `true` | Language servers. `false` edits every file without one. |
| `servers` | `{}` | Language id to server command, over the built-in table: `{ "python": "pyright-langserver --stdio" }`. `""` turns a language's server off. Quotes group words; nothing is expanded. A server that needs a project's own shell can be run in it: `{ "cpp": "nix develop -c clangd" }`. |
| `formatters` | `{}` | Language id to formatter command, over the built-in table, with `{file}`, `{ext}`, `{dir}` and `{temp}` (a temporary copy of the text; without it the text goes on stdin). `""` turns one off. |
| `formatOnSave` | `false` | Format each file before it is saved, with its server or formatter (*Format on save* in the editor's EDIT menu flips this). The save waits at most 4 s and is never lost to it: a file that can't be formatted is saved as it is, with a note. |
| `openText` | `false` | Text files opened from Fuel handling (Enter, a double click) and the launcher's file search go to the editor instead of `xdg-open`. |
| `restore` | `true` | Reopen the last session's folder, files, tree and vty when it starts. |
| `recovery` | `true` | Keep copies of unsaved edits in `$XDG_STATE_HOME/criticality/procedures`, so a crash or restart doesn't lose them; the file comes back with them and asks whether to keep them. |
| `vim` | `false` | Vim's keys in the text and the tree: normal, insert, replace and visual modes (characters and lines), counts, registers (`a`–`z`, `"+`/`"*` the clipboard, `0`, `_`), `.`, the motions, operators and text objects, the `:` commands (`:w :q :e :s :set` and more), macros, the jump list, and the language server's `gd K ]d [d gl`. The mode, what is typed so far and the recording show in the status strip; the cursor is a block outside insert mode. See [the manual](manual.md#vim-keys). |
| `vimMaps` | `{}` | Maps for the Vim keys, Vim's notation on both sides: `{ "i jk": "<Esc>", "nv H": "^" }`. The modes before the space (`n` normal, `i` insert, `v`/`x` visual) default to normal. A key that starts a map waits a second for the rest. Not recursive. |
| `engine` | `"builtin"` | What edits the files: `"builtin"` (the editor's own text), `"nvim"`, `"vim"`, or a command of your own (`"nvim -u ~/.config/nvim/lean.lua"`, `"hx"`). Anything but `"builtin"` runs in a terminal tab with your own config and keys: nvim gets a socket of its own and every file goes into the one nvim, the tab and the unsaved count follow it, and closing the tab asks about its unsaved buffers; Vim and other commands get a tab a file. One that isn't installed falls back to the built-in editor, with a note. See [the manual](manual.md#nvim-or-vim-instead). |

<!-- /keys -->

## network

NetworkManager's VPN profiles (WireGuard, OpenVPN and other VPN plugins,
Proton's): the VPN state on the bar's network lamp (`bar.status.vpn`), the
VPN lever on the network panel and control panel, and the annunciator's
VPN window. The VPN row and its lever are always there: thrown on with no
VPN to bring up (or a bring-up that fails), the row turns red and says why
until the lever goes back off. Network settings has IMPORT VPN for a
WireGuard `.conf` or OpenVPN `.ovpn` file (`nmcli connection import`).
Proton VPN deletes its profile on disconnect; while its app
runs (its tray icon), the lever stays and works its tray menu's Quick
Connect and Disconnect. With `netmon.ids` on, the network panel warns
when the packet detector isn't capturing on the VPN tunnel and so sees
only ciphertext.

<!-- keys network -->
| Key | Default | What it does |
|---|---|---|
| `vpn.alarm` | `true` | Trip the annunciator's CONTAINMENT VPN LOST window when a VPN that was up goes down without the shell's lever and stays down for 10 s. |

<!-- /keys -->

## netmon

The effluent monitor: the network monitor's window (the apparatus rack's
NETMON key, `crit-shell ipc call netmon toggle`) and its marks on
traffic that looks suspicious. No socket is read while the window is
shut, unless `watch` is on; the perimeter feeds (`ids`, `firewall`) are
followed whenever they are enabled. The marks are rules of thumb, explained in the
[manual](manual.md#effluent-monitor).

<!-- keys netmon -->
| Key | Default | What it does |
|---|---|---|
| `watch` | `false` | Read the sockets in the background too, every `interval` seconds, and trip the annunciator's EFFLUENT RADIATION HI window (`netmon`) on a red mark that isn't trusted. |
| `interval` | `10` | Seconds between background reads. |
| `refresh` | `2` | Seconds between reads while the window is open. |
| `ports` | `[23, 1337, 3333, 4444, 5555, 6667, 6668, 6669, 7777, 14444, 31337]` | Remote ports marked red (amber on the LAN): telnet, IRC, mining pools (stratum), the usual backdoor ports. |
| `blocklist` | `""` | A file of IP addresses and CIDR ranges (`203.0.113.7`, `198.51.100.0/24`, `2001:db8::/32`), one a line, `#` for comments. A connection to an internet address in it is marked red (private and link-local ranges in the list are ignored, so FireHOL's level 1 `.netset` works as is). Nothing is downloaded: fill it yourself or keep it fresh with a timer. `~` works; the file is watched. |
| `fanout` | `60` | A program that reaches more internet hosts than this in a minute is marked amber (scanning, beaconing). Browsers can come close: trust the program if it does. `0` never. |
| `resolve` | `true` | Show internet hosts by name, looked up with `getent hosts` (reverse DNS), while the window is open. |
| `ids.enabled` | `false` | Follow the packet detector's (Suricata's) alerts as they are written: the monitor's DETECTOR list, `ids` marks on connections to the addresses they name, and the annunciator's PERIMETER INTRUSION window (`ids`). Runs whether or not the window is open. |
| `ids.eve` | `"/var/log/suricata/eve.json"` | Suricata's eve.json. It must be readable by you; until it is, the monitor shows the detector OFFLINE (and nothing rings). `~` works. |
| `ids.minSeverity` | `2` | Alerts this bad or worse trip the window (1 the worst, 3 the least): red when one is severity 1, amber otherwise. Milder ones are listed only. |
| `ids.hold` | `30` | Minutes an alert stays on the board and marks its address, and before the same signature from the same address rings again after ACK. |
| `ids.quiet` | `[]` | Signatures that are listed in the monitor but never trip the window: any part of the name (case ignored) or the rule's number, as `["SSDP Amplification", "2019102"]`. For rules your own machine sets off in the ordinary run of things (UPnP discovery, an updater's HTTP client). |
| `firewall.enabled` | `false` | Follow the connections the firewall refuses (the kernel's `refused connection: ` lines, from NixOS `networking.firewall.logRefusedConnections`, read with `journalctl -k -f`): the monitor's REFUSED list and the annunciator's CONTAINMENT PRESSURE HI window (`firewall`). Needs the `systemd-journal` group. |
| `firewall.burst` | `10` | Refused connections from one source that trip the window. |
| `firewall.window` | `60` | Seconds the burst has to come in. |
| `firewall.hold` | `30` | Minutes a burst stays on the board, and before the same source rings again after ACK. |
| `firewall.ignorePorts` | `[67, 68, 137, 138, 139, 1900, 5353, 5355]` | Ports never listed or counted: the LAN's DHCP, NetBIOS, SSDP, mDNS and LLMNR chatter. Multicast and broadcast addresses are always ignored. |

<!-- /keys -->

## sysmon

The parameter display: the system monitor's window (the apparatus rack's
SYSTEM key, `:system`, `crit-shell ipc call sysmon toggle`), described in
the [manual](manual.md#parameter-display-the-system-monitor).

<!-- keys sysmon -->
| Key | Default | What it does |
|---|---|---|
| `interval` | `500` | Milliseconds between reads of the tab on show (250 to 60000). The other tabs are read every ten seconds meanwhile, for their charts; nothing is read while the window is shut, out of sight or paused. The window's RATE key steps it through 250, 500, 1000, 2000 and 5000. |
| `span` | `120` | Seconds the charts go back (10 to 3600). The window's SPAN key steps it through 1, 2, 5, 15 and 30 minutes. |

<!-- /keys -->

## maps

The maps' window (the apparatus rack's MAPS key, `:maps`, `crit-shell ipc
call maps toggle`), described in the [manual](manual.md#site-survey-maps).

<!-- keys maps -->
| Key | Default | What it does |
|---|---|---|
| `tiles` | `"https://tile.openstreetmap.org/{z}/{x}/{y}.png"` | The tile server the map's pictures come from: an `http` or `https` address with `{z}`, `{x}` and `{y}` in it. OpenStreetMap's own by default. Another has rules of its own, and may want a key in the address. |

<!-- /keys -->

## links

Web links, wherever one is clicked in the shell, and the link window: a
small portrait Firefox with a profile of its own (`crit-shell ipc call
links open URL | other URL`), described in the
[manual](manual.md#web-links-and-the-link-window).

<!-- keys links -->
| Key | Default | What it does |
|---|---|---|
| `open` | `"browser"` | Where a web link opens. `"browser"`: the default browser (`xdg-open`). `"window"`: the link window, a small portrait Firefox on a profile of its own. Ctrl held on the click goes the other way. With no `firefox` on PATH they open in the default browser. |
| `width` | `480` | The link window's width in logical px, 360 at least. Pages lay themselves out as for a phone up to about 600. Held to nine tenths of the screen, as its height is. |
| `height` | `860` | Its height in logical px, 400 at least. Both count from the next time it opens. |

<!-- /keys -->

## polkit

<!-- keys polkit -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | The shell is the session's polkit authentication agent: the plate that asks for your password when a program needs the system's leave. Only one agent can serve a session, so turn others off (hyprpolkitagent, polkit-gnome), or set this to `false` to keep one of them. |

<!-- /keys -->

## lock

The built-in lock screen.

<!-- keys lock -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` turns off the built-in lock screen. Locking then runs `session.lock`, so point that at another locker (hyprlock, swaylock and so on). |
| `beforeSleep` | `true` | Lock when logind announces the machine is about to sleep or hibernate. The doors slam shut (about 150 ms, without the console, which comes up on waking), and the shell holds sleep back with a logind delay inhibitor until they have met, for at most 2 s. |
| `pamService` | `""` | The PAM service that checks your password. `""` uses the bundled `assets/pam.d/criticality`. A name such as `"login"` uses `/etc/pam.d/<name>`. |
| `fingerprint` | `true` | Unlock with a finger on the reader too, alongside the passkey. It only turns on when fprintd lists a finger enrolled for you (`fprintd-enroll`). |
| `fingerprintPamService` | `""` | The PAM service that checks your finger. `""` uses the bundled `assets/pam.d/criticality-fingerprint`, which needs `pam_fprintd.so` in PAM's module directory. On NixOS it isn't there, so make a service that names it by path and put its name here. |
| `face` | `true` | Unlock with your face too, alongside the passkey, where [Howdy](https://github.com/boltgolt/howdy) is installed. The camera takes one look when the lock goes up, when the machine wakes, and when you press a key after a while. |
| `facePamService` | `""` | The PAM service that checks your face. `""` uses the bundled `assets/pam.d/criticality-face`, which needs `pam_howdy.so` in PAM's module directory. On NixOS it isn't there, so make a service that names it by path and put its name here. |
| `avatar` | `""` | The operator photo. `""` tries `~/.face`, then your AccountsService icon. |
| `consoleScreen` | `""` | The output that shows the password console, such as `"DP-3"`. `""` uses the focused monitor. Other screens show the core. |

<!-- /keys -->

## idle

The vigilance device: what the shell does as nobody touches the machine,
in seconds since the last input (`0` is never). Keep-awake and idle
inhibitors (a playing video) hold it all off. See
[Vigilance device](../README.md#vigilance-device).

<!-- keys idle -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `false` | The shell's own idle timeouts. Turn hypridle's (or swayidle's) timeouts off when turning this on, or both act. |
| `dim` | `0` | Dim the backlight to `dimLevel` after this long; any input brings it back. |
| `dimLevel` | `10` | The dimmed backlight, in %. |
| `lock` | `600` | Lock after this long. |
| `warning` | `20` | Before the lock, the VIGILANCE plate counts this many seconds down over every screen; any input or its ACKNOWLEDGE key stops it. `0` locks without a count. |
| `screenOff` | `0` | Turn the screens off (DPMS) after this long; any input turns them on. |
| `sleep` | `0` | Suspend after this long, with the session's suspend command. |
| `sleepCommand` | `[]` | Run this instead of suspending, as in `["systemctl", "suspend-then-hibernate"]`. |
| `holdOnAudio` | `true` | Hold all of it off (dimming, the lock, screens off, sleep) while an app is making sound: an output stream that is running, not a paused one. Looked at every few seconds; the counts start again when the sound stops. |
| `holdOnVideo` | `true` | The same while a media player says it is playing (MPRIS): a video in a browser or a player, with sound or without. |
| `hosts` | `{}` | A machine's own settings, for one shell.json shared between several: a host name (as in `/etc/hostname`) to the keys of this section that differ there, as in `{ "tower": { "lock": 600, "dim": 0, "sleepCommand": ["systemctl", "hibernate"] } }`. Keys it leaves out stay as above. `crit-shell ipc call idle status` says what is in force. |

<!-- /keys -->

## displays

The displays window (`:displays`). See [Displays](../README.md#displays).

<!-- keys displays -->
| Key | Default | What it does |
|---|---|---|
| `confirm` | `15` | Seconds a change waits to be kept before the screens go back as they were. `0` keeps every change at once. |
| `restore` | `true` | Make the layouts kept in the window again when the shell starts, when Hyprland reloads its config (which puts the config's own monitor rules back) and when a screen is plugged in. `false` leaves them saved but unused. |

<!-- /keys -->

## tablet

A convertible's tablet side: the hinge's tablet-mode switch (read with
libinput; needs the `input` group) and the accelerometer (through
iio-sensor-proxy). See [Tablet](../README.md#tablet).

<!-- keys tablet -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | Watch the switch and the sensor, where the machine has them. |
| `autoRotate` | `"tablet"` | Turn the built-in screen with the machine: `"tablet"` in tablet mode only (upright again when folded back), `"always"`, or `"never"`. The control panel's ROTATION LOCK holds it either way. |
| `output` | `""` | The output that turns, such as `"eDP-1"`. `""` is the built-in one (the first eDP, LVDS or DSI screen). |
| `keyboard` | `true` | Folding into tablet mode counts as a touch for the [on-screen keyboard](#osk), so a focused text field brings it up (with `osk.show` `"touch"`); folding back puts it away. |

<!-- /keys -->

## touch

Telling a hand resting on the touchscreen from a finger meaning it (palm
rejection). Three things read these keys: the shell's Hyprland plugin (the
same one as the [SCRAM close](#closeeffect)), which holds a resting hand's
touches back from every app and from Hyprland's focus and swipes, over `hyprctl eval`
and again after each config reload; the shell's own touch zones at the
screen's edges; and the touchscreen gesture daemon, which reads this file
and reads it again when it changes. Without the plugin the apps get every
touch, as before. See [Palm rejection](manual.md#palm-rejection).

<!-- keys touch -->
| Key | Default | What it does |
|---|---|---|
| `palmRejection` | `true` | All of it. `false`: every touch counts, as before (a touch zone takes the first finger only). |
| `penGuard` | `true` | While the screen's own pen is in range, a touch anywhere on the screen is the hand holding it: it reaches no app and no touch zone, and the gesture daemon makes no gestures. libinput alone only drops touches in a patch beside the pen. A pen on another device (a tablet on the desk) changes nothing. |
| `penGrace` | `500` | And for this long after the pen leaves range, ms: the heel of the hand lands as the pen lifts away. |
| `palmReach` | `30` | A touch landing within this many mm of one held back is the same hand (its knuckles, its little finger), and is held back too until it lifts. `0`: no. |
| `holdTime` | `500` | A finger that rests still this long, ms, is a grip (a thumb holding the tablet, a hand on the lid's edge). On a touch zone it opens nothing, when it lifts or if it then slides, so a tap there has to lift sooner. Within 20 mm of the screen's edge the gesture daemon leaves it out of its finger count. |
| `clusterDistance` | `10` | Two touches landing closer together than this, mm, within `clusterTime` of each other are parts of one palm: the gesture daemon leaves both out until they spread apart (fingertips bunched for a pinch out can land that close; a palm's parts move together or not at all). |
| `clusterTime` | `150` | That time, ms. On a touch zone, two fingers at once, or a second landing within this of the first, are a hand: neither opens anything, and nothing does until all have lifted. |
| `clusterApps` | `false` | Hold back from the apps, too, a touch landing that close to another so soon (only the later one: the first has already gone to the app). Off, as a pinch can begin with the fingers together, and an app that loses the second finger pans instead of zooming. |
| `gestureFile` | `""` | The file a gesture daemon writes each gesture to, for the touch test page (`ipc call touchtest open`): one line, written in place, `<n> <kind> <fingers> <direction>` with `n` counted up (`17 swipe 3 up`, `18 tap 1 -`). Read only while that page is open. `""` is `$XDG_RUNTIME_DIR/criticality-gestures`. `crit-shell ipc call touch gesture swipe 3 up` says one too. |

<!-- /keys -->

## pointer

The mouse pointer's speed, sent to Hyprland as its own
`input.sensitivity` over `hyprctl eval` and again after each config
reload, the way the [window borders](#appearance) are. Needs a Lua
Hyprland config (0.57+). One speed for every mouse and touchpad: Hyprland
has no touchpad-wide sensitivity, only per-device rules by name. See
[Pointer speed](manual.md#pointer-speed).

<!-- keys pointer -->
| Key | Default | What it does |
|---|---|---|
| `setSpeed` | `false` | Set the mouse pointer's speed from here. `false`: the shell leaves `input.sensitivity` as your Hyprland config has it (switching this off puts that back with a config reload). |
| `speed` | `0` | Hyprland's `input.sensitivity`, from `-1` (slowest) to `1` (fastest); `0` is libinput's own speed. Sent over `hyprctl eval` as it changes and again after each config reload; needs a Lua config (Hyprland 0.57+). |

<!-- /keys -->

## screenshot

The screenshot tool and its preview window.

<!-- keys screenshot -->
| Key | Default | What it does |
|---|---|---|
| `directory` | `""` | Where shots are saved. `""` is `Screenshots/` in your XDG pictures directory. A leading `~` works. |
| `autoSave` | `false` | Save every shot to `directory` as soon as it's taken. With `false`, shots stay in a temporary folder until you save one from the preview. |
| `fullscreen` | `true` | The preview opens fullscreen. `false`: as a window of its own that floats, the shape of its plates. F11 in it goes from one to the other, for that shot. |
| `editor` | `[]` | An outside editor, run by Shift+E in the preview (the EDIT key itself brings out the built-in tools). It gets the shot with whatever marks are on it. `{file}` becomes the shot's path and `{dir}` becomes `directory` (created if need be). Without a `{file}`, the shot's path is appended to the end. `[]` for none. For satty: `["satty", "--filename", "{file}", "--output-filename", "{dir}/Screenshot_%Y-%m-%d_%H-%M-%S.png", "--copy-command", "wl-copy"]` (satty is no longer part of the Nix package: install it yourself). |
| `textLanguages` | `"eng"` | The languages the text grab (OCR, on the tool rack or `criticality:screenshotText`) reads, in tesseract's `-l` form: `"eng+deu"` for English and German. Each needs tesseract's language data; the Nix package brings English only, and a `tesseract` earlier on your `PATH` is used instead of its own. |
| `smartShapes` | `true` | In the editor, a pen stroke held still for half a second at its end becomes the straight line, arrow (straight or curved), rectangle, ellipse, equilateral triangle or five-pointed star it was drawn as. |

<!-- /keys -->

## controls

The control panel, out of a hot corner of the frame away from the bar (top
right with the bar on the left or bottom, top left with it on the right,
bottom right with it on top): switches for Wi-Fi, Bluetooth, the microphone and airplane mode, the screen
recorder, keep-awake, and volume and brightness.

<!-- keys controls -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` turns the control panel off. |
| `showOnHover` | `true` | Bring the panel out when the pointer goes into its corner (no mark shows it). It goes away again when the pointer leaves. With `false`, open it with `crit-shell ipc call controls toggle` or the `criticality:controls` shortcut. |
| `scale` | `0.7` | How big the panel's levers, keys and rows are drawn: `1` is their full size, which makes a panel most of a screen tall; `0.7` is about as tall as the apparatus rack. From `0.5` to `1`. The plain look's sheet is not scaled. |

<!-- /keys -->

## apps

The apparatus rack, out of the other hot corner on the control panel's side
of the screen (bottom right with the bar on the left, bottom left with it
on the right or on top, top left with it at the bottom): a key for each of
the shell's
own apps and instruments (the grapher, calculator, calendar, timer, shift
log, files, the system windows, the tool rack's tools, and so on). Type to
find one, arrows and Enter to start it. The same keys are the launcher's
APPARATUS tab too.

<!-- keys apps -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` turns the rack off, and the launcher's APPARATUS tab with it. |
| `showOnHover` | `true` | Bring the rack out when the pointer goes into its corner (no mark shows it). It goes away again when the pointer leaves. With `false`, open it with `crit-shell ipc call apps toggle` or the `criticality:apps` shortcut. |

<!-- /keys -->

## updates

Update status for a NixOS system built from a flake: the bar's updates lamp
and its panel. A rebuild is pending when a file the build reads has changed
since the running system was switched to: one the flake's git repository
tracks under the flake's directory, less docs (`*.md`, licences, git's own
files) and live-linked configs (anything a link under `~/.config`,
`~/.local/share` or `~/.claude` resolves to, in use without a rebuild), or a
submodule with a new commit (the build takes its committed tree, so an
uncommitted edit there doesn't count); or when `flake.lock` pins
a different nixpkgs from the one the system was built with. A restart is
pending when the running kernel isn't the switched-to system's. The panel
lists the flake's inputs oldest first, amber past half of
`alarms.flakeDays` and red past it. See
[Update status](../README.md#update-status).

<!-- keys updates -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` turns the checks and the lamp off. |
| `flake` | `""` | The flake's directory. `""` is the directory of `alarms.flakeLock` (`/etc/nixos` when that is unset). Takes a leading `~`. |
| `flakeFile` | `""` | The file the panel's EDIT key opens, in your default editor. `""` is `flake.nix` in the directory above; a relative name is looked for there. Takes a leading `~`. |
| `rebuild` | `"sudo nixos-rebuild switch --flake {flake}"` | The panel's REBUILD key runs this with `sh -c` in a terminal that slides out of the panel; `{flake}` is the directory above. When it finishes, Enter closes the terminal and the panel, and the status is checked again. `crit-shell ipc call updates rebuild` still opens it in a terminal window (`launcher.terminal`, after `launcher.prefix`). |
| `update` | `"nix flake update --flake {flake}"` | The UPDATE INPUTS key's command, run the same way (in the panel's terminal; over IPC, `crit-shell ipc call updates update`, in a terminal window). |
| `interval` | `10` | Minutes between checks. It also checks when `flake.lock` changes and when the panel opens. |

<!-- /keys -->

The [plant room](../README.md#plant-room)'s keys run these the same way, in
a terminal. `{flake}` is as above, `{input}` a flake input's name,
`{generation}` a system generation's number, `{generations}` one or more of
them, and `{days}` is `keepDays`.

<!-- keys updates: updateInput switchGeneration deleteGenerations collect purge keepDays -->
| Key | Default | What it does |
|---|---|---|
| `updateInput` | `"nix flake update {input} --flake {flake}"` | An input's UPDATE key. |
| `switchGeneration` | `"sudo nix-env -p /nix/var/nix/profiles/system --switch-generation {generation} && sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch"` | SWITCH TO: rolls the system to the generation picked. |
| `deleteGenerations` | `"sudo nix-env -p /nix/var/nix/profiles/system --delete-generations {generations} && sudo /run/current-system/bin/switch-to-configuration boot"` | DELETE: deletes the generation picked (never the running one) and rewrites the boot menu. |
| `collect` | `"nix-store --gc"` | COLLECT: garbage-collects the store. |
| `purge` | `"sudo nix-collect-garbage --delete-older-than {days}d && sudo /run/current-system/bin/switch-to-configuration boot"` | PURGE: deletes the generations older than `keepDays` days, collects, and rewrites the boot menu. |
| `keepDays` | `14` | How many days of generations PURGE keeps. |

<!-- /keys -->

## recording

Screen recordings, made with `wf-recorder` from the control panel's record key,
`crit-shell ipc call record toggle` or the `criticality:record` shortcuts.

<!-- keys recording -->
| Key | Default | What it does |
|---|---|---|
| `directory` | `""` | Where recordings are saved, as `Recording_<date>.mp4`. `""` is `Recordings/` in your XDG videos directory. A leading `~` works. |
| `hardware` | `true` | Encode on the GPU with VA-API (`/dev/dri/renderD128`). If that won't start, the recording falls back to the CPU at once. `false` always uses the CPU. |
| `trimAfter` | `true` | A finished recording opens in TRIM VIDEO, to cut and save it. `false`: only the notification. |
| `sharePicker` | `false` | A program that asks to share the screen (a browser, a call) is answered from the shell's own plate, and not Hyprland's window. Only where the screen-share portal runs `crit-share-picker` (its `custom_picker_binary`: the manual, "Sharing the screen"). |

<!-- /keys -->

## notifications

The shell's notification daemon: popups at the top right, and the event log
from the right edge. Silencing popups is a switch in the log, on the control
panel and on the bar lamp, not a setting here; it's kept across restarts.

<!-- keys notifications -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | Run the notification daemon. Only one can run, so with another (Caelestia, mako, dunst) already up the shell stands aside anyway; `false` leaves notifications to it for good, and hides the event log and the bar lamp. |
| `timeout` | `6000` | How long a popup stays, in ms, when the app doesn't say. Critical notifications stay until dismissed. |
| `maxPopups` | `4` | Popups shown at once. The rest are in the event log. |
| `history` | `100` | Notifications the event log keeps. Past that the oldest go. |
| `logWidth` | `400` | How wide the event log is, in px, scaled with the shell. |
| `handle` | `true` | A lit slot at the top of the right frame that opens and closes the event log. Amber while some wait unread, flashing red for a critical one, dim otherwise. |

<!-- /keys -->

## calculator

A keypad out of the right frame that works sums out with `bc -l`
(`criticality:calculator`, or `crit-shell ipc call calc toggle`).

<!-- keys calculator -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves it out: no slot, and the shortcut and IPC do nothing. |
| `handle` | `true` | A lit slot in the right frame, below the gauges' drawer, that opens and closes it. |

<!-- /keys -->

## handover

The shift handover: one plate, out of the bottom frame, of what the shift
before left (work orders open, what is left on the checklist, the alarms
since the login before), and of what is new in the shell since the build
before. See [Shift handover](manual.md#shift-handover).
`crit-shell ipc call handover open` brings it out at any time.

<!-- keys handover -->
| Key | Default | What it does |
|---|---|---|
| `atLogin` | `false` | The plate comes by itself once as you log in (never when the shell is restarted inside a login), if a line of it has something to say: work orders open, items left on the checklist, alarms since the login before. `false`: only when asked for (`crit-shell ipc call handover open`). |
| `news` | `true` | After a rebuild the plate comes by itself with what is new in the shell since the build before (the entries of its `NEWS.md` not shown yet), each with a key that puts its lines on the checklist. It takes no keys until the pointer is on it. `false`: only when asked for. |

<!-- /keys -->

## assistant

Claude on a tall plate out of the right frame, through the Claude Code CLI
and the account it is signed in to (`criticality:assistant`, or
`crit-shell ipc call assistant toggle`). CLAUDE only talks; the CLAUDE
CODE tabs (up to five) read files and run commands, and ask first. The key left
of the tabs slides the text editor out beside it (`editor.bench`).
The same assistant also stands in a window of its own
(`criticality:assistantWindow`, `:assistant` in the launcher, or
`crit-shell ipc call assistant-window toggle`); the keys below are for
both. See the [manual](manual.md#assistant).

<!-- keys assistant -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves it out: no slot, and the shortcut and IPC do nothing. |
| `handle` | `true` | A lit slot in the right frame, between the event log's and the gauges, that opens and closes it. It glows while a reply is coming and flashes red while leave is asked. |
| `suggestions` | `true` | What Claude Code thinks you may say next, dim in the empty box to type in after a reply: Tab puts it there to send or change. Claude's own tabs only; each is a small request more of your plan. `false`: none asked for. |
| `width` | `520` | How wide the plate's contents are, in px before the shell's own scaling. Never more than half the screen. The conversation's margins (`margin`) come out of it. The editor's bench takes its share of the room left beside it. |
| `margin` | `24` | The room left either side of the conversation, in px before the shell's own scaling, so that it reads as a column of text with margins and not from edge to edge. |
| `measure` | `760` | The widest the conversation's column of text goes, in px before the shell's own scaling: in a wider plate or window it stays this wide, in the middle. `0` is as wide as there is room. |
| `engine` | `"claude"` | Who answers on the talking tab: `"claude"` (Claude, through the Claude Code CLI and the account it is signed in to), `"codex"` (OpenAI's models, through the Codex CLI and its sign-in) or `"local"` (an open model on a server of your own, `localUrl`). A tab can pick another in its model menu, or with `/engine`. A conversation stays with the one it was begun with: a change here is for the next one. Anything else is `"claude"`. |
| `codeEngine` | `"claude"` | The same, for the tabs that read files and run commands. |
| `command` | `"claude"` | The Claude Code CLI: a name on `PATH`, or a path. An open model (`"local"`) is run through it too. |
| `model` | `""` | Claude's model on the talking tab: `"sonnet"`, `"opus"`, `"haiku"` or a model's full name. Empty leaves it to the CLI. |
| `codeModel` | `""` | The same, for the CLAUDE CODE tabs. |
| `nameModel` | `"haiku"` | The model that names a conversation with Claude once it is put away (a new conversation begun, or a past one taken back): a few words on what it was about, in place of its first message, in the list of past conversations. One short turn on your account, with no tools. `""` keeps the first message as the name. One with an open model is named by that model, never by Claude (`""`: not at all), and one with Codex keeps its first message. |
| `outsideSessions` | `40` | How many of the conversations Claude Code keeps itself (a transcript each in `~/.claude/projects`: one had in a terminal, or on another machine whose `~/.claude` is synced here) the history lists beside those the panel put away, the newest first, on a tab with Claude. Looked for only while the history is on show, and never written to. `0`: only the panel's own. |
| `codexCommand` | `"codex"` | The Codex CLI: a name on `PATH`, or a path. Sign in to it with `codex login` in a terminal. |
| `codexModel` | `""` | Codex's model on the talking tab, as its model menu names it. Empty is Codex's own. |
| `codexCodeModel` | `""` | The same, for the tabs with tools. |
| `localUrl` | `"http://127.0.0.1:8080"` | Where the server of an open model answers: any that speaks Anthropic's `/v1/messages` (llama-server, Ollama, LM Studio, vLLM). |
| `localModel` | `""` | Its model on the talking tab, as the server lists it. Empty is the first it lists. |
| `localCodeModel` | `""` | The same, for the tabs with tools. |
| `localKeyFile` | `""` | A file with the server's key in it, for a server that wants one. The file's path and not the key: this file is often in a repository others can read. |
| `localTools` | `["Bash", "Read", "Edit", "Write", "Glob", "Grep"]` | The tools an open model has on a tab with tools, by Claude Code's names for them. All of them are a prompt of about 13,000 tokens, more than many a local model has room for; these six are about 5,000. `[]` for all of them. |
| `directory` | `"~"` | Where CLAUDE CODE works: files in it are read without asking, anything outside it is asked about. `~` is the home directory. A code tab given a folder of its own on the plate works there instead. A conversation belongs to the directory it began in; change this and the next message starts a new one. |
| `notify` | `true` | A reply that finishes while its tab isn't in view, and leave asked on a tab that isn't, come as a desktop notification ("Claude replied", with the start of the reply). Clicking it opens the plate on that tab with the reply in view; one per tab, a newer one in the old one's place, taken back once the reply is seen. `false` for none. |
| `focus` | `false` | Focus mode, on the CLAUDE CODE tabs: each stretch of tool calls in the conversation is one summary row ("Read 4 files, ran 3 commands"), counted from the calls themselves, which opens on a click to the calls as they are shown without it. What Claude says, failed and refused calls and its questions always show. The FOCUS key in the assistant's header turns it on and off. A view only: nothing kept changes. |
| `detached` | `true` | Claude runs apart from the shell (a systemd scope of its own, `criticality-assistant-<tab>-<id>.scope`, or a daemon where there is no user manager), so a turn under way, agents in the background and leave being asked carry on through a restart, a crash or a rebuild of the shell, which takes them up again as they were. Not through a logout or a reboot. `crit-shell ipc call assistant jobs` lists what runs, `assistant stopJob` ends one. A scope stays listed by `systemctl --user` while anything Claude started still runs in it (a shell it restarted among them): `assistant jobs` says whether a job runs, and stopping such a unit stops those programs too. `false`: Claude is the shell's own child and stops with it. See [a turn outlives the shell](manual.md#a-turn-outlives-the-shell). |
| `remoteHost` | `""` | The machine `crit-remote` goes to when it is not told one: a host as `ssh` knows it (a name in `~/.ssh/config`, `user@host`), with this shell running on it. Its assistant is then had in a terminal here: read, written to, and given leave. Empty: it asks to be told. See [from another machine](manual.md#from-another-machine). |
| `dictation` | `["whisper-cli", "-nt", "-np", "-m", "~/.local/share/whisper/ggml-base.en.bin", "-f"]` | The command that writes out what was dictated: the recording (a 16 kHz WAV file) is added to the end, and what it prints is typed in. `~` is the home directory. The default is whisper.cpp with its base English model, which has to be fetched to that path (`whisper-cpp-download-ggml-model base.en`). `[]` for no dictation. |
| `messageFont` | `""` | The face of what you and Claude say, and of the box you type in. Empty is the panel font (`appearance.font`). |
| `messageFontSize` | `0` | Its size in px, before `appearance.fontScale`. `0` is the shell's own (14). |
| `codeFont` | `""` | The face of the code in a reply. Empty is the panel font. |
| `codeFontSize` | `0` | Its size; `0` is the shell's own (12). |
| `commandFont` | `""` | The face of a tool's row in the conversation and of what leave is asked for. Empty is the panel font. |
| `commandFontSize` | `0` | Its size; `0` is the shell's own (12). |
| `summaryFont` | `""` | The face of the panel's own notes, of messages waiting their turn and of an agent's line in the agents list. Empty is the panel font. |
| `summaryFontSize` | `0` | Its size; `0` is the shell's own (11). |
| `fileLinks` | `true` | Paths in a reply (absolute, `~/`, or from a Claude Code tab's folder, with a `:line` or without) are links once they are found to be there: a click opens the file with `xdg-open`, or a text file given a line in the shell's editor at that line. Whether each is there is asked off the GUI thread and kept a while. |
| `markdown.heading1` | `""` | A `#` heading. Empty: the scheme's `coolant`. |
| `markdown.heading2` | `""` | A `##` heading. Empty: the scheme's `pink`. |
| `markdown.heading3` | `""` | A `###` heading and every smaller one. Empty: the scheme's `hazard`. |
| `markdown.strong` | `""` | **Strong** words. Empty: the scheme's `bright`. |
| `markdown.emphasis` | `""` | *Emphasised* words. Empty: the scheme's `lavender`. |
| `markdown.link` | `""` | A link. Empty: the scheme's `sky`. |
| `markdown.code` | `""` | `Inline code` (a fenced block keeps its language's colours, on the glass). Empty: the scheme's `uranium`. |
| `markdown.quote` | `""` | A `>` quote. Empty: the scheme's `label`. |
| `markdown.bullet` | `""` | The markers of a `-` list. Empty: the scheme's `hazard`. |
| `markdown.number` | `""` | The numbers of a `1.` list. Empty: the scheme's `hazard`. |
| `markdown.table` | `""` | The words in a table. Empty: the scheme's `teal`. |

<!-- /keys -->

## timer

A timer and a stopwatch on a plate out of the right frame, below the
calculator (`criticality:timer`, `criticality:stopwatch`, or
`crit-shell ipc call timer toggle`). See
[Timer and stopwatch](../README.md#timer-and-stopwatch).

<!-- keys timer -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves it out: no slot, and the shortcuts, the IPC and the tool rack's keys for it do nothing. |
| `handle` | `true` | A lit slot in the right frame, below the calculator's, that opens and closes it. It glows while the timer or the stopwatch runs and flashes red when the timer goes off. |
| `ring` | `30` | Seconds the bell rings when the timer goes off. `0` rings no bell (the toast and the flashing slot only); `-1` rings until it is stopped. |
| `presets` | `[1, 5, 10, 25]` | The preset keys over the keypad, in minutes; one starts the timer at once. Four fit. |

<!-- /keys -->

## calendar

The full calendar: a window of its own (the key in the dashboard's month,
the bar clock's panel, `criticality:calendar`, `:calendar` in the
launcher, or `crit-shell ipc call calendar toggle`), with entries and their
reminders. Entries are kept in `$XDG_STATE_HOME/criticality/calendar.json`.

<!-- keys calendar -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves it out: its window shuts, no key on the month panels, the rack or the launcher, the shortcut and IPC do nothing, and no reminders. |
| `size` | `0.5` | The share of the screen's area its window opens at, 0.2 to 0.9, in the screen's shape. Once you resize the window it opens at your size. |
| `reminders` | `true` | Send a notification when an entry's reminder falls due. `false` keeps the entries and says nothing. |
| `subscriptions` | `[]` | Read-only calendars shown beside your entries: `{ "name", "url", "colour" }` each. The `url` is a feed's (`webcal://` is read as `https://`; CalDAV through its ICS export URL) or an `.ics` file's path (`~` is home), read again at every refresh. The calendar's import key (`I`) adds and drops them. Times are converted to local time. Fetched with curl and cached in `$XDG_CACHE_HOME/criticality/calendar`. They never remind and can't be edited. |
| `refresh` | `30` | Minutes between fetches of the subscriptions (5 at the least). |

<!-- /keys -->

## shiftlog

The shift log's window (`crit-shell ipc call shiftlog toggle`): its
OVERVIEW tab groups the work orders by the start of their titles.

<!-- keys shiftlog -->
| Key | Default | What it does |
|---|---|---|
| `groups` | `[]` | The groups of the OVERVIEW tab, by the start of a work order's title before its first `:` ("panels" takes "panels: the clock drifts"), case ignored, in this order. Empty: a group for every start the titles have. |
| `syncFolder` | `""` | A folder that something else keeps the same on every machine (`~/Sync/shiftlog`, by Syncthing say), to carry the work orders between them: each machine writes its own to a file of its own there, `shiftlog-<hostname>.json`, and merges in the others' (the newer version of each order wins, a scrapped one stays scrapped), by itself whenever one changes, and on the SYNC key or `shiftlog sync`. The folder is not made here. The orders' pictures go along, as WebP files in `shots/` there. Empty: off. |
| `sync` | `""` | Used when `syncFolder` is empty: a file in a git checkout to carry the work orders between machines through (`~/notes/shiftlog.json`). The SYNC key in the window's header, and `shiftlog sync`, merge the orders here with the ones there (the newer version of each wins, a scrapped one stays scrapped), write both, and commit and push that file alone. The checkout is pulled only when nothing else in it has changed. Pictures stay on the machine they were taken on. Empty: off; with both empty there is no key. |

<!-- /keys -->

## clock

The clock panel's world clocks and wake alarms. Wake alarms are set on the
panel or with `crit-shell ipc call alarm add 07:30 mon-fri Wake` (`list`,
`remove <id|time>`, `enable`, `disable`, `stop`, `snooze`) and kept in
`$XDG_STATE_HOME/criticality/wake-alarms.json`.

<!-- keys clock -->
| Key | Default | What it does |
|---|---|---|
| `zones` | `[]` | World clocks: `{ "label": "Tokyo", "tz": "Asia/Tokyo" }`, tz from the TZ database. Their offsets are asked of `date` once a minute while the panel is out. |

<!-- /keys -->

## terminal

A terminal on a tray that ejects from under the dashboard, from the key at
the right of its selector (`criticality:terminal`, `crit-shell ipc call
terminal toggle`, or `:term` in the launcher). See the README's Dashboard
section for its keys.

<!-- keys terminal -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` leaves it out: no key on the dashboard, and the shortcut and IPC do nothing. |
| `columns` | `80` | The grid's width in characters (20 to 300). The tray is as wide as this makes it. |
| `rows` | `18` | Its height in lines. On a screen too short for them under the dashboard's current page, it takes as many as fit (at least 4). |
| `fontSize` | `13` | The text's size in px, before `appearance.fontScale`. The font is `appearance.font`. |
| `shell` | `""` | The program it runs, as a path. Empty is `$SHELL`. |
| `scrollback` | `2000` | Lines kept above the screen, for the wheel and Shift+PageUp. `0` keeps none. |

<!-- /keys -->

## toasts

Short status messages that come up out of the bottom frame edge beside the
bar, on the focused screen, and go back down a few seconds later. Hovering
one holds it; a click puts it away. Under a fullscreen window only alarms
show. The battery warnings and Wi-Fi connections use them whatever the keys
below say, as long as `enabled` is on. Scripts can raise their own with
`crit-shell ipc call toast post <title> <message> <icon> <level>`.

<!-- keys toasts -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | Show toasts. `false` turns them all off, the battery warnings' included. |
| `timeout` | `5000` | How long a toast stays, in ms. Alarms (the `error` level) stay twice as long, and the annunciator's six times, while there is an ACK key on them to press. |
| `charger` | `true` | A toast when the charger is plugged in or pulled, with the charge. Only on machines with a battery. |
| `audioDevice` | `true` | A toast when the default output or input device changes, naming the new one. |
| `silence` | `true` | A toast when notification popups are silenced or turned back on. |
| `keepAwake` | `true` | A toast when keep-awake is turned on or off. |
| `powerProfile` | `true` | A toast when the power mode changes: from the power supply panel, another program, or the laptop's own power-mode key. |

<!-- /keys -->

## battery

Low-battery warnings, as toasts. Nothing happens on machines without a
battery, or while charging; plugging in re-arms every warning.

<!-- keys battery -->
| Key | Default | What it does |
|---|---|---|
| `warnLevels` | `[20, 10, 5]` | Charge levels, in %, to warn at on the way down, once each. The lowest two are alarms (red, with hazard striping); the lowest is "station blackout imminent". After a resume below several levels, only the lowest is shown. `[]` turns the warnings off. |
| `criticalLevel` | `3` | At or under this charge, a toast stays up and counts down a minute to `criticalAction`. Plugging in calls it off. `0` turns this off. |
| `criticalAction` | `"hibernate"` | What happens when the minute runs out: `"hibernate"`, `"suspend"` or `"shutdown"`, using the commands in [session](#session). `""` only warns. Hibernating needs swap at least the size of your memory, set up as the resume device; if it isn't, choose `"suspend"`. |
| `followPlatformProfile` | `true` | Some laptops have a power-mode key that changes only the firmware's profile (`/sys/firmware/acpi/platform_profile`), not the power-profiles daemon the power supply panel uses, so the key moves half of the power mode. With this on, the shell sets the daemon's profile to match when the firmware's changes by itself. It asks up to three times; if the daemon still hasn't followed, the panel goes back to the mode the daemon has, a toast says so, and the annunciator's LOAD DISPATCH MISMATCH window lights. |
| `autoSaver` | `false` | The auto saver (the power supply panel's AUTO SAVER switch): power saver when the charger comes out, and the mode it had before back when the charger goes in. It waits a moment after the charger so that TLP, which switches the mode by itself, goes first. A mode picked by hand on battery is kept. |

<!-- /keys -->

## emoji

The emoji and symbol picker (`criticality:emoji`, `criticality:symbols`, or
`crit-shell ipc call emoji toggle`).

<!-- keys emoji -->
| Key | Default | What it does |
|---|---|---|
| `type` | `true` | Paste the pick into the window you were typing in, as well as copying it: Hyprland presses Ctrl+V there (Ctrl+Shift+V in a terminal). `false` only copies it to the clipboard. |
| `font` | `""` | The colour emoji font family. `""` is Noto Color Emoji, which the Nix package brings. Symbols are drawn in `appearance.sansFont`. |
| `columns` | `14` | Glyphs across the picker, 8 to 28. |
| `rows` | `6` | Rows of glyphs on show before the grid scrolls, 3 to 14. |

<!-- /keys -->

## tools

The tool rack (`criticality:tools`, or `crit-shell ipc call tools toggle`):
screenshot, text grab, colour pick, emoji, clipboard history, cheatsheet,
calculator, timer, stopwatch and key trace on one plate in the middle of the
screen. The clipboard history
(`criticality:clipboard`) reads what cliphist keeps, so something has to
run `wl-paste --watch cliphist store`.

<!-- keys tools -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` turns off the tool rack and its clipboard history. |
| `paste` | `true` | Enter on a clipboard entry puts it back on the clipboard and pastes it into the window you were in: Hyprland presses Ctrl+V there (Ctrl+Shift+V in a terminal). Shift+Enter only copies. `false` only copies. |
| `keyNames` | `{}` | Names the key trace shows for keys, by XKB key code (the code the trace reads out), for keys that have no name of their own: `{ "248": "MODE" }`. A key the kernel doesn't know arrives as key code 248 and reads UNKNOWN. |
| `zones` | `["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]` | The time zones the converter shows a time in, by their IANA names (`"Asia/Tokyo"`), in that order. |
| `soundTrimDefault` | `false` | WAV, MP3, FLAC, Ogg, Opus, M4A, AAC, AIFF, WavPack and MKA files open in TRIM SOUND from anywhere on the desktop (`xdg-open`, a file manager's double click). `false` gives them back to whatever opened them before. It writes `~/.config/hyprland-mimeapps.list`, never `mimeapps.list`. |
| `pickKeys` | `false` | The pick mode (`ipc call pick toggle`) takes the keyboard while it is on, so that Escape leaves it wherever the keyboard was, and its card's keys work (C, W, the arrows): nothing can be typed anywhere meanwhile. `false`: the keys go where they went, Escape leaves the mode only while a panel or window of the shell has the keyboard (its key again and a right press always do), and the card is worked with the pointer. See [the manual](manual.md#the-pick-mode). |

<!-- /keys -->

## osk

The on-screen keyboard: a keyboard for touchscreens that floats over the
windows. Toggle it with `crit-shell ipc call osk toggle`; drag its header,
or two fingers on its keys, to move it.

<!-- keys osk -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `false` | Run it. It becomes the seat's input method, so nothing else may be one: not squeekboard, fcitx5 or ibus. |
| `show` | `"touch"` | What brings it up by itself: `"touch"` a tap on the touchscreen in a text field (a tap anywhere else brings nothing, whether a field has focus or not; see `inputFile`), `"always"` every field that takes focus, `"never"` only by hand. |
| `inputFile` | `""` | The file a gesture daemon writes `touch` to at every tap on the screen and `keys` at a hardware key or the pointer, for `"touch"`. A tap brings the keyboard up if a text field takes focus or moves its cursor at that moment; a hardware key puts it away. `""` is `$XDG_RUNTIME_DIR/criticality-input`. `crit-shell ipc call osk input touch` does the same. |
| `width` | `0.5` | How wide it is, as a share of the screen (at least 480 pixels). The keys grow with it, up to a limit. |
| `layout` | `"us"` | The XKB layout of the keymap it types with. Characters it lacks, like é or €, are sent as text to the field instead. |
| `preview` | `true` | Show the key under your finger above it, larger. Never shown in a password field. |
| `swipe` | `true` | Swipe typing: draw a finger across a word's letters without lifting, and the word goes in when it lifts, with runners-up in the header to tap. Letters page only, never in a password field. |
| `words` | `""` | The swipe word list: a file of lines `word frequency` (the frequency optional), commonest first. `""` is the English list that comes with the shell (`assets/words/en.txt`, 40,000 words). |

<!-- /keys -->

## sounds

Panel sounds: switches and keys, drawers and the dashboard dropping onto its
chock, the annunciator's horn, the lock's doors. They play on the default
output as a stream of their own ("Criticality Shell sounds" in a mixer),
which exists only while something sounds. The files are in `assets/sounds`,
most of them recorded, the small clicks synthesised by
`tools/gen-sounds.py`; `python3 tools/gen-sounds.py --list` says what most
are for.

<!-- keys sounds -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | Play them. |
| `source` | `"shell"` | Whose sounds are heard. `"shell"`: the panel sounds, and the desktop's event sounds stand down while the shell runs (GTK's `org.gnome.desktop.sound event-sounds` is turned off, and `$XDG_RUNTIME_DIR/criticality-sounds` reads `shell <pid>` for scripts to check). `"system"`: the shell is silent and the desktop's are back on. |
| `volume` | `0.5` | How loud, 0 to 1, on top of the output's own volume. |
| `speed` | `1` | Playback rate of the shell's sounds, 0.25 to 4: `2` twice as fast (and higher), `0.5` half. |
| `followAnimation` | `false` | The sounds' rate follows `appearance.animationSpeed` (its inverse: slower animations, slower sounds), overriding `speed` while animations are on. |
| `muted` | `[]` | Sounds left out, by name or the start of one: `"geiger"` silences `geiger-1` to `geiger-3`, `"toast"` every toast, `"key"` the keys. |
| `horn` | `6` | Seconds the horn sounds for an alarm nobody acknowledges. `0` is no horn, `-1` until it is acknowledged. Warnings only chime, once. |
| `geiger` | `true` | The radiation monitor clicks at each count while the core monitor is open. |
| `directory` | `""` | A directory of your own `.wav` files (16-bit or float, any rate). One named like a bundled sound, e.g. `drop.wav`, plays instead of it. `~` works. Read when the shell starts. |
| `own` | `{}` | A sound file of your own for one sound, by the sound's name: `{ "toast-error": "~/Music/klaxon.ogg" }`. Any format ffmpeg reads; the first 30 seconds are made into a WAV under `$XDG_STATE_HOME/criticality/sounds-own`, again when the file changes. It wins over `directory` and the bundled sound. A name alone is one of the shell's own files: `{ "bell": "alarm.wav" }`. Set from Settings, Sounds, Your sounds. |
| `awake` | `"never"` | When the output is held awake between sounds. An output that has gone to sleep takes a moment to wake, and a click that arrives that late is dropped: usually the first drawer after a quiet spell. `"never"`: the stream is paused two seconds after the last sound (pointing at the bar still wakes it ahead of time). `"mains"`: held awake while plugged in. `"always"`: on battery too. Not while the session is locked or the screens are off. Held awake, the sound card can't power down, which costs a little battery. |

<!-- /keys -->

## wallpaper

The wallpaper behind every screen, an image or one flat colour, picked in the
launcher with `:wallpaper` (`:wallpaper colour` is a colour selector: a hue
and saturation wheel with a level rod).

<!-- keys wallpaper -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | Draw the wallpaper. `false` leaves the background to another program (hyprpaper, swww, ...). |
| `directory` | `""` | Where `:wallpaper` looks for images (JPEG, PNG, WebP, BMP), down to three folders deep. `~` works. `""` is `Wallpapers/` in your XDG pictures directory. |
| `colour` | `""` | One flat colour in place of the image: `"#1a1b26"` (or `"#rgb"`), or `"scheme"` for the scheme's background colour, which follows the scheme. `""` is the image. A wallpaper or colour picked in `:wallpaper` afterwards wins, until you change this key again: whichever was set last is on. |
| `live` | `false` | The live reactor core in place of the image or colour: fuel assemblies glow with each CPU core's load, coolant streaks rise faster with memory use, the pool glow follows activity. It moves on the ambient tick (`appearance.ambientFps`) and holds still while locked, with the screens off, or under a fullscreen window. |

<!-- /keys -->

## colours

<!-- keys colours -->
| Key | Default | What it does |
|---|---|---|
| `apps` | `false` | The colours of other programs follow the scheme: GTK's (and its light or dark preference, theme and icon theme), Qt's through qtengine, and the borders and shadow of a Hyprland with a Lua config. A file the shell did not make is never written over: `crit-shell ipc call colours apps` says how each kind is hooked up, and the manual ("The colours of other programs") how to do it and which open programs change at once. Turned off, the colours from before come back. Terminals keep their own. |
| `fromWallpaper` | `false` | Draw the colour scheme from the wallpaper image (`tools/gen-schemes.py --from-image`) into `$XDG_STATE_HOME/criticality/wallpaper-scheme.txt` and switch to it whenever the wallpaper changes. `:scheme` offers "from wallpaper" while an image is on, whatever this says. |

<!-- /keys -->

## settings

The settings window (`criticality:settings`, `:settings` in the launcher, or
the gear in the control panel).

<!-- keys settings -->
| Key | Default | What it does |
|---|---|---|
| `size` | `0.25` | The share of the screen's area the window's plate opens at, 0.1 to 0.9, in the screen's shape: `0.25` is half its width and half its height. Its two trays have their room beside it. The other app windows open at this share whole. They are windows, so you can resize them from there. |
| `snapshots` | `12` | How many copies of `shell.json` are kept to go back to (0 to 50): the file as it stood before it was changed, by the shell or by hand, one a minute at the most, in `$XDG_STATE_HOME/criticality/shell-snapshots`. The settings window lists them (Panels, Go back). `0` keeps none; the ones already there stay. See [the manual](manual.md#going-back-to-an-earlier-shelljson). |

<!-- /keys -->

Other panels' sizes: `launcher.width` and `launcher.shown`,
`terminal.columns` and `terminal.rows`, `osk.width`, `notifications.logWidth`,
`emoji.columns` and `emoji.rows`, `bar.width`; the calendar's window opens
at `calendar.size`. The dashboard, control panel,
calculator and tool rack are as large as the instruments on them, and follow
`appearance.fontScale`.

## logging

The shell's log, `$XDG_STATE_HOME/criticality/shell.log`
(`~/.local/state/criticality/shell.log`; `$CRITICALITY_LOG` names another
file, or `off`). It's on disk, so unlike Quickshell's and Hyprland's logs
(in the runtime directory) it survives a crash or a hard reboot. See
[Logs](../README.md#logs).

<!-- keys logging -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` writes nothing. |
| `level` | `"info"` | The least the shell's own lines are written at: `"debug"`, `"info"`, `"warn"` or `"error"`. Qt's and Quickshell's messages are written from warnings up whatever this says. |
| `debugCategories` | `[]` | Categories written down to debug whatever `level` says. One takes in those under it: `"qs.dbus"` covers `"qs.dbus.properties"`. The shell's are `action` (every panel, drawer and tool asked for) and `hypr` (every Hyprland event); Qt's and Quickshell's work too (`"qml"` for `console.log`). |
| `maxSizeKb` | `2048` | The file is rotated at this size (at least 64): `shell.log.1` is the newest old one. |
| `keep` | `3` | Old files kept. |
| `heartbeat` | `60` | Seconds between heartbeat lines: load, free memory, the shell's size and how late its main thread ran. A gap in them dates a freeze. `0` for none. |
| `stallSeconds` | `5` | A watchdog writes it down when the shell's main thread hangs this long, while it hangs. `0` turns it off. |

<!-- /keys -->

## alarms

The annunciator board: alarm windows for things nothing else on the bar
watches. See [Annunciator](../README.md#annunciator) for how the board
behaves.

<!-- keys alarms -->
| Key | Default | What it does |
|---|---|---|
| `enabled` | `true` | `false` checks nothing, leaves the board dark and hides the bar's alarm lamp. |
| `interval` | `60` | Seconds between checks of the slow alarms (failed units, the journal, filesystems, the restart check). At least 10. Drive health is read every thirtieth check. |
| `toast` | `true` | Raise a toast when an alarm trips, with an ACK key for that alarm. |
| `disabled` | `[]` | Windows to leave out of service, by key. See the table after this one. |
| `diskPercent` | `90` | A filesystem at or over this percentage full trips `volume`. |
| `memoryPercent` | `92` | Memory at or over this percentage in use trips `pressure`. |
| `loadPerCore` | `1` | The 5 minute load average at or over the core count times this trips `load`: `1` trips at 8 on 8 cores, `1.5` at 12. Builds and test runs keep the load over the core count for minutes on end; raise this if they trip it. |
| `journalPriority` | `2` | Journal messages at this priority or worse trip `journal`. `2` is critical. `3` takes in errors, which some kernels and services write constantly, so pair it with `journalIgnore`. |
| `journalMinutes` | `15` | How far back the journal check looks, in minutes. The alarm clears once the messages are older than this, or as soon as you ACK it: messages you have seen are done with, and only new ones raise it again. |
| `journalIgnore` | `[]` | Journal messages containing any of these strings are passed over. |
| `chargerWatts` | `0` | A USB-C charger offering fewer watts than this trips `charger`, on machines whose port reports what it negotiated. `0` leaves that out: the window then goes only by the battery draining while plugged in. |
| `flakeLock` | `""` | A `flake.lock` to watch for age. `""` tries `/etc/nixos/flake.lock`. `~` works. With no such file the `burnup` window is out of service. |
| `flakeInput` | `"nixpkgs"` | The input in that lock file whose age counts. |
| `flakeDays` | `30` | The input pinned this many days ago or more trips `burnup`. `0` turns the alarm off. |
| `history` | `500` | How many turns of the windows (trips, ACK, clears, returns, RESET) the alarm history keeps, in `$XDG_STATE_HOME/criticality/alarm-history.json`; past that the oldest go. `0` keeps no record. The HISTORY key under the board opens it. |

<!-- /keys -->

The windows:

| Key | On the board | Trips when |
|---|---|---|
| `outlet` | CORE OUTLET TEMP HI | The CPU is over `plant.tempWarn`. |
| `pressure` | PRIMARY PRESS HI | Memory in use is over `memoryPercent`. |
| `load` | NEUTRON FLUX SUSTAINED HI | The 5 minute load average is over the number of cores. |
| `battery` | STATION BATTERY LO | On battery, at or under the highest of `battery.warnLevels`. |
| `charger` | OFFSITE POWER DEGRADED | Plugged in, and the battery has still been running down for a minute and a half: the charger can't keep up. Or it offers under `chargerWatts`. |
| `dispatch` | LOAD DISPATCH MISMATCH | The laptop's power-mode key changed the firmware's power profile, and the power-profiles daemon still hadn't followed after three tries (see `battery.followPlatformProfile`). Clears when the two agree again. |
| `units` | SAFETY SYSTEM FAULT | A system unit has failed (`systemctl --failed`). |
| `userUnits` | AUX SYSTEM FAULT | One of your user units has failed. |
| `journal` | PLANT COMPUTER CRITICAL | The journal holds recent messages at `journalPriority` or worse. |
| `trip` | UNPLANNED SHUTDOWN | The machine last went down without shutting down. Needs `logging.enabled`. |
| `volume` | STORAGE POOL LEVEL HI | A filesystem is over `diskPercent`. |
| `drive` | STORAGE POOL INTEGRITY | A drive reports SMART trouble, read through UDisks. |
| `burnup` | FUEL BURNUP HI | The `flakeLock` pin is older than `flakeDays`. |
| `restart` | RESTART REQUIRED | On NixOS, the running kernel isn't the one the current system has installed. |
| `vpn` | CONTAINMENT VPN LOST | A VPN went down without the shell's lever and stayed down for 10 s (`network.vpn.alarm`). |
| `netmon` | EFFLUENT RADIATION HI | With `netmon.watch` on, the effluent monitor has a red mark that isn't trusted. A new one rings it again after ACK; a report line opens the monitor on it. |
| `ids` | PERIMETER INTRUSION | With `netmon.ids.enabled`, the packet detector raised an alert at `ids.minSeverity` or worse. Red for severity 1, amber otherwise. ACK puts the alerts to rest. |
| `firewall` | CONTAINMENT PRESSURE HI | With `netmon.firewall.enabled`, the firewall refused `firewall.burst` connections from one source inside `firewall.window` seconds. ACK puts the burst to rest. |

Red windows are alarms and amber ones (`load`, `battery`, `charger`, `dispatch`, `userUnits`,
`volume`, `burnup`, `restart`, `firewall`, and `ids` below severity 1) are warnings.

## hosts

Settings a machine has of its own, for a `shell.json` shared by several
(kept in git, say). Each entry is a host name, as in `/etc/hostname`, and
under it a part of `shell.json` written as the whole file is: the shell on
that machine runs with it laid over the rest, and the other machines never
see it.

```json
{
  "appearance": { "fontScale": 1 },
  "bar": { "side": "top" },
  "hosts": {
    "yoga9i": { "appearance": { "fontScale": 1.2 }, "bar": { "side": "left" } },
    "vengeance": { "plant": { "tempWarn": 90 } }
  }
}
```

- **It is merged key by key.** An object (a section, or a map such as
  `sounds.own`) takes the entry's keys and keeps its other ones, so an
  entry can add to a map or change one of its keys. A list, a number or a
  string replaces the shared one whole.
- **A null takes a key out.** A key set to `null` in an entry is taken out
  of what that machine runs with: a key of a shared map is dropped there
  (`"sounds": { "own": { "power-on": null } }`), and a setting goes back
  to its default. The settings window writes such a null itself when a
  key of a map is taken out on a machine whose entry holds the map. A
  whole section set to `null` (`"files": null`) puts every key of it at
  its default there, and its keys count as this machine's: a change to
  one replaces the null with the section's defaults and that change.
- **Edits apply live**, as anywhere in the file: an entry changed or taken
  out is followed at once, and a key it no longer has goes back to the
  shared value (or the default).
- **Changes stay where they belong.** A key this machine has in its entry
  is written there when the settings window changes it, and so is the bar
  dragged to another edge and any other change the shell writes itself;
  every other key is written to the shared part. The bar's sizes
  (`bar.sideSizes`, and `bar.width` or `bar.height` put back as it moves)
  go where `bar.side` is, so a bar moved on one machine leaves the others'
  sizes alone. The settings window marks
  such a key with a HOST tag, and its right-click menu (and the details
  pane) gives a key a value of this machine's own or takes it back to the
  shared one.
- `$CRITICALITY_HOST`, set, is the name looked up in place of
  `/etc/hostname`.
- `plant.hosts` and `idle.hosts` still work as before, and win over
  `hosts` for the keys they give.

<!-- keys hosts -->
| Key | Default | What it does |
|---|---|---|
| `hosts` | `{}` | Settings a machine has of its own, for one shell.json shared by several: a host name (as in `/etc/hostname`) to a part of this file, laid over the rest when the shell runs on that machine, as in `{ "yoga9i": { "appearance": { "fontScale": 1.2 }, "bar": { "side": "left" } } }`. Objects are merged key by key, and a key set to null here is taken out (a host can drop a key of a shared map); a list or a value replaces the shared one. A change to a key the machine has here (the settings window, the bar dragged to another edge) is written here, and to the shared key otherwise. `plant.hosts` and `idle.hosts` still work, and win over this. |

<!-- /keys -->

## Example

A file that changes a few things and leaves everything else at its default:

```json
{
  "appearance": {
    "font": "Hack Nerd Font Mono",
    "fontScale": 1.1,
    "ambientFps": 0
  },
  "bar": {
    "clock": { "twentyFourHour": false, "showSeconds": false },
    "workspaces": { "specialOrder": ["special", "sysmon", "explorer"] }
  },
  "dashboard": {
    "weather": { "location": "Chicago", "fahrenheit": true }
  },
  "launcher": { "prefix": ["app2unit", "--"] }
}
```
