#!/usr/bin/env python3
# tools/gen-schemes.py
"""Generate the grey, high-contrast and sanrio schemes,
assets/scheme/criticality-{dark,light}-{grey,high-contrast,sanrio}.txt,
and the ones taken from well-known editor themes, assets/scheme/<name>.txt
(THEMES, further down: Tokyo Night, GitHub, One, Gruvbox, Catppuccin).

Both are painted in real control-panel greys. Their lamps are not the
default scheme's red, teal and amber lightened or darkened: each grey scheme
has its own set, named for what glows, burns or stains in and around a
reactor, and coloured after it. The roles stay put (accent is the alarm,
hazard the warning, coolant nominal, uranium good, ion the violet extra),
so every gauge still reads the same way.

  dark grey   "Hot cell". Bare metal, not paint: gunmetal plates in a
              carbon frame, their edges grid iron and brushed steel, the
              engraving and the type chrome (each grey leans a little
              blue, as steel does, and the thinner a thing is the
              brighter). Lit like a hot cell's window wall:
                accent    Corium          the molten core, red-orange lava
                accentDim Elephant's Foot the corium mass under Chernobyl 4
                error     Strontium       strontium burns crimson
                peach     Sodium          sodium-vapour lamps, sodium coolant
                hazard    Yellowcake      uranium ore concentrate
                uranium   Tritium         the green of tritium vials
                coolant   Cherenkov       the blue glow in the pool
                sky       Heavy water
                blue      Cobalt-60       the teletherapy source
                sapphire  Xenon           the poison, and the arc lamp
                ion       Americium       its salts dissolve pink-violet
                rosewater Caesium         the gold metal
                flamingo  Carnotite       the ochre ore

  light grey  "Radiochemistry lab". Grey sheet-metal cabinets (between
              RAL 7038 Agate grey and RAL 7040 Window grey) with legends
              printed in the colours of the lab bench:
                accent    Trefoil         the radiation sign's first
                                          colour: magenta, Berkeley 1946
                accentDim Pitchblende     deep wine-black ore
                error     Strontium
                peach     Yellowcake      printed mustard
                hazard    Sodium fire     orange: ANSI Z535 "warning"
                uranium   Trinitite       the bottle-green glass the
                                          Trinity test left in the sand
                coolant   Heavy water     deep petrol blue
                blue      Cobalt-60
                ion       Neptunium       Np(III) is blue-violet
                rosewater Caesium
                flamingo  Zircaloy        fuel cladding, oxidised bronze

  dark high contrast   "Containment, emergency lighting". Black plates,
                       light-grey edges, white text, and lamps bright
                       enough to read at a glance (7:1 or better on
                       black; only accentDim, the blink's off phase, is
                       dimmer).
  light high contrast  "Containment, survey sheet". White plates, black
                       edges and text, lamps deep enough to read like
                       print (6.7:1 or better on white).

  light sanrio  "Strawberry milk". The control room repainted by someone
                with a bow in her hair: strawberry-milk plates in a
                whipped-cream frame, ribbon-pink edges, legends in plum
                ink. The lamps are a sticker sheet, deepened to print:
                  accent    Ribbon         the red bow, gone raspberry
                  hazard    Custard        pudding yellow
                  coolant   Cloud          the sky-blue of a puppy who flies
                  uranium   Clover         a frog's green
                  ion       Jolly Roger    the purple of a rival's hood
                The glass is plum, not black, and lit in candy.
  dark sanrio   "Sleepover". The same room with the lights off: plum-black
                plates, lilac edges, pink-white type, and the sticker
                sheet lit as it is: bow pink, custard, cloud blue, mint
                and lilac.

Every scheme also has a display: the smoked glass in front of a clock's
digits, a counter or a chart. It stays dark in every scheme, as it does in
a real control room (on the light ones dark for the plate around it, not
black: see glass()), and carries its own lit colours (`display*`); on the
light scheme those are the same hues as the printed legends, lit.

Every role the dark scheme has is written, in its order; the Material
containers and on-colours are mixed from the palette below. A contrast
report is printed for checking a change: lamps against the plate, and the
display's lit colours against the glass.

    python3 tools/gen-schemes.py

A scheme can also be drawn from a picture (the shell's "From wallpaper" in
`:scheme`, and colours.fromWallpaper):

    python3 tools/gen-schemes.py --from-image IMAGE --out FILE [--dark|--light]

The image is shrunk to 64 px and its colours sorted into a handful of
clusters (k-means). The plates take the commonest colour's hue, faintly, as
paint over the grey schemes' ramp; each lamp keeps its role and its place in
the spectrum (the alarm stays red, the warning amber) but is drawn round to
the nearest colour the picture has within reach, then lightened or darkened
until it reads on the plate at least as well as the grey scheme's own lamp
does (4.5:1 at the least). Dark or light follows the picture unless told.
Needs Pillow.
"""

import colorsys
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SCHEMES = os.path.join(HERE, "..", "assets", "scheme")


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def hexc(c):
    return "".join(f"{max(0, min(255, round(v))):02x}" for v in c)


def mix(a, b, t):
    """a, with t of b mixed in"""
    a, b = rgb(a), rgb(b)
    return hexc(tuple(x + (y - x) * t for x, y in zip(a, b)))


def luminance(h):
    c = [v / 255 for v in rgb(h)]
    c = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def contrast(a, b):
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


# A light scheme's display glass is dark relative to its plates: near-black
# glass on a pale plate is a hole in it. The glass, its bezel and its grid
# start near black and are lifted this far towards the frame's colour, so a
# paler scheme gets paler glass. (services/Colours.qml does the same for a
# scheme of your own that names no display colours.)
GLASS_LIFT = 0.15


def glass(dark, frame):
    return mix(dark, frame, GLASS_LIFT)


