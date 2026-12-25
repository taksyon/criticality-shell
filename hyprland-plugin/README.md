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
[palm rejection](#palm-rejection), [window shapes](#window-shapes).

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

### Tests

[tests/README.md](tests/README.md) has how a feature of the plugin gets
tested, step by step, and the tools for it (`tests/tools/`: a build with
warnings, shader checks, the symbol check against a Hyprland binary,
mutation testing, fuzzing). The two kinds of test, neither part of the
build:

- `tests/*.cpp`: unit tests of everything that needs no Hyprland (the
  shape language, the outlines' geometry and what is drawn round them,
  the hit-test logic, what the decorations decide: what is drawn, how
  large, the focus fade, a shadow's colour), plain C++ with a small
  harness. From this directory: `g++ -std=c++26
  -fsanitize=address,undefined tests/*_test.cpp shape/*.cpp
  tests/check_main.cpp -o /tmp/crit-shape-tests && /tmp/crit-shape-tests`.
- `tests/vm/`: the shapes suite, the plugin live in a Hyprland inside a
  NixOS test VM (QEMU in the Nix sandbox; nothing runs in your session),
  measuring screenshots px by px against Hyprland's own border and shadow
  and driving the pointer. `tests/vm/run.sh --flake <your system's flake>
  --host <host>`, about 25 minutes; see
  [tests/vm/README.md](tests/vm/README.md).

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
Hyprland's own animation.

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
  untested: Hyprland draws no blur in the test VM.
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

## Window shapes

`plugin:crit_shape:*`: for a window that is drawn in another shape than a
rectangle (a cross, cut corners, a union of rectangles, a polygon, an
ellipse) and is see-through everywhere else: a shell surface, a widget, an
app made that way. The plugin gives Hyprland's side of such a window the
same shape: a border and a shadow along the outline, and with `input` on
the pointer goes through the empty parts to whatever is underneath. It is
a tool for windows designed with a shape, not a way to reshape ordinary
apps: it never cuts a window's picture (see
[What the plugin leaves alone](#what-the-plugin-leaves-alone)). A window is
given its shape by a window rule or from Lua:

```lua
local crit = require("criticality")
crit.setup({})
-- after setup(): false while the plugin isn't loaded (see below)
crit.shaped_rule({ class = "^(org\\.example\\.Plate)$" }, "rect cut:14")
crit.shaped_rule({ class = "^(org\\.example\\.Dial)$" }, "cross:60%,40% cut:12")

hl.plugin.shape.set("class:org.example.Dial", "ellipse")   -- at runtime; wins over the rule
hl.plugin.shape.clear("class:org.example.Dial")            -- back to the rule's shape
```

`shaped_rule(match, spec)` adds `hl.window_rule({ match = match, crit_shape
= spec, rounding = 0, border_color = "rgba(00000000) rgba(00000000)",
no_shadow = true })`: Hyprland's own border, shadow and rounding are
hidden, since they would draw the rectangle round the shape. A bare
`crit_shape = ...` rule works too, with Hyprland's rectangle border still
drawn round it (`status()` says `builtin_border=visible`). Put it after
your own rules that set rounding, border colours or shadows: the later rule
wins. The guard matters at login: Hyprland reads the config once before it
loads any plugin and once after, and on the first read `crit_shape` is an
unknown field.

The shell's settings `windows.shapes` drive the options (and send `input` 1
when "pointer passes through" is on). The darkroom (screenshot preview) is
the first user: its rule is `input nodraw`, its shape the plates and trays
it gives as its input region, its borders its own. The shell's windows drawn as one
cut-corner plate (the archive and the tools) are the second: each sends
`set()` a `poly:` of its plate's outline and tags itself
`criticality-plate`, which a rule `criticality.lua` makes at config load
turns into what `shaped_rule` hides (components/WindowShape.qml in the
shell); `windows.shapes.tiled` sends `on_tiled`, which holds for every
shaped window, those of `shaped_rule` too.

### The shape language

```
spec := part (" | " part)* mod*
part := input | rect | rects:B;B;... | poly:X Y,X Y,... | hole:B
      | ellipse | ellipse:B | cross:W,H | off
B    := X,Y,W,H
num  := N | N% | -N      % of the window's width or height
mod  := cut:N[/M] | round:N[/M] | nodraw | debug
```

Coordinates are logical px from the window's top left: the top left of
the box Hyprland draws and hit-tests, which in Hyprland 0.57.2 is also the
top left of the app's surface (Hyprland draws an app's client-side shadow
inside the box too; such an app's xdg geometry offset is logged as a
warning when it is given a shape).

| part | |
|---|---|
| `input` | the window's own input region (`wl_surface.set_input_region`, Quickshell's `mask`): rectangles the app sets, following its every frame. No region set (an infinite one) is no shape: every such window's state before its first commit with a region, so it is a debug line in the log, not an error |
| `rect` | the whole window (with `cut:` or `round:`, a window with cut or rounded corners) |
| `rects:B;B;...` | the union of rectangles, at most 32 (more become their bounding box) |
| `poly:X Y,X Y,...` | a polygon, at most 64 points; it may not overlap the other parts |
| `hole:B` | a rectangle cut out of the rectangle parts |
| `ellipse`, `ellipse:B` | the inscribed ellipse of the window, or of a box |
| `cross:W,H` | a vertical bar `W` wide and a horizontal bar `H` high, centred, each the window's full length |
| `off` | explicitly no shape (overrides a rule from `set()`) |

