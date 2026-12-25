# tools/rig/checks/check_widgets.py
"""The desk widgets (services/Widgets.qml, components/WidgetWindow.qml,
modules/widgets): every widget of the registry comes out over IPC as a
window of its title and size, in the shape its outline says (seen on a
magenta wallpaper: the wallpaper round its pieces, none of it in them),
with a shape spec the Hyprland plugin would take, and goes away again;
the outline follows a widget's state at once; the shape is given to
Hyprland once it lists the window as the shell's, for every new spec and
after a config reload; a widget floats whatever windows.tile says; a
widget is live where Hyprland draws it; the shell's lists of windows
leave a widget out; a widget is dragged by its
body, put away by a middle click or by the window manager's close, and
made again at another UI scale; each first stands at a spot of its own,
the whole of it on the screen, and is not shown before Hyprland has the
rule for its place; and which are out, and where, comes back with the
shell.

What only a real Hyprland with the plugin can show is not looked at here:
that the window is given that shape, the border and shadow gone, and the
pointer passing through its empty parts."""

import json
import math
import os
import re

import widgets
from rig import REPO, static

RIG = dict(widgets.RIG, timeout=240)

# where the pictures of a failure, and those asked for with
# RIG_KEEP_SHOTS=1, are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")


def _read(*path):
    with open(os.path.join(REPO, *path)) as f:
        return f.read()


# ---- with no rig -------------------------------------------------------


@static
def check_registry_holds_together():
    """Every widget of the registry has a key, a name, a legend and an
    icon of its own, a spot of its own to stand at first, and a file in
    modules/widgets that starts at WidgetWindow and says that key; no
    other file there is a widget nobody lists; the launcher has a command
    for each, named as its key; the IPC page names every key, and so does
    the manual (the Widgets table, the launcher's commands there and in
    the launcher's own table, the IPC line); each has a file of checks;
    and the rule in hypr/criticality.lua is for the title they all start
    with."""
    reg = widgets.registry()
    assert len(reg) >= 6, reg
    for field in ("key", "type", "name", "legend", "icon"):
        said = [w.get(field) for w in reg]
        assert all(said) and len(set(said)) == len(said), (field, said)
    assert all(w.get("about") for w in reg), reg
    spots = [tuple(w.get("spot") or ()) for w in reg]
    assert all(len(at) == 2 and 0 <= at[0] <= 1 and 0 <= at[1] <= 1 for at in spots), "a `spot` is two shares from 0 to 1: %s" % spots
    assert len(set(spots)) == len(spots), "two widgets first stand at one spot: %s" % spots
    prefix = re.search(r'^    readonly property string widgetPrefix: "([^"]+)"$', _read("services", "Hypr.qml"), re.M)
    assert prefix and prefix.group(1) == widgets.PREFIX, "services/Hypr.qml's widgetPrefix is not %r" % widgets.PREFIX
    apps = _read("services", "ShellApps.qml")
    page = _read("docs", "crit-shell.txt")
    manual = _read("docs", "manual.md")
    section = manual[manual.index("\n## Widgets\n"):]
    section = section[:section.index("\n## ", 1)]
    commands = [ln for ln in manual.splitlines() if ln.startswith("|") and "[widget](#widgets)" in ln]
    calls = max([ln for ln in manual.splitlines() if ln.startswith("crit-shell ipc call widgets ")], key=len, default="")
    for w in reg:
        text = _read("modules", "widgets", w["type"] + ".qml")
        root = re.search(r"^(\w+) \{$", text, re.M).group(1)
        assert root == "WidgetWindow", "modules/widgets/%s.qml: the root is a %s, not WidgetWindow" % (w["type"], root)
        assert re.findall(r'^    key: (.*)$', text, re.M) == ['"%s"' % w["key"]], 'modules/widgets/%s.qml does not say key: "%s"' % (w["type"], w["key"])
        assert not re.search(r"^    (title|color|visible|implicit(Width|Height)|minimumSize|maximumSize):", text, re.M), \
            "modules/widgets/%s.qml sets what the frame sets (title, colour, size, visible): say designWidth, designHeight and ready" % w["type"]
        assert re.search(r'^            command: "%s"$' % re.escape(w["key"]), apps, re.M), "no launcher command :%s" % w["key"]
        assert 'Widgets.flip("%s")' % w["key"] in apps, "the launcher's :%s does not toggle the widget" % w["key"]
        word = r"\b%s\b" % re.escape(w["key"])
        assert re.search(word, page[page.index("widgets toggle|open|close"):page.index("widgets list")]), \
            "docs/crit-shell.txt does not name the key %s" % w["key"]
        assert re.search(r"^\| %s \| `%s` \|" % (re.escape(w["legend"]), re.escape(w["key"])), section, re.M), \
            "docs/manual.md, Widgets: the table has no row `| %s | `%s` |`" % (w["legend"], w["key"])
        assert "`:%s`" % w["key"] in section, "docs/manual.md, Widgets: the launcher's commands do not name `:%s`" % w["key"]
        assert commands and "`:%s`" % w["key"] in commands[0], "docs/manual.md: the launcher's table of commands has no `:%s` in its row of widgets" % w["key"]
        assert re.search(word, calls), "docs/manual.md: no `crit-shell ipc call widgets ...` line names the key %s" % w["key"]
        assert os.path.isfile(os.path.join(REPO, "tools", "rig", "checks", "check_widget_%s.py" % w["key"])), \
            "no tools/rig/checks/check_widget_%s.py" % w["key"]
    listed = set(w["type"] + ".qml" for w in reg) | {"WidgetWindows.qml", "WidgetsPane.qml"}
    extra = sorted(set(n for n in os.listdir(os.path.join(REPO, "modules", "widgets")) if n.endswith(".qml")) - listed)
    for name in extra:
        assert not re.search(r"^WidgetWindow \{$", _read("modules", "widgets", name), re.M), "modules/widgets/%s is a widget the registry does not list" % name
    lua = _read("hypr", "criticality.lua")
    assert 'title = "^(%s.*)$"' % widgets.PREFIX in lua, "hypr/criticality.lua has no window rule for the title %r..." % widgets.PREFIX


