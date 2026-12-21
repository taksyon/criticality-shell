<!-- hyprland-plugin/README.md -->
# criticality-scram

criticality-shell's Hyprland plugin: the SCRAM window close. A closing
window loses its picture like a control-room monitor whose feed is cut: it
tears, snows and splits under a flashing SCRAM plate, folds to a line and a
dot that cools, and only then does the window go. What it looks like and
which closes play it: [the manual](../docs/manual.md#scram-close). The
shell drives it from `closeEffect` in its own settings.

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
