# tools/rig/checks/check_window_shapes.py
"""The shell's windows drawn as one cut-corner plate (the archive, checksum,
converter, QR code, regex, scratch pad and both trimmers) and the hyprshapes
Hyprland plugin (components/WindowShape.qml): each has the outline of its
plate, corners where the panel cuts them, at the UI scale, written from
the far edges so it fits any size; without the plugin (the fake Hyprland
refuses every eval, as a Hyprland without it has no hl.plugin.hyprshapes)
nothing is sent and the window is drawn on its rectangle as before; with
the plugin taken as there, each window sends its outline and tags itself
for the rule (hypr/criticality.lua) that hides Hyprland's own border, and
is see-through round the plate, the plate itself kept opaque; fullscreen,
grouped, tiled with windows.shapes.tiled off and windows.shapes.plates off
take the shape back; a second question whether the plugin is there, asked
while one is out, never reads as no plugin. Real clipping, the tag's rule
and what Hyprland draws (Hyprland, the plugin) are not tested here: the
rig has neither (hyprland-plugin/tests/vm does it in a VM). Without a rig:
hypr/criticality.lua read as Hyprland does, over and over, against a
stand-in for `hl` (which plugins it names, what it leaves out while
hyprshapes isn't there), the two pins of hyprshapes agree, and the Home
Manager module builds it against the Hyprland the shell's plugin has."""

import json
import os
import re
import shutil
import subprocess
import tempfile
import time

from rig import REPO, Skip, static, tool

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
    return [x for x in _evals(rig, since) if 'hl.plugin.hyprshapes.set("address:%s"' % address in x]


def _clears(rig, address, since=0):
    return [x for x in _evals(rig, since) if 'hl.plugin.hyprshapes.clear("address:%s"' % address in x]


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


def check_no_shape_goes_by_the_windows_own_maximised():
    """Hyprland tells every window it maps that it is maximised, so that
    none draws a title bar. A shape that went by the window's own
    `maximized` was never sent there, and the rig's sway tells no window
    so: the code is read for it instead (Hyprland's word is `fullscreen`)."""
    with open(os.path.join(REPO, "components", "WindowShape.qml")) as f:
        code = [line for line in f if not line.strip().startswith("//")]
    assert not [line for line in code if "maximized" in line]


def check_with_the_plugin_the_outline_is_sent(rig):
    """The plugin taken as there: the archive sends its outline and the
    rule hiding Hyprland's border, and is see-through; fullscreen it is a
    rectangle again, back from fullscreen shaped again; tiled it keeps its
    shape while windows.shapes.tiled is on and loses it off."""
    address = _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    since = len(_evals(rig))
    rig.probe("Hypr.shapeLoaded = true")
    spec = _expected(rig)
    want = 'hl.plugin.hyprshapes.set("address:%s", "%s")' % (address, spec)
    rig.wait_for(lambda: any(want in x for x in _sets(rig, address, since)), 10, what="the archive's outline sent")
    sent = _sets(rig, address, since)[-1]
    assert TAG_ON % address in sent, sent
    assert sent.startswith("if hl.plugin and hl.plugin.hyprshapes and hl.plugin.hyprshapes.set then"), sent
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
            want = 'hl.plugin.hyprshapes.set("address:%s", "%s")' % (address, spec)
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
        want = 'hl.plugin.hyprshapes.set("address:%s", "%s")' % (address, big)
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


