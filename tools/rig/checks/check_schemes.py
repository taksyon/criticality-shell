# tools/rig/checks/check_schemes.py
"""The bundled colour schemes: every one the shell names has its file, whole
and as tools/gen-schemes.py makes it, and the shell takes each when it is
picked."""

import importlib.util
import os
import re

from rig import REPO, static

RIG = {"group": "schemes", "timeout": 180}

SCHEMES = os.path.join(REPO, "assets", "scheme")


def _bundled():
    """{name: file} as services/Colours.qml lists them."""
    with open(os.path.join(REPO, "services", "Colours.qml")) as f:
        text = f.read()
    block = text[text.index("readonly property var builtins"):]
    block = block[:block.index("})")]
    return dict(re.findall(r'"?([\w-]+)"?: Quickshell\.shellDir \+ "/assets/scheme/([\w-]+\.txt)"', block))


def _read(file):
    with open(os.path.join(SCHEMES, file)) as f:
        return [line.split() for line in f if line.strip() and not line.startswith("#")]


def _generator():
    spec = importlib.util.spec_from_file_location("gen_schemes", os.path.join(REPO, "tools", "gen-schemes.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@static
def check_every_scheme_is_whole():
    """Each bundled scheme has a file with every colour the default scheme has, in its order, as six hex digits."""
    bundled = _bundled()
    assert len(bundled) >= 18, bundled
    want = [k for k, _ in _read("criticality-dark.txt")]
    for name, file in bundled.items():
        assert os.path.isfile(os.path.join(SCHEMES, file)), "%s: no %s" % (name, file)
        rows = _read(file)
        assert [k for k, _ in rows] == want, "%s: its colours are not the default scheme's, or not in its order" % name
        bad = [(k, v) for k, v in rows if not re.fullmatch(r"[0-9a-f]{6}", v)]
        assert not bad, "%s: %s" % (name, bad)
    # and no file the shell doesn't offer
    stray = sorted(set(f for f in os.listdir(SCHEMES) if f.endswith(".txt")) - set(bundled.values()))
    assert not stray, "in assets/scheme and not in Colours.builtins: %s" % stray


@static
def check_generated_schemes_are_current():
    """The files tools/gen-schemes.py writes are what it would write now."""
    gen = _generator()
    made = [("criticality-" + name, p) for name, p in gen.PALETTES.items()] + [(name, gen.themed(name)) for name in gen.THEMES]
    assert len(made) >= 16, len(made)
    for file, p in made:
        r = gen.roles(p)
        rows = _read(file + ".txt")
        stale = [(k, v, r.get(k)) for k, v in rows if r.get(k) != v]
        assert not stale, "%s.txt is not what gen-schemes.py makes (run it): %s" % (file, stale[:4])


@static
def check_theme_pairs():
    """A light editor theme names a dark one, and each is as light or dark as it says."""
    gen = _generator()
    for name, p in gen.THEMES.items():
        light = gen.luminance(p["base"]) > 0.5
        assert light != p["dark"], name
        assert gen.luminance(p["text"]) < gen.luminance(p["base"]) if light else gen.luminance(p["text"]) > gen.luminance(p["base"]), name
        if light:
            assert gen.THEMES[p["sibling"]]["dark"], name
        else:
            assert "sibling" not in p and "display" in p, name


def check_shell_takes_every_scheme(rig):
    """Picked one after another, each bundled scheme becomes the shell's colours."""
    mark = rig.mark()
    names = rig.probe("Object.keys(Colours.builtins)")
    assert set(names) == set(_bundled()), names
    try:
        for name in names:
            rows = dict(_read(_bundled()[name]))
            rig.probe("Colours.setScheme(%r)" % name)
            rig.wait_probe("[Colours.current, String(Colours.base), String(Colours.accent), String(Colours.displayText)]",
                           [name, "#" + rows["base"], "#" + rows["primary"], "#" + rows["displayText"]])
            gen_light = int(rows["background"][0:2], 16) + int(rows["background"][2:4], 16) + int(rows["background"][4:6], 16) > 382
            assert rig.probe("Colours.isLight") is gen_light, name
            assert rig.probe("Colours.schemeLabel(%r)" % name) == name.replace("-", " ")
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")
        rig.wait_probe("Colours.picked", "")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