LAMPS = ["red", "maroon", "pink", "peach", "yellow", "green", "teal", "sky",
         "blue", "sapphire", "mauve", "lavender", "rosewater", "flamingo"]
LIT = ["red", "peach", "yellow", "green", "teal", "sky", "blue", "mauve"]

PALETTES = {
    "dark-grey": {
        "dark": True,
        # the ramp, frame (darkest) to brightest text
        "crust": "1d1f21",      # carbon: the frame, near neutral
        "mantle": "24272a",
        "base": "2d3237",       # gunmetal: the plates, a cold blue in it
        "surface0": "353b41",
        "container": "3b4249",  # a plate under the pointer
        "containerHigh": "424a52",
        "surface1": "56616b",   # grid iron: the 1 px edges
        "surface2": "76828d",   # brushed steel: the strong edges
        "overlay0": "8d99a3",   # chrome, in shadow: engraving, ticks
        "overlay1": "9ba6af",
        "overlay2": "a7b1b9",
        "subtext0": "b6bfc6",
        "subtext1": "c9d1d7",
        "text": "dde3e8",       # chrome, lit
        "bright": "f5f8fa",     # its highlight
        # hot cell lamps
        "red": "ff5a2a",        # Corium
        "maroon": "b8461f",     # Elephant's Foot
        "pink": "ff5c79",       # Strontium
        "peach": "ffa033",      # Sodium
        "yellow": "f2cb3a",     # Yellowcake
        "green": "52f07c",      # Tritium
        "teal": "3ab5ff",       # Cherenkov
        "sky": "a0dcff",        # Heavy water
        "blue": "7b86ff",       # Cobalt-60
        "sapphire": "b0b8ff",   # Xenon
        "mauve": "e46cff",      # Americium
        "lavender": "f0b0ff",
        "rosewater": "e6c584",  # Caesium
        "flamingo": "d4a253",   # Carnotite
        # the display: darker glass than the frame, a steel bezel; the
        # lamps are lit already, so they light it as they are
        "display": "0d0f11",
        "displayEdge": "6a7680",
        "displayGrid": "1d2226",
        "displayText": "e6ecf0",
        "displayLabel": "8f9ba5",
        "lit": {},
    },
    "light-grey": {
        "dark": False,
        "crust": "b9bdba",
        "mantle": "b4b8b5",
        "base": "afb4b0",       # between RAL 7038 Agate and 7040 Window grey
        "surface0": "a8ada9",
        "container": "a4a9a5",
        "containerHigh": "9da29e",
        "surface1": "8a908d",
        "surface2": "737977",
        "overlay0": "585d5b",
        "overlay1": "4c5150",
        "overlay2": "444a4a",
        "subtext0": "363c3f",
        "subtext1": "2b3033",   # RAL 7021 Black grey
        "text": "1f2326",
        "bright": "111316",     # RAL 9011 Graphite black
        # radiochemistry lab legends
        "red": "9c0f4c",        # Trefoil
        "maroon": "650c2b",     # Pitchblende
        "pink": "a8172b",       # Strontium
        "peach": "665300",      # Yellowcake
        "yellow": "8f3a07",     # Sodium fire
        "green": "355f14",      # Trinitite
        "teal": "075a78",       # Heavy water
        "sky": "074a63",
        "blue": "25329c",       # Cobalt-60
        "sapphire": "3a46ad",
        "mauve": "4e2cad",      # Neptunium
        "lavender": "5f45b5",
        "rosewater": "5f4a12",  # Caesium
        "flamingo": "5f4b2e",   # Zircaloy
        # the display: smoked glass in a graphite bezel, and the legends'
        # hues lit behind it. Dark for this plate, not black: each is
        # lifted GLASS_LIFT of the way to the frame (see glass())
        "display": glass("15191b", "b9bdba"),
        "displayEdge": glass("2b3033", "b9bdba"),
        "displayGrid": glass("262b2e", "b9bdba"),
        "displayText": "d6dcd8",
        "displayLabel": mix("8d9692", "ffffff", 0.12),
        "lit": {
            "red": "ff3d8f",    # Trefoil, lit
            "peach": "e8cf3a",  # Yellowcake
            "yellow": "ff8a2a", # Sodium fire
            "green": "9be05a",  # Trinitite
            "teal": "3fc6f0",   # Heavy water
            "sky": "9be3ff",
            "blue": "7d8bff",   # Cobalt-60
            "mauve": "a78bff",  # Neptunium
        },
    },
    "dark-high-contrast": {
        "dark": True,
        "crust": "000000",
        "mantle": "000000",
        "base": "000000",
        "surface0": "333333",   # unlit cells: visible against black
        "container": "1a1a1a",
        "containerHigh": "262626",
        "surface1": "a6a6a6",   # edges: bright, not hairlines in the dark
        "surface2": "d9d9d9",
        "overlay0": "c4c4c4",   # dim legends, still 11:1
        "overlay1": "cccccc",
        "overlay2": "d4d4d4",
        "subtext0": "e6e6e6",
        "subtext1": "f0f0f0",
        "text": "ffffff",
        "bright": "ffffff",
        "red": "ff5f6d",
        "maroon": "d23a49",
        "pink": "ff8fb1",
        "peach": "ffa14a",
        "yellow": "ffd000",
        "green": "66ff4f",
        "teal": "00e8ff",
        "sky": "a6f4ff",
        "blue": "80a8ff",
        "sapphire": "b8ccff",
        "mauve": "d98cff",
        "lavender": "ecc4ff",
        "rosewater": "ffe08a",
        "flamingo": "e8b76a",
        "display": "000000",
        "displayEdge": "d9d9d9",
        "displayGrid": "333333",
        "displayText": "ffffff",
        "displayLabel": "d9d9d9",
        "lit": {},
    },
    "light-high-contrast": {
        "dark": False,
        "crust": "f0f0f0",
        "mantle": "f7f7f7",
        "base": "ffffff",
        "surface0": "c7c7c7",   # unlit cells: visible against white
        "container": "ededed",
        "containerHigh": "e0e0e0",
        "surface1": "333333",   # edges: black ink
        "surface2": "000000",
        "overlay0": "3d3d3d",   # dim legends, still 11:1
        "overlay1": "333333",
        "overlay2": "2b2b2b",
        "subtext0": "1f1f1f",
        "subtext1": "141414",
        "text": "000000",
        "bright": "000000",
        "red": "b0001e",
        "maroon": "7a0015",
        "pink": "a8003f",
        "peach": "9e3d00",
        "yellow": "804d00",
        "green": "1d6b00",
        "teal": "005c70",
        "sky": "004a5c",
        "blue": "0032b3",
        "sapphire": "1f47c2",
        "mauve": "6200c4",
        "lavender": "6b2fc2",
        "rosewater": "6b5200",
        "flamingo": "6b4a1f",
        "display": "000000",
        "displayEdge": "000000",
        "displayGrid": "333333",
        "displayText": "ffffff",
        "displayLabel": "d9d9d9",
        "lit": {
            "red": "ff5f6d",
            "peach": "ffa14a",
            "yellow": "ffd000",
            "green": "66ff4f",
            "teal": "00e8ff",
            "sky": "a6f4ff",
            "blue": "80a8ff",
            "mauve": "d98cff",
        },
    },
    "light-sanrio": {
        "dark": False,
        "crust": "fff0f5",      # whipped cream: the frame
        "mantle": "ffe7ef",
        "base": "ffdce8",       # strawberry milk: the plates
        "surface0": "fbcddd",
        "container": "fac8d9",
        "containerHigh": "f7bdd2",
        "surface1": "ea97b7",   # ribbon pink: the 1 px edges
        "surface2": "d26c98",
        "overlay0": "a04a74",   # plum ink, thinned
        "overlay1": "92416a",
        "overlay2": "853961",
        "subtext0": "722e57",
        "subtext1": "61254d",
        "text": "4f1d42",       # plum ink
        "bright": "36102e",
        # the sticker sheet, deep enough to print on pink
        "red": "c4003f",        # Ribbon
        "maroon": "8f0f3d",
        "pink": "b5126a",       # Bubblegum
        "peach": "a8481c",      # Apple pie
        "yellow": "8a5a00",     # Custard
        "green": "1f7045",      # Clover
        "teal": "1565a8",       # Cloud
        "sky": "205a94",
        "blue": "4048b8",       # Twin stars
        "sapphire": "4f58c4",
        "mauve": "7d35b8",      # Jolly Roger
        "lavender": "8c4fc4",
        "rosewater": "96506a",
        "flamingo": "a8406f",
        # the display: plum glass in a deeper bezel, lit in candy
        "display": glass("2b1027", "fff0f5"),
        "displayEdge": glass("6a2f5a", "fff0f5"),
        "displayGrid": glass("451b3c", "fff0f5"),
        "displayText": "ffe6f0",
        "displayLabel": "dba6c2",
        "lit": {
            "red": "ff85b5",
            "peach": "ffab8f",
            "yellow": "ffe066",
            "green": "8ff0b5",
            "teal": "7fd4ff",
            "sky": "c4e8ff",
            "blue": "9aa5ff",
            "mauve": "d59bff",
        },
    },
    "dark-sanrio": {
        "dark": True,
        "crust": "1b0f1c",      # the room with the lights off
        "mantle": "211323",
        "base": "29182c",       # plum-black plates
        "surface0": "332037",
        "container": "39243e",
        "containerHigh": "412946",
        "surface1": "66406b",   # lilac edges
        "surface2": "8e5c90",
        "overlay0": "ac7aab",
        "overlay1": "b888b6",
        "overlay2": "c396c0",
        "subtext0": "d6aed0",
        "subtext1": "e8c7e1",
        "text": "fde3f1",       # pink-white type
        "bright": "fff6fa",
        # the sticker sheet, lit
        "red": "ff5c9d",        # Ribbon
        "maroon": "b83a6e",
        "pink": "ff8fbb",       # Bubblegum
        "peach": "ffb08a",      # Apple pie
        "yellow": "ffe27a",     # Custard
        "green": "8ff0b5",      # Clover, gone mint
        "teal": "8fd3ff",       # Cloud
        "sky": "c4e8ff",
        "blue": "9aa5ff",       # Twin stars
        "sapphire": "bcc3ff",
        "mauve": "d59bff",      # Jolly Roger
        "lavender": "e8c4ff",
        "rosewater": "ffd6e0",
        "flamingo": "ffb3cf",
        "display": "110912",
        "displayEdge": "8e5c90",
        "displayGrid": "29182c",
        "displayText": "ffeaf4",
        "displayLabel": "b888b6",
        "lit": {},
    },
}