def check_a_pinch_leaves_the_outline_alone(rig):
    """Magnified by a pinch, a shaped window keeps its outline: the spec
    measured anew is the same and nothing is sent, the plate's fill and
    the place its picture is cut to are where the plate is at rest, and
    moved about in, the picture never leaves an edge of the plate bare."""
    address = _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    rig.probe("Hypr.shapeLoaded = true")
    try:
        rig.wait_probe("(() => { Hypr.shapeLoaded = true; return %s.shape.active; })()" % ARCHIVE, True)
        spec = rig.wait_probe(ARCHIVE + ".shape.spec", _expected(rig))
        rest = "(w => { const p = w.shapePlate, a = p.mapToItem(null, 0, 0); return [a.x, a.y, p.width, p.height]; })(%s)" % ARCHIVE
        fill = "(f => [f.x, f.y, f.width, f.height])(%s.shapeFill)" % ARCHIVE
        port = "(r => [r.x, r.y, r.width, r.height])(%s.lens.port)" % ARCHIVE
        at = rig.probe(rest)
        assert rig.probe(fill) == at and rig.probe(port) == at, (at, rig.probe(fill), rig.probe(port))
        since = len(_sets(rig, address))
        rig.probe("(w => { w.lens.by(2, Qt.point(300, 200)); w.shape.measure(); return true; })(%s)" % ARCHIVE)
        rig.settle(0.5)
        assert rig.probe(rest)[2:] == at[2:], "the plate was laid out anew"
        assert rig.probe(ARCHIVE + ".shape.spec") == spec == _expected(rig), rig.probe(ARCHIVE + ".shape.spec")
        assert len(_sets(rig, address)) == since, "the outline was sent again"
        assert rig.probe(fill) == at and rig.probe(port) == at, (at, rig.probe(fill), rig.probe(port))
        rig.shot("pinch-shaped")
        for far in (-1e6, 1e6):
            rig.probe("%s.lens.move(%r, %r)" % (ARCHIVE, far, far))
            x, y = rig.probe(rest)[:2]
            assert x <= at[0] + 0.5 and y <= at[1] + 0.5 and x + at[2] * 2 >= at[0] + at[2] - 0.5 and y + at[3] * 2 >= at[1] + at[3] - 0.5, (far, x, y, at)
        rig.probe(ARCHIVE + ".lens.reset()")
        assert rig.probe(rest) == at
    finally:
        rig.ipc("instruments", "close")


def check_a_plate_window_can_go_clear(rig):
    """A plate window opens solid and goes clear round its plate later,
    which only a surface asked for as not solid can do (Quickshell fixes it
    when the window is made; Hyprland draws the clear part of a solid one
    black)."""
    _open(rig, "Instruments.archiveOpen = true", TITLE, ARCHIVE)
    try:
        assert rig.probe(ARCHIVE + ".surfaceFormat.opaque") is False
        assert "Cannot set window surface format" not in rig.log()
    finally:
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
    assert "hyprshapes" not in body, body


# A stand-in for Hyprland's `hl`: every call into it noted, criticality.lua
# read `reads` times as a config, each in a Lua state of its own, with the
# plugins named by one read loaded for the next, as Hyprland does. `there`:
# plugin namespaces that are there from the start, whatever is named.
FAKE_HL = r"""
local lua_file, note, reads, opts, there = arg[1], arg[2], tonumber(arg[3]), arg[4], arg[5]
local loaded = {}
for read = 1, reads do
    local named, rules = {}, {}
    local any
    any = setmetatable({}, { __index = function() return any end, __call = function() return any end })
    local plugin = { load = function(path) named[#named + 1] = path end }
    for ns in there:gmatch("%S+") do plugin[ns] = { set = function() end, close = function() end } end
    for _, path in ipairs(loaded) do
        if path:find("hyprshapes") then plugin.hyprshapes = { set = function() end } end
        if path:find("scram") then plugin.scram = { close = function() end } end
    end
    hl = setmetatable({ plugin = plugin, window_rule = function(r) rules[#rules + 1] = r; return any end,
        get_monitors = function() return {} end }, { __index = function() return any end })
    local crit = dofile(lua_file)
    crit.pluginNote = note
    crit.edges = "/nonexistent"
    crit.setup(load("return " .. opts)())
    local said = tostring(crit.shaped_rule({ class = "^(mine)$" }, "rect cut:14"))
    local shapes, old, quiet = 0, 0, 0
    for _, r in ipairs(rules) do
        if r.hyprshapes then shapes = shapes + 1 end
        if r.crit_shape then old = old + 1 end
        if r.match.title == "^(Exposure)$" and r.no_blur then quiet = quiet + 1 end
    end
    for i, path in ipairs(named) do named[i] = path:match("[^/]+$") end
    print(table.concat(named, ",") .. "|" .. said .. "|" .. shapes .. "|" .. old .. "|" .. quiet)
    loaded = named
end
"""