@static
def check_spec_limits():
    """The copy of the plugin's limits this file holds the widgets to
    (widgets.spec_problems) is the plugin's own numbers, read from its two
    headers, and takes what the plugin takes and refuses what it refuses:
    too many points, parts or characters, a negative number, a number
    that is no percentage, boxes that overlap, no nodraw. A share half
    way between two hundredths is rounded up, as the shell rounds it."""
    def limit(header, name):
        found = re.search(r"^\s*inline constexpr size_t %s\s*=\s*(\d+);" % name, _read("hyprland-plugin", "shape", header), re.M)
        assert found, "hyprland-plugin/shape/%s has no %s" % (header, name)
        return int(found.group(1))

    theirs = (limit("ShapeSpec.hpp", "MAX_SPEC_LENGTH"), limit("ShapeSpec.hpp", "MAX_PARTS"), limit("ShapeGeom.hpp", "MAX_CONTOURS"), limit("ShapeGeom.hpp", "MAX_POINTS"))
    ours = (widgets.MAX_SPEC, widgets.MAX_PARTS, widgets.MAX_CONTOURS, widgets.MAX_POINTS)
    assert ours == theirs, "tools/rig/widgets.py takes the plugin's limits to be %s (characters, parts, contours, points), its headers say %s" % (ours, theirs)

    def poly(n, x0=0.0, x1=40.0):
        return "poly:" + ",".join("%.2f%% %.2f%%" % (x0 + (x1 - x0) * (i % 2), 100.0 * i / (n - 1)) for i in range(n))

    good = poly(64, 0, 40) + " | " + poly(3, 40, 100) + " nodraw"
    assert widgets.spec_problems(good) == [], widgets.spec_problems(good)
    assert widgets.spec_problems("poly:0.00% 0.00%,50.00% 0.00%,50.00% 100.00% | poly:50.00% 0.00%,100.00% 0.00%,100.00% 50.00% nodraw") == [], "boxes that touch"
    bad = {
        "points": poly(65) + " nodraw",
        "two points": "poly:0.00% 0.00%,50.00% 0.00% nodraw",
        "overlap": poly(4, 0, 40) + " | " + poly(4, 39.99, 100) + " nodraw",
        "negative": "poly:-0.00% 0.00%,50.00% 0.00%,50.00% 100.00% nodraw",
        "px": "poly:0 0,50 0,50 100 nodraw",
        "over": "poly:0.00% 0.00%,100.01% 0.00%,50.00% 100.00% nodraw",
        "nodraw": poly(4),
        "contours": " | ".join(poly(3, 10.0 * i, 10.0 * i + 9) for i in range(9)) + " nodraw",
        "length": " | ".join(poly(64, 12.0 * i, 12.0 * i + 11) for i in range(8)) + " nodraw",
        "kind": "rect cut:14 nodraw",
    }
    for what, text in bad.items():
        assert widgets.spec_problems(text), "taken: %s (%s)" % (what, text[:80])
    assert widgets.spec_of([[(45, 0), (90, 26), (0, 26)]], 365, 260) == "poly:12.33% 0.00%,24.66% 10.00%,0.00% 10.00% nodraw"
    assert widgets.spec_of([[(-0.001, 0), (400, 421), (0, 26)]], 400, 420) == "poly:0.00% 0.00%,100.00% 100.00%,0.00% 6.19% nodraw"
    # (60 of 384 is 15.625 %: JavaScript's toFixed, which makes the shell's
    # spec, says 15.63 where Python's "%.2f" says 15.62)
    assert widgets.spec_of([[(60, 0), (384, 336), (0, 336)]], 384, 336) == "poly:15.63% 0.00%,100.00% 100.00%,0.00% 100.00% nodraw"


# ---- on the rig --------------------------------------------------------


def _taps(rig, key):
    """A counter of the widget's `tapped` signal, made in the shell: the
    probe expression of it (`.taps`, `.piece`)."""
    name = "taps-" + key
    rig.probe("root.make('import QtQuick\\nimport qs.services\\nConnections { objectName: \"%s\"; property int taps: 0; property int piece: -2; "
              "target: Widgets.window(\"%s\"); function onTapped(at, piece) { taps += 1; this.piece = piece; } }').objectName" % (name, key))
    return "root.made.find(o => o.objectName === '%s')" % name


# the fake Hyprland's one monitor, and two windows of its own on the
# workspace in front (2) and one on the special workspace `scratch`
MONITOR = (2000, 1250)
WINDOW = "0x5a5a00000002"
SCRATCH_WINDOW = "0x5a5a00000006"
# a spot of bare desktop for the pointer to rest on
REST = (1500, 900)


def _first_place(rig, key, size, edges=(0, 0, 0, 0)):
    """Where a widget whose window is `size` first stands on the fake
    Hyprland's monitor: at its spot (shares across and down) of the room
    that the edges kept clear, and a gap inside them, leave it."""
    spot = rig.probe("Widgets.entry(%s).spot" % json.dumps(key))
    gap = rig.probe("Tokens.s(24)")
    left, top, right, bottom = edges
    room = (MONITOR[0] - left - right - gap * 2 - size[0], MONITOR[1] - top - bottom - gap * 2 - size[1])
    assert room[0] >= 0 and room[1] >= 0, "%s: a window of %s does not fit the screen" % (key, size)
    return (math.floor(left + gap + spot[0] * room[0] + 0.5), math.floor(top + gap + spot[1] * room[1] + 0.5))


def _rule(rig, key):
    """The rule the shell last made in the fake Hyprland for a widget's
    window, or None."""
    return json.loads(rig.ctl("rule"))["rules"].get("widget_" + key)


def _to_workspace(rig, key, address, name):
    """Have the fake Hyprland move a widget's window to a workspace (one
    the shell knows of already) and wait until the shell has it there."""
    rig.hyprctl("dispatch", "movetoworkspacesilent %s,address:%s" % (name, address))
    rig.wait_probe("%s.toplevel?.workspace?.name ?? ''" % widgets.win(key), name, 8)


def _shape_calls(rig, since, address):
    """The specs the shell gave the plugin for a window since a point of
    the dispatch log, in order."""
    found = []
    for line in rig.dispatches(since):
        m = re.search(r'hl\.plugin\.shape\.set\("address:%s", "([^"]*)"\)' % re.escape(address), line)
        if m:
            found.append(m.group(1))
    return found


def check_ipc(rig):
    """`widgets list` names every widget, out or away; toggle, open and
    close answer what they did; a key that is no widget's is refused in
    words; and none is out to begin with."""
    keys = widgets.keys(rig)
    assert keys == [w["key"] for w in widgets.registry()], keys
    assert rig.probe("Widgets.ready") is True
    assert rig.probe("Widgets.out") == [], "a widget is out with nothing asked: %s" % rig.probe("Widgets.out")
    lines = rig.ipc("widgets", "list").splitlines()
    assert [ln.split()[:2] for ln in lines] == [[k, "away"] for k in keys], lines
    assert "no widget" in rig.ipc("widgets", "open", "manhole"), "a widget that is none was not refused"
    assert rig.probe("Widgets.out") == []
    key = keys[-1]
    try:
        assert rig.ipc("widgets", "toggle", key) == key + " out"
        rig.wait_for(lambda: widgets.box(rig, key), 15, what="the window")
        assert [ln.split()[1] for ln in rig.ipc("widgets", "list").splitlines()].count("out") == 1
        assert rig.ipc("widgets", "open", key) == key + " out", "open on one that is out"
        assert rig.ipc("widgets", "close", key) == key + " away"
        rig.wait_for(lambda: widgets.box(rig, key) is None, 15, what="the window gone")
        assert rig.ipc("widgets", "close", key) == key + " away", "close on one that is away"
        assert [ln.split()[1] for ln in rig.ipc("widgets", "list").splitlines()].count("out") == 0
        assert rig.ipc("widgets", "toggle", key) == key + " out"
        rig.wait_for(lambda: widgets.box(rig, key), 15, what="the window again")
        assert rig.ipc("widgets", "toggle", key) == key + " away"
        rig.wait_for(lambda: widgets.box(rig, key) is None, 15, what="the window gone again")
    finally:
        rig.ipc("widgets", "close", key)
    # every icon of the registry is a glyph of the icon font, and the
    # settings tab's
    tab = re.search(r'id: "widgets",\s*title: "Widgets",\s*icon: "(\w+)"', _read("modules", "settings", "Schema.qml"))
    assert tab, "modules/settings/Schema.qml has no section `widgets` with an icon"
    missing = rig.probe("Widgets.all.map(w => w.icon).concat([%s]).filter(i => !Lamps.isGlyph(i))" % json.dumps(tab.group(1)))
    assert missing == [], "icons that are no glyph: %s" % missing