# ---- other people's schemes ------------------------------------------------
# Well-known editor themes, a dark and a light one of each, named as their
# authors name them (Tokyo Night's dark one is plain "Tokyo Night", its
# style "night"; its light one is "Day". Catppuccin's are Mocha and Latte).
# The colours are theirs, copied from the palettes they publish, not
# adjusted: where a light theme's ink is thin on its paper (Latte's yellow)
# it is thin here too, as it is in an editor. What is ours is where each
# colour goes:
#
#   base      the editor's background: the plates
#   crust     the darker chrome round it (side bar, title bar): the frame
#   surface*  selection, line highlight, borders: cells and edges
#   overlay*, subtext*, text
#             comments, line numbers, dim and plain foreground, in order
#   red       the alarm (accent), with a dimmer red for accentDim
#   yellow    the warning (hazard)     teal   nominal (coolant): the
#   green     good (uranium)                  theme's cyan or aqua
#   mauve     the violet extra (ion)   peach  its orange
#   pink, sky, sapphire, lavender, rosewater, flamingo
#             the theme's second red, cyan, blue and purple and two warm
#             extras where it has them, mixed from its own where it
#             doesn't (said beside each)
#
# The roles stay put, so a gauge reads the same in every scheme: a theme
# whose own accent is blue or mauve still rings its alarms in its red.
#
# A dark one names its display (glass darker than its frame). A light one
# names the dark one it is the sibling of and has that one's glass, lifted
# as glass() lifts it, lit in that one's colours: Latte's clock is Mocha's.
#
# Sources (2026-12): folke/tokyonight.nvim extras/lua/tokyonight_{night,day}.lua;
# catppuccin/palette palette.json; primer primitives as in
# projekt0n/github-nvim-theme palette/primitives/{dark,light}.lua; Atom's
# one-dark-syntax and one-light-syntax (and navarasu/onedark.nvim
# palette.lua for the greys); morhetz/gruvbox.
THEMES = {
    "tokyo-night": {
        "dark": True,
        "crust": "16161e",      # bg_dark: side bar, status line
        "mantle": "18181f",
        "base": "1a1b26",       # bg
        "surface0": "292e42",   # bg_highlight
        "container": "1f2230",
        "containerHigh": "232637",
        "surface1": "3b4261",   # fg_gutter
        "surface2": "414868",   # terminal_black
        "overlay0": "565f89",   # comment
        "overlay1": "656d96",
        "overlay2": "737aa2",   # dark5
        "subtext0": "9199bf",
        "subtext1": "a9b1d6",   # fg_dark
        "text": "c0caf5",       # fg
        "bright": "dfe4fa",
        "red": "f7768e",
        "maroon": "db4b4b",     # red1, its error colour
        "pink": "ff007c",       # magenta2
        "error": "db4b4b",
        "peach": "ff9e64",      # orange
        "yellow": "e0af68",
        "green": "9ece6a",
        "teal": "7dcfff",       # cyan
        "sky": "a4daff",        # terminal bright cyan
        "blue": "7aa2f7",
        "sapphire": "8db0ff",   # terminal bright blue
        "mauve": "bb9af7",      # magenta
        "lavender": "c7a9ff",   # terminal bright magenta
        "rosewater": "faba4a",  # terminal bright yellow
        "flamingo": "1abc9c",   # its teal: a place for it
        "display": "0c0e14",    # bg_dark1
        "displayEdge": "414868",
        "displayGrid": "1f2335",    # Storm's bg_dark
        "displayText": "c0caf5",
        "displayLabel": "9199bf",
    },
    "tokyo-night-day": {
        "dark": False,
        "sibling": "tokyo-night",
        "crust": "d0d5e3",      # bg_dark
        "mantle": "d9dce5",
        "base": "e1e2e7",       # bg
        "surface0": "c4c8da",   # bg_highlight
        "container": "d7d9e2",
        "containerHigh": "d0d2df",
        "surface1": "a8aecb",   # fg_gutter
        "surface2": "8990b3",   # dark3
        "overlay0": "848cb5",   # comment
        "overlay1": "767ea8",
        "overlay2": "68709a",   # dark5
        "subtext0": "546aa9",
        "subtext1": "4665b4",
        "text": "3760bf",       # fg: Day's ink is blue
        "bright": "233d7d",
        "red": "f52a65",
        "maroon": "c64343",     # red1
        "pink": "d20065",       # magenta2
        "error": "c64343",
        "peach": "b15c00",
        "yellow": "8c6c3e",
        "green": "587539",
        "teal": "007197",       # cyan
        "sky": "07879d",        # blue2
        "blue": "2e7de9",
        "sapphire": "188092",   # blue1
        "mauve": "9854f1",
        "lavender": "7847bd",   # purple
        "rosewater": "a27629",  # terminal bright yellow
        "flamingo": "118c74",   # teal
    },
    "github-dark": {
        "dark": True,
        "crust": "010409",      # canvas.inset
        "mantle": "070b10",
        "base": "0d1117",       # canvas.default
        "surface0": "21262d",   # gray.7
        "container": "161b22",  # canvas.subtle
        "containerHigh": "1c2128",
        "surface1": "30363d",   # border.default
        "surface2": "484f58",
        "overlay0": "6e7681",   # fg.subtle
        "overlay1": "7d8590",
        "overlay2": "848d97",   # fg.muted
        "subtext0": "8b949e",
        "subtext1": "c9d1d9",
        "text": "e6edf3",       # fg.default
        "bright": "ffffff",
        "red": "ff7b72",
        "maroon": "da3633",     # red.5
        "pink": "f778ba",
        "error": "f85149",      # danger.fg
        "peach": "ffa657",      # orange.2
        "yellow": "d29922",     # attention.fg
        "green": "3fb950",      # success.fg
        "teal": "39c5cf",       # ansi cyan
        "sky": "56d4dd",        # ansi bright cyan
        "blue": "58a6ff",       # accent.fg
        "sapphire": "79c0ff",
        "mauve": "bc8cff",      # done.fg
        "lavender": "d2a8ff",
        "rosewater": "e3b341",  # yellow.2
        "flamingo": "f78166",   # coral.3, the tab underline
        "display": "010409",
        "displayEdge": "30363d",
        "displayGrid": "161b22",
        "displayText": "e6edf3",
        "displayLabel": "8b949e",
    },
    "github-light": {
        "dark": False,
        "sibling": "github-dark",
        "crust": "f6f8fa",      # canvas.subtle
        "mantle": "fafbfc",
        "base": "ffffff",       # canvas.default
        "surface0": "eaeef2",   # gray.1
        "container": "f3f5f7",
        "containerHigh": "eaeef2",
        "surface1": "d0d7de",   # border.default
        "surface2": "afb8c1",
        "overlay0": "8c959f",
        "overlay1": "6e7781",   # fg.subtle
        "overlay2": "656d76",   # fg.muted
        "subtext0": "57606a",
        "subtext1": "424a53",
        "text": "1f2328",       # fg.default
        "bright": "010409",
        "red": "cf222e",        # danger.fg
        "maroon": "a40e26",     # red.6
        "pink": "bf3989",
        "error": "cf222e",
        "peach": "bc4c00",      # severe.fg
        "yellow": "9a6700",     # attention.fg
        "green": "1a7f37",      # success.fg
        "teal": "1b7c83",       # ansi cyan
        "sky": "3192aa",        # ansi bright cyan
        "blue": "0969da",       # accent.fg
        "sapphire": "218bff",
        "mauve": "8250df",      # done.fg
        "lavender": "a475f9",
        "rosewater": "bf8700",  # yellow.4
        "flamingo": "c4432b",   # coral.5
    },
    # One has no pink, pale cyan, second blue or lavender of its own:
    # pink is its red and purple mixed, lavender its purple and blue, sky
    # its cyan thinned (dark) or deepened (light), and so on
    "one-dark": {
        "dark": True,
        "crust": "21252b",      # the UI's background
        "mantle": "25292f",
        "base": "282c34",       # the editor's
        "surface0": "393f4a",
        "container": "2c313a",  # the cursor's line
        "containerHigh": "31353f",
        "surface1": "3e4451",   # selection
        "surface2": "4b5263",   # gutter text
        "overlay0": "5c6370",   # comment
        "overlay1": "707784",
        "overlay2": "848b98",
        "subtext0": "9da5b4",   # the UI's text
        "subtext1": "a4abb9",
        "text": "abb2bf",
        "bright": "d7dae0",     # the UI's highlighted text
        "red": "e06c75",
        "maroon": "be5046",     # the darker red
        "pink": mix("e06c75", "c678dd", 0.5),
        "error": "e06c75",
        "peach": "d19a66",      # the darker yellow: its orange
        "yellow": "e5c07b",
        "green": "98c379",
        "teal": "56b6c2",       # cyan
        "sky": mix("56b6c2", "ffffff", 0.3),
        "blue": "61afef",
        "sapphire": "73b8f1",
        "mauve": "c678dd",      # purple
        "lavender": mix("c678dd", "61afef", 0.4),
        "rosewater": "ebd09c",
        "flamingo": mix("be5046", "d19a66", 0.5),
        "display": "181a1f",    # its black, the UI's border
        "displayEdge": "3e4451",
        "displayGrid": "282c34",
        "displayText": "abb2bf",
        "displayLabel": "9da5b4",
    },
    "one-light": {
        "dark": False,
        "sibling": "one-dark",
        "crust": "eaeaeb",      # the UI's background
        "mantle": "f2f2f3",
        "base": "fafafa",       # the editor's
        "surface0": "e5e5e6",   # selection
        "container": "f0f0f0",
        "containerHigh": "e6e6e6",
        "surface1": "dbdbdc",   # the UI's border
        "surface2": "c9c9c9",
        "overlay0": "a0a1a7",   # comment
        "overlay1": "8e8f96",
        "overlay2": "818387",
        "subtext0": "696c77",
        "subtext1": "50525c",
        "text": "383a42",
        "bright": "101012",
        "red": "e45649",
        "maroon": "ca1243",     # the deeper red
        "pink": mix("e45649", "a626a4", 0.5),
        "error": "e45649",
        "peach": "986801",      # the darker yellow: its orange
        "yellow": "c18401",
        "green": "50a14f",
        "teal": "0184bc",       # cyan
        "sky": mix("0184bc", "383a42", 0.3),
        "blue": "4078f2",
        "sapphire": mix("4078f2", "0184bc", 0.5),
        "mauve": "a626a4",      # purple
        "lavender": mix("a626a4", "4078f2", 0.4),
        "rosewater": "7c5c20",
        "flamingo": "833b3b",
    },
    # Gruvbox, medium contrast. Its second colours are the "neutral" ones
    # of the same hue; its one purple is pink enough to be the pink's half
    "gruvbox-dark": {
        "dark": True,
        "crust": "1d2021",      # bg0_h
        "mantle": "232425",
        "base": "282828",       # bg0
        "surface0": "3c3836",   # bg1
        "container": "32302f",  # bg0_s
        "containerHigh": "373433",
        "surface1": "504945",   # bg2
        "surface2": "665c54",   # bg3
        "overlay0": "7c6f64",   # bg4
        "overlay1": "928374",   # gray
        "overlay2": "a89984",   # fg4
        "subtext0": "bdae93",   # fg3
        "subtext1": "d5c4a1",   # fg2
        "text": "ebdbb2",       # fg1
        "bright": "fbf1c7",     # fg0
        "red": "fb4934",
        "maroon": "cc241d",
        "pink": mix("fb4934", "d3869b", 0.5),
        "error": "fb4934",
        "peach": "fe8019",      # orange
        "yellow": "fabd2f",
        "green": "b8bb26",
        "teal": "8ec07c",       # aqua
        "sky": "689d6a",
        "blue": "83a598",
        "sapphire": "458588",
        "mauve": "d3869b",      # purple
        "lavender": "b16286",
        "rosewater": "d79921",
        "flamingo": "d65d0e",
        "display": mix("1d2021", "000000", 0.4),
        "displayEdge": "504945",
        "displayGrid": "282828",
        "displayText": "ebdbb2",
        "displayLabel": "a89984",
    },
    "gruvbox-light": {
        "dark": False,
        "sibling": "gruvbox-dark",
        "crust": "f2e5bc",      # bg0_s
        "mantle": "f6ebc1",
        "base": "fbf1c7",       # bg0
        "surface0": "ebdbb2",   # bg1
        "container": "f5e8bf",
        "containerHigh": "f0e2b8",
        "surface1": "d5c4a1",   # bg2
        "surface2": "bdae93",   # bg3
        "overlay0": "a89984",   # bg4
        "overlay1": "928374",   # gray
        "overlay2": "7c6f64",   # fg4
        "subtext0": "665c54",   # fg3
        "subtext1": "504945",   # fg2
        "text": "3c3836",       # fg1
        "bright": "282828",     # fg0
        "red": "9d0006",
        "maroon": "cc241d",
        "pink": mix("9d0006", "8f3f71", 0.5),
        "error": "9d0006",
        "peach": "af3a03",      # orange
        "yellow": "b57614",
        "green": "79740e",
        "teal": "427b58",       # aqua
        "sky": "689d6a",
        "blue": "076678",
        "sapphire": "458588",
        "mauve": "8f3f71",      # purple
        "lavender": "b16286",
        "rosewater": "d79921",
        "flamingo": "d65d0e",
    },
    # Catppuccin's names are the shell's own, so these two go in as they
    # are; only the alarm's dim half and the error are picked
    "catppuccin-mocha": {
        "dark": True,
        "crust": "11111b",
        "mantle": "181825",
        "base": "1e1e2e",
        "surface0": "313244",
        "container": mix("1e1e2e", "313244", 0.4),
        "containerHigh": mix("1e1e2e", "313244", 0.7),
        "surface1": "45475a",
        "surface2": "585b70",
        "overlay0": "6c7086",
        "overlay1": "7f849c",
        "overlay2": "9399b2",
        "subtext0": "a6adc8",
        "subtext1": "bac2de",
        "text": "cdd6f4",
        "bright": mix("cdd6f4", "ffffff", 0.5),
        "red": "f38ba8",
        "maroon": "eba0ac",
        "accentDim": mix("f38ba8", "1e1e2e", 0.4),
        "pink": "f5c2e7",
        "error": "eba0ac",      # maroon
        "peach": "fab387",
        "yellow": "f9e2af",
        "green": "a6e3a1",
        "teal": "94e2d5",
        "sky": "89dceb",
        "blue": "89b4fa",
        "sapphire": "74c7ec",
        "mauve": "cba6f7",
        "lavender": "b4befe",
        "rosewater": "f5e0dc",
        "flamingo": "f2cdcd",
        "display": mix("11111b", "000000", 0.35),
        "displayEdge": "45475a",
        "displayGrid": "1e1e2e",
        "displayText": "cdd6f4",
        "displayLabel": "a6adc8",
    },
    "catppuccin-latte": {
        "dark": False,
        "sibling": "catppuccin-mocha",
        "crust": "dce0e8",
        "mantle": "e6e9ef",
        "base": "eff1f5",
        "surface0": "ccd0da",
        "container": mix("eff1f5", "ccd0da", 0.3),
        "containerHigh": mix("eff1f5", "ccd0da", 0.6),
        "surface1": "bcc0cc",
        "surface2": "acb0be",
        "overlay0": "9ca0b0",
        "overlay1": "8c8fa1",
        "overlay2": "7c7f93",
        "subtext0": "6c6f85",
        "subtext1": "5c5f77",
        "text": "4c4f69",
        "bright": mix("4c4f69", "11111b", 0.5),
        "red": "d20f39",
        "maroon": "e64553",
        "accentDim": mix("d20f39", "11111b", 0.35),
        "pink": "ea76cb",
        "error": "e64553",      # maroon
        "peach": "fe640b",
        "yellow": "df8e1d",
        "green": "40a02b",
        "teal": "179299",
        "sky": "04a5e5",
        "blue": "1e66f5",
        "sapphire": "209fb5",
        "mauve": "8839ef",
        "lavender": "7287fd",
        "rosewater": "dc8a78",
        "flamingo": "dd7878",
    },
}


