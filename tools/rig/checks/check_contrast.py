# tools/rig/checks/check_contrast.py
"""Text against its ground in every bundled colour scheme: for each pair of
Colours roles the shell sets words in (`PAIRS`: the plate's words on the
frame, the plates and their keys, the glass's on the glass, and the few of
one set on the other's ground), WCAG's contrast ratio is no less than the
floor of its kind of text (4.5 for words read, 3 for large or dim legends
and lamp colours); the pairs under it that are known (`KNOWN`, with the
ratio measured) fail only when new or worse. Read from the scheme files
and services/Colours.qml, with no shell. `python3
tools/rig/checks/check_contrast.py` prints every pair under its floor,
`--all` every pair."""

import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from rig import REPO, static  # noqa: E402

RIG = None

SCHEMES = os.path.join(REPO, "assets", "scheme")
COLOURS = os.path.join(REPO, "services", "Colours.qml")

# The least ratio for each kind of text. WCAG 2: 4.5 for body text, 3 for
# large text and for what tells a control's state apart.
FLOORS = {
    "body": 4.5,    # words that are read: text, values, names
    "dim": 3.0,     # legends that stand back on purpose, engraved or small
    "lamp": 3.0,    # a state's colour on an icon, a lamp or a word or two
}

# The grounds the plate's own words stand on, and the glass's.
PLATE = ("frame", "plate", "plateRaised")
KEYS = ("surface0", "surface1")    # a key at rest; a key or a row under the pointer
GLASS = ("display", "displayGrid")    # the glass; a cell or the current line on it


def _each(texts, grounds, kind, where):
    return [(t, g, kind, where) for t in texts for g in grounds]


# (text role, ground role, kind, where it is used), found from use: which
# roles colour a Txt or an Icon, and which a Rectangle under one. A pair
# the shell stops using goes from here; one it starts using is added.
PAIRS = (
    _each(("text", "bright", "label"), PLATE + KEYS, "body", "words on the bar, the plates and their keys")
    + _each(("engraving",), PLATE, "dim", "engraved legends, unlit lamps' names")
    + _each(("accent", "coolant", "hazard", "uranium", "ion", "peach", "cyan"), PLATE, "lamp", "state colours on the bar and the plates")
    + _each(("displayText",), GLASS, "body", "readouts, the editor's text, the file tree's names (the row under the pointer too)")
    + _each(("displayBright",), GLASS, "body", "the editor's folder name and its open file's")
    + _each(("displayLabel",), GLASS, "dim", "legends on the glass, line numbers")
    + _each(("displayAccent", "displayHazard", "displayCoolant", "displayUranium", "displayIon", "displaySky", "displayPeach", "displayBlue"),
            ("display",), "lamp", "lit colours on the glass")
)

