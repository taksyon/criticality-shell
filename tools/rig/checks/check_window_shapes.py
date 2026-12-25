# tools/rig/checks/check_window_shapes.py
"""The shell's windows drawn as one cut-corner plate (the archive, checksum,
converter, QR code, regex, scratch pad and both trimmers) and the shell's
Hyprland plugin (components/WindowShape.qml): each has the outline of its
plate, corners where the panel cuts them, at the UI scale, written from
the far edges so it fits any size; without the plugin (the fake Hyprland
refuses every eval, as a Hyprland without it has no hl.plugin.shape)
nothing is sent and the window is drawn on its rectangle as before; with
the plugin taken as there, each window sends its outline and tags itself
for the rule (hypr/criticality.lua) that hides Hyprland's own border, and
is see-through round the plate, the plate itself kept opaque; fullscreen,
grouped, tiled with windows.shapes.tiled off and windows.shapes.plates off
take the shape back; a second question whether the plugin is there, asked
while one is out, never reads as no plugin. Real clipping, the tag's rule
and what Hyprland draws (Hyprland, the plugin) are not tested here: the
rig has neither."""

import json
import os
import re
import time

from rig import REPO, static

RIG = {"group": "window_shapes"}

ARCHIVE = "Instruments.archiveView"
TITLE = "Capture archive"
TAG_ON = 'hl.dispatch(hl.dsp.window.tag({ tag = "+criticality-plate", window = "address:%s" }))'
TAG_OFF = 'hl.dispatch(hl.dsp.window.tag({ tag = "-criticality-plate", window = "address:%s" }))'
# how each plate window opens, and its title
WINDOWS = [
    ("Instruments.hashOpen = true", "Checksum"),
    ("Instruments.scratchOpen = true", "Scratch pad"),
    ("Instruments.regexOpen = true", "Regex"),
    ("Instruments.converterOpen = true", "Converter"),
    ("Instruments.trimOpen = true", "Trim video"),
    ("Instruments.soundTrimOpen = true", "Trim sound"),
    ("Instruments.qrMode = 'make'", "QR code"),
]
# the fake desktop's active workspace (fullscreen is only for a window on it)
WS = 2
# the fake Hyprland's client for each title, made once a rig (it cannot
# remove one, and a second of the same title would not be the one the
# shell finds)
CLIENTS = {}


def _num(v):
    return ("%.2f" % v).rstrip("0").rstrip(".")


def _expected(rig):
    """The outline a Panel window should send, from the panel's own sizes:
    inset Tokens.s(10) from each edge, the top right cut Tokens.s(14), the
    bottom left Tokens.s(8), the other two square."""
    m, tr, bl = rig.probe("[Tokens.s(10), Tokens.s(14), Tokens.s(8)]")
    pts = [(m, m), ("-" + _num(m + tr), m), ("-" + _num(m), m + tr), ("-" + _num(m), "-" + _num(m)),
           (m + bl, "-" + _num(m)), (m, "-" + _num(m + bl))]
    return "poly:" + ",".join("%s %s" % tuple(_num(v) if not isinstance(v, str) else v for v in p) for p in pts)


def _from_geometry(rig):
    """The same outline worked out from the archive's plate as it stands:
    where it is in the window and the cuts its CutBox draws."""
    g = rig.probe("(() => { const w = %s, p = w.shapePlate, a = p.mapToItem(null, 0, 0);"
                  " return [a.x, a.y, p.width, p.height, w.width, w.height, p.tl, p.tr, p.br, p.bl]; })()" % ARCHIVE)
    x, y, w, h, ww, wh, tl, tr, br, bl = g
    r, b = ww - x - w, wh - y - h
    assert tl == 0 and br == 0 and tr > 0 and bl > 0, "the panel's cuts moved: %r" % g
    pts = [(_num(x), _num(y)), ("-" + _num(r + tr), _num(y)), ("-" + _num(r), _num(y + tr)), ("-" + _num(r), "-" + _num(b)),
           (_num(x + bl), "-" + _num(b)), (_num(x), "-" + _num(b + bl))]
    return "poly:" + ",".join("%s %s" % p for p in pts)