def check_every_widget_in_its_shape(rig):
    """Each widget of the registry, put out over IPC: a window with its
    title, of its design size at the UI scale; a shape spec made of its
    pieces that the plugin would take; the wallpaper showing round its
    pieces and through none of them; then away again, and nothing in the
    log."""
    mark = rig.mark()
    scale = rig.probe("Tokens.ui")
    # (what widgets.spec_of rounds as: a share half way goes up)
    assert rig.probe("(15.625).toFixed(2)") == "15.63"
    for w in widgets.registry():
        key = w["key"]
        with widgets.out(rig, key) as box:
            sizes = [t for t in rig.windows() if t["title"] == widgets.PREFIX + w["name"]]
            assert len(sizes) == 1, "%s: %d windows titled %r" % (key, len(sizes), widgets.PREFIX + w["name"])
            design = rig.probe("[%s.designWidth, %s.designHeight]" % (widgets.win(key), widgets.win(key)))
            assert (box[2], box[3]) == (round(design[0] * scale), round(design[1] * scale)), "%s is %dx%d, its design %s at scale %s" % (key, box[2], box[3], design, scale)
            pieces = rig.probe(widgets.win(key) + ".pieces.map(p => p.points)")
            assert pieces and all(len(p) >= 3 for p in pieces), "%s has no pieces" % key
            spec = widgets.spec(rig, key)
            assert spec == widgets.spec_of(pieces, design[0], design[1]), "%s: its spec is not its pieces: %s" % (key, spec)
            assert widgets.spec_problems(spec) == [], "%s: %s" % (key, widgets.spec_problems(spec))
            # (drawn from the same points, scaled to the window)
            drawn = widgets.outline(rig, key)
            for piece, shown in zip(pieces, drawn):
                for (dx, dy), (sx, sy) in zip(piece, shown):
                    assert abs(dx * box[2] / design[0] - sx) < 0.01 and abs(dy * box[3] / design[1] - sy) < 0.01, "%s: a corner drawn off its design" % key
            wrong = widgets.picture_problems(rig, key, name=os.path.join(SHOTS, "wrong-%s.png" % key))
            assert not wrong, "%s (picture in %s): %s" % (key, SHOTS, wrong[:6])
            assert rig.probe(widgets.win(key) + ".live") is True, "%s is not live on a desk with nothing over it" % key
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                widgets.shot(rig, key, os.path.join(SHOTS, key + ".png"), margin=12)
    assert rig.probe("Widgets.out") == []
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_outline_follows_the_state(rig):
    """A widget whose outline changes with its state is drawn in the new
    outline at once, with a new spec: the pendant's three banks (kept in
    its state, which the file then holds) and the tank's valve."""
    mark = rig.mark()
    try:
        with widgets.out(rig, "pendant"):
            seen = []
            for bank in (1, 2, 0):
                assert rig.probe("Widgets.setState('pendant', 'bank', %d)" % bank) is True
                rig.wait_probe(widgets.win("pendant") + ".bank", bank)
                seen.append(widgets.spec(rig, "pendant"))
                assert widgets.spec_problems(seen[-1]) == [], widgets.spec_problems(seen[-1])
                rig.wait_still(widgets.box(rig, "pendant"))
                wrong = widgets.picture_problems(rig, "pendant", name=os.path.join(SHOTS, "wrong-pendant-bank%d.png" % bank))
                assert not wrong, "bank %d: %s" % (bank, wrong[:6])
            assert len(set(seen)) == 3, "the three banks do not have three outlines"
            rig.wait_for(lambda: rig.read_state("widgets.json", {}).get("state", {}).get("pendant", {}).get("bank") == 0, 5, what="the bank kept")
        with widgets.out(rig, "tank"):
            standing = widgets.spec(rig, "tank")
            assert standing.count("poly:") == 2, standing
            rig.probe(widgets.win("tank") + ".running = true")
            rig.wait_for(lambda: widgets.spec(rig, "tank").count("poly:") == 1, 5, what="the valve open")
            assert widgets.spec_problems(widgets.spec(rig, "tank")) == []
            rig.wait_still(widgets.box(rig, "tank"))
            wrong = widgets.picture_problems(rig, "tank", name=os.path.join(SHOTS, "wrong-tank-running.png"))
            assert not wrong, "running: %s" % wrong[:6]
            # (the neck is glass now, where the desktop showed)
            x, y = widgets.design(rig, "tank", 110, 190)
            assert not widgets.magenta(rig.pixel(x, y)), "the neck is still open"
            rig.probe(widgets.win("tank") + ".running = false")
            rig.wait_for(lambda: widgets.spec(rig, "tank") == standing, 5, what="the valve shut")
            rig.wait_for(lambda: widgets.magenta(rig.pixel(x, y)), 5, what="the desktop through the neck")
    finally:
        rig.probe("Widgets.setState('pendant', 'bank', null)")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_shape_is_given_to_hyprland(rig):
    """The shape goes to the plugin by the window's address: not before
    Hyprland lists a window of that title under the shell's own pid
    (another program's of the same title is not it), then once; again
    for each new spec; and again after a config reload."""
    mark = rig.mark()
    since = len(rig.dispatches())
    key = "tank"
    with widgets.out(rig, key):
        title = widgets.title(rig, key)
        rig.settle(0.6)
        assert not [ln for ln in rig.dispatches(since) if "shape.set" in ln], "a shape was sent with no window listed"
        # another program's window of that title
        other = rig.ctl("client", 2, "org.quickshell", title, 4242)
        rig.wait_for(lambda: rig.probe("Hyprland.toplevels.values.some(t => '0x' + t.address === '%s' && t.lastIpcObject?.pid === 4242)" % other), 8,
                     what="the other window listed in the shell")
        rig.settle(0.8)
        assert not [ln for ln in rig.dispatches(since) if "shape.set" in ln], "the shape was given to another program's window"
        assert rig.probe(widgets.win(key) + ".keeper.address") == ""
        # its own
        address = widgets.listed(rig, key)
        standing = widgets.spec(rig, key)
        rig.wait_for(lambda: _shape_calls(rig, since, address) == [standing], 8, what="the shape given once")
        assert rig.probe(widgets.win(key) + ".keeper.address").replace("0x", "") == address.replace("0x", "")
        line = [ln for ln in rig.dispatches(since) if "shape.set" in ln][-1]
        assert "if hl.plugin and hl.plugin.shape and hl.plugin.shape.set then" in line and "error(err, 0)" in line, line
        # a new spec
        rig.probe(widgets.win(key) + ".running = true")
        rig.wait_for(lambda: len(_shape_calls(rig, since, address)) == 2, 5, what="the new shape given")
        running = widgets.spec(rig, key)
        assert _shape_calls(rig, since, address) == [standing, running] and running != standing
        # the config read again (a plugin loaded late shows up so too)
        rig.ctl("reload")
        rig.wait_for(lambda: _shape_calls(rig, since, address) == [standing, running, running], 5, what="the shape given again after a reload")
        rig.settle(0.5)
        assert _shape_calls(rig, since, address) == [standing, running, running], "the shape is sent over and over"
        assert not [ln for ln in rig.dispatches(since) if "shape.set" in ln and other in ln]
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_floats_whatever_the_setting(rig):
    """windows.tile is not for a widget. The layout Lua the shell sends
    Hyprland ends in a rule, made after the one that tiles the shell's
    windows, which floats every window of the shell's whose title starts
    as a widget's does; and when the setting is turned on with a widget
    out, the shell tiles its other floating window and sends nothing for
    the widget's."""
    mark = rig.mark()
    key = "clock"
    shell = 'class = "^(org\\\\.quickshell)$"'
    rule = ('_G.criticalityWidgetFloats = _G.criticalityWidgetFloats or hl.window_rule({ match = { %s, title = "^(%s.*)$" }, float = true })'
            % (shell, widgets.PREFIX))
    lua = rig.probe("Hypr.layoutLua")
    assert lua.endswith("; " + rule), lua
    assert 0 <= lua.find("_G.criticalityTiles = ") < lua.index(rule), "the widgets' rule is not made after the tiling one: %s" % lua
    assert rig.probe("Config.windows.tile") is True

    def evals():
        return json.loads(rig.ctl("evals"))

    def switch(tile):
        e = len(evals())
        word = "true" if tile else "false"
        rig.probe("Config.windows.tile = " + word)
        rig.wait_for(lambda: any("criticalityTiles:set_enabled(%s)" % word in x for x in evals()[e:]), 10, what="the layout rule switched")

    floating = "Hyprland.toplevels.values.find(t => '0x' + t.address === '%s')?.lastIpcObject?.floating ?? null"
    try:
        with widgets.out(rig, key):
            address = widgets.listed(rig, key)
            # another window of the shell's, floating as the widget's is
            other = rig.ctl("client", 2, "org.quickshell", "Bench", rig.probe("Quickshell.processId"))
            rig.wait_for(lambda: rig.probe(widgets.win(key) + ".keeper.address").replace("0x", "") == address.replace("0x", ""), 8,
                         what="the widget's window listed as the shell's")
            for a in (address, other):
                rig.ctl("float", a, "on")
            switch(False)
            rig.probe("Hyprland.refreshToplevels()")
            for a in (address, other):
                rig.wait_probe(floating % a, True, 8)
            rig.settle(0.8)
            n = len(rig.dispatches())
            switch(True)
            rig.wait_for(lambda: [ln for ln in rig.dispatches(n) if other in ln], 8, what="the shell's other window tiled")
            rig.settle(0.7)
            assert len([ln for ln in rig.dispatches(n) if other in ln]) == 1, rig.dispatches(n)
            assert not [ln for ln in rig.dispatches(n) if address in ln], "the widget's window was tiled with the rest: %s" % rig.dispatches(n)
    finally:
        rig.probe("Config.windows.tile = true")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_live_where_hyprland_draws_it(rig):
    """A widget Hyprland lists is live by its own workspace and by
    Hyprland's word for its window. On a workspace that is not shown it
    is not. Under a fullscreen window of its workspace it is not; pinned
    it is over that window, and so it is once it has been given the
    keyboard (Hyprland lets it over then, and the shell asks). One listed
    after the window went fullscreen is over it from the first. On the
    special workspace that is open it is live over a fullscreen window of
    the workspace underneath, and not once that special workspace is
    shut; and under a special workspace with a fullscreen window of its
    own neither is."""
    mark = rig.mark()
    key, late = "clock", "tank"
    live = widgets.win(key) + ".live"
    address = None
    try:
        with widgets.out(rig, key):
            address = widgets.listed(rig, key)
            rig.wait_probe(widgets.win(key) + ".keeper.address !== ''", True, 8)
            rig.wait_probe(live, True)
            rig.ctl("workspace", 3)
            rig.wait_probe(live, False)
            rig.ctl("workspace", 2)
            rig.wait_probe(live, True)
            # a fullscreen window on its workspace, and the widget under it
            rig.ctl("fullscreen", 1, WINDOW)
            rig.wait_probe(live, False)
            rig.ctl("pin", address, "on")
            rig.wait_probe(live, True, 8)
            rig.ctl("pin", address, "off")
            rig.wait_probe(live, False, 8)
            rig.ctl("focus", address)
            rig.wait_probe(live, True, 8)
            rig.ctl("focus", WINDOW)
            rig.settle(0.8)
            assert rig.probe(live) is True, "let go of, the widget is no longer over the fullscreen window"
            # one that comes while the window is fullscreen
            with widgets.out(rig, late):
                assert rig.probe(widgets.win(late) + ".live") is False, "not listed, under a fullscreen window, it counts as seen"
                widgets.listed(rig, late)
                rig.wait_probe(widgets.win(late) + ".live", True, 8)
                # fullscreen anew: both are under it again
                rig.ctl("fullscreen", 0)
                rig.wait_probe(live, True)
                rig.ctl("fullscreen", 1, WINDOW)
                rig.wait_probe("[%s, %s.live]" % (live, widgets.win(late)), [False, False], 8)
                # the special workspace: shut, the widget on it is not seen;
                # open, it is over the workspace underneath
                _to_workspace(rig, key, address, "special:scratch")
                assert rig.probe(live) is False
                rig.ctl("special", "scratch")
                rig.wait_probe(live, True, 8)
                assert rig.probe(widgets.win(late) + ".live") is False
                # a fullscreen window on the special workspace covers both
                rig.ctl("fullscreen", 1, SCRATCH_WINDOW)
                rig.wait_probe("Hypr.workspaces.values.filter(w => w.hasFullscreen).map(w => w.name)", ["special:scratch"], 8)
                rig.wait_probe("[%s, %s.live]" % (live, widgets.win(late)), [False, False], 8)
                rig.ctl("fullscreen", 0)
                rig.wait_probe("[%s, %s.live]" % (live, widgets.win(late)), [True, True], 8)
                rig.ctl("special", "off")
                rig.wait_probe("[%s, %s.live]" % (live, widgets.win(late)), [False, True], 8)
            _to_workspace(rig, key, address, "2")
            rig.wait_probe(live, True, 8)
            rig.wait_probe("Widgets.places.%s?.ws ?? ''" % key, "2", 8)
    finally:
        rig.ctl("fullscreen", 0)
        rig.ctl("special", "off")
        rig.ctl("workspace", 2)
        if address:
            rig.ctl("pin", address, "off")
            rig.hyprctl("dispatch", "movetoworkspacesilent 2,address:%s" % address)
        rig.ctl("focus", WINDOW)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_lists_of_windows_leave_them_out(rig):
    """A widget's window is none to the shell's lists of windows
    (Hypr.isWidget, which each of them asks): listed by Hyprland and
    holding the keyboard, it is not the window in hand; the launcher
    finds no window by its name; the switcher, the fuel map and the mimic
    panel do not show it; alone on a workspace it does not make that one
    occupied for the bar, nor give a special workspace a cell there or a
    board on the mimic panel. Another program's window of the same title
    is a window like any other to all of them."""
    mark = rig.mark()
    key = "trefoil"
    top = "Hyprland.toplevels.values.find(t => '0x' + t.address === '%s')"
    cell = "root.find(null, 'wsId', %d)"
    boards = "root.appWindow('mimic').instances[0].boards.map(b => ({ key: b.key, wins: b.wins.map(t => '0x' + t.address) }))"
    address = None
    try:
        with widgets.out(rig, key):
            title = widgets.title(rig, key)
            pid = rig.probe("Quickshell.processId")
            address = widgets.listed(rig, key)
            other = rig.ctl("client", 2, "org.quickshell", title, 4243)
            rig.wait_probe("(%s)?.lastIpcObject?.pid ?? null" % (top % address), pid, 8)
            rig.wait_probe("(%s)?.lastIpcObject?.pid ?? null" % (top % other), 4243, 8)
            assert rig.probe("[Hypr.isWidget(%s), Widgets.isWidget(%s), Hypr.isWidget(%s)]" % (top % address, top % address, top % other)) == [True, True, False]
            # as `hyprctl clients -j` gives them, which the switcher and the
            # fuel map read
            clients = {c["address"]: c for c in json.loads(rig.hyprctl("clients", "-j"))}
            assert rig.probe("[Hypr.isWidget(%s), Hypr.isWidget(%s), Hypr.isWidget(null)]" % (json.dumps(clients[address]), json.dumps(clients[other]))) == [True, False, False]
            # with the keyboard, it is no window in hand; the other is
            rig.ctl("focus", address)
            rig.wait_probe("'0x' + (Hyprland.activeToplevel?.address ?? '')", address, 5)
            assert rig.probe("Hypr.activeToplevel === null") is True, "a widget with the keyboard is the window in hand"
            rig.ctl("focus", other)
            rig.wait_probe("'0x' + (Hypr.activeToplevel?.address ?? '')", other, 5)
            # the launcher's windows
            found = rig.probe("Finder.windows(%s).map(w => '0x' + w.address)" % json.dumps(title.lower()))
            assert other in found and address not in found, "the launcher's windows for %r: %s (the widget is %s)" % (title.lower(), found, address)
            # the switcher
            rig.ipc("switcher", "open")
            rig.wait_probe("root.switcher.item?.loaded ?? false", True, 10)
            found = rig.probe("root.switcher.item.wins.map(w => w.address)")
            assert other in found and address not in found, "the switcher's windows: %s (the widget is %s)" % (found, address)
            rig.ipc("switcher", "close")
            rig.wait_probe("root.switcher.item === null", True, 10)
            # the fuel map
            rig.ipc("fuelmap", "open")
            rig.wait_probe("root.fuelMap.item?.loaded ?? false", True, 10)
            found = rig.probe("Object.values(root.fuelMap.item.windows).reduce((all, some) => all.concat(some), []).map(w => w.addr)")
            assert other in found and address not in found, "the fuel map's windows: %s (the widget is %s)" % (found, address)
            rig.ipc("fuelmap", "close")
            rig.wait_probe("root.fuelMap.item === null", True, 15)
            # alone on a workspace: the bar's cell for it, and the mimic's board
            rig.ctl("workspace", 4)
            rig.wait_probe("Hypr.focusedWorkspace?.id ?? 0", 4, 5)
            _to_workspace(rig, key, address, "4")
            rig.ctl("workspace", 2)
            rig.wait_probe("Hypr.focusedWorkspace?.id ?? 0", 2, 5)
            mine = lambda c: c["title"].startswith(widgets.PREFIX) and c["pid"] == pid
            on = lambda ws: [c for c in json.loads(rig.hyprctl("clients", "-j")) if c["workspace"]["id"] == ws]
            assert len(on(4)) == 1 and mine(on(4)[0]), on(4)
            rig.wait_probe("[%s.windows, %s.occupied]" % (cell % 4, cell % 4), [0, False], 5)
            others = len([c for c in on(2) if not mine(c)])
            assert others >= 3, on(2)
            rig.wait_probe((cell % 2) + ".windows", others, 5)
            # (with no cells for empty workspaces, it has none)
            rig.write_config({"bar": {"workspaces": {"showEmpty": False}}})
            rig.wait_probe("[1, 2, 3, 4, 5, 6].filter(n => root.find(null, 'wsId', n) !== null)", [1, 2, 3, 5], 8)
            rig.write_config({"bar": {"workspaces": {"showEmpty": True}}})
            rig.wait_probe((cell % 4) + " !== null", True, 8)
            rig.ipc("mimic", "open")
            rig.wait_probe("(root.appWindow('mimic')?.instances ?? []).length > 0", True, 10)
            shown = {b["key"]: b["wins"] for b in rig.probe(boards)}
            assert shown.get("4") == [] and other in shown.get("2", []) and not [k for k, wins in shown.items() if address in wins], "the mimic panel's boards: %s" % shown
            # alone on a special workspace: no cell in the bar, no board
            rig.ctl("special", "desk")
            rig.wait_probe("Hypr.workspaces.values.some(w => w.name === 'special:desk')", True, 5)
            _to_workspace(rig, key, address, "special:desk")
            # (open with nothing but a widget on it, it is the empty one
            # of them: no spare is put beside it)
            rig.wait_probe("Hypr.specialsFor('desk', Hypr.workspaces.values.find(w => w.name === 'special:desk')).filter(e => e.spare || e.name === 'desk').map(e => e.spare)", [False], 5)
            rig.ctl("special", "off")
            rig.wait_probe("Hypr.specialWorkspaceFor(Hypr.focusedMonitor) === null", True, 5)
            rig.settle(0.5)
            assert rig.probe("Hypr.workspaces.values.find(w => w.name === 'special:desk').toplevels.values.map(t => '0x' + t.address)") == [address]
            specials = rig.probe("Hypr.specialsFor('', null).map(e => e.name)")
            assert "desk" not in specials and "scratch" in specials, "the bar's special workspaces: %s" % specials
            # (their cells are kept in a drawer while none is open: out)
            rig.write_config({"bar": {"workspaces": {"tuckSpecials": False}}})
            rig.wait_probe("root.find(null, 'specialName', 'scratch') !== null", True, 8)
            assert rig.probe("root.find(null, 'specialName', 'desk') === null") is True, "the bar has a cell for a special workspace with nothing but a widget on it"
            rig.write_config({"bar": {"workspaces": {"tuckSpecials": True}}})
            shown = {b["key"]: b["wins"] for b in rig.probe(boards)}
            assert "special:desk" not in shown and "special:scratch" in shown, "the mimic panel's boards: %s" % sorted(shown)
            rig.ipc("mimic", "close")
            rig.wait_probe("root.appWindow('mimic') === null", True, 10)
            _to_workspace(rig, key, address, "2")
            rig.wait_probe("Widgets.places.%s?.ws ?? ''" % key, "2", 8)
    finally:
        rig.write_config({"bar": {"workspaces": {"showEmpty": True, "tuckSpecials": True}}})
        rig.ipc("switcher", "close")
        rig.ipc("fuelmap", "close")
        rig.ipc("mimic", "close")
        rig.ctl("special", "off")
        rig.ctl("workspace", 2)
        if address:
            rig.hyprctl("dispatch", "movetoworkspacesilent 2,address:%s" % address)
        rig.ctl("focus", WINDOW)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_hand(rig):
    """A left drag on a widget's body moves its window, and is no tap; a
    click on it is a tap on that piece, also while the widget is drawn
    anew under the pointer; a press where the box is empty does nothing at
    all, drag or click; a middle click puts the widget away."""
    mark = rig.mark()
    key = "tank"
    with widgets.out(rig, key, at=(700, 300)) as box:
        taps = _taps(rig, key)
        # the top flange is body; the slot across the neck is desktop
        body = widgets.design(rig, key, 110, 15)
        gap = widgets.design(rig, key, 110, 190)
        lower = widgets.design(rig, key, 110, 365)
        assert widgets.magenta(rig.pixel(*gap)) and not widgets.magenta(rig.pixel(*body))
        rig.click(*gap)
        rig.settle(0.3)
        assert rig.probe(taps + ".taps") == 0, "a click on an empty part was a tap"
        rig.click(*lower)
        rig.wait_probe(taps + ".taps", 1)
        assert rig.probe(taps + ".piece") == 1, "the tap was on piece %s" % rig.probe(taps + ".piece")
        # A press with a redraw in it (a reading that changes, a lamp that
        # blinks: here the body's edge turned red and back). Qt asks again
        # what the pointer is over after such a frame, and a hand that is
        # told then that the pointer has left it gives no click.
        rig.move(*lower)
        rig.pointer.press()
        try:
            rig.probe(widgets.win(key) + ".alarm = true")
            rig.settle(0.2)
            rig.probe(widgets.win(key) + ".alarm = false")
            rig.settle(0.2)
        finally:
            rig.pointer.release()
        rig.wait_for(lambda: rig.probe(taps + ".taps") == 2, 5, what="a tap from a click the widget was drawn anew in")
        rig.drag(gap, (gap[0] + 150, gap[1] + 90))
        rig.settle(0.4)
        assert widgets.box(rig, key) == box, "a drag from an empty part moved the window"
        assert rig.probe(taps + ".taps") == 2, "a drag from an empty part was a tap"
        # (the window is taken hold of once the hand has gone 6 px, so it
        # ends that much short, and one step of the rig's pointer more: in
        # 60 steps a step is under 3 px)
        rig.drag(body, (body[0] + 150, body[1] + 90), steps=60)
        rig.wait_for(lambda: widgets.box(rig, key) != box, 5, what="the window moved by its body")
        rig.wait_still(widgets.box(rig, key))
        now = widgets.box(rig, key)
        short = (150 - (now[0] - box[0]), 90 - (now[1] - box[1]))
        assert -1 <= short[0] <= 12 and -1 <= short[1] <= 8, "dragged by 150, 90 it went from %s to %s" % (box[:2], now[:2])
        assert (now[2], now[3]) == (box[2], box[3])
        assert rig.probe(taps + ".taps") == 2, "a drag was a tap"
        rig.click(now[0] + (body[0] - box[0]), now[1] + (body[1] - box[1]), button="middle")
        rig.wait_for(lambda: widgets.box(rig, key) is None, 10, what="the widget put away by a middle click")
        assert rig.probe("Widgets.out") == []
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_closed_by_the_window_manager(rig):
    """A widget's window closed as any window is closed (the window
    manager's close) is the widget put away: it is no longer out, in the
    shell or in widgets.json, and `widgets list` says away."""
    mark = rig.mark()
    key = "tank"
    with widgets.out(rig, key):
        rig.wait_for(lambda: rig.read_state("widgets.json", {}).get("out") == [key], 5, what="widgets.json with the tank out")
        rig.swaymsg('[title="^%s$"] kill' % re.escape(widgets.title(rig, key)))
        rig.wait_for(lambda: widgets.box(rig, key) is None, 10, what="the window closed")
        rig.wait_probe("Widgets.out", [], 5)
        rig.wait_for(lambda: rig.read_state("widgets.json", {}).get("out") == [], 5, what="widgets.json with none out")
        assert [ln.split()[1] for ln in rig.ipc("widgets", "list").splitlines()].count("out") == 0
        rig.settle(0.6)
        assert widgets.box(rig, key) is None, "closed, the widget came back by itself"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_made_again_at_another_scale(rig):
    """The UI scale changed with a widget out: its window is made again
    (another window, as one keeps the size it was made at) at the new
    size, in its shape, and the widget is out still; and again on the way
    back."""
    mark = rig.mark()
    key = "clock"
    win = widgets.win(key)
    scale = rig.read_config()["appearance"]["fontScale"]
    # the window as it was, held where a probe can compare it with the next
    rig.probe("root.make('import QtQuick\\nQtObject { objectName: \"widget-before\"; property var held: null }').objectName")
    before = "root.made.find(o => o.objectName === 'widget-before')"
    size = lambda: tuple(rig.probe("[%s.implicitWidth, %s.implicitHeight]" % (win, win)))
    try:
        with widgets.out(rig, key) as box:
            small = size()
            assert small == (box[2], box[3])
            for to, grown in ((1.35, True), (scale, False)):
                assert rig.probe("(%s.held = %s) !== null && %s.held === %s" % (before, win, before, win)) is True
                ui = rig.probe("Tokens.ui")
                rig.write_config({"appearance": {"fontScale": to}})
                rig.wait_for(lambda: rig.probe("Tokens.ui") != ui, 10, what="the UI scale changed")
                rig.wait_for(lambda: rig.probe("%s !== null && %s.held !== %s" % (win, before, win)), 10, what="the window made again")
                rig.wait_for(lambda: widgets.box(rig, key) is not None and widgets.box(rig, key)[2:] == size(), 15, what="the new window on the screen")
                assert (size() != small) == grown, "at the UI scale %s the window is %s, at %s it was %s" % (rig.probe("Tokens.ui"), size(), ui, small)
                assert rig.probe("Widgets.out") == [key], "made again, the widget is no longer out"
                assert widgets.spec_problems(widgets.spec(rig, key)) == []
                rig.wait_still(widgets.box(rig, key), timeout=15)
                wrong = widgets.picture_problems(rig, key, name=os.path.join(SHOTS, "wrong-%s-scale.png" % key))
                assert not wrong, "at the UI scale %s (picture in %s): %s" % (rig.probe("Tokens.ui"), SHOTS, wrong[:6])
    finally:
        rig.write_config({"appearance": {"fontScale": scale}})
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def _settings_spot(rig, name):
    """Where on the screen an item of the Widgets tab is, by objectName."""
    at = rig.wait_for(lambda: rig.spot("objectName", name, top="Widgets.pane"), 8, what=name)
    rect = [w["rect"] for w in rig.windows() if w["title"] == "Shell settings"][0]
    return (rect[0] + at[0], rect[1] + at[1])


