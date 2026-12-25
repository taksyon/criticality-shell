# tools/rig/checks/check_window_shapes.py
"""The shell's windows drawn as one cut-corner plate (the archive, checksum,
converter, QR code, regex, scratch pad and both trimmers) and the shell's
Hyprland plugin (components/WindowShape.qml): each has the outline of its
plate, corners where the panel cuts them, at the UI scale, written from
the far edges so it fits any size; without the plugin (the fake Hyprland
refuses every eval, as a Hyprland without it has no hl.plugin.shape)
nothing is sent and the window is drawn on its rectangle as before; with
the plugin taken as there, each window sends its outline and the rule
that hides Hyprland's own border, and is see-through round the plate;
fullscreen, tiled with windows.shapes.tiled off and windows.shapes.plates
off take the shape back. Real clipping (Hyprland, the plugin) is not
tested here: the rig has neither."""

import json

RIG = {"group": "window_shapes"}

ARCHIVE = "Instruments.archiveView"
TITLE = "Capture archive"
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
    assert not [x for x in _evals(rig, since) if "criticalityPlates" in x]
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
    assert 'title = "^(Capture archive)$"' in sent and "no_shadow = true" in sent and "r:set_enabled(true)" in sent, sent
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
    assert "r:set_enabled(false)" in _clears(rig, address, mark)[-1]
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