def themed(name):
    """A theme's palette, whole: a light one with its dark sibling's glass
    and lit colours, and the ink that goes on a lit lamp."""
    p = dict(THEMES[name])
    if p["dark"]:
        p["lit"] = {}
        p.setdefault("ink", p["crust"])
        return p
    dark = THEMES[p["sibling"]]
    for k in ("display", "displayEdge", "displayGrid"):
        p[k] = glass(dark[k], p["crust"])
    p["displayText"] = dark["displayText"]
    p["displayLabel"] = dark["displayLabel"]
    p["lit"] = {c: dark[c] for c in LIT}
    p.setdefault("ink", p["base"])
    return p


def roles(p):
    dark = p["dark"]
    ink = p.get("ink", "101214" if dark else "ffffff")   # text on a lit lamp
    dim = p.get("accentDim", p["maroon"])       # the alarm's dim half
    error = p.get("error", p["pink"])
    # containers: the lamp washed into the plate
    cont = lambda c: mix(p["base"], p[c], 0.22 if dark else 0.2)
    oncont = lambda c: mix(p[c], p["bright"], 0.45) if dark else mix(p[c], p["bright"], 0.55)
    lit = lambda c: p["lit"].get(c, p[c])
    r = {
        "primary_paletteKeyColor": p["red"],
        "secondary_paletteKeyColor": p["teal"],
        "tertiary_paletteKeyColor": p["yellow"],
        "neutral_paletteKeyColor": p["container"],
        "neutral_variant_paletteKeyColor": p["surface2"],
        "background": p["crust"],
        "onBackground": p["text"],
        "surface": p["crust"],
        "surfaceDim": p["crust"] if dark else p["surface0"],
        "surfaceBright": p["surface1"] if dark else p["mantle"],
        "surfaceContainerLowest": p["crust"],
        "surfaceContainerLow": p["base"],
        "surfaceContainer": p["container"],
        "surfaceContainerHigh": p["containerHigh"],
        "surfaceContainerHighest": p["surface1"],
        "onSurface": p["text"],
        "surfaceVariant": p["surface2"],
        "onSurfaceVariant": p["subtext0"],
        "inverseSurface": p["text"],
        "inverseOnSurface": p["base"],
        "outline": p["overlay1"],
        "outlineVariant": p["surface2"],
        "shadow": "000000",
        "scrim": "000000",
        "surfaceTint": p["red"],
        "primary": p["red"],
        "onPrimary": ink,
        "primaryContainer": cont("red"),
        # the brightest text, as in the dark scheme
        "onPrimaryContainer": p["bright"],
        "inversePrimary": dim,
        "secondary": p["teal"],
        "onSecondary": ink,
        "secondaryContainer": cont("teal"),
        "onSecondaryContainer": oncont("teal"),
        "tertiary": p["yellow"],
        "onTertiary": ink,
        "tertiaryContainer": cont("yellow"),
        "onTertiaryContainer": oncont("yellow"),
        "error": error,
        "onError": ink,
        "errorContainer": mix(p["base"], dim, 0.22 if dark else 0.2),
        "onErrorContainer": p["bright"],
        "primaryFixed": p["pink"],
        "primaryFixedDim": p["red"],
        "onPrimaryFixed": ink,
        "onPrimaryFixedVariant": dim,
        "secondaryFixed": p["sky"],
        "secondaryFixedDim": p["teal"],
        "onSecondaryFixed": ink,
        "onSecondaryFixedVariant": cont("teal"),
        "tertiaryFixed": oncont("yellow"),
        "tertiaryFixedDim": p["yellow"],
        "onTertiaryFixed": ink,
        "onTertiaryFixedVariant": cont("yellow"),
        # terminal colours: the ramp's ends and the lamps
        "term0": p["crust"] if dark else p["text"],
        "term1": p["red"], "term2": p["green"], "term3": p["yellow"], "term4": p["blue"],
        "term5": p["mauve"], "term6": p["teal"], "term7": p["text"] if dark else p["surface1"],
        "term8": p["overlay1"], "term9": p["pink"], "term10": mix(p["green"], p["bright"], 0.25),
        "term11": mix(p["yellow"], p["bright"], 0.25), "term12": p["sapphire"], "term13": p["lavender"],
        "term14": p["sky"], "term15": p["bright"] if dark else p["crust"],
        "rosewater": p["rosewater"], "flamingo": p["flamingo"], "pink": p["pink"], "mauve": p["mauve"],
        "red": p["red"], "maroon": p["maroon"], "peach": p["peach"], "yellow": p["yellow"],
        "green": p["green"], "teal": p["teal"], "sky": p["sky"], "sapphire": p["sapphire"],
        "blue": p["blue"], "lavender": p["lavender"],
        "klink": p["blue"], "klinkSelection": p["blue"], "kvisited": p["mauve"], "kvisitedSelection": p["mauve"],
        "knegative": p["red"], "knegativeSelection": p["red"], "kneutral": p["yellow"],
        "kneutralSelection": p["yellow"], "kpositive": p["green"], "kpositiveSelection": p["green"],
        "text": p["text"], "subtext1": p["subtext1"], "subtext0": p["subtext0"],
        "overlay2": p["overlay2"], "overlay1": p["overlay1"], "overlay0": p["overlay0"],
        "surface2": p["surface2"], "surface1": p["surface1"], "surface0": p["surface0"],
        "base": p["base"], "mantle": p["mantle"], "crust": p["crust"],
        "success": p["green"], "onSuccess": ink, "successContainer": cont("green"),
        "onSuccessContainer": oncont("green"),
        # the display window, and what lights it
        "display": p["display"], "displayEdge": p["displayEdge"], "displayGrid": p["displayGrid"],
        "displayText": p["displayText"], "displayLabel": p["displayLabel"],
        **{"display" + c.capitalize(): lit(c) for c in LIT},
    }
    return r


