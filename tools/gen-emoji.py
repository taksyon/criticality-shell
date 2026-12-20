#!/usr/bin/env python3
# tools/gen-emoji.py
"""Build assets/emoji.tsv, the emoji picker's table, from Unicode's
emoji-test.txt and CLDR's English annotations (search keywords).

    python3 tools/gen-emoji.py EMOJI_TEST CLDR_DIR > assets/emoji.tsv

EMOJI_TEST is emoji-test.txt (nixpkgs: unicode-emoji, share/unicode/emoji).
CLDR_DIR is the CLDR `common` directory holding annotations/en.xml and
annotationsDerived/en.xml (nixpkgs: cldr-annotations, share/unicode/cldr/common).

Only fully-qualified emoji are kept. A variant with one skin tone goes on its
base emoji's line, as the five tones in order, rather than on a line of its
own; variants mixing several tones are left out. Components (the bare tone
swatches, hair) are left out too.

Output, UTF-8, one line each:
    @<group name>                                   a group; the lines after it are in it
    <emoji>\t<name>\t<keywords>\t<tone variants>    keywords and tones space-separated
"""

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

TONES = ["light skin tone", "medium-light skin tone", "medium skin tone",
         "medium-dark skin tone", "dark skin tone"]
# Unicode's names for the groups, shortened for the picker's keys
GROUPS = {
    "Smileys & Emotion": "Smileys",
    "People & Body": "People",
    "Animals & Nature": "Nature",
    "Food & Drink": "Food",
    "Travel & Places": "Travel",
    "Activities": "Activities",
    "Objects": "Objects",
    "Symbols": "Symbols",
    "Flags": "Flags",
}
LINE = re.compile(r"^([0-9A-F ]+?)\s*;\s*fully-qualified\s*#\s*(\S+)\s+E[\d.]+\s+(.*)$")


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


def clean(text: str) -> str:
    return text.replace("\t", " ").replace("\n", " ").strip()


def main() -> None:
    test, cldr = Path(sys.argv[1]), Path(sys.argv[2])
    words = keywords(cldr)

    groups = {}  # group -> [entry]
    by_name = {}  # base name -> entry
    group = None
    for raw in test.read_text(encoding="utf-8").splitlines():
        if raw.startswith("# group:"):
            group = GROUPS.get(raw.split(":", 1)[1].strip())
            continue
        m = LINE.match(raw)
        if not m or group is None:
            continue
        emoji, name = m.group(2), m.group(3)
        # a one-tone variant joins its base
        if ": " in name:
            base, rest = name.split(": ", 1)
            if rest in TONES and base in by_name:
                by_name[base]["tones"].append(emoji)
                continue
            if any(t in rest for t in TONES):
                continue
        entry = {"emoji": emoji, "name": name, "tones": []}
        by_name.setdefault(name, entry)
        groups.setdefault(group, []).append(entry)

    out = sys.stdout
    for group in GROUPS.values():
        out.write(f"@{group}\n")
        for e in groups.get(group, []):
            name = e["name"]
            name_words = set(re.split(r"[\s:,]+", name.lower()))
            kw = []
            for w in words.get(e["emoji"].replace("️", ""), []):
                for part in w.split():
                    if part not in name_words and part not in kw:
                        kw.append(part)
            # a country flag: its ISO code ("us") as a keyword too
            letters = [ord(c) - 0x1F1E6 for c in e["emoji"] if 0x1F1E6 <= ord(c) <= 0x1F1FF]
            if len(letters) == 2:
                code = "".join(chr(ord("a") + x) for x in letters)
                if code not in kw:
                    kw.insert(0, code)
            tones = e["tones"] if len(e["tones"]) == 5 else []
            out.write(f"{e['emoji']}\t{clean(name)}\t{' '.join(kw)}\t{' '.join(tones)}\n")


if __name__ == "__main__":
    main()