A size written `-N` reaches to `N` from the far edge (`-0` to the edge); a
position written `-N` is measured from the right or bottom. Rectangles are
cut to the window; a polygon or ellipse wholly outside it is an error.

| mod | |
|---|---|
| `cut:N[/M]` | cut corners: convex ones `N` px along each edge, concave ones `M` (default 0) |
| `round:N[/M]` | rounded corners: an arc of radius `N` at convex corners, `M` at concave ones (default 0), touching both edges whatever the corner's angle |
| `nodraw` | pass-through only: no border, no shadow from the plugin |
| `debug` | a 1 px magenta line on the outline instead of the border |

A cut or an arc takes at most half of each edge next to its corner, so
neighbouring corners never run into each other. At a right angle an arc
of radius `N` takes `N` px of each edge; at a sharper corner it takes more
(`N * tan(turn / 2)`, the turn being how far the outline changes direction
there), so a pointed tip without that much edge gets the largest radius
that fits, and one sharper than 10 degrees is cut across instead: a needle
loses its point. `poly:0 40%,100% 50%,0 60% round:30` on a 400x300 window,
a tip of under 9 degrees, ends flat about half way along; leave `round:`
off a shape like that, or give the tip more angle.

Only neighbours are kept apart. In a concave shape a cut or an arc can
reach an edge that is not next to its corner, when a part is thinner than
the amount asked for: `rects:0,0,10,300;0,290,300,10 round:40`, an L of
10 px walls, gets an outer arc that passes the inner corner, and the
outline crosses itself there. Keep the amount under the thinnest part's
width; convex shapes are never affected.

Curves (an ellipse, `round:` corners) are drawn and hit-tested as straight
segments, as many as keep them within a quarter of a device px of the true
curve on the window's monitor (0.25 / scale logical px): 16 to 256 for an
ellipse (about 80 for 400x300 at scale 1.6, about 170 for one filling a
2880x1800 panel), up to 64 a corner. `status()` gives the count.

Limits: 4096 characters, 16 parts, 8 contours, 512 segments (a shape whose
curves would pass that is made coarser until it fits). A spec that doesn't
parse, an empty result, or one past a limit leaves the window a rectangle
and says why in Hyprland's log (as an error) and in `status()`. A shape
never makes a window invisible.