def _evals(rig, since=0):
    return json.loads(rig.ctl("evals"))[since:]


def _sets(rig, address, since=0):
    return [x for x in _evals(rig, since) if 'hl.plugin.shape.set("address:%s"' % address in x]


def _clears(rig, address, since=0):
    return [x for x in _evals(rig, since) if 'hl.plugin.shape.clear("address:%s"' % address in x]


def _open(rig, expr, title, top):
    rig.probe(expr)
    rig.wait_for(lambda: any(w["title"] == title for w in rig.windows()), 10, what="the %s window" % title)
    mine = CLIENTS.setdefault(rig.dir, {})
    if title not in mine:
        address = rig.ctl("client", WS, "org.quickshell", title, rig.shell_pid())
        mine[title] = address if address.startswith("0x") else "0x" + address
    return mine[title]


def _base(rig, expr):
    return rig.probe("String(%s.color) === String(Colours.base)" % expr)


def check_without_the_plugin_nothing_is_sent(rig):
    """No plugin: the archive knows its outline but sends nothing, keeps
    its own colour, and the log has no error."""
    mark = rig.mark()
    since = len(_evals(rig))
    address = _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    rig.wait_probe("Hyprland.toplevels.values.some(t => t.title === %s)" % json.dumps(TITLE), True)
    assert rig.probe("Hypr.shapeLoaded") is False
    spec = rig.wait_probe(ARCHIVE + ".shape.spec", _expected(rig))
    assert spec == _from_geometry(rig), (spec, _from_geometry(rig))
    rig.settle(1.5)
    assert rig.probe(ARCHIVE + ".shape.active") is False
    assert _base(rig, ARCHIVE), rig.probe("String(%s.color)" % ARCHIVE)
    assert not _sets(rig, address, since), _sets(rig, address, since)
    assert not [x for x in _evals(rig, since) if "criticality-plate" in x]
    # (the archive's panel has a binding loop of its own, from before,
    # which check_archive.py lets by too)
    errors = rig.log_errors(since=mark, allow=[r'QML Panel at .*Binding loop detected for property "implicitWidth"'])
    assert not errors, errors
    rig.ipc("instruments", "close")


def check_with_the_plugin_the_outline_is_sent(rig):
    """The plugin taken as there: the archive sends its outline and the
    rule hiding Hyprland's border, and is see-through; fullscreen it is a
    rectangle again, back from fullscreen shaped again; tiled it keeps its
    shape while windows.shapes.tiled is on and loses it off."""
    address = _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    since = len(_evals(rig))
    rig.probe("Hypr.shapeLoaded = true")
    spec = _expected(rig)
    want = 'hl.plugin.shape.set("address:%s", "%s")' % (address, spec)
    rig.wait_for(lambda: any(want in x for x in _sets(rig, address, since)), 10, what="the archive's outline sent")
    sent = _sets(rig, address, since)[-1]
    assert TAG_ON % address in sent, sent
    assert sent.startswith("if hl.plugin and hl.plugin.shape and hl.plugin.shape.set then"), sent
    rig.wait_probe(ARCHIVE + ".color.a", 0)
    # once: a resize sends nothing more (the outline is the same at any size)
    n = len(_sets(rig, address, since))
    rig.probe(ARCHIVE + ".implicitWidth = %s.width + 60" % ARCHIVE)
    rig.settle(1)
    assert rig.probe(ARCHIVE + ".shape.spec") == spec
    assert len(_sets(rig, address, since)) == n, _sets(rig, address, since)

    # fullscreen: the plugin leaves it a rectangle, so it is drawn as one
    mark = len(_evals(rig))
    rig.ctl("fullscreen", 1, address)
    rig.wait_for(lambda: _clears(rig, address, mark), 10, what="the shape cleared for fullscreen")
    # (the tag off outside the plugin's guard: a plugin unloaded since
    # would leave the window without its border)
    assert _clears(rig, address, mark)[-1].startswith(TAG_OFF % address), _clears(rig, address, mark)[-1]
    rig.wait_probe("String(%s.color) === String(Colours.base)" % ARCHIVE, True)
    mark = len(_evals(rig))
    rig.ctl("fullscreen", 0)
    rig.wait_for(lambda: any(want in x for x in _sets(rig, address, mark)), 10, what="the outline sent again")
    rig.wait_probe(ARCHIVE + ".color.a", 0)

    # tiled: shaped with windows.shapes.tiled, a rectangle without
    rig.ctl("float", address, "off")
    rig.wait_probe("Hypr.shellToplevel(%s)?.lastIpcObject?.floating" % json.dumps(TITLE), False)
    assert rig.probe(ARCHIVE + ".shape.active") is True
    try:
        rig.probe("Config.windows.shapes.tiled = false")
        rig.wait_probe("(() => { Hypr.shapeLoaded = true; return %s.shape.active; })()" % ARCHIVE, False)
        rig.wait_probe("String(%s.color) === String(Colours.base)" % ARCHIVE, True)
    finally:
        rig.probe("Config.windows.shapes.tiled = true")
        rig.ctl("float", address, "on")
    rig.wait_probe("(() => { Hypr.shapeLoaded = true; return %s.shape.active; })()" % ARCHIVE, True)
    rig.ipc("instruments", "close")