def _config_reads(opts="{ autostart = false }", reads=4, there="", note='return "@/libcriticality-scram.so", "@/libhyprshapes.so"', files=("libcriticality-scram.so", "libhyprshapes.so")):
    """What each read of the config did: (the plugins it named, what
    shaped_rule returned, rules with a hyprshapes field, rules with
    crit_shape, the darkroom's rule for no plugin)."""
    try:
        lua = tool("lua")
    except Exception as e:
        raise Skip(str(e))
    with tempfile.TemporaryDirectory(prefix="crit-lua-") as d:
        for f in files:
            open(os.path.join(d, f), "w").close()
        with open(os.path.join(d, "note.lua"), "w") as f:
            f.write(note.replace("@", d))
        with open(os.path.join(d, "fake.lua"), "w") as f:
            f.write(FAKE_HL)
        r = subprocess.run([lua, os.path.join(d, "fake.lua"), os.path.join(REPO, "hypr", "criticality.lua"), os.path.join(d, "note.lua"), str(reads), opts.replace("@", d), there],
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20)
    assert r.returncode == 0, r.stderr
    return [tuple(x.split("|")) for x in r.stdout.splitlines()]


# which layers count as a panel of the shell's that is out
PANEL_OUT = r"""
local none = setmetatable({}, { __index = function() return function() end end })
hl = none
local crit = dofile(arg[1])
local function out(...)
    local layers = { ... }
    hl = { get_layers = function() return layers end }
    io.write(tostring(crit.panel_out()), " ")
end
local function layer(ns, keys, mapped) return { namespace = ns, keyboard_interactivity = keys, mapped = mapped } end
out()
out(layer("criticality-shell", 0, true), layer("criticality-wallpaper", 0, true))
out(layer("wofi", 1, true))
out(layer("criticality-shell", 2, false))
out(layer("criticality-wallpaper", 0, true), layer("criticality-shell", 2, true))
"""


@static
def check_panel_out_is_a_panel_with_the_keyboard():
    """criticality.lua's panel_out(): true for a mapped layer of the
    shell's that takes the keyboard; not for the frame at rest, another
    program's layer, or one that is gone."""
    try:
        lua = tool("lua")
    except Exception as e:
        raise Skip(str(e))
    with tempfile.TemporaryDirectory(prefix="crit-lua-") as d:
        with open(os.path.join(d, "out.lua"), "w") as f:
            f.write(PANEL_OUT)
        r = subprocess.run([lua, os.path.join(d, "out.lua"), os.path.join(REPO, "hypr", "criticality.lua")],
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20)
    assert r.returncode == 0, r.stderr
    assert r.stdout.split() == ["false", "false", "false", "false", "true"], r.stdout


BOTH = "libcriticality-scram.so,libhyprshapes.so"
SCRAM = "libcriticality-scram.so"


@static
def check_both_plugins_are_named_on_every_read():
    """setup() names the shell's plugin and hyprshapes on every read of the
    config, loaded or not: one left out because it is already there would
    be unloaded by Hyprland, which reads the config again, for ever. The
    first read, before any plugin is in, names no hyprshapes field."""
    reads = _config_reads()
    assert [r[0] for r in reads] == [BOTH] * 4, reads
    # the first read: shaped_rule adds nothing, the darkroom has the rule
    # for no plugin; from the second on it has its shape
    assert reads[0][1:] == ("false", "0", "0", "1"), reads
    assert all(r[1:] == ("true", "2", "0", "0") for r in reads[1:]), reads