The border and the shadow are each drawn from a picture of their own, at
most 8192 device px a side (less if the GPU's textures are smaller): the
shape's bounds with the border round them, for the shadow with its range
and offset too. A window too large for that (a shape more than about 5100
logical px wide at scale 1.6) is drawn without that part: no shadow, or no
outline at all, which with `shaped_rule` means no border, Hyprland's own
being hidden. Hyprland's log has a warning, once for the window; the
pointer still follows the shape.

### Lua

| | |
|---|---|
| `hl.plugin.shape.version()` | `1` |
| `hl.plugin.shape.set(window, spec)` | `true`, or `false, error`. `window` an `HL.Window`, a selector (`"address:0x..."`, `"class:foot"`) or nil for the focused one |
| `hl.plugin.shape.clear(window)` | back to the rule's shape |
| `hl.plugin.shape.get(window)` | `spec, outline, why`: the outline in global logical px (as `hyprctl -j clients`' `at`), a list of contours, each `{x1, y1, x2, y2, ...}`; nil and a reason when the window is drawn as a rectangle |
| `hl.plugin.shape.status()` | the options, the hook, every window with a shape, as text |

`hyprctl eval` prints only `ok` or an error, so from a shell:
`hyprctl eval 'error(hl.plugin.shape.status())'` (the error is the text).
It also goes to Hyprland's log.

### Options

| Option | Default | |
|---|---|---|
| `enabled` | `1` | `0`: every window a rectangle again (the decorations come off) |
| `draw` | `1` | border and shadow along the outline (`nodraw` turns them off per window) |
| `input` | `0` | `1`: the pointer goes through the empty parts. `0` here and after every reload until the shell sends `1` again, so a reload leaves the corners taking the pointer, as without the plugin |
| `shadow` | `1` | the outline's shadow, while `decoration:shadow:enabled` is on |
| `on_tiled` | `0` | `1`: tiled windows keep their shape |
| `on_maximized` | `0` | `1`: maximised windows keep their shape |
| `debug` | `0` | `1`: every shape outlined by a magenta line |

### What is drawn, and where not

The border is drawn outside the outline, `general:border_size` wide, in
`general:col.active_border` / `inactive_border` (gradients and angle
included, blended in OkLab as Hyprland does), fading between them on focus
over the `border` animation's time (linearly). With `border_size` 0 there
is no border, as in Hyprland (not a hairline along cuts and curves either);
the shadow is still drawn. Per-window `border_color`
rules are not followed: the helper uses them to hide Hyprland's own. The
shadow follows `decoration:shadow:range`, `render_power`, `offset` and
`color` / `color_inactive`; not `scale` or `sharp`.
It is filled as Hyprland's is for a rectangle: solid over everything the
shape, moved by `offset` and grown by the border, covers, fading out over
`range` round that, and left out where the shape itself is (Hyprland leaves
the window's box out of its own). Its colour is made the way Hyprland's
shadow shader makes it: `color` (or `color_inactive` for a window without
focus, when that is set) as the gradient it may be, across the shadow's
whole box, and multiplied by its alpha in linear light when Hyprland's
`render:cm_enabled` is on (the default), which is what makes a translucent
coloured shadow glow as it does round an ordinary window, far brighter
than the colour times its alpha. With two colours the whole shadow fades
from one to the other on focus over the `fadeShadow` animation's time
(linearly). Neither fade runs with that animation off or with
`animations:enabled` off: the colour changes at once, as Hyprland's does.
The gradients' own turning (`borderangle`, `shadowangle`) is not followed.

Next to Hyprland's shadow on a rectangle of the same size, a `rect`
shape's is the same picture, colour for colour, along the straight edges,
to within a device px of falloff at a fractional scale (Hyprland cuts the
scaled range to whole px), and a little tighter at the corners, where this
border is round. A window that is not opaque (an opacity rule, a fade in)
gets its shadow as Hyprland would draw it once its alpha has stood still
for a frame; while the alpha moves, a coloured shadow is a little fainter
than Hyprland's would be.
The outline is redrawn in the next frame when the shape changes (`set()`,
`clear()`, a rule, an `input` window committing another region), an option
it is drawn with does, or the focus does; nothing else about the window
has to.

On the pixel grid the outline does what Hyprland does with its own boxes:
at a fractional scale (1.6, 1.25) Hyprland rounds a window's box to whole
device px, edge by edge, and draws the app's picture and its border there.
The outline's straight horizontal and vertical edges, and the window's own
four edges, are put on those same px, so a `rect` shape's border is
Hyprland's border px for px (but for the outer corners, which are round
here and square there), crisp and flush with the app's picture wherever
the window stands; a border is `round(border_size * scale)` px wide, as
Hyprland's. Cuts and curves run between those edges and are antialiased
over one device px. `get()` and the hit test stay in logical px, so they
can differ from the picture by up to one device px.

Shapes apply to floating windows. Not shaped (drawn as the rule says
otherwise, which with `shaped_rule` is without a border): fullscreen,
maximised (unless `on_maximized`), tiled (unless `on_tiled`), grouped and
X11 windows. Hyprland itself leaves the decorations out of a window
screen-share or capture, and of fullscreen. The outline is drawn in the
window's close animation, so it fades with it. A window drawn with its
shape closes without the SCRAM; one that is a rectangle for now (tiled,
grouped, an `input` shape without a region) closes with it.

While Hyprland animates a window to another size (opening, a resize
animation), the shape stays at the size the app last committed and is
stretched over the box with the app's picture, outline and pass-through
alike; it is worked out again at the new size once the box settles.

### What the plugin leaves alone

The window's picture. A shape is meant for a window whose own drawing
already has it, see-through outside the outline: then the border, the
shadow and the pointer agree with what is on screen. An ordinary app
paints its whole rectangle, and given a shape it goes on doing so: the
outline is drawn across its picture, and the parts of the picture outside
it stay on screen (with `input` on, the pointer goes through them all the
same). Cutting an app's pixels to a shape is left out on purpose: a window
made as a rectangle is best left one, and there is no option for it.

Blur is behind the window's whole box too, unless the window limits it
(Quickshell windows can, with `HyprlandWindow.visibleMask`) or has none
(`no_blur`). Also unchanged: dim_around, and the shell's own views of
windows (switcher, fuel map, window panel), which stay rectangles. HDR
monitors get the outline in sRGB, and a shadow's colour multiplied by its
alpha plainly there (Hyprland uses the monitor's own curve).
`render:cm_enabled` changed while Hyprland runs leaves a shaped window's
shadow a different colour from an ordinary window's until Hyprland is
restarted (Hyprland keeps the shader it compiled at start, as that option
says it does; the plugin reads the option as it stands). A shadow offset
that is not a number draws no shadow (Hyprland 0.57.2 itself aborts on
one as soon as it draws an ordinary window's shadow, plugin or no
plugin).

### Pointer pass-through

With `input = 1`, one hook on Hyprland's window hit test
(`CViewHitTester::windowAtInternal`) asks again with the shaped window left
out whenever the point is outside its shape, outside Hyprland's own border
grab area round the outline (`resize_on_border`: `border_size +
extend_border_grab_area`) and not on one of its popups. That covers
hover, clicks, scrolling, touch, tablets, drag-and-drop targets and focus
follows mouse. The window under the empty part is asked about as it is: it
is not asked about its own shape in turn. When an `input` shape changes
under a pointer that stands still (a sliding tray), the pointer is looked
at again within 50 ms.

Not covered: a button held down (Hyprland keeps sending to the window that
got the press), where a window dragged with the mouse is dropped, and
which window gets focus where a window moved silently to another
workspace stood (those callers already leave one window out, so the
corner stays the shaped window's: a drop there doesn't go into a group
underneath; the drag itself crosses corners freely), a confined pointer, popup menus' grabs, and subsurfaces outside
the shape. `input:follow_mouse_shrink` isn't applied round the outline.

The hook goes in when `input` becomes 1 and comes out at 0 and when the
plugin unloads. If Hyprland's function can't be found or hooked, or
anything inside the hook fails, pass-through switches off with a
notification and the pointer works as it always did, until the next config
reload. Outlines fail the same way (a shader that won't compile): off, with
a notification. Each reason is shown once a session (a missing function
would otherwise come back after every reload); the log has every time.

With [focus leaving](#focus-leaving-a-floating-window) on, the pointer
in an empty part of the focused window's own shape has not left it: the
window keeps the keyboard until the pointer leaves its box for the bare
desktop. A window under the empty part still takes focus the way
follow_mouse gives it.

Getting out of a bad state: `hl.config({ plugin = { crit_shape = { enabled
= 0 } } })` (or the shell's "Shaped windows" switch) takes every shape
away; `plugin = false` in `crit.setup` and a config reload unloads the
plugin; a crash restarts Hyprland in safe mode, without plugins. Without
the plugin `shaped_rule` adds nothing, so after the reload an unload
brings, those windows are rectangles with Hyprland's own border again.