def check_settings_page(rig):
    """The settings window's Widgets tab has a switch for every widget,
    which puts it out and away, and says whether the pointer passes
    through a widget's empty parts. With widgets.enabled off every widget
    goes (`widgets list` says away of each), and its launcher command and
    IPC with it, to come back when it is on again."""
    mark = rig.mark()
    key = "clock"
    lever = "root.find(Widgets.pane, 'objectName', 'widget-%s')"
    try:
        rig.ipc("settings", "section", "widgets")
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Shell settings"], 15, what="the settings window")
        rig.wait_probe("Widgets.pane !== null", True, 10)
        rig.settle(1.0)
        assert [rig.probe((lever % k) + ".checked") for k in widgets.keys(rig)] == [False] * len(widgets.keys(rig)), "a switch is on with no widget out"
        through = "root.find(Widgets.pane, 'objectName', 'widgets-through').text"
        assert rig.probe(through) == "OFF"
        rig.write_config({"windows": {"shapes": {"passThrough": True}}})
        rig.wait_probe(through, "ON", 5)
        rig.write_config({"windows": {"shapes": {"passThrough": False}}})
        rig.wait_probe(through, "OFF", 5)
        # the switch, clicked
        rig.click(*_settings_spot(rig, "widget-" + key))
        rig.wait_for(lambda: widgets.box(rig, key), 15, what="the clock put out by its switch")
        rig.wait_probe((lever % key) + ".checked", True, 5)
        assert rig.probe("Widgets.out") == [key]
        # (sway puts the new window in the middle, over the page: aside)
        widgets.move(rig, key, (1300, 820))
        rig.click(*_settings_spot(rig, "widget-" + key))
        rig.wait_for(lambda: widgets.box(rig, key) is None, 15, what="the clock put away by its switch")
        rig.wait_probe((lever % key) + ".checked", False, 5)
        # widgets turned off and on again
        assert rig.probe("Widgets.toggle('%s')" % key) == ""
        rig.wait_for(lambda: widgets.box(rig, key), 15, what="the clock's window")
        rig.write_config({"widgets": {"enabled": False}})
        rig.wait_for(lambda: widgets.box(rig, key) is None, 10, what="every widget away with widgets.enabled off")
        assert rig.probe("Widgets.out") == [key], "turned off, what was out is forgotten"
        assert [ln.split()[1] for ln in rig.ipc("widgets", "list").splitlines()].count("out") == 0, "turned off, `widgets list` says one is out"
        assert "turned off" in rig.ipc("widgets", "open", "tank")
        assert rig.probe("[ShellApps.find('widget-%s').on, ShellApps.find('widgets').on, %s.enabled]" % (key, lever % key)) == [False, True, False]
        rig.write_config({"widgets": {"enabled": True}})
        rig.wait_for(lambda: widgets.box(rig, key), 15, what="the clock back with widgets.enabled on")
        assert [ln.split()[:2] for ln in rig.ipc("widgets", "list").splitlines() if ln.split()[1] == "out"] == [[key, "out"]]
    finally:
        rig.write_config({"widgets": {"enabled": True}, "windows": {"shapes": {"passThrough": False}}})
        rig.ipc("widgets", "close", key)
        rig.ipc("settings", "close")
    rig.wait_for(lambda: widgets.box(rig, key) is None and not [w for w in rig.windows() if w["title"] == "Shell settings"], 10, what="the desk as it was")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_each_first_stands_clear(rig):
    """With no place kept for it, each widget is sent (by its rule) to a
    spot of its own on the monitor in front, the whole of its window
    inside the room a gap leaves, six widgets at six places: by the size
    its window really has, which for the lattice is the machine's (cut
    for 16 and for 32 threads it is wider than for 8, and still stands
    inside). The edges the shell has Hyprland keep clear of windows
    (Reserved.zones) are kept clear of, though Hyprland's own list of the
    monitor does not have them yet."""
    mark = rig.mark()
    keys = widgets.keys(rig)
    gap = rig.probe("Tokens.s(24)")

    def sent(key, edges=(0, 0, 0, 0)):
        """Where the widget's rule sends its window, with the window's
        size: held to its spot, and to the room."""
        made, box = _rule(rig, key), widgets.box(rig, key)
        assert made and made["enabled"] and made["floating"] and made["at"], "%s: no rule for a first place: %s" % (key, made)
        x, y, w, h = made["at"][0], made["at"][1], box[2], box[3]
        left, top, right, bottom = edges
        assert left + gap <= x and x + w <= MONITOR[0] - right - gap and top + gap <= y and y + h <= MONITOR[1] - bottom - gap, \
            "%s (%dx%d) is sent to %s, not inside the room the edges %s and a gap of %s leave on %s" % (key, w, h, made["at"], list(edges), gap, MONITOR)
        assert (x, y) == _first_place(rig, key, (w, h), edges), "%s (%dx%d) is sent to %s, its spot is %s" % (key, w, h, made["at"], _first_place(rig, key, (w, h), edges))
        return (x, y, w, h)

    try:
        assert rig.probe("Widgets.out") == []
        rig.probe("(function() { Widgets.places = ({}); Widgets.save(); return true; })()")
        # all six, out together
        for key in keys:
            assert rig.ipc("widgets", "open", key) == key + " out"
        rig.wait_for(lambda: all(widgets.box(rig, k) for k in keys), 20, what="the six windows")
        places = [sent(key) for key in keys]
        assert len(set(p[:2] for p in places)) == len(keys), "two widgets first stand at one place: %s" % dict(zip(keys, places))
        for key in keys:
            rig.ipc("widgets", "close", key)
        rig.wait_for(lambda: all(widgets.box(rig, k) is None for k in keys), 15, what="the six away")
        # the lattice, cut for other machines
        eight = places[keys.index("lattice")] if rig.probe("Plant.monitor.coreCount") == 8 else None
        widths = {}
        for threads in (8, 16, 32):
            assert rig.probe("Widgets.setState('lattice', 'threads', %d)" % threads) is True
            with widgets.out(rig, "lattice"):
                assert rig.probe(widgets.win("lattice") + ".threads") == threads
                widths[threads] = sent("lattice")[2]
        assert widths[16] > widths[8] and widths[32] > widths[8], "the lattices for 8, 16 and 32 threads are %s wide" % widths
        assert eight is None or eight[2] == widths[8]
        # the shell's own edges, which Hyprland's list of the monitor
        # (the fake's: nothing reserved) does not have
        edges = (52, 8, 8, 8)
        rig.probe("(function() { Reserved.zones = ({ 'HEADLESS-1': %s }); return true; })()" % json.dumps(list(edges)))
        for key in ("pendant", "synchroscope"):
            with widgets.out(rig, key):
                sent(key, edges)
    finally:
        rig.probe("(function() { Reserved.zones = ({}); return true; })()")
        rig.probe("Widgets.setState('lattice', 'threads', null)")
        for key in keys:
            rig.ipc("widgets", "close", key)
    rig.wait_for(lambda: all(widgets.box(rig, k) is None for k in keys), 15, what="every widget away")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_unseen_until_hyprland_has_its_place(rig):
    """A widget's window is made at once, to say its size, and held back
    unseen until Hyprland has the rule for its place: with a Hyprland slow
    to make the rule the window is there and not shown, and the rule is on
    the moment it shows."""
    mark = rig.mark()
    key = "tank"
    seen = {}

    def shown():
        box = widgets.box(rig, key)
        if box and "rule" not in seen:
            seen["rule"] = _rule(rig, key)
        return box

    # (the shell waits a second at most for the rule)
    rig.ctl("evaldelay", 0.5)
    try:
        assert rig.ipc("widgets", "open", key) == key + " out"
        made = rig.wait_for(lambda: rig.probe("(w => w?.ready ? [w.implicitWidth > 0, w.visible, w.keeper.clear] : null)(%s)" % widgets.win(key)), 5, what="the window made, and ready")
        assert made == [True, False, False], "the window as it is made is [sized, visible, cleared to show] = %s" % made
        assert widgets.box(rig, key) is None, "the window is on the screen before Hyprland has the rule for its place"
        rig.wait_for(shown, 10, what="the window shown")
        assert seen["rule"] and seen["rule"]["enabled"] and seen["rule"]["at"], "the rule as the window showed: %s" % seen["rule"]
    finally:
        rig.ctl("evaldelay", 0)
        rig.ipc("widgets", "close", key)
    rig.wait_for(lambda: widgets.box(rig, key) is None, 10, what="the widget away")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_out_and_place_come_back(rig):
    """Two widgets out: each gets a rule of its own in Hyprland before its
    window (its first place: two different ones), which is turned off once
    the window is listed. Dragged, the place is read again (every few
    seconds for a while after the widget was taken hold of, and as it is
    let go of; not for as long as it has the keyboard) and kept. The shell
    stopped, the file still says they are out; started again, both come
    back, each by a rule for the place it stood at; and two more that the
    file says are out with no place kept come up at their first places,
    by rules too, not on top of each other in the middle."""
    mark = rig.mark()
    keys = ["lattice", "clock"]
    fresh = ["tank", "trefoil"]
    moved = {"lattice": (311, 207), "clock": (905, 641)}
    rule = lambda k: _rule(rig, k)
    try:
        first = {}
        for key in keys:
            assert rig.ipc("widgets", "open", key) == key + " out"
            rig.wait_for(lambda: widgets.box(rig, key), 15, what="the %s window" % key)
            made = rule(key)
            assert made and made["enabled"] and made["floating"] and made["at"], "%s: no rule made before its window: %s" % (key, made)
            assert re.fullmatch(made["title"], widgets.title(rig, key)) and not re.fullmatch(made["title"], widgets.title(rig, keys[1 - keys.index(key)]))
            first[key] = tuple(made["at"])
            address = widgets.listed(rig, key)
            rig.wait_for(lambda: not rule(key)["enabled"], 8, what="the %s rule off once the window is listed" % key)
            rig.wait_for(lambda: rig.probe("[Widgets.places.%s?.x, Widgets.places.%s?.y]" % (key, key)) == list(first[key]), 8, what="the first place kept")
            # dragged: Hyprland says nothing of it. The shell asks every few
            # seconds while the widget has the keyboard (the first one is
            # waited for here), and when the window is let go of
            box = widgets.box(rig, key)
            rig.ctl("focus", address)
            if key == keys[0]:
                # (moved a moment after it was taken hold of, so that
                # nothing the focus itself brings about reads the place)
                rig.settle(0.8)
                rig.ctl("place", address, 77, 99, box[2], box[3])
                rig.wait_for(lambda: rig.probe("[Widgets.places.%s?.x, Widgets.places.%s?.y]" % (key, key)) == [77, 99], 9, what="the place of a widget still in hand read")
                # Left alone with the keyboard it is asked no more (one
                # alone on its workspace keeps the keyboard for hours);
                # the pointer on it is the widget taken hold of again
                held = "[Widgets.polling, %s.toplevel?.activated ?? false]" % widgets.win(key)
                assert rig.probe(held) == [True, True], rig.probe(held)
                rig.wait_probe(held, [False, True], 14)
                rig.move(box[0] + box[2] // 2, box[1] + box[3] // 2)
                rig.wait_probe(held, [True, True], 5)
                rig.move(*REST)
            rig.ctl("place", address, moved[key][0], moved[key][1], box[2], box[3])
            rig.ctl("focus", "0x5a5a00000002")
            rig.wait_for(lambda: rig.probe("Widgets.places.%s" % key) == {"x": moved[key][0], "y": moved[key][1], "w": box[2], "h": box[3], "ws": "2", "wsId": 2, "pinned": False},
                         8, what="the %s widget's new place read" % key)
        assert first["lattice"] != first["clock"], "both widgets first stand at %s" % (first["lattice"],)
        # (a widget an earlier check put out may have a place there too)
        places = {k: rig.probe("Widgets.places.%s" % k) for k in keys}
        held = lambda: (rig.read_state("widgets.json", {}).get("out"), {k: rig.read_state("widgets.json", {}).get("places", {}).get(k) for k in keys})
        rig.wait_for(lambda: held() == (keys, places), 5, what="widgets.json")
        evals = len(json.loads(rig.ctl("rule"))["evals"])
        rig.stop_shell("TERM")
        assert held() == (keys, places), "after the shell went: %s" % rig.read_state("widgets.json", {})
        # (two more, as another program would put them out: no place kept)
        state = rig.read_state("widgets.json")
        state["out"] = keys + fresh
        state["places"] = {k: v for k, v in state.get("places", {}).items() if k not in fresh}
        rig.write_state("widgets.json", state)
        rig.start_shell()
        rig.wait_probe("Widgets.out", keys + fresh, 15)
        for key in keys:
            rig.wait_for(lambda: widgets.box(rig, key), 20, what="the %s window back" % key)
            made = rule(key)
            assert made["enabled"] and tuple(made["at"]) == moved[key], "%s: its rule after the restart is %s" % (key, made)
            address = widgets.listed(rig, key)
            now = next(c for c in json.loads(rig.hyprctl("clients", "-j")) if c["address"] == address)
            assert tuple(now["at"]) == moved[key] and now["floating"], "%s mapped at %s" % (key, now["at"])
            rig.wait_for(lambda: not rule(key)["enabled"], 8, what="the %s rule off again" % key)
        assert len(json.loads(rig.ctl("rule"))["evals"]) > evals
        rig.settle(0.8)
        assert rig.probe("[Widgets.places.lattice.x, Widgets.places.clock.y]") == [moved["lattice"][0], moved["clock"][1]]
        # the two with no place: the shell was too new to know the screen
        # when the file said they were out, and waited for it
        for key in fresh:
            box = rig.wait_for(lambda: widgets.box(rig, key), 20, what="the %s window at the start" % key)
            made = rule(key)
            # (a rule still on is this start's: the one of an earlier
            # check was turned off as its widget was put away)
            assert made and made["enabled"] and made["floating"] and made["at"], "%s, out at the start with no place kept, was given no rule: %s" % (key, made)
            assert tuple(made["at"]) == _first_place(rig, key, (box[2], box[3])), "%s was sent to %s at the start, its first place is %s" % (key, made["at"], _first_place(rig, key, (box[2], box[3])))
    finally:
        if not rig.shell_pid():
            rig.start_shell()
        for key in keys + fresh:
            rig.ipc("widgets", "close", key)
    rig.wait_for(lambda: all(widgets.box(rig, k) is None for k in keys + fresh), 10, what="all away")
    rig.wait_for(lambda: rig.read_state("widgets.json", {}).get("out") == [], 5, what="widgets.json with none out")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
