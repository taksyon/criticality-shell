#!/usr/bin/env python3
# tools/gen-symbols.py
"""Build assets/symbols.tsv, the symbol side of the emoji picker: Unicode
symbols (arrows, maths, Greek, currency, box drawing, ...) by group, named
from Python's own Unicode database, with CLDR's English keywords.

    python3 tools/gen-symbols.py CLDR_DIR [FONT ...] > assets/symbols.tsv

CLDR_DIR is CLDR's `common` directory (nixpkgs: cldr-annotations,
share/unicode/cldr/common). With FONT files given (needs fontTools), only
characters one of them can draw are kept: the picker draws symbols in
DejaVu Sans, falling back on other fonts, so pass the DejaVu Sans, Sans Mono
and Math TeX Gyre files (nixpkgs: dejavu_fonts).

Same format as assets/emoji.tsv (tools/gen-emoji.py), without tones:
    @<group name>
    <symbol>\t<name>\t<keywords>\t
"""

import sys
import unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path


def r(a: int, b: int) -> list:
    return list(range(a, b + 1))


# (group, the key's legend, code points), in the picker's order. A code
# point goes in the first group that lists it.
GROUPS = [
    ("Arrows", "→", r(0x2190, 0x21FF) + r(0x27F0, 0x27FF) + r(0x2900, 0x297F)),
    ("Maths", "∑", [0xB1, 0xD7, 0xF7, 0xAC] + r(0x2200, 0x22FF) + r(0x27C0, 0x27EF) + r(0x2980, 0x29FF)),
    ("Greek", "Ω", r(0x391, 0x3A9) + r(0x3B1, 0x3C9) + [0x3D1, 0x3D5, 0x3D6, 0x3F0, 0x3F1, 0x3F5]),
    ("Latin", "é", r(0xC0, 0xFF) + r(0x100, 0x17F)),
    ("Currency", "€", [0x24] + r(0xA2, 0xA5) + r(0x20A0, 0x20C0)),
    ("Punctuation", "¶", [0xA1, 0xA6, 0xA7, 0xA8, 0xA9, 0xAB, 0xAE, 0xAF, 0xB0, 0xB4, 0xB6, 0xB7, 0xB8, 0xBB, 0xBF]
     + r(0x2010, 0x2027) + r(0x2030, 0x205E)),
    ("Letterlike", "℃", r(0x2100, 0x214F)),
    ("Numbers", "½", [0xB2, 0xB3, 0xB9, 0xBC, 0xBD, 0xBE] + r(0x2070, 0x209F) + r(0x2150, 0x218B)
     + r(0x2460, 0x24FF) + r(0x2776, 0x2793)),
    ("Technical", "⌘", r(0x2300, 0x23FF)),
    ("Box drawing", "┼", r(0x2500, 0x259F)),
    ("Shapes", "■", r(0x25A0, 0x25FF)),
    ("Symbols", "☢", r(0x2600, 0x26FF)),
    ("Dingbats", "✓", r(0x2700, 0x27BF)),
]
# not characters you'd pick: spaces, controls, format and combining marks
SKIP_CATEGORIES = {"Cc", "Cf", "Cs", "Co", "Cn", "Zs", "Zl", "Zp", "Mn", "Me"}


def keywords(cldr: Path) -> dict:
    words = {}
    for name in ("annotations/en.xml", "annotationsDerived/en.xml"):
        path = cldr / name
        if not path.exists():
            continue
        for a in ET.parse(path).getroot().iter("annotation"):
            if a.get("type") == "tts" or not a.text:
                continue
            key = a.get("cp", "").replace("️", "")
            words.setdefault(key, [])
            words[key] += [w.strip().lower() for w in a.text.split("|") if w.strip()]
    return words


def coverage(fonts: list) -> set | None:
    if not fonts:
        return None
    from fontTools.ttLib import TTFont

    cps = set()
    for f in fonts:
        cps |= set(TTFont(f, lazy=True).getBestCmap())
    return cps


def main() -> None:
    cldr = Path(sys.argv[1])
    drawable = coverage(sys.argv[2:])
    words = keywords(cldr)
    seen = set()
    out = sys.stdout
    for group, legend, cps in GROUPS:
        out.write(f"@{group}\t{legend}\n")
        for cp in cps:
            if cp in seen:
                continue
            ch = chr(cp)
            name = unicodedata.name(ch, "")
            if not name or unicodedata.category(ch) in SKIP_CATEGORIES:
                continue
            if drawable is not None and cp not in drawable:
                continue
            seen.add(cp)
            name = name.lower()
            name_words = set(name.replace("-", " ").split())
            kw = []
            for w in words.get(ch, []):
                for part in w.split():
                    if part not in name_words and part not in kw:
                        kw.append(part)
            out.write(f"{ch}\t{name}\t{' '.join(kw)}\t\n")


if __name__ == "__main__":
    main()