# The pairs under their floor today, by scheme: (text, ground): the ratio
# measured. Not approved, only known: each is the user's to decide (a role
# of the scheme changed in tools/gen-schemes.py, or the floor of its kind
# held to be the wrong one for it). A pair not here, or one worse than
# written here, fails; one that is over its floor now is taken out.
KNOWN = {
    "catppuccin-latte": {
        ("coolant", "frame"): 2.83,
        ("cyan", "frame"): 2.66,
        ("cyan", "plateRaised"): 2.84,
        ("engraving", "frame"): 1.97,
        ("engraving", "plate"): 2.30,
        ("engraving", "plateRaised"): 2.10,
        ("hazard", "frame"): 1.98,
        ("hazard", "plate"): 2.31,
        ("hazard", "plateRaised"): 2.11,
        ("label", "frame"): 3.73,
        ("label", "plate"): 4.37,
        ("label", "plateRaised"): 3.99,
        ("label", "surface0"): 3.20,
        ("label", "surface1"): 2.72,
        ("peach", "frame"): 2.25,
        ("peach", "plate"): 2.64,
        ("peach", "plateRaised"): 2.41,
        ("text", "surface1"): 4.39,
        ("uranium", "frame"): 2.53,
        ("uranium", "plate"): 2.96,
        ("uranium", "plateRaised"): 2.70,
    },
    "catppuccin-mocha": {
        ("label", "surface1"): 4.10,
    },
    "criticality-dark": {
        ("engraving", "frame"): 2.53,
        ("engraving", "plate"): 2.43,
        ("engraving", "plateRaised"): 2.31,
    },
    "criticality-dark-grey": {
        ("label", "surface1"): 3.39,
    },
    "criticality-dark-high-contrast": {
        ("bright", "surface1"): 2.43,
        ("label", "surface1"): 1.95,
        ("text", "surface1"): 2.43,
    },
    "criticality-dark-sanrio": {
        ("label", "surface1"): 4.31,
    },
    "criticality-light": {
        ("coolant", "plateRaised"): 2.97,
        ("engraving", "frame"): 2.82,
        ("engraving", "plate"): 2.57,
        ("engraving", "plateRaised"): 2.42,
        ("hazard", "plate"): 2.96,
        ("hazard", "plateRaised"): 2.78,
        ("peach", "plate"): 2.86,
        ("peach", "plateRaised"): 2.69,
        ("uranium", "plateRaised"): 2.96,
    },
    "criticality-light-grey": {
        ("engraving", "plateRaised"): 2.81,
        ("label", "surface1"): 3.44,
    },
    "criticality-light-high-contrast": {
        ("bright", "surface1"): 1.66,
        ("label", "surface1"): 1.30,
        ("text", "surface1"): 1.66,
    },
    "criticality-light-sanrio": {
        ("label", "surface1"): 4.28,
    },
    "github-dark": {
        ("label", "surface1"): 3.97,
    },
    "github-light": {
        ("engraving", "frame"): 2.85,
        ("engraving", "plateRaised"): 2.78,
        ("label", "surface1"): 4.40,
    },
    "gruvbox-dark": {
        ("engraving", "plateRaised"): 2.70,
        ("label", "surface1"): 4.05,
    },
    "gruvbox-light": {
        ("engraving", "frame"): 2.21,
        ("engraving", "plate"): 2.45,
        ("engraving", "plateRaised"): 2.27,
        ("label", "surface1"): 3.80,
    },
    "one-dark": {
        ("engraving", "frame"): 2.55,
        ("engraving", "plate"): 2.32,
        ("engraving", "plateRaised"): 2.16,
        ("label", "surface0"): 4.27,
        ("label", "surface1"): 3.94,
    },
    "one-light": {
        ("displayText", "displayGrid"): 4.30,
        ("engraving", "frame"): 2.14,
        ("engraving", "plate"): 2.47,
        ("engraving", "plateRaised"): 2.26,
        ("hazard", "frame"): 2.66,
        ("hazard", "plateRaised"): 2.81,
        ("label", "frame"): 4.35,
        ("label", "surface0"): 4.16,
        ("label", "surface1"): 3.78,
        ("uranium", "frame"): 2.67,
        ("uranium", "plateRaised"): 2.81,
    },
    "tokyo-night": {
        ("engraving", "frame"): 2.91,
        ("engraving", "plate"): 2.76,
        ("engraving", "plateRaised"): 2.55,
        ("label", "surface1"): 3.51,
    },
    "tokyo-night-day": {
        ("accent", "frame"): 2.65,
        ("accent", "plateRaised"): 2.76,
        ("cyan", "frame"): 2.86,
        ("cyan", "plateRaised"): 2.98,
        ("engraving", "frame"): 2.24,
        ("engraving", "plate"): 2.54,
        ("engraving", "plateRaised"): 2.33,
        ("ion", "frame"): 2.94,
        ("label", "frame"): 3.57,
        ("label", "plate"): 4.05,
        ("label", "plateRaised"): 3.72,
        ("label", "surface0"): 3.15,
        ("label", "surface1"): 2.39,
        ("text", "frame"): 3.99,
        ("text", "plateRaised"): 4.16,
        ("text", "surface0"): 3.52,
        ("text", "surface1"): 2.67,
    },
}


def _hex(v):
    v = v.lstrip("#")
    return tuple(int(v[i:i + 2], 16) / 255 for i in (0, 2, 4))


def luminance(c):
    """WCAG 2's relative luminance of an (r, g, b) of 0 to 1 (Colours.luminance)."""
    lin = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def _args(text):
    """The arguments of a call's inside, split at its own commas."""
    out, depth, at = [], 0, 0
    for i, ch in enumerate(text):
        depth += ch == "("
        depth -= ch == ")"
        if ch == "," and depth == 0:
            out.append(text[at:i].strip())
            at = i + 1
    return out + [text[at:].strip()]


