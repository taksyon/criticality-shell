#!/usr/bin/env python3
"""Generate the grey schemes: assets/scheme/criticality-{dark,light}-grey.txt.

Both are painted in real control-panel greys and lit with real signal
colours, rather than the black-and-neon of the default dark scheme:

  dark grey   RAL 7016 Anthracite panels in a RAL 7021 Black grey frame,
              RAL 7015 Slate edges, legends in RAL 7037 Dust grey up to
              RAL 7035 Light grey; lit pilot lamps.
  light grey  RAL 7035 Light grey cabinets (the usual enclosure grey) in a
              RAL 7047 Telegrey 4 frame, ANSI 70 / ANSI 61 Light Gray
              edges, legends in ANSI 49 Medium Gray down to RAL 7021;
              printed legend colours.

The lamps follow the signal colours (RAL 3020 Traffic red, RAL 1003 Signal
yellow, RAL 6032 Signal green, RAL 5015 Sky blue, RAL 2004 Pure orange) and
ANSI Z535.1 safety colours (Safety Red, Safety Orange, and Safety Purple,
the radiation-hazard colour, for ion violet): brightened to read as lit on
the dark panel, deepened to read as print on the light one.

Every role the dark scheme has is written, in its order; the Material
containers and on-colours are mixed from the palette below.

    python3 tools/gen-schemes.py
"""

import os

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


PALETTES = {
    "dark-grey": {
        "dark": True,
        # the ramp, frame (darkest) to brightest text
        "crust": "2e3234",      # RAL 7021 Black grey
        "mantle": "33373a",
        "base": "383e42",       # RAL 7016 Anthracite grey
        "surface0": "3d4347",
        "container": "41474c",  # a plate under the pointer
        "containerHigh": "464c51",
        "surface1": "4f5358",   # RAL 7015 Slate grey
        "surface2": "5e6368",
        "overlay0": "7d7f7d",   # RAL 7037 Dust grey
        "overlay1": "8a8d8b",
        "overlay2": "8e9291",   # RAL 7042 Traffic grey A
        "subtext0": "a9ada8",
        "subtext1": "bcc0bb",
        "text": "cbd0cc",       # RAL 7035 Light grey
        "bright": "ecece7",     # RAL 9003 Signal white
        # lit lamps
        "red": "ff5047",        # RAL 3020 Traffic red, lit
        "maroon": "af2b1e",     # RAL 3000 Flame red
        "pink": "ff6a5c",
        "peach": "ff6b2c",      # RAL 2004 Pure orange, lit
        "yellow": "f9a800",     # RAL 1003 Signal yellow
        "green": "33c47a",      # RAL 6032 Signal green, lit
        "teal": "34c3b0",       # RAL 6033 Mint turquoise, lit
        "sky": "8fe3d6",
        "blue": "3b8eea",       # RAL 5015 Sky blue, lit
        "sapphire": "7db2f2",
        "mauve": "c078f0",      # ANSI Z535 Safety Purple, lit
        "lavender": "d0a8f5",
        "rosewater": "e3cf9a",
        "flamingo": "c49e6a",
    },
    "light-grey": {
        "dark": False,
        "crust": "d3d5d3",      # RAL 7047 Telegrey 4
        "mantle": "cfd2cf",
        "base": "cbd0cc",       # RAL 7035 Light grey
        "surface0": "c5cac6",
        "container": "c2c7c3",
        "containerHigh": "bcc1bd",
        "surface1": "aab0ae",   # ANSI 70 Light Gray
        "surface2": "8e9593",   # ANSI 61 Light Gray
        "overlay0": "6f7472",
        "overlay1": "5e6361",
        "overlay2": "575e5e",   # ANSI 49 Medium Gray
        "subtext0": "4a5154",   # RAL 7012 Basalt grey
        "subtext1": "3a4043",
        "text": "2e3234",       # RAL 7021 Black grey
        "bright": "1c1e21",     # RAL 9011 Graphite black
        # printed legends
        "red": "c8102e",        # ANSI Z535 Safety Red (Pantone 186 C)
        "maroon": "9b111e",     # RAL 3003 Ruby red
        "pink": "d6303c",
        "peach": "d9541b",      # ANSI Z535 Safety Orange, deepened
        "yellow": "966000",     # RAL 1003 Signal yellow, deepened to print
        "green": "2e7d46",      # RAL 6024 Traffic green
        "teal": "0f7c70",
        "sky": "0b5f57",
        "blue": "1f5aa6",       # RAL 5005 Signal blue, lifted
        "sapphire": "3567b5",
        "mauve": "6b3fa0",      # ANSI Z535 Safety Purple
        "lavender": "7f59b4",
        "rosewater": "8c7330",
        "flamingo": "80602f",
    },
}


def roles(p):
    dark = p["dark"]
    ink = "101214" if dark else "ffffff"   # text on a lit lamp
    # containers: the lamp washed into the plate
    cont = lambda c: mix(p["base"], p[c], 0.22 if dark else 0.2)
    oncont = lambda c: mix(p[c], p["bright"], 0.45) if dark else mix(p[c], p["bright"], 0.55)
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
        "inversePrimary": p["maroon"],
        "secondary": p["teal"],
        "onSecondary": ink,
        "secondaryContainer": cont("teal"),
        "onSecondaryContainer": oncont("teal"),
        "tertiary": p["yellow"],
        "onTertiary": ink,
        "tertiaryContainer": cont("yellow"),
        "onTertiaryContainer": oncont("yellow"),
        "error": p["pink"],
        "onError": ink,
        "errorContainer": cont("maroon"),
        "onErrorContainer": p["bright"],
        "primaryFixed": p["pink"],
        "primaryFixedDim": p["red"],
        "onPrimaryFixed": ink,
        "onPrimaryFixedVariant": p["maroon"],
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
    }
    return r


def main():
    order = [l.split()[0] for l in open(os.path.join(SCHEMES, "criticality-dark.txt")) if l.strip()]
    for name, p in PALETTES.items():
        r = roles(p)
        missing = [k for k in order if k not in r]
        if missing:
            raise SystemExit(f"{name}: no value for {missing}")
        path = os.path.join(SCHEMES, f"criticality-{name}.txt")
        with open(path, "w") as f:
            f.writelines(f"{k} {r[k]}\n" for k in order)
        print("wrote", os.path.relpath(path))


if __name__ == "__main__":
    main()