@static
def check_plugin_paths_out_of_step():
    """criticality-plugin.lua from before hyprshapes (one path), or none; a
    path that is gone; the options that leave one out; and the shell's old
    plugin, which had crit_shape, still loaded: never an error, and no
    shape's rule without hyprshapes."""
    none = ("false", "0", "0", "1")
    # (the rule field of the old plugin is not used, only left alone)
    for there in ("", "scram shape"):
        reads = _config_reads(note='return "@/libcriticality-scram.so"', there=there)
        assert reads == [(SCRAM,) + none] * 4, (there, reads)
        assert _config_reads(note="error('no note')", there=there) == [("",) + none] * 4
    assert _config_reads(files=("libcriticality-scram.so",)) == [(SCRAM,) + none] * 4
    assert _config_reads(opts="{ autostart = false, plugin = false }") == [("",) + none] * 4
    assert _config_reads(opts="{ autostart = false, hyprshapes = false }") == [(SCRAM,) + none] * 4
    # loaded by something else: not named here, its rules made all the same
    assert _config_reads(opts="{ autostart = false, hyprshapes = false }", there="hyprshapes") == [(SCRAM, "true", "2", "0", "0")] * 4
    # only hyprshapes, by hand
    reads = _config_reads(opts='{ autostart = false, plugin = false, hyprshapes = "@/libhyprshapes.so" }')
    assert [r[0] for r in reads] == ["libhyprshapes.so"] * 4 and reads[-1][1] == "true", reads


@static
def check_hyprshapes_pins_agree():
    """nix/hyprshapes.nix (for a config that imports the module from a
    checkout) and flake.lock name the same commit of hyprshapes."""
    with open(os.path.join(REPO, "nix", "hyprshapes.nix")) as f:
        nix = f.read()
    with open(os.path.join(REPO, "flake.lock")) as f:
        locked = json.load(f)["nodes"]["hyprshapes"]["locked"]
    assert re.search(r'rev = "([0-9a-f]+)"', nix).group(1) == locked["rev"], locked
    assert re.search(r'hash = "([^"]+)"', nix).group(1) == locked["narHash"], locked


@static
def check_hyprshapes_is_built_for_the_plugins_hyprland():
    """nix/hm-module.nix: hyprshapes is built against the Hyprland
    `hyprland.plugin.package` was, so a config that overrides only that one
    (a Hyprland from elsewhere) has no second plugin that refuses to load;
    from the flake's input where there is one. The module's option is read
    with stand-ins for lib and pkgs: nothing is built or fetched."""
    if not shutil.which("nix-instantiate"):
        raise Skip("no nix-instantiate")
    expr = """
      let
        lib = { mkOption = o: o; mkEnableOption = d: d; optionalAttrs = c: a: if c then a else { }; };
        pkgs = { hyprland = "pkgs"; callPackage = _: args: args; };
        ask = self: package: (import %s self {
          inherit lib pkgs;
          config.programs.criticality-shell.hyprland.plugin.package = package;
        }).options.programs.criticality-shell.hyprland.plugin.hyprshapes.default;
      in [
        (ask { } { hyprland = "pkgs"; })
        (ask { } { hyprland = "other"; })
        (ask { } { })
        (ask { inputs.hyprshapes = "input"; } { hyprland = "other"; })
      ]
    """ % os.path.join(REPO, "nix", "hm-module.nix")
    r = subprocess.run(["nix-instantiate", "--eval", "--strict", "--json", "--expr", expr], stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    assert json.loads(r.stdout) == [{"hyprland": "pkgs"}, {"hyprland": "other"}, {"hyprland": "pkgs"},
                                    {"hyprland": "other", "hyprshapesSource": "input"}], r.stdout