def check_every_plate_window_sends_its_outline(rig):
    """Every window drawn as one Panel sends the same outline, its cut
    corners where the panel draws them."""
    rig.probe("Hypr.shapeLoaded = true")
    spec = _expected(rig)
    try:
        for expr, title in WINDOWS:
            since = len(_evals(rig))
            address = _open(rig, expr, title, None)
            want = 'hl.plugin.shape.set("address:%s", "%s")' % (address, spec)
            rig.wait_for(lambda: (rig.probe("Hypr.shapeLoaded = true") or True) and any(want in x for x in _sets(rig, address, since)),
                         10, what="the %s window's outline sent" % title)
    finally:
        rig.ipc("instruments", "close")


def check_outline_follows_the_ui_scale(rig):
    """A larger UI scale gives larger margins and cuts, sent again; the
    setting off takes the shape away and the colour back."""
    address = _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    rig.probe("Hypr.shapeLoaded = true")
    small = _expected(rig)
    rig.wait_probe(ARCHIVE + ".shape.spec", small)
    try:
        rig.write_config({"appearance": {"fontScale": 1.5}})
        rig.wait_probe("Tokens.ui > 1", True)
        big = _expected(rig)
        assert big != small, (big, small)
        since = 0
        want = 'hl.plugin.shape.set("address:%s", "%s")' % (address, big)
        rig.wait_for(lambda: (rig.probe("Hypr.shapeLoaded = true") or True) and any(want in x for x in _sets(rig, address, since)),
                     10, what="the outline at the larger scale sent")
        assert rig.probe(ARCHIVE + ".shape.spec") == _from_geometry(rig)

        mark = len(_evals(rig))
        rig.write_config({"windows": {"shapes": {"plates": False}}})
        rig.wait_for(lambda: _clears(rig, address, mark), 10, what="the shape cleared with windows.shapes.plates off")
        rig.wait_probe("String(%s.color) === String(Colours.base)" % ARCHIVE, True)
    finally:
        rig.write_config({"appearance": {"fontScale": 1}, "windows": {"shapes": {"plates": True}}})
        rig.ipc("instruments", "close")


def check_grouped_windows_take_the_shape_back(rig):
    """Grouped (togglegroup, moveintogroup) the archive is a rectangle
    again, out of the group (togglegroup 0, moveoutofgroup) shaped again:
    the window list is asked anew on each of those events."""
    address = _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    rig.probe("Hypr.shapeLoaded = true")
    shaped = "(() => { Hypr.shapeLoaded = true; return %s.shape.active; })()" % ARCHIVE
    try:
        rig.wait_probe(shaped, True)
        for on, off in (("on", "off"), ("into", "outof")):
            mark = len(_evals(rig))
            rig.ctl("group", address, on)
            rig.wait_probe(shaped, False)
            rig.wait_for(lambda: _clears(rig, address, mark), 10, what="the shape cleared, grouped (%s)" % on)
            rig.wait_probe("String(%s.color) === String(Colours.base)" % ARCHIVE, True)
            rig.ctl("group", address, off)
            rig.wait_probe(shaped, True)
    finally:
        rig.ctl("group", address, "off")
        rig.ipc("instruments", "close")