def report(name, p):
    lit = lambda c: p["lit"].get(c, p[c])
    print(f"  {name}: contrast of lamps on the plate ({p['base']}), and lit on the display ({p['display']})")
    for c in LAMPS:
        on_display = f"{contrast(lit(c), p['display']):5.1f}" if c in LIT else ""
        print(f"    {c:10} {contrast(p[c], p['base']):5.1f}  {on_display}")
    for c in ("text", "subtext0", "overlay0"):
        print(f"    {c:10} {contrast(p[c], p['base']):5.1f}")
    for c in ("displayText", "displayLabel"):
        print(f"    {c:10}        {contrast(p[c], p['display']):5.1f}")


def main():
    order = [l.split()[0] for l in open(os.path.join(SCHEMES, "criticality-dark.txt")) if l.strip()]
    made = [(f"criticality-{name}", name, p) for name, p in PALETTES.items()]
    made += [(name, name, themed(name)) for name in THEMES]
    for file, name, p in made:
        r = roles(p)
        missing = [k for k in order if k not in r]
        if missing:
            raise SystemExit(f"{name}: no value for {missing}")
        path = os.path.join(SCHEMES, f"{file}.txt")
        with open(path, "w") as f:
            f.writelines(f"{k} {r[k]}\n" for k in order)
        print("wrote", os.path.relpath(path))
        report(name, p)