class Roles:
    """The colours of services/Colours.qml for one scheme file: each
    `readonly property color` there, worked out as the shell does (`pick`
    from the file or its fallback, another role, `mix`, `alpha` without its
    alpha: a ground is judged solid)."""

    def __init__(self, scheme):
        self.scheme = scheme
        with open(COLOURS) as f:
            text = f.read()
        self.exprs = dict(re.findall(r"^    readonly property color (\w+): (.+?)(?:\s+//.*)?$", text, re.M))
        self.reals = {k: float(v) for k, v in re.findall(r"^    readonly property real (\w+): ([0-9.]+)$", text, re.M)}
        self.seen = {}

    def light(self):
        c = self["background"]
        return (max(c) + min(c)) / 2 > 0.5

    def __getitem__(self, name):
        if name not in self.seen:
            if name not in self.exprs:
                raise KeyError("services/Colours.qml has no colour named %s" % name)
            self.seen[name] = self.value(self.exprs[name])
        return self.seen[name]

    def value(self, expr):
        expr = expr.strip()
        m = re.fullmatch(r'"#([0-9a-fA-F]{6})"', expr)
        if m:
            return _hex(m.group(1))
        m = re.fullmatch(r"isLight \? (.+) : (.+)", expr)
        if m:
            return self.value(m.group(1) if self.light() else m.group(2))
        m = re.fullmatch(r"(\w+)\((.*)\)", expr)
        if m:
            call, args = m.group(1), _args(m.group(2))
            if call == "pick":
                key = args[0].strip('"')
                return _hex(self.scheme[key]) if key in self.scheme else self.value(args[1])
            if call == "alpha":
                return self.value(args[0])
            if call == "mix":
                a, b = self.value(args[0]), self.value(args[1])
                t = self.reals[args[2]] if args[2] in self.reals else float(args[2])
                return tuple(x + (y - x) * t for x, y in zip(a, b))
            raise ValueError("check_contrast cannot work out %s(...): teach Roles.value" % call)
        if re.fullmatch(r"\w+", expr):
            return self[expr]
        raise ValueError("check_contrast cannot work out %r: teach Roles.value" % expr)


def schemes():
    """{name: {key: hex}} of every bundled scheme file."""
    out = {}
    for file in sorted(os.listdir(SCHEMES)):
        if file.endswith(".txt"):
            with open(os.path.join(SCHEMES, file)) as f:
                out[file[:-4]] = dict(line.split()[:2] for line in f if line.strip() and not line.startswith("#"))
    return out


def measure():
    """[(scheme, text, ground, kind, ratio, where)] for every pair in every scheme."""
    out = []
    for name, scheme in schemes().items():
        roles = Roles(scheme)
        for text, ground, kind, where in PAIRS:
            out.append((name, text, ground, kind, contrast(roles[text], roles[ground]), where))
    return out


def under(rows=None):
    """The rows of `measure` under their kind's floor."""
    return [r for r in (measure() if rows is None else rows) if r[4] < FLOORS[r[3]]]


def judge(rows, known):
    """What is wrong with the measured rows against the known ones: a list
    of lines, none when all is as written."""
    said = []
    low = {(s, t, g): (kind, ratio) for s, t, g, kind, ratio, _ in under(rows)}
    for (s, t, g), (kind, ratio) in sorted(low.items()):
        was = known.get(s, {}).get((t, g))
        if was is None:
            said.append("%s: %s on %s is %.2f, under %s's %.1f" % (s, t, g, ratio, kind, FLOORS[kind]))
        elif ratio < was - 0.005:
            said.append("%s: %s on %s is %.2f, worse than the %.2f it is known at" % (s, t, g, ratio, was))
    for s, pairs in sorted(known.items()):
        for (t, g), was in sorted(pairs.items()):
            if (s, t, g) not in low:
                said.append("%s: %s on %s is known at %.2f and is over its floor now (or is no pair any more): take it out of KNOWN" % (s, t, g, was))
            elif low[(s, t, g)][1] > was + 0.005:
                said.append("%s: %s on %s is %.2f, better than the %.2f it is known at: write the new ratio in KNOWN" % (s, t, g, low[(s, t, g)][1], was))
    return said


@static
def check_every_scheme_reads():
    """In each bundled scheme every pair is at its floor or over, but for
    the known ones, which are no worse than written."""
    rows = measure()
    assert len(schemes()) >= 18 and len(rows) == len(schemes()) * len(PAIRS), (len(schemes()), len(rows))
    said = judge(rows, KNOWN)
    assert not said, "%d pairs of text and ground (python3 tools/rig/checks/check_contrast.py lists all):\n  %s" % (len(said), "\n  ".join(said))
    return "%d pairs in %d schemes, %d known under their floor" % (len(PAIRS), len(schemes()), sum(len(v) for v in KNOWN.values()))