def check_plate_stays_opaque_with_transparency(rig):
    """With appearance.transparency the plate's own fill is see-through;
    while the window round it is clear, an opaque fill in the plate's
    shape lies under it, so it is as solid as before (and as every other
    app window), and goes with the shape."""
    _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    rig.probe("Hypr.shapeLoaded = true")
    shaped = "(() => { Hypr.shapeLoaded = true; return %s.shape.active; })()" % ARCHIVE
    try:
        rig.write_config({"appearance": {"transparency": 0.5}})
        rig.wait_probe("Colours.panelOpacity", 0.5)
        rig.wait_probe(shaped, True)
        assert rig.probe(ARCHIVE + ".shapePlate.color.a") < 0.9
        got = rig.wait_probe(
            "(() => { const w = %s, f = w.shapeFill, p = w.shapePlate, a = p.mapToItem(null, 0, 0);"
            " return !!f && f.visible && f.color.a === 1 && String(f.color) === String(Colours.base)"
            " && f.x === a.x && f.y === a.y && f.width === p.width && f.height === p.height"
            " && f.tl === p.tl && f.tr === p.tr && f.br === p.br && f.bl === p.bl"
            " && f.z < 0; })()" % ARCHIVE, True)
        assert got
        rig.write_config({"windows": {"shapes": {"plates": False}}})
        rig.wait_probe(shaped, False)
        assert rig.probe(ARCHIVE + ".shapeFill.visible") is False
        assert _base(rig, ARCHIVE)
    finally:
        rig.write_config({"appearance": {"transparency": 0}, "windows": {"shapes": {"plates": True}}})
        rig.ipc("instruments", "close")


def check_asking_again_never_reads_as_no_plugin(rig):
    """The plugin there (the fake answers the shell's question "ok", a
    second late): asked again while an answer is out, as a setting and a
    reload do, shapeLoaded stays true throughout and the newest answer is
    the one read."""
    rig.ctl("shapes", "on", 1)
    try:
        rig.probe("Hypr.applyShape()")
        rig.wait_probe("Hypr.shapeLoaded", True, timeout=10)
        rounds = rig.probe("Hypr.shapeRound")
        rig.probe("(() => { Hypr.applyShape(); Hypr.applyShape(); return true; })()")
        seen = set()
        end = time.monotonic() + 3.5
        while time.monotonic() < end:
            seen.add(rig.probe("Hypr.shapeLoaded"))
            time.sleep(0.05)
        assert seen == {True}, "shapeLoaded flickered: %r" % seen
        assert rig.probe("Hypr.shapeRound") > rounds
        assert rig.probe("Hypr.shapeProbeAgain") is False
    finally:
        rig.ctl("shapes", "off")
        rig.probe("Hypr.applyShape()")
        rig.wait_probe("Hypr.shapeLoaded", False, timeout=10)


@static
def check_criticality_lua_hides_the_border_of_a_tagged_plate():
    """The tag the shell gives a shaped plate window (Hypr.plateTag) is the
    one hypr/criticality.lua's rule, made at config load, matches, and that
    rule takes Hyprland's border, shadow and rounding off as shaped_rule
    does, naming no plugin field (it is read before the plugin loads)."""
    with open(os.path.join(REPO, "services", "Hypr.qml")) as f:
        tag = re.search(r'readonly property string plateTag: "([^"]+)"', f.read()).group(1)
    with open(os.path.join(REPO, "hypr", "criticality.lua")) as f:
        lua = f.read()
    m = re.search(r'hl\.window_rule\(\{\s*match = \{ class = "\^\(org\\\\\.quickshell\)\$", tag = "%s" \},(.*?)\}\)' % re.escape(tag), lua, re.S)
    assert m, "no rule in criticality.lua for the tag %r" % tag
    body = m.group(1)
    for want in ("rounding = 0", 'border_color = "rgba(00000000) rgba(00000000)"', "no_shadow = true"):
        assert want in body, (want, body)
    assert "crit_shape" not in body, body