# ---- a scheme from a picture --------------------------------------------

def hls(h):
    return colorsys.rgb_to_hls(*(v / 255 for v in rgb(h)))


def from_hls(h, l, s):
    return hexc(tuple(v * 255 for v in colorsys.hls_to_rgb(h % 1, max(0, min(1, l)), max(0, min(1, s)))))


def kmeans(px, k=8, rounds=12):
    """the picture's main colours: [(share, (r, g, b))], commonest first"""
    px = list(px)
    step = max(1, len(px) // k)
    centres = [px[i * step] for i in range(k)]
    for _ in range(rounds):
        sums = [[0, 0, 0, 0] for _ in centres]
        for p in px:
            best = min(range(len(centres)), key=lambda i: sum((a - b) ** 2 for a, b in zip(p, centres[i])))
            s = sums[best]
            s[0] += p[0]; s[1] += p[1]; s[2] += p[2]; s[3] += 1
        centres = [(s[0] / s[3], s[1] / s[3], s[2] / s[3]) if s[3] else centres[i] for i, s in enumerate(sums)]
    counts = [0] * len(centres)
    for p in px:
        counts[min(range(len(centres)), key=lambda i: sum((a - b) ** 2 for a, b in zip(p, centres[i])))] += 1
    return sorted(((n / len(px), c) for n, c in zip(counts, centres) if n), reverse=True)


def read_image(path):
    try:
        from PIL import Image
    except ImportError:
        raise SystemExit("gen-schemes: --from-image needs Pillow (python3 -m pip install pillow)")
    with Image.open(path) as im:
        im = im.convert("RGB")
        im.thumbnail((64, 64))
        flat = getattr(im, "get_flattened_data", None)
        return list(flat() if flat else im.getdata())


def hue_gap(a, b):
    d = abs(a - b) % 1
    return min(d, 1 - d)


def settle(c, plate, want, dark):
    """c, lightened (dark plate) or darkened (light plate) until it reads
    `want`:1 on the plate"""
    h, l, s = hls(c)
    for _ in range(100):
        if contrast(c, plate) >= want:
            break
        l += 0.01 if dark else -0.01
        if not 0 <= l <= 1:
            break
        c = from_hls(h, l, s)
    return c


def image_palette(path, dark=None):
    px = read_image(path)
    clusters = kmeans(px)
    mean = hexc(tuple(sum(p[i] for p in px) / len(px) for i in range(3)))
    if dark is None:
        dark = luminance(mean) < 0.35
    ref = PALETTES["dark-grey" if dark else "light-grey"]
    p = {"dark": dark, "lit": {}}

    # the paint: the commonest colour with any colour in it, faintly
    tinted = [(share, hexc(c)) for share, c in clusters]
    paint = next((c for _, c in tinted if hls(c)[2] > 0.12), tinted[0][1])
    ph, _, ps = hls(paint)
    tint = min(0.14, ps * 0.4)
    for k in ("crust", "mantle", "base", "surface0", "container", "containerHigh", "surface1",
              "surface2", "overlay0", "overlay1", "overlay2", "subtext0", "subtext1", "text", "bright",
              "display", "displayEdge", "displayGrid", "displayText", "displayLabel"):
        _, l, s = hls(ref[k])
        # the text and the glass take less of it than the plates
        t = tint * (0.5 if k.startswith(("display", "text", "bright", "sub")) else 1)
        p[k] = from_hls(ph, l, max(s * 0.5, t))

    # the lamps: each drawn round to a colour of the picture's, near its own
    vivid = [(share, hls(c)) for share, c in tinted if hls(c)[2] > 0.25 and 0.12 < hls(c)[1] < 0.88]
    for k in LAMPS:
        h, l, s = hls(ref[k])
        near = [(share, ch) for share, ch in vivid if hue_gap(ch[0], h) < 30 / 360]
        if near:
            share, ch = max(near, key=lambda n: n[0])
            # pull most of the way, never past the band its role lives in
            d = ((ch[0] - h + 0.5) % 1) - 0.5
            h += d * 0.8
            s = (s + ch[2]) / 2
        want = max(4.5, min(7, contrast(ref[k], ref["base"])))
        p[k] = settle(from_hls(h, l, s), p["base"], want, dark)
        if k in ref["lit"] or (not dark and k in LIT):
            lh, ll, ls = hls(ref["lit"].get(k, ref[k]))
            p["lit"][k] = settle(from_hls(h, ll, ls), p["display"], 4.5, True)
    # the blink's off phase stays dimmer than the alarm
    p["maroon"] = mix(p["red"], p["base"], 0.35) if dark else mix(p["red"], p["bright"], 0.35)
    return p


def write_scheme(path, p, source=""):
    order = [l.split()[0] for l in open(os.path.join(SCHEMES, "criticality-dark.txt")) if l.strip()]
    r = roles(p)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        if source:
            f.write(f"# Criticality colour scheme, drawn from {source}\n")
        f.writelines(f"{k} {r[k]}\n" for k in order)
    os.replace(tmp, path)


def from_image(argv):
    args = {"--dark": True, "--light": False}
    dark = None
    img = out = None
    it = iter(argv)
    for a in it:
        if a == "--from-image":
            img = next(it, None)
        elif a == "--out":
            out = next(it, None)
        elif a in args:
            dark = args[a]
        elif a == "--report":
            pass
        else:
            raise SystemExit(f"gen-schemes: what is {a}?")
    if not img or not out:
        raise SystemExit("usage: gen-schemes.py --from-image IMAGE --out FILE [--dark|--light] [--report]")
    p = image_palette(img, dark)
    write_scheme(out, p, os.path.basename(img))
    if "--report" in argv:
        report(os.path.basename(img), p)


if __name__ == "__main__":
    if "--from-image" in sys.argv:
        from_image(sys.argv[1:])
    else:
        main()
