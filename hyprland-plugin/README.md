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
[focus leaving a floating window](#focus-leaving-a-floating-window) and
[palm rejection](#palm-rejection). Window shapes are a plugin of their
own, [hyprshapes](https://github.com/taksyon/hyprshapes), which the shell
loads beside this one ([how the two get on](#windows-with-a-shape)).

Hyprland 0.57+ with a Lua config, GL renderer.

## Build and load

With Nix, the Home Manager module does both, for hyprshapes too:
`programs.criticality-shell.hyprland.plugin.enable = true` builds it against
`pkgs.hyprland` and `criticality.lua`'s `setup()` loads it. Or
`nix build .#hyprland-plugin` (against the flake's own nixpkgs).

Without: `make` here (needs the running Hyprland's headers through
`pkg-config hyprland`), then in `hyprland.lua`
`require("criticality").setup({ plugin = "/path/to/criticality-scram.so" })`,
or `hl.plugin.load(path)` yourself. It refuses to load into any Hyprland but
the one it was built against: rebuild after each Hyprland update.

### Tests

[tests/README.md](tests/README.md) has how a feature of the plugin gets
tested, step by step, and the tools for it (`tests/tools/`: a build with
warnings, shader checks, the symbol check against a Hyprland binary,
mutation testing, fuzzing). The two kinds of test, neither part of the
build:

- `tests/*.cpp`: unit tests of what needs no Hyprland (when a window
  counts as drawn in its shape), plain C++ with a small harness. From this
  directory: `g++ -std=c++26 -I. -fsanitize=address,undefined
  tests/*_test.cpp tests/check_main.cpp -o /tmp/crit-tests &&
  /tmp/crit-tests`.
- `tests/vm/`: this plugin and hyprshapes live in a Hyprland inside a
  NixOS test VM (QEMU in the Nix sandbox; nothing runs in your session),
  loaded through `criticality.lua` and sent what the shell sends, with
  screenshots measured px by px. `tests/vm/run.sh --flake <your system's
  flake> --host <host>`; see [tests/vm/README.md](tests/vm/README.md).

## Closing

```lua
hl.plugin.scram.close()                     -- the focused window
hl.plugin.scram.close("address:0x5f3a...")  -- any selector the dispatchers take
require("criticality").close()              -- the same, or a plain close without the plugin
```

The effect plays where the window is, while it is still in its tile: the
real window is hidden the moment its last frame is captured, so only that
copy tears and folds away, over whatever is behind it. The close goes out
at `close_at` of the burst. A fullscreen window leaves fullscreen first,
as Hyprland's own close has it, so the windows it covered come back in
under the fold. A window that doesn't close (an unsaved-changes prompt)
fades in again over the effect's fade once the hold runs out (fullscreen
again if it was). The plugin also registers a classic dispatcher,
`scram:close`, with the selector as its argument. Any other close gets the
effect too, played over where the window was while the neighbours move in.
The plugin sees such a close on the window's own unmap signal, before
Hyprland's `window.close` event: by then Hyprland has forgotten the
window's decorations, and a plugin loaded again after startup would
capture the window without its shadow. When there is no frame to capture
(a window not being drawn: on another workspace, an inactive group tab,
behind a fullscreen window; a call from inside a frame), or the window
lies across two monitors, there is no effect: the window closes with
Hyprland's own animation. Nor is there one for a window with the `no_anim`
rule, which closes with no animation at all. The shell's windows have that
rule while it restarts, as a stand-in takes each one's place.

## Options

`plugin:crit_scram:<name>`, set as `hl.config({ plugin = { crit_scram = {
... } } })`. The shell sets several of them (and the colours, with
`closeEffect.themed`) after every config reload. Colours: `0` is the built-in
one, otherwise a colour string such as `"rgba(ffb547ff)"` (alpha ignored).

| Option | Default | |
|---|---|---|
| `enabled` | `1` | `0`: windows close as usual; `close()` still closes |
| `duration` | `650` | the burst, ms (100–5000) |
| `fade` | `140` | the effect's fade after the window has gone, ms |
| `hold` | `1000` | longest wait after the burst for the window to go, ms |
| `close_at` | `1.0` | when `close()` sends the real close, as a fraction of the burst |
| `announce` | `1` | post `scram>>ADDRESS,CLASS` on the event socket as an effect starts |
| `intensity` | `1.0` | how hard the picture breaks up, 0–3 |
| `static` | `0.45` | snow |
| `split` | `0.5` | colour channels parting |
| `shear` | `0.6` | bands slipping sideways |
| `collapse` | `1.0` | the power-off: picture to a line to a dot (0 = none) |
| `collapse_at` | `0.55` | where in the burst it begins |
| `backdrop_alpha` | `0` | opt-in dead screen: a `col.backdrop` fill over the window's box, under the shrinking picture, at this opacity. `0`: nothing is drawn but the window's own picture |
| `col.glow` | amber | the trace and dot |
| `col.split_a`, `col.split_b` | red, teal | the fringes |
| `col.backdrop` | near black | the dead screen (with `backdrop_alpha` above 0) |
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

As the effect starts, the plugin captures the window's last frame
(`makeSnapshotFB`: the window with its border, shadow, group bar and
popups, its see-through parts kept) and then hides the real window by
warping its fade alpha to 0, so Hyprland draws none of it (surface,
popups, border, shadow, blur) while it keeps its tile, focus and input.
The window's own close animation is switched off too. Both are given back
if the window outlives the hold or the plugin is unloaded; after a real
close there is nothing to give back. While it is hidden, the plugin sends
the window's surfaces their frame callbacks and releases their FIFO locks
after each frame (as Hyprland's `render_unfocused` does for windows it does
not draw), so a client that waits on them still reads its close.

As each frame begins (`RENDER_BEGIN`) each effect runs one fragment shader
(`shader.hpp`) over that capture into a framebuffer of its own. That
framebuffer is one of Hyprland's own fadeouts (`Desktop::IFadeout`), drawn
by Hyprland in the window's plane (tiled, floating, over a fullscreen
window) and only with its workspace: a tiled window's copy stays under the
floating windows that were over it, a regular workspace's under a special
workspace open over it. Hyprland still places, clips, damages and
colour-manages it, and draws what the fadeout asks for round it: the
window's blur (its surface's rounded box, folded as the picture folds,
since the capture is taken without blur) and its `dim_around` (lifting as
the tube powers off). The box it draws is the window as it was drawn: the
surface, the border and every decoration's extents (the shadow, a group
bar), damaged whole every frame. The fold, the glow and the plate centre on
the window itself (surface and border), not on a lopsided shadow. The
shader works in premultiplied colour throughout and keeps the capture's
alpha: rounded corners and translucent windows stay see-through, nothing is
drawn outside the picture (the trace's glow aside, which is gone before the
box's edge), and the dot cools to nothing. It never adds colour past alpha;
where the capture itself has more (Hyprland's shadow under colour
management is premultiplied in linear light and encoded back), that passes
through as it was, so the first frame is the window. The framebuffer takes
the capture's format and colour description (FP16 and the work buffer's
description on a 10-bit or HDR monitor). The plate is pass elements over
all the windows (`RENDER_POST_WINDOWS`), scaled to fit inside the window,
and not drawn under an open special workspace.

Known limits:

- A floating window's copy is drawn after all the floating windows (the
  floating plane), so another floating window that was over it is under
  the copy for the burst. The caption plate is over every window.
- The blur put back is the surface's box folded as a whole: the bands
  slipping sideways in the burst move over it rather than with it. It is
  untested: in the test VM Hyprland has drawn no blur behind an open
  window, only behind one that fades out.
- While hidden the window still takes the pointer and the keyboard until
  it closes. Popups reaching past the box disappear at once.
- On an HDR monitor (or `render:fp16_sdr_tf` linear) the framebuffer is in
  the work buffer's linear (scRGB) description, like the capture, while the
  glow, fringe and static colours are written as sRGB values, so they look
  paler there. Converting them needs Hyprland's SDR-to-HDR luminance
  mapping, which the plugin does not reproduce; HDR is untested.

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

## Windows with a shape

Other shapes than a rectangle are the work of another plugin,
[hyprshapes](https://github.com/taksyon/hyprshapes) (they were
`plugin:crit_shape` here once). The shell loads both; neither needs the
other. When hyprshapes has given a window a shape, this plugin takes note
in three places:

- The window closes without the SCRAM: the effect folds a rectangle, and
  would run over the empty parts.
- Nothing is blurred behind it while it fades out. Hyprland draws that
  blur over the window's whole box, whatever its visible region says, so
  the empty parts would go blurred as it closes.
- With [focus leaving](#focus-leaving-a-floating-window) on, the pointer
  in an empty part of the focused window's own shape has not left it: the
  window keeps the keyboard until the pointer leaves its box for the bare
  desktop.

All only while the window is drawn in its shape. One that is a rectangle
for now (tiled without hyprshapes' `on_tiled`, maximised without its
`on_maximized`, fullscreen, grouped) closes with the SCRAM like any other.
`Shaped.cpp` finds out from the decorations hyprshapes puts on the window
and from its options, looked up by name each time, so either plugin can be
loaded or unloaded at any moment.
