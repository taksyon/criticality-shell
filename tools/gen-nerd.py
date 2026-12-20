#!/usr/bin/env python3
# tools/gen-nerd.py
"""Make assets/nerd.tsv, the glyph register's Nerd Fonts table (its NF key).

Every glyph Nerd Fonts adds to a font, by the class nerdfonts.com lists it
under ("nf-md-account"), in the sets they come from, the logos first. The
table has assets/symbols.tsv's shape:

    @Set name<TAB>a glyph for the set's key
    glyph<TAB>nf-set-name<TAB>the name's words

The names are Nerd Fonts' glyphnames.json
(https://github.com/ryanoasis/nerd-fonts/blob/master/glyphnames.json, MIT).
Give a patched font as well and only the glyphs it has are written (fc-query
reads it):

    python3 tools/gen-nerd.py glyphnames.json [HackNerdFontPropo-Regular.ttf]
"""

import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "nerd.tsv")

# prefix: (the set's name, the glyph on its key); in the order they're shown
SETS = {
    "linux": ("Font Logos", "linux-tux"),
    "dev": ("Devicons", "dev-git"),
    "seti": ("Seti UI", "seti-folder"),
    "custom": ("Custom", "custom-vim"),
    "fa": ("Font Awesome", "fa-font_awesome"),
    "fae": ("Font Awesome Extension", "fae-palette_color"),
    "md": ("Material Design", "md-material_design"),
    "cod": ("Codicons", "cod-code"),
    "oct": ("Octicons", "oct-mark_github"),
    "weather": ("Weather", "weather-day_sunny"),
    "pom": ("Pomicons", "pom-pomodoro_ticking"),
    "iec": ("IEC Power", "iec-power"),
    "pl": ("Powerline", "pl-branch"),
    "ple": ("Powerline Extra", "ple-flame_thick"),
}


def charset(font):
    out = subprocess.run(["fc-query", "--format", "%{charset}", font], check=True, capture_output=True, text=True).stdout
    have = set()
    for part in out.split():
        lo, _, hi = part.partition("-")
        have.update(range(int(lo, 16), int(hi or lo, 16) + 1))
    return have


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    names = json.load(open(sys.argv[1], encoding="utf-8"))
    names.pop("METADATA", None)
    have = charset(sys.argv[2]) if len(sys.argv) > 2 else None
    by = {}
    for name, g in names.items():
        prefix, _, rest = name.partition("-")
        if prefix not in SETS or (have is not None and int(g["code"], 16) not in have):
            continue
        by.setdefault(prefix, []).append((rest, g["char"]))
    total = 0
    with open(OUT, "w", encoding="utf-8") as f:
        for prefix, (title, key) in SETS.items():
            glyphs = sorted(by.get(prefix, []))
            if not glyphs:
                continue
            legend = dict(glyphs).get(key.partition("-")[2], glyphs[0][1])
            f.write(f"@{title}\t{legend}\n")
            for rest, char in glyphs:
                f.write(f"{char}\tnf-{prefix}-{rest}\t{rest.replace('_', ' ')} {title.lower()}\n")
            total += len(glyphs)
    print("wrote", os.path.relpath(OUT), total, "glyphs", os.path.getsize(OUT) // 1024, "KiB")


if __name__ == "__main__":
    main()
