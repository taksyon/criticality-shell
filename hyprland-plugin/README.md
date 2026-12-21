<!-- hyprland-plugin/README.md -->
# criticality-scram

criticality-shell's Hyprland plugin: the SCRAM window close. A closing
window loses its picture like a control-room monitor whose feed is cut: it
tears, snows and splits under a flashing SCRAM plate, folds to a line and a
dot that cools, and only then does the window go. What it looks like and
which closes play it: [the manual](../docs/manual.md#scram-close). The
shell drives it from `closeEffect` in its own settings.

It also carries the shell's other compositor-side pieces, each with options
of its own (`plugin:crit_<name>:*`):
[focus leaving a floating window](#focus-leaving-a-floating-window),
[palm rejection](#palm-rejection).

Hyprland 0.57+ with a Lua config, GL renderer.

## Build and load

With Nix, the Home Manager module does both:
`programs.criticality-shell.hyprland.plugin.enable = true` builds it against
`pkgs.hyprland` and `criticality.lua`'s `setup()` loads it. Or
`nix build .#hyprland-plugin` (against the flake's own nixpkgs).

Without: `make` here (needs the running Hyprland's headers through
`pkg-config hyprland`), then in `hyprland.lua`
`require("criticality").setup({ plugin = "/path/to/criticality-scram.so" })`,
or `hl.plugin.load(path)` yourself. It refuses to load into any Hyprland but
the one it was built against: rebuild after each Hyprland update.

## Closing

```lua
hl.plugin.scram.close()                     -- the focused window
hl.plugin.scram.close("address:0x5f3a...")  -- any selector the dispatchers take
require("criticality").close()              -- the same, or a plain close without the plugin
```

The effect plays over the window while it is still in its tile; the close
goes out at `close_at` of the burst. The plugin also registers a classic
dispatcher, `scram:close`, with the selector as its argument. Any other close
gets the effect too, played over where the window was.

## Options

`plugin:crit_scram:<name>`, set as `hl.config({ plugin = { crit_scram = {
... } } })`. The shell sets several of them (and the colours, with
`closeEffect.themed`) after every config reload. Colours: `0` is the built-in
one, otherwise a colour string such as `"rgba(ffb547ff)"` (alpha ignored).

| Option | Default | |
|---|---|---|
| `enabled` | `1` | `0`: windows close as usual; `close()` still closes |
| `duration` | `650` | the burst, ms (100–5000) |
| `fade` | `140` | the overlay's fade after the window has gone, ms |
| `hold` | `1000` | longest wait after the burst for the window to go, ms |
| `close_at` | `1.0` | when `close()` sends the real close, as a fraction of the burst |
| `announce` | `1` | post `scram>>ADDRESS,CLASS` on the event socket as an effect starts |
| `intensity` | `1.0` | how hard the picture breaks up, 0–3 |
| `static` | `0.45` | snow |
| `split` | `0.5` | colour channels parting |
| `shear` | `0.6` | bands slipping sideways |
| `collapse` | `1.0` | the power-off: picture to a line to a dot (0 = none) |
| `collapse_at` | `0.55` | where in the burst it begins |
| `backdrop_alpha` | `0.92` | the dead screen round the shrinking picture |
| `col.glow` | amber | the trace and dot |
| `col.split_a`, `col.split_b` | red, teal | the fringes |
| `col.backdrop` | near black | the dead screen |
| `caption` | `"SCRAM"` | the plate's word; `""` for no plate |
| `font` | `"monospace"` | |
| `caption_size` | `18` | pt |
| `caption_at` | `0.12` | when it lights (it goes out as the tube folds) |
| `caption_blink` | `90` | flash half-period, ms; 0 steady |
| `caption_padding` | `12` | px |
| `plate_alpha` | `0.9` | 0: the word alone |
| `col.caption` | white | the word and the plate's rim |
| `col.plate` | red | |
| `min_size` | `80` | smaller windows close plainly, px |
| `ignore_children` | `1` | dialogs and parented windows close plainly |
| `ignore_class` | `^(xdg-desktop-portal.*)$` | ECMAScript regex |
| `ignore_title` | `""` | ECMAScript regex |

`caption`, `font`, `caption_size` and `col.caption` are drawn into a cached
texture that is redrawn on a config reload; everything else is read every
frame.

## How it draws

At `RENDER_POST_WINDOWS` each effect runs one fragment shader
(`shader.hpp`) over the window's captured last frame into a framebuffer of
its own, and hands that to the render pass as a plain texture, so Hyprland
still places, clips and damages it. The plate is two pass elements on top.
The window's own close animation is switched off while the effect covers it
(and given back if the window outlives the hold), so it never reappears.

## Focus leaving a floating window

`plugin:crit_focus:float_leave` (default `0`): with `1`, a focused floating
window loses keyboard focus, and so reads inactive (border, dim,
`activewindow>>,`), when the pointer leaves it for the bare desktop. Plain
Hyprland with `input:follow_mouse = 1` keeps it focused there: empty desktop
is a background layer (a wallpaper) or nothing, and neither takes focus.
The shell sets it from `windows.unfocusOnLeave`.

```lua
hl.config({ plugin = { crit_focus = { float_leave = 1 } } })
```

The rules:

- Only a *leave* counts: the pointer has to have been over the focused
  window (its surface, the border grab area, its popups) since it got
  focus, and then move to over no window at all. A window focused from the
  keyboard, a keybind, the shell's switcher or by opening while the pointer
  was out on the desktop keeps focus until the pointer has been in and out.
  A pointer that doesn't move never unfocuses, even when the window moves
  or shrinks off it; nor does the next nudge after that: the window has to
  still be under the spot where the pointer was last over it.
- The desktop is a background or bottom layer surface (the shell's
  wallpaper), or no surface. Moving onto a top or overlay layer (the bar,
  the frame, a popout) or any popup is neither in nor out: focus stays, and
  carrying on from there to the desktop still counts as leaving. Moving
  onto another window is Hyprland's own follow_mouse, which focuses it.
- Coming back over the window, Hyprland focuses it again (follow_mouse
  focuses the window under the pointer whenever nothing has the keys).
- Nothing happens while `follow_mouse` isn't `1`, a mouse button is held
  (a drag, a text selection) or a window is being moved or resized, a popup
  menu holds a grab, a drag and drop runs, the pointer is confined or
  locked, the session is locked, a layer with exclusive keyboard
  interactivity is up, a layer surface rather than the window has the keys,
  an X11 app has a menu, dropdown or tooltip open (a mapped
  override-redirect window of the same process: those take no Wayland
  grab, and Hyprland counts the pointer over them as over the focused
  window), or the window is fullscreen or has the `no_follow_mouse` rule.
  Tiled windows are never unfocused.
- Touch never unfocuses: a tap is a click, and Hyprland's own touch-down
  refocus decides. A touch also resets the leave, so a mouse has to enter
  the window again before leaving counts. A pen hovering moves the pointer
  and counts like a mouse; a pen touching down is like a held button.
- Special workspaces are treated like any other: leaving a floating window
  on an open special workspace for its empty space unfocuses the window and
  leaves the special workspace open.

Each pointer motion only queues an idle callback; the decision is made
there, once Hyprland has handled the motion and whatever focus change it
made, from where the cursor then is. The hit test follows Hyprland's own
order (input-method popups, layer popups, overlay and top layers, windows
as follow_mouse picks them).

## Palm rejection

`plugin:crit_palm:*`: touches that are a hand resting on the screen rather
than a finger meaning it are held back from every app and from Hyprland's
own touch handling (refocus, edge swipes).
The shell sets these from its `touch` settings.

```lua
hl.config({ plugin = { crit_palm = { enabled = 1, pen_grace = 500 } } })
```

| Option | Default | |
|---|---|---|
| `enabled` | `0` | `1` turns it on (`0` here, so loading the plugin changes nothing) |
| `pen` | `1` | touches while a pen is in range: `0` left to libinput, `1` held back anywhere on the screen while that screen's own pen is near, `2` while any pen is |
| `pen_grace` | `500` | and for this long after the pen goes out of range, ms (0–5000) |
| `reach` | `30` | a touch landing closer than this to one held back is held back too, mm (`0`: no) |
| `cluster` | `0` | a touch landing closer than this to another that landed under `cluster_ms` ago is held back, mm (`0`: no) |
| `cluster_ms` | `150` | see `cluster` |

What it adds to libinput. libinput pairs a screen's pen with its
touchscreen (one device group) and, while the pen is in range, drops the
touches in a patch on the pen hand's side (the whole screen when the pen
reports no tilt), then lets touches through again 90 ms after the pen goes.
That misses the heel of the hand landing just after the pen lifts out of
range, and knuckles or fingers outside the patch. Here:

- **The pen.** With `pen = 1`, a touch landing anywhere on the screen while
  a pen of the same device group is in range, or under `pen_grace` after it
  left, is held back. A tablet on the desk (another device group) changes
  nothing; `pen = 2` counts any pen. Mice, lenses and totems on a tablet
  are not pens. A pen that has said nothing for 10 s is taken as gone, so a
  missed proximity-out can't keep the screen dead.
- **Reach.** A touch landing within `reach` of a touch still held back is
  the same hand: a resting palm held back by the pen keeps its knuckles and
  little finger out after the grace ends. Nothing is held back on reach
  alone, so it costs fingers nothing until something is already held back.
- **Cluster** (off by default). Two fingertips can't land centres a few mm
  apart; parts of one palm can. With `cluster` above 0, a touch landing
  that close to one that landed under `cluster_ms` before is held back.
  Only the later one: the first was already let through, and Hyprland
  can't take a touch back from an app (see below). It is off because the
  cost falls on pinches: a pinch out begins with thumb and finger together,
  often landing within 150 ms and 15 mm of each other, and a fast two-thumb
  typist on the on-screen keyboard lands neighbouring keys about as close.
  Losing the second finger turns a zoom into a pan, silently, in every
  app. Held back alone it would save only the palm's second contact.
  10 mm is a reasonable setting for someone who never pinches from closed
  fingers.

How a touch is held back: its down is cancelled before Hyprland looks at
it, so nothing is refocused, no workspace swipe starts and no client is
sent anything; every motion and the up with its id are then cancelled too,
until it lifts. Cancelling stops Hyprland's own touch handling, not other
listeners on the same event, and in 0.57.2 two still see held touches: a
drag and drop in progress (a file dragged with the pen) is dropped where
it is when a held touch lifts, and sent drag motion at a held touch's
spot while it moves; and Hyprland's bookkeeping (the last input was touch,
the last touch position, the last pointer activity) counts them. A down is never let through and taken back later, and a
touch let through is never held back part way, so no app or Hyprland
itself is left with half a touch. Distances come from the touchscreen's
size as libinput reports it, turned with the calibration matrix Hyprland
sets for `input:touchdevice:transform`; a screen of unknown size gets no
reach or cluster rule. Virtual touchscreens (a remote desktop) are left
alone.

Not handled: a touch already down when the pen arrives. libinput cancels
it, and Hyprland 0.57.2 passes the cancel on to no client, so the app never
hears that touch end. The `pen` rule keeps new touches out, which is the
common order (the pen first, then the hand). Nor is unloading the plugin
while it holds a touch: that touch's up then gets through, and Hyprland
counts it off the touch another finger still has down in an app, which
never hears that finger lift.