@static
def check_the_pairs_are_roles_in_use():
    """Every role in PAIRS is a colour of Colours.qml that some QML file
    uses: a role renamed or dropped is taken out here too."""
    used = set()
    for top in ("components", "modules", "services", "config", "apps"):
        for at, _dirs, files in os.walk(os.path.join(REPO, top)):
            for file in files:
                if file.endswith(".qml") and not (top == "services" and file == "Colours.qml"):
                    with open(os.path.join(at, file)) as f:
                        used.update(re.findall(r"Colours\.(\w+)", f.read()))
    roles = Roles({})
    for text, ground, _kind, _where in PAIRS:
        for role in (text, ground):
            assert role in roles.exprs, "%s is no colour of services/Colours.qml" % role
            assert role in used, "no QML file uses Colours.%s" % role


@static
def check_the_ratio_and_the_verdicts():
    """The ratio is WCAG's on colours whose ratio is known, a role is
    worked out as Colours.qml does, and `judge` on made-up rows says a new
    pair, a worse one, one gone and one better, and nothing of a known one
    as written."""
    assert abs(contrast(_hex("000000"), _hex("ffffff")) - 21) < 1e-9
    assert abs(contrast(_hex("777777"), _hex("ffffff")) - 4.48) < 0.005
    assert abs(contrast(_hex("767676"), _hex("ffffff")) - 4.54) < 0.005
    dark = Roles({"crust": "000000", "background": "000000", "sky": "ff0000", "blue": "0000ff", "subtext0": "123456"})
    assert dark["frame"] == (0, 0, 0) and dark["label"] == _hex("123456") and dark["display"] == (0, 0, 0)
    assert dark["cyan"] == (0.6, 0, 0.4), dark["cyan"]
    light = Roles({"crust": "ffffff", "background": "ffffff"})
    assert light.light() and not dark.light()
    assert light["displayText"] == _hex("d4dad2") and dark["displayText"] == dark["text"]
    lift = light.reals["glassLift"]
    assert abs(light["display"][0] - (0x12 / 255 + (1 - 0x12 / 255) * lift)) < 1e-9
    rows = [("s", "text", "plate", "body", 4.0, ""), ("s", "label", "plate", "body", 3.0, ""), ("s", "bright", "plate", "body", 9.0, ""),
            ("s", "engraving", "plate", "dim", 2.5, "")]
    assert judge(rows, {"s": {("text", "plate"): 4.0, ("label", "plate"): 3.0, ("engraving", "plate"): 2.5}}) == []
    said = judge(rows, {"s": {("text", "plate"): 4.2, ("bright", "plate"): 4.4, ("engraving", "plate"): 2.2}})
    assert len(said) == 4 and "label on plate is 3.00, under body's 4.5" in said[0], said
    assert "worse than the 4.20" in said[1] and "take it out" in said[2] and "better than the 2.20" in said[3], said


def main(argv):
    rows = measure() if "--all" in argv else under()
    known = sum(len(v) for v in KNOWN.values())
    print("%d pairs in %d schemes; %d under their floor, %d of them known" % (len(PAIRS), len(schemes()), len(under()), known))
    scheme = None
    for s, t, g, kind, ratio, where in sorted(rows, key=lambda r: (r[0], r[4])):
        if s != scheme:
            scheme = s
            print("\n%s" % s)
        mark = "" if ratio >= FLOORS[kind] else "  known" if (t, g) in KNOWN.get(s, {}) else "  NEW"
        print("  %5.2f  (%s %.1f)  %-15s on %-12s %s%s" % (ratio, kind, FLOORS[kind], t, g, where, mark))
    if "--known" in argv:
        # the KNOWN table as it would be written from what is measured now
        print("\nKNOWN = {")
        by = {}
        for s, t, g, _kind, ratio, _where in under():
            by.setdefault(s, []).append((t, g, ratio))
        for s in sorted(by):
            print('    "%s": {' % s)
            for t, g, ratio in sorted(by[s]):
                print('        ("%s", "%s"): %.2f,' % (t, g, ratio))
            print("    },")
        print("}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
