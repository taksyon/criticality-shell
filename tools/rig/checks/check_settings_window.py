# tools/rig/checks/check_settings_window.py
"""The settings window's own parts: the tablet it is, whose one key sends a
panel out at either side; the menus and the search that slide out of keys in
its header, over the title; the outline Hyprland is given of it and the size
it opens at; the table of every setting keeps its
tick, its filter and its title apart at any width; a tip stays up for as
long as the pointer rests; the Your sounds page, every sound with the
file it plays, where either is changed only after it is said what that does;
and the Panel sounds page, whose table has every sound too and whose muted
list offers them; and the To try page, every setting that was merged
switched off until tried with what to try; and the table of every setting
is sized and laid out only while it is on show."""

import json
import os
import shutil
import time

from rig import REPO

TITLE = "Shell settings"
WIN = "Zoom.open['settings']"
RIG = {"group": "settings-window", "timeout": 180,
       "sway_config": ['for_window [title="^%s$"] floating enable, border none' % TITLE, "floating_maximum_size -1 x -1"]}

TOP = "(Object.values(Zoom.open).find(w => w.title === '%s')?.zoomStage ?? null)" % TITLE
REST = (5, 5)


def _open(rig, section, size, scale=1):
    """The window on a section, floating at a size, and its rect."""
    rig.write_config({"appearance": {"fontScale": scale}})
    rig.wait_probe("Config.appearance.fontScale", scale, 15)
    rig.probe("(k => { k.openW = %d; k.openH = %d; return true; })(Windows.keeper('settings'))" % size)
    rig.ipc("settings", "section", section)
    rig.wait_probe(TOP + " !== null", True, 15)
    rig.settle(0.8)
    return _rect(rig)


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None
    return rig.wait_for(read, 10, what="the settings window")


def _resize(rig, w, h):
    rig.swaymsg('[title="^%s$"] resize set %d %d' % (TITLE, w, h))
    rig.wait_for(lambda: _rect(rig)[2:] == [w, h] or _rect(rig)[2:] == (w, h), 5, what="the window at %dx%d" % (w, h))
    rig.wait_probe("%s.width" % WIN, w, 5)


def _shut(rig):
    rig.move(*REST)
    rig.ipc("settings", "close")
    rig.wait_probe(TOP + " === null", True, 10)


def _item(name, top=TOP):
    return "root.find(%s, 'objectName', %s)" % (top, json.dumps(name))


def _box(rig, name, top=TOP):
    """[x, y, w, h] of an item in the window, or None when it is not up."""
    return rig.probe("(i => { if (!i || !i.visible) return null; const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; })(%s)" % _item(name, top))


def _press(rig, name, top=TOP):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=top), 10, what=name)
    rig.settle(0.2)
    at = rig.spot("objectName", name, top=top)
    x, y = _rect(rig)[:2]
    rig.click(round(x + at[0]), round(y + at[1]))
    rig.settle(0.2)


def _keep(rig, name):
    if os.environ.get("RIG_KEEP_SHOTS") == "1":
        rig.shot(name)


def _apart(a, b):
    return a[0] + a[2] <= b[0] + 0.5 or b[0] + b[2] <= a[0] + 0.5 or a[1] + a[3] <= b[1] + 0.5 or b[1] + b[3] <= a[1] + 0.5


def check_a_change_is_kept_though_the_window_shuts_at_once(rig):
    """A setting changed and the window shut in the same breath: the change
    is in shell.json and in force all the same (what it is written by, a
    moment later, goes with the window)."""
    mark = rig.mark()
    try:
        _open(rig, "bar", (1300, 800))
        assert rig.probe("Config.bar.clickToOpen") is False
        row = ("(top => { const at = i => { if (i.fd !== undefined && i.store !== undefined) return i;"
               " for (const c of i.children) { const f = at(c); if (f) return f; } return null; }; return at(top); })(%s)" % TOP)
        rig.wait_probe(row + " !== null", True, 5)
        rig.probe("(row => { row.store.set('bar.clickToOpen', true); ShellState.settingsOpen = false; return true; })(%s)" % row)
        rig.wait_probe(TOP + " === null", True, 10)
        rig.wait_probe("Config.bar.clickToOpen", True, 5)
        assert rig.read_config()["bar"]["clickToOpen"] is True
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("settings", "close")
        rig.write_config({"bar": {"clickToOpen": False}})


def check_it_opens_on_the_common_settings(rig):
    """Asked for with no section it opens on Common, the first tab, though
    it was opened for another before: one page of settings that live in
    other sections. Each has a row there, named for where it stands;
    changed there it is changed, and counted on both tabs; and the search
    and the table of every setting have it once, under its own section."""
    mark = rig.mark()
    shows = WIN + ".shows"
    row = lambda key: "%s.rows[%s]" % (shows, json.dumps(key))
    plan = "%s.shows.rows['bar.side'].store.schema" % WIN
    try:
        rig.probe("(k => { k.openW = 1300; k.openH = 900; return true; })(Windows.keeper('settings'))")
        rig.ipc("settings", "section", "sounds")
        rig.wait_probe("%s?.here?.id ?? ''" % shows.replace("].", "]?."), "sounds", 15)
        rig.ipc("settings", "section", "plant")
        rig.wait_probe(shows + ".here.id", "plant", 5)
        _shut(rig)
        rig.ipc("settings", "open")
        rig.wait_probe(TOP + " !== null", True, 15)
        rig.settle(0.8)
        assert rig.probe("[%s.section, %s.here.id, root.find(%s, 'objectName', 'settingsTitle').text]" % (shows, shows, TOP)) == [0, "common", "Common"]
        _keep(rig, "settings-common")
        keys = rig.probe("%s.common.reduce((all, g) => all.concat(g.keys), [])" % plan)
        assert len(keys) >= 20 and rig.probe("Object.keys(%s.rows).sort()" % shows) == sorted(keys), keys
        labels = rig.probe("%s.map(k => %s.rows[k].fd.label)" % (json.dumps(keys), shows))
        assert all(labels) and len(set(labels)) == len(labels), "two rows of one name on the page: %s" % labels
        assert rig.probe("[%s.fields.length, new Set(%s.fields.map(f => f.k)).size]" % (plan, plan)) == [rig.probe("Object.keys(%s.byKey).length" % plan)] * 2
        # changed here, it is changed, and both its tabs count it
        counts = "[0, 2].map(i => %s.changedIn(%s.sectionFields(i)))" % (shows, shows)
        before = rig.probe(counts)
        assert rig.probe("%s.sections[2].id" % plan) == "bar"
        rig.probe("(%s.store.set('bar.clickToOpen', true), true)" % row("bar.clickToOpen"))
        rig.wait_probe("Config.bar.clickToOpen", True, 5)
        assert rig.probe(counts) == [n + 1 for n in before], (before, rig.probe(counts))
        # found once, under the bar
        rig.probe("(%s.query = 'bar.clickToOpen', true)" % shows)
        found = rig.probe("%s.groups.map(g => [g.title, g.fields.length])" % shows)
        assert found == [["Bar · Bar", 1]], found
        # and sent to, it is its own section that shows it
        rig.probe("(%s.reveal('bar.clickToOpen'), true)" % shows)
        rig.wait_probe(shows + ".here.id", "bar", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
        rig.write_config({"bar": {"clickToOpen": False}})


# ---- the tablet and its panels -----------------------------------------

def _state(rig):
    """The window's parts: how far each panel is out, the tablet's box, and
    which panels there is room for."""
    return rig.probe("""(w => { const p = w.shapePlate.parent, l = w.shapeTrays[0], r = w.shapeTrays[1];
        return {left: l.slid, right: r.slid, plate: [p.x, p.y, p.width, p.height], both: w.shows.both, one: w.shows.one, grip: l.grip,
                room: [l.room, r.room], stage: [w.zoomStage.width, w.zoomStage.height], margin: w.shows.margin, rise: w.shapePlate.rise}; })(%s)""" % WIN)


def _trays(rig, left, right):
    rig.wait_probe("%s.shapeTrays.slice(0, 2).map(t => t.slid)" % WIN, [left, right], 5)
    return _state(rig)


def _out(rig, out):
    """The panels out or in, as there is room for them."""
    rig.probe("(d => { d.takes(Object.assign(d.leaves(), { panels: %s })); return true; })(%s.shows)" % (json.dumps(out), WIN))


def _lights(rig):
    """The colour of each grip's light, by its scheme name."""
    return rig.probe("""["settingsTabTray", "settingsInfoTray"].map(n => root.find(root.find(%s, 'objectName', n), 'objectName', 'trayLight').color)
        .map(c => Qt.colorEqual(c, Colours.coolant) ? "coolant" : Qt.colorEqual(c, Colours.alpha(Colours.accent, 0.85)) ? "accent" : String(c))""" % TOP)


def _afloat(rig, section="appearance", size=(0, 0)):
    """The window with the plugin taken as there, and as Hyprland lists it:
    floating. (0, 0): at the size it opens at by itself."""
    rig.probe("Hypr.shapeLoaded = true")
    rect = _open(rig, section, size)
    mine = [c for c in json.loads(rig.hyprctl("clients", "-j")) if c["title"] == TITLE and c["pid"] == rig.shell_pid()]
    address = mine[0]["address"] if mine else rig.ctl("client", 2, "org.quickshell", TITLE, rig.shell_pid())
    address = address if address.startswith("0x") else "0x" + address
    rig.ctl("float", address, "on")
    rig.wait_probe("(() => { Hypr.shapeLoaded = true; return %s.shape.active && %s.shape.afloat; })()" % (WIN, WIN), True, 10)
    return rect, address


def check_one_key_sends_both_panels_out(rig):
    """The key in the tablet's chin, and F8, send both panels out at once and
    back in; both start in, with a grip at either side whose light is red
    in and teal out. As a rectangle (no plugin) the tablet fills the window
    between its grips, and gives each panel its room; a page that is another
    window's pane has no details, and only the left one goes; and the window
    coming back after a restart has them as they were."""
    mark = rig.mark()
    try:
        rect = _open(rig, "appearance", (1300, 800))
        start = _trays(rig, 0, 0)
        x, y, w, h = start["plate"]
        m, grip, rise = start["margin"], start["grip"], start["rise"]
        assert abs(x - m - grip) <= 1 and abs(w - (rect[2] - 2 * m - 2 * grip)) <= 1, start
        assert y == m + rise and abs(h - (rect[3] - 2 * m - 2 * rise)) <= 1, start
        # the grips at its sides, short of its corners; the key in its foot,
        # clear of what is said either side of it
        for name, at in (("settingsTabTray", x - grip), ("settingsInfoTray", x + w - 10)):
            tray = _box(rig, name)
            assert abs(tray[0] - at) <= 1 and tray[1] > y + 26 and tray[1] + tray[3] < y + h - 26, (name, tray, start)
        assert _lights(rig) == ["accent", "accent"], _lights(rig)
        key, glass = _box(rig, "settingsPanelsKey"), _box(rig, "settingsGlass")
        assert abs(key[0] + key[2] / 2 - x - w / 2) <= 1 and glass[1] + glass[3] <= key[1] and key[1] + key[3] <= y + h + rise, (key, glass, start)
        named = _box(rig, "settingsName")
        assert named and _apart(named, key) and named[0] + named[2] < x + w, (named, key)
        _press(rig, "settingsPanelsKey")
        both = _trays(rig, 1, 1)
        x2, y2, w2, h2 = both["plate"]
        assert both["both"] and abs(x2 - m - both["room"][0]) <= 1 and abs(x2 + w2 + both["room"][1] + m - rect[2]) <= 1 and (y2, h2) == (y, h), both
        rig.wait_for(lambda: _lights(rig) == ["coolant", "coolant"], 5, what="the grips' lights lit")
        assert rig.probe(WIN + ".shows.leaves().panels") is True
        _press(rig, "settingsPanelsKey")
        assert _trays(rig, 0, 0)["plate"] == start["plate"]
        assert rig.probe(WIN + ".shows.leaves().panels") is False
        rig.key_until("F8", lambda: _state(rig)["left"] == 1, what="the panels out by F8")
        assert _trays(rig, 1, 1)["plate"] == both["plate"]
        # (F9 was the details')
        rig.key("F9")
        rig.settle(0.4)
        _trays(rig, 1, 1)
        rig.ipc("settings", "section", "network")
        _trays(rig, 1, 0)
        _press(rig, "settingsPanelsKey")
        _trays(rig, 0, 0)
        _press(rig, "settingsPanelsKey")
        _trays(rig, 1, 0)
        rig.ipc("settings", "section", "bar")
        _trays(rig, 1, 1)
        _out(rig, False)
        _trays(rig, 0, 0)
        _out(rig, True)
        _trays(rig, 1, 1)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_one_panel_at_a_time_in_a_narrow_window(rig):
    """With no room for both panels beside the tablet the key goes through
    them: the sections, the details, neither (and past the details on a
    page that has none); with room for none, picking a section puts the
    tabs away again; and a window made narrower keeps out what there is
    room for."""
    mark = rig.mark()
    next_ = WIN + ".shows.next"
    try:
        _open(rig, "bar", (800, 700))
        s = _trays(rig, 0, 0)
        assert s["one"] and not s["both"], s
        for says, want in (("tabs", (1, 0)), ("details", (0, 1)), ("in", (0, 0)), ("tabs", (1, 0))):
            assert rig.probe(next_) == says, (says, rig.probe(next_))
            _press(rig, "settingsPanelsKey")
            _trays(rig, *want)
        rig.ipc("settings", "section", "network")
        assert rig.probe(next_) == "in"
        _press(rig, "settingsPanelsKey")
        _trays(rig, 0, 0)
        rig.ipc("settings", "section", "bar")
        # out in a wide window, and the window made narrower and wider
        _resize(rig, 1300, 700)
        _press(rig, "settingsPanelsKey")
        _trays(rig, 1, 1)
        for width, want in ((800, (1, 0)), (560, (0, 0)), (800, (1, 0)), (1300, (1, 1))):
            _resize(rig, width, 700)
            _trays(rig, *want)
        _shut(rig)
        _open(rig, "bar", (560, 700))
        s = _trays(rig, 0, 0)
        assert not s["one"], s
        _press(rig, "settingsPanelsKey")
        _trays(rig, 1, 0)
        _keep(rig, "settings-560-tabs")
        rig.probe("(%s.shows.pick(4), true)" % WIN)
        _trays(rig, 0, 0)
        assert rig.probe(WIN + ".shows.here.id") == "alarms"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_the_title_gives_way(rig):
    """The section's name is in the header's one row, between its keys: it
    goes while the menus lie over it and comes back after them; beside the
    search it stays where there is room, with how many were found, and goes
    where there is none."""
    mark = rig.mark()
    title = lambda: _box(rig, "settingsTitle")
    try:
        _open(rig, "appearance", (900, 700))
        menu, find = _box(rig, "settingsMenuKey"), _box(rig, "settingsFindKey")
        rig.wait_for(title, 5, what="the title")
        at = title()
        assert at[0] >= menu[0] + menu[2] and at[0] + at[2] <= find[0] and at[1] < menu[1] + menu[3] and at[1] + at[3] > menu[1], (at, menu, find)
        assert abs(at[0] + at[2] / 2 - (menu[0] + find[0] + find[2]) / 2) <= 1, (at, menu, find)
        _press(rig, "settingsMenuKey")
        rig.wait_for(lambda: title() is None, 5, what="the title gone under the menus")
        _press(rig, "settingsMenuKey")
        rig.wait_for(title, 5, what="the title back")
        assert title() == at, (title(), at)
        _resize(rig, 1300, 700)
        rig.probe("(d => { d.find(); return true; })(%s.shows)" % WIN)
        rig.settle(0.4)
        rig.type("font")
        rig.wait_probe(WIN + ".shows.query", "font", 5)
        rig.settle(0.6)
        got = {n: _box(rig, n) for n in ("settingsTitle", "tableCount", "settingsFinder")}
        assert all(got.values()) and _apart(got["tableCount"], got["settingsFinder"]) and _apart(got["settingsTitle"], got["tableCount"]), got
        _resize(rig, 700, 700)
        rig.wait_for(lambda: title() is None, 5, what="the title gone where the search leaves no room")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_the_menus_and_the_search_slide_out_of_their_keys(rig):
    """The menu key sends the menus and the tools out to its right, the
    magnifier the search box to its left; both in, neither is there, and
    the menus' shortcuts work all the same. A row taken puts the menus
    away. Ctrl+F brings the search out with the keyboard; Escape clears it,
    then puts it away; its cross does both. Too narrow for both, the menus
    stand in for the search, which keeps what was typed."""
    mark = rig.mark()
    query = WIN + ".shows.query"
    try:
        rect = _open(rig, "appearance", (1300, 800))
        key, glass = _box(rig, "settingsMenuKey"), _box(rig, "settingsFindKey")
        assert _box(rig, "settingsMenus") is None and _box(rig, "settingsFinder") is None
        rig.click(round(rect[0] + key[0] + key[2] / 2), round(rect[1] + key[1] + key[3] / 2))
        rig.settle(0.6)
        menus = _box(rig, "settingsMenus")
        assert menus and menus[0] >= key[0] + key[2] and menus[2] > 300 and menus[0] + menus[2] < glass[0], (key, menus, glass)
        assert _box(rig, "settingsUndo"), "no undo beside the menus"
        # a row of a menu: every setting in one table
        for text in ("View", "All settings"):
            top = "%s.zoomStage" % WIN if text == "View" else "%s.contentItem.Window.window.contentItem" % WIN
            at = rig.wait_for(lambda: rig.probe("root.spot(root.find(%s, 'text', %s, i => i.visible))" % (top, json.dumps(text))) if text == "View"
                              else rig.probe("(m => m ? root.spot(m) : null)((top => { const hits = []; const walk = i => { if (!i || !i.visible) return; if (i.text === 'All settings' && i.subMenu !== undefined) hits.push(i); for (const c of i.children) walk(c); }; walk(top); return hits[0] ?? null; })(%s))" % top), 5, what=text)
            rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
            rig.settle(0.3)
        rig.wait_probe(WIN + ".shows.all", True, 5)
        rig.wait_for(lambda: _box(rig, "settingsMenus") is None, 5, what="the menus put away once a row is taken")
        # in, their shortcuts work
        rig.key_until("alt+3", lambda: rig.probe("%s.shows.here?.id ?? ''" % WIN) == "bar", what="Alt+3")
        # the search
        rig.key_until("ctrl+f", lambda: _box(rig, "settingsFinder") is not None, what="Ctrl+F")
        rig.settle(0.5)
        field = _box(rig, "settingsFinder")
        assert field[0] + field[2] <= glass[0] and field[2] > 200, (field, glass)
        rig.type("scheme")
        rig.wait_probe(query, "scheme", 5)
        rig.key_until("Escape", lambda: rig.probe(query) == "", what="the search cleared by Escape")
        assert _box(rig, "settingsFinder"), "one Escape put the search away with something in it"
        rig.key_until("Escape", lambda: _box(rig, "settingsFinder") is None, what="the search put away")
        _press(rig, "settingsFindKey")
        rig.settle(0.4)
        rig.type("font")
        rig.wait_probe(query, "font", 5)
        _press(rig, "settingsSearchClear")
        rig.wait_for(lambda: _box(rig, "settingsFinder") is None, 5, what="the search put away by its cross")
        assert rig.probe(query) == ""
        _shut(rig)
        # no room for both
        _open(rig, "appearance", (520, 700))
        _press(rig, "settingsFindKey")
        rig.settle(0.4)
        rig.type("scheme")
        rig.wait_probe(query, "scheme", 5)
        _press(rig, "settingsMenuKey")
        rig.settle(0.5)
        assert _box(rig, "settingsFinder") is None and _box(rig, "settingsMenus")[2] > 150 and rig.probe(query) == "scheme"
        _press(rig, "settingsMenuKey")
        rig.settle(0.5)
        assert _box(rig, "settingsMenus") is None and _box(rig, "settingsFinder")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def _far(spec, w, h):
    """The points of an outline's polygon in a window of that size."""
    assert spec.startswith("poly:"), spec
    pts = []
    for p in spec[len("poly:"):].split(" nodraw")[0].split(","):
        x, y = p.split(" ")
        pts.append(tuple(a - float(v[1:]) if v.startswith("-") else float(v) for v, a in ((x, w), (y, h))))
    return pts


def check_the_outline_is_the_tablet_and_its_panels(rig):
    """With hyprshapes, floating: the window has clear room for both panels,
    so the tablet stays put as they slide; Hyprland is given the tablet with
    its bar and its chin, the grips, and the panels as far as they are out,
    as one polygon, with no border of the plugin's unless the darkroom has
    one; what is opaque is as large; a pinch is cut to it; and it is clear
    from the first, before Hyprland has listed it."""
    mark = rig.mark()
    try:
        rig.probe("Hypr.shapeLoaded = true")
        rig.ctl("shapes", "on", 0)
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rect, address = _afloat(rig)
        w, h = rig.probe("[%s.width, %s.height]" % (WIN, WIN))
        _out(rig, True)
        s = _trays(rig, 1, 1)
        x, y, pw, ph = s["plate"]
        rise = s["rise"]
        assert rig.probe(WIN + ".color.a") == 0
        spec = rig.probe(WIN + ".shape.spec")
        assert spec.endswith(" nodraw"), spec
        pts = _far(spec, w, h)
        boxes = [_box(rig, n) for n in ("settingsTabTray", "settingsInfoTray")]
        assert len(pts) == 44, pts
        assert abs(min(p[0] for p in pts) - boxes[0][0]) < 0.1 and abs(max(p[0] for p in pts) - boxes[1][0] - boxes[1][2]) < 0.1, (pts, boxes)
        assert abs(min(p[1] for p in pts) - y + rise) < 0.1 and abs(max(p[1] for p in pts) - y - ph - rise) < 0.1, (pts, s)
        sent = lambda: [e for e in json.loads(rig.ctl("evals")) if 'hl.plugin.hyprshapes.set("address:%s"' % address in e]
        rig.wait_for(lambda: sent() and spec in sent()[-1], 5, what="the outline sent")
        # in: the tablet and its grips, where it was, and one word of it
        n = len(sent())
        rig.probe("(%s.shows.panels(), true)" % WIN)
        s2 = _trays(rig, 0, 0)
        assert s2["plate"] == s["plate"], (s, s2)
        rig.wait_for(lambda: len(_far(rig.probe(WIN + ".shape.spec"), w, h)) == 36, 5, what="the outline with the panels in")
        pts = _far(rig.probe(WIN + ".shape.spec"), w, h)
        grip = s["grip"]
        assert abs(min(p[0] for p in pts) - x + grip) < 0.1 and abs(max(p[0] for p in pts) - x - pw - grip) < 0.1, (pts, s2)
        tl, tr, br, bl = rig.probe("(p => [p.tl, p.tr, p.br, p.bl])(%s.shapePlate)" % WIN)
        for want in ((x, y + tl), (x + tl, y), (x + pw - tr, y), (x + pw, y + tr), (x + pw, y + ph - br), (x + pw - br, y + ph), (x + bl, y + ph), (x, y + ph - bl)):
            assert any(abs(p[0] - want[0]) < 0.1 and abs(p[1] - want[1]) < 0.1 for p in pts), (want, pts)
        # the bar over it and the chin under it, in the middle, the chin
        # wider than the key
        key = _box(rig, "settingsPanelsKey")
        for level, least in ((y - rise, 200), (y + ph + rise, key[2])):
            ends = sorted(p[0] for p in pts if abs(p[1] - level) < 0.1)
            assert len(ends) == 2 and ends[1] - ends[0] > least and abs(sum(ends) / 2 - x - pw / 2) < 0.1, (level, ends)
        # what the window tells Hyprland is not clear takes in all of it
        seen = rig.probe("%s.shape.boxes.map(b => [b.x, b.y, b.width, b.height])" % WIN)
        assert len(seen) == 4 and abs(min(b[1] for b in seen) - y + rise) < 0.1 and abs(max(b[1] + b[3] for b in seen) - y - ph - rise) < 0.1, seen
        rig.wait_for(lambda: len(sent()) > n, 5, what="the tablet's outline sent")
        rig.settle(0.4)
        assert len(sent()) == n + 1, "sent %d times for one slide" % (len(sent()) - n)
        # the darkroom's border is this window's too
        rig.probe("Config.windows.shapes.darkroomBorder = true")
        rig.wait_for(lambda: not rig.probe(WIN + ".shape.spec").endswith("nodraw"), 5, what="an outline with a border")
        rig.probe("Config.windows.shapes.darkroomBorder = false")
        # magnified, the picture is cut to the outline
        assert rig.probe("%s.lens.outline.length" % WIN) == 36
        rig.probe("(%s.lens.by(1.5, Qt.point(500, 300)), true)" % WIN)
        rig.settle(0.3)
        assert rig.probe("[%s.lens.power, %s.lens.port.x, %s.shape.spec.split(',').length]" % (WIN, WIN, WIN)) == [1.5, 0, 36]
        _keep(rig, "settings-pinch-shaped")
        rig.probe("(%s.lens.reset(), true)" % WIN)
        # taken as a tile the tablet fills it, and gives the panels its room
        rig.ctl("float", address, "off")
        rig.wait_for(lambda: abs(_state(rig)["plate"][2] - (w - 2 * s["margin"] - 2 * grip)) <= 1, 5, what="the tablet as wide as its tile")
        rig.ctl("float", address, "on")
        rig.wait_for(lambda: _state(rig)["plate"] == s["plate"], 5, what="the tablet as it was, afloat")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ctl("shapes", "off")
        _shut(rig)
        rig.probe("Hypr.shapeLoaded = false")


def check_it_opens_with_room_for_its_panels(rig):
    """settings.size is the tablet's share of the screen, and the panels have
    their room beside it; a size kept that is too narrow for the window as
    it is now (one from before it had panels) is not used; and with the
    plugin it is laid out for its panels and clear from its first picture,
    before Hyprland lists it."""
    try:
        rig.ctl("shapes", "on", 0)
        rig.probe("Hypr.shapeLoaded = true")
        screen = rig.probe("[Quickshell.screens[0].width, Quickshell.screens[0].height]")
        share = rig.probe("Config.settings.size") ** 0.5
        for kept in ((0, 0), (900, 562)):
            rig.probe("Hypr.shapeLoaded = true")
            rect = _open(rig, "bar", kept)
            s = _state(rig)
            if kept == (0, 0):
                # (not listed by the fake Hyprland yet, in the first check of a rig)
                assert rig.probe("%s.seeThrough && %s.shape.afloat && %s.color.a === 0" % (WIN, WIN, WIN)) is True
            assert abs(s["plate"][2] - screen[0] * share) <= 1 and abs(s["plate"][3] - screen[1] * share) <= 1, (kept, s, rect)
            assert s["both"] and s["left"] == s["right"] == 0, s
            assert abs(s["plate"][0] - (rect[2] - s["plate"][0] - s["plate"][2])) <= 1, "the plate is not in the middle of its window: %s, %s" % (s, rect)
            _shut(rig)
    finally:
        rig.ctl("shapes", "off")
        rig.probe("Hypr.shapeLoaded = false")
        rig.probe("Windows.forget('')")


def check_the_details_fit_the_lowest_window(rig):
    """At the least height the window goes to, with the plugin and at text
    scale 1 and 1.2, the file's tree on the right panel ends over the line
    that says how much is off its default, and that is inside the panel."""
    try:
        rig.ctl("shapes", "on", 0)
        rig.probe("Hypr.shapeLoaded = true")
        for scale in (1, 1.2):
            rect = _open(rig, "bar", (1500, 200), scale)
            _out(rig, True)
            _trays(rig, 1, 1)
            assert rect[3] == rig.probe(WIN + ".minimumSize.height"), rect
            tray, tree, tally = (_box(rig, n) for n in ("settingsInfoTray", "settingsTree", "settingsTally"))
            assert tree[3] >= 30 * scale, tree
            assert tree[1] + tree[3] <= tally[1], (scale, tree, tally)
            assert tally[1] + tally[3] < tray[1] + tray[3], (scale, tally, tray)
            _keep(rig, "settings-lowest-%s" % scale)
            _shut(rig)
    finally:
        rig.ctl("shapes", "off")
        rig.probe("Hypr.shapeLoaded = false")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.probe("Windows.forget('')")


def _setting(rig, key):
    """The box of a setting's row on the page, in the window."""
    return rig.probe("(r => { if (!r) return null; const p = r.mapToItem(null, 0, 0); return [p.x, p.y, r.width, r.height]; })(%s.shows.rows[%s])" % (WIN, json.dumps(key)))


def _beside(rig, key, rect):
    """A place on a setting's row that is no part of its control: over its
    name, on the screen."""
    box = _setting(rig, key)
    return round(rect[0] + box[0] + 40), round(rect[1] + box[1] + box[3] / 2)


def _read(rig):
    """[what the details are of, what they are held on]"""
    return rig.probe("[%s.shows.shownField?.k ?? '', %s.shows.heldKey]" % (WIN, WIN))


def check_the_details_wait_for_the_pointer(rig):
    """The details stay on the setting last pointed at while the pointer
    goes to the keys under them, over other settings on its way, and the
    keys work. A click on a row beside its control holds them there (the
    row and the panel say so) until it is clicked again, another is, or
    Escape or the tag by their title lets go, and none of it shuts the
    window; the row's own control still works. With the details put away a
    row holds nothing. As both panels are out, and in a narrow window with
    the details alone."""
    mark = rig.mark()
    a, b, c = "bar.clickToOpen", "bar.side", "bar.width"
    held = lambda key: rig.probe("root.find(%s.shows.rows[%s], 'objectName', 'fieldHeld') !== null" % (WIN, json.dumps(key)))
    reset = "root.find(%s, 'text', 'Reset to default')" % _item("settingsInfoTray")
    try:
        for size, scale, outs in (((1500, 900), 1, 1), ((1000, 900), 1.35, 2)):
            rect = _open(rig, "bar", size, scale)
            for _ in range(outs):
                _press(rig, "settingsPanelsKey")
            rig.wait_probe(WIN + ".shapeTrays[1].slid", 1, 5)
            rig.wait_probe("%s.shapeTrays[0].slid" % WIN, 1 if outs == 1 else 0, 5)
            at = {k: _beside(rig, k, rect) for k in (a, b, c)}
            rig.probe("(%s.shows.rows[%s].store.set(%s, true), true)" % (WIN, json.dumps(a), json.dumps(a)))
            rig.wait_probe("Config.bar.clickToOpen", True, 5)
            # pointed at, left, and its key pressed
            rig.move(*at[c])
            rig.wait_for(lambda: _read(rig) == [c, ""], 5, what="the details of %s" % c)
            rig.move(*at[a])
            rig.wait_for(lambda: _read(rig) == [a, ""], 5, what="the details of %s" % a)
            key = rig.probe("root.spot(%s)" % reset)
            to = round(rect[0] + key[0]), round(rect[1] + key[1])
            rig.pointer.glide(*at[b], steps=2, pause=0.005)
            rig.pointer.glide(*to, steps=4, pause=0.005)
            rig.settle(0.4)
            assert _read(rig) == [a, ""], (size, _read(rig))
            rig.click(*to)
            rig.wait_probe("Config.bar.clickToOpen", False, 5)
            # held, whatever is pointed at
            rig.click(*at[a])
            rig.wait_for(lambda: _read(rig) == [a, a], 5, what="the details held")
            rig.move(*at[c])
            rig.settle(0.5)
            assert _read(rig) == [a, a] and held(a) and not held(c) and _box(rig, "settingsLetGo"), (_read(rig), held(a), held(c))
            _keep(rig, "settings-held-%d" % size[0])
            # (a long description's keys can be scrolled to)
            view = _item("settingsDetails")
            if size[0] == 1000:
                keys = "%s.shows.shownFields().sort((a, b) => b.tip.length - a.tip.length)[0].k" % WIN
                rig.probe("(%s.shows.heldKey = %s, true)" % (WIN, keys))
                rig.settle(0.3)
                assert rig.probe("(v => v.contentHeight > v.height)(%s)" % view), "nothing to scroll"
                rig.move(to[0], to[1] - 60)
                rig.wheel(8)
                rig.wait_probe("(v => Math.abs(v.contentY - (v.contentHeight - v.height)) < 1)(%s)" % view, True, 5)
                _keep(rig, "settings-held-long")
                rig.probe("(%s.shows.heldKey = %s, true)" % (WIN, json.dumps(a)))
                rig.wait_probe(view + ".contentY", 0, 5)
            # its control is its control
            on = rig.probe("root.spot(root.find(%s.shows.rows[%s], 'checked', false))" % (WIN, json.dumps(a)))
            rig.click(round(rect[0] + on[0]), round(rect[1] + on[1]))
            rig.wait_probe("Config.bar.clickToOpen", True, 5)
            assert _read(rig) == [a, a], _read(rig)
            # let go: another clicked, itself again, Escape, the tag
            rig.click(*at[b])
            rig.wait_for(lambda: _read(rig) == [b, b], 5, what="the other one held")
            rig.click(*at[b])
            rig.wait_for(lambda: _read(rig) == [b, ""], 5, what="let go by a second click")
            rig.click(*at[c])
            rig.wait_for(lambda: _read(rig) == [c, c], 5, what="held again")
            rig.key_until("Escape", lambda: _read(rig) == [c, ""], what="let go by Escape")
            rig.click(*at[c])
            rig.wait_for(lambda: _read(rig) == [c, c], 5, what="held once more")
            _press(rig, "settingsLetGo")
            rig.wait_for(lambda: _read(rig) == [c, ""], 5, what="let go by the tag")
            assert _box(rig, "settingsLetGo") is None and rig.probe(TOP + " !== null")
            # put away, nothing is held, and a row takes no click
            rig.click(*at[c])
            rig.wait_for(lambda: _read(rig) == [c, c], 5, what="held at last")
            _press(rig, "settingsPanelsKey")
            rig.wait_probe(WIN + ".shapeTrays[1].slid", 0, 5)
            rig.click(*_beside(rig, c, rect))
            rig.settle(0.3)
            assert _read(rig)[1] == "", _read(rig)
            _shut(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}, "bar": {"clickToOpen": False}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def check_the_group_under_the_pointer_is_lit(rig):
    """Each bordered group of settings lights its frame while the pointer
    is in it, on its name, its margins and its controls alike, and only
    that one; out of the page none is lit. The same in a page that is
    another window's pane."""
    mark = rig.mark()
    groups = """(top => { const all = []; const walk = i => { if (!i.visible) return; if (i.title !== undefined && i.over !== undefined && i.label) all.push(i);
        for (const c of i.children) walk(c); }; walk(top); return all; })(%s)""" % TOP
    lit = groups + ".filter(g => (root.find(g, 'objectName', 'groupEdge')?.opacity ?? 0) === 1).map(g => g.title)"
    boxes = groups + ".map(g => { const p = g.mapToItem(null, 0, 0); return [g.title, p.x, p.y, g.width, g.height]; })"
    try:
        for section, scale in (("common", 1.35), ("nixos", 1)):
            rect = _open(rig, section, (1300, 900), scale)
            foot = rect[1] + _box(rig, "settingsFoot")[1]
            got = [b for b in rig.probe(boxes) if rect[1] + b[2] + 30 < foot]
            assert len(got) > 1, (section, got)
            rig.move(*REST)
            rig.wait_probe(lit, [], 5)
            for title, x, y, w, h in got[:2]:
                low = min(rect[1] + y + h, foot) - rect[1] - y
                for dx, dy in ((30, 6), (5, low / 2), (w / 2, low / 2), (w - 6, low - 8)):
                    rig.move(round(rect[0] + x + dx), round(rect[1] + y + dy))
                    rig.wait_probe(lit, [title], 5)
            _keep(rig, "settings-group-lit-" + section)
            rig.move(round(rect[0] + rect[2] / 2), round(foot + 10))
            rig.wait_probe(lit, [], 5)
            _shut(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def check_table_tools_reflow(rig):
    """"Only what is off its default" and the filter beside it stand clear
    of the title and of each other, and inside the window, from a wide
    window to the narrowest, at text scale 1 and 1.2: side by side under
    the title where there is room, else a row each."""
    mark = rig.mark()
    rows = set()
    try:
        for scale in (1, 1.2):
            for size in ((1500, 900), (980, 760), (820, 700), (620, 620)):
                rect = _open(rig, "all", size, scale)
                what = "%s (given %s) at text scale %s" % (size, rect[2:], scale)
                rig.wait_for(lambda: _box(rig, "tableChangedOnly"), 5, what="the table's tick")
                if size[0] == 620:
                    # (the narrowest: a panel out beside it)
                    rig.probe("(%s.shows.panels(), true)" % WIN)
                else:
                    _out(rig, True)
                rig.settle(0.3)
                got = {n: _box(rig, n) for n in ("tableCount", "tableChangedOnly", "tableFilter")}
                assert all(got.values()), (what, got)
                # (the words as they are, not the room the tick was given)
                need = rig.probe(_item("tableChangedOnly") + ".implicitWidth")
                assert got["tableChangedOnly"][2] >= need - 0.5, "%s: the tick's words are cut: %s of %s" % (what, got["tableChangedOnly"], need)
                assert got["tableFilter"][2] >= 100, (what, got)
                names = list(got)
                for i, a in enumerate(names):
                    for b in names[i + 1:]:
                        assert _apart(got[a], got[b]), "%s: %s lies over %s: %s" % (what, a, b, got)
                for n, b in got.items():
                    assert b[0] >= 0 and b[0] + b[2] <= rect[2] + 0.5, "%s: %s runs out of the window: %s" % (what, n, b)
                assert got["tableChangedOnly"][1] >= got["tableCount"][1] + got["tableCount"][3], (what, got)
                rows.add(got["tableFilter"][1] >= got["tableChangedOnly"][1] + got["tableChangedOnly"][3])
                _keep(rig, "settings-all-%dx%d-%s" % (size[0], size[1], scale))
                _shut(rig)
        assert rows == {True, False}, "never both side by side and a row each: %s" % rows
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def check_tip_stays_while_the_pointer_rests(rig):
    """A tip over a setting's name is still up long after it came (it used
    to go after 12 s), and goes as the pointer leaves."""
    # (a popup is no child of the item it is over: looked for in `data`,
    # which some items will not hand out)
    tip = """(top => { let hit = ''; const walk = i => { let l = []; try { l = Array.from(i.data ?? []); } catch (e) {}
        for (const d of l) { if (!d) continue; if (String(d).startsWith('SetTip')) { if (d.opened) hit = d.text; } else walk(d); } };
        walk(top); return hit; })(%s)""" % TOP
    try:
        x, y = _open(rig, "sounds", (1300, 800))[:2]
        at = rig.wait_for(lambda: rig.spot("text", "Horn", top=TOP), 10, what="the Horn setting")
        rig.click(x + 500, y + 60)
        rig.move(round(x + at[0]) - 1, round(y + at[1]))
        rig.move(round(x + at[0]), round(y + at[1]))
        rig.wait_for(lambda: "sounds.horn" in rig.probe(tip), 5, what="the tip")
        time.sleep(14)
        assert "sounds.horn" in rig.probe(tip), "the tip went with the pointer still there"
        _keep(rig, "settings-tip")
        rig.move(*REST)
        rig.wait_probe(tip, "", 5)
    finally:
        _shut(rig)


# ---- Your sounds -------------------------------------------------------------

ROWS = _item("soundRows")
PAGE = ROWS + ".parent.parent"


def _row(name):
    return _item("sound-" + name, ROWS)


def _sounds(rig, size, scale=1):
    _open(rig, "sounds", size, scale)
    at = rig.wait_for(lambda: rig.spot("text", "Your sounds", top=TOP), 10, what="the page's tab")
    x, y = _rect(rig)[:2]
    rig.click(round(x + at[0]), round(y + at[1]))
    rig.wait_for(lambda: rig.probe(ROWS + ".count") > 80, 10, what="the sounds")


def _find(rig, name):
    """The row brought to the top by the page's search."""
    rig.probe("(f => { f.text = %s; return true; })(%s)" % (json.dumps(name), _item("soundFind")))
    rig.wait_for(lambda: _box(rig, "soundFile", _row(name)), 5, what="the row of " + name)
    rig.settle(0.3)


def _type(rig, text):
    """The box typed over, and Enter: in one run of keys, since the window
    has no keyboard between two, which is the box left."""
    rig.settle(0.3)
    rig._wtype(["-s", "100", "-M", "ctrl", "-s", "25", "-k", "a", "-s", "25", "-m", "ctrl", "-s", "50", "-d", "15", text, "-s", "80", "-k", "Return"])


def _says(rig, name):
    return rig.probe("(i => i ? i.text : '')(%s)" % _item("soundSays", _row(name)))


def check_your_sounds_changes_either(rig):
    """Every sound is listed with the file it plays; the file typed, a file
    given to another sound by changing the key, and DEFAULT, each asked
    about first with what it will do (what it replaces, what else plays
    the file), nothing written until CHANGE IT, one undo each; one of the
    shell's own files stands for another sound by its name alone."""
    mark = rig.mark()
    src = os.path.join(rig.home, "horn.wav")
    shutil.copy(os.path.join(REPO, "assets", "sounds", "bell.wav"), src)
    own = "Config.sounds.own"
    try:
        _sounds(rig, (1300, 800))
        want = sorted(rig.probe("Sounds.played"))
        listed = rig.probe(PAGE + ".names.map(n => [n, %s.playing(n)])" % PAGE)
        assert {n: f for n, f in listed if f} == {n: n + ".wav" for n in want}, listed
        assert sorted(n for n, f in listed if not f) == sorted(rig.probe("Sounds.optional"))
        _keep(rig, "sounds-list")

        # the file, typed: asked, and nothing changed yet
        _find(rig, "ack")
        _press(rig, "soundFile", _row("ack"))
        rig.wait_probe(PAGE + ".editing?.what ?? ''", "file")
        _type(rig, "~/horn.wav")
        rig.wait_probe(PAGE + ".asking?.to ?? ''", "~/horn.wav")
        rig.settle(0.3)
        assert _says(rig, "ack") == "ack will play ~/horn.wav, in place of ack.wav."
        assert rig.probe(own) == {}, "changed before it was agreed to"
        _keep(rig, "sounds-sure")
        _press(rig, "soundLeave", _row("ack"))
        rig.wait_probe(PAGE + ".asking", None)
        assert rig.probe(own) == {} and rig.probe(PAGE + ".playing('ack')") == "ack.wav"
        rig.probe("(%s.ask('ack', 'file', '~/horn.wav'), true)" % PAGE)
        _press(rig, "soundDo", _row("ack"))
        rig.wait_probe(own, {"ack": "~/horn.wav"}, 10)
        rig.wait_probe("Sounds.standing('ack')", "own", 20)

        # one of the shell's own, by its name, which other sounds play
        _find(rig, "bell")
        rig.probe("(%s.ask('bell', 'file', 'alarm'), true)" % PAGE)
        rig.settle(0.3)
        assert _says(rig, "bell") == "bell will play alarm.wav, in place of bell.wav. alarm plays alarm.wav too: they will sound the same.", _says(rig, "bell")
        _press(rig, "soundDo", _row("bell"))
        rig.wait_probe(own, {"ack": "~/horn.wav", "bell": "alarm.wav"}, 10)
        rig.wait_probe("Sounds.standing('bell')", "own", 20)
        made = os.path.join(rig.state_dir, "sounds-own", "bell.wav.from")
        with open(made) as f:
            assert f.read().endswith("/assets/sounds/alarm.wav")

        # the key: ack's file goes to toast-warn, ack back to its own
        _find(rig, "ack")
        _press(rig, "soundKey", _row("ack"))
        rig.wait_probe(PAGE + ".editing?.what ?? ''", "key")
        _type(rig, "toast-warn")
        rig.wait_probe(PAGE + ".asking?.to ?? ''", "toast-warn")
        rig.settle(0.3)
        assert _says(rig, "ack") == "toast-warn will play ~/horn.wav, in place of toast-warn.wav. ack goes back to ack.wav.", _says(rig, "ack")
        _press(rig, "soundDo", _row("ack"))
        rig.wait_probe(own, {"toast-warn": "~/horn.wav", "bell": "alarm.wav"}, 10)
        # one step for undo
        rig.probe("(%s.store.undo(), true)" % PAGE)
        rig.wait_probe(own, {"ack": "~/horn.wav", "bell": "alarm.wav"}, 10)
        # the shell's own file given on: both play it, and it says so
        assert rig.probe("%s.consequence({name: 'scram', what: 'key', to: 'timer'})" % PAGE) == "timer will play scram.wav, in place of timer.wav. scram goes on playing it too."

        # what can't be is said, with no key to do it
        for name, what, to in (("ack", "file", "klaxon.ogg"), ("ack", "key", "nonesuch")):
            rig.probe("(%s.ask(%s, %s, %s), true)" % (PAGE, json.dumps(name), json.dumps(what), json.dumps(to)))
            rig.settle(0.2)
            assert "no sound" in _says(rig, "ack") and to in _says(rig, "ack"), _says(rig, "ack")
            assert _box(rig, "soundDo", _row("ack")) is None

        # DEFAULT: asked as well
        _press(rig, "soundDefault", _row("ack"))
        rig.wait_probe(PAGE + ".asking?.to ?? 'none'", "")
        rig.settle(0.2)
        assert _says(rig, "ack") == "ack will play ack.wav, in place of ~/horn.wav."
        _press(rig, "soundDo", _row("ack"))
        rig.wait_probe(own, {"bell": "alarm.wav"}, 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
        conf = rig.read_config()
        conf.setdefault("sounds", {})["own"] = {}
        with open(rig.config_path + ".tmp", "w") as f:
            json.dump(conf, f, indent=4)
        os.replace(rig.config_path + ".tmp", rig.config_path)
        rig.wait_probe(own, {}, 10)


# ---- Panel sounds ------------------------------------------------------------

EDITOR = "root.find(%s, 'keyLabel', 'Sound')" % TOP
TABLE = _item("mapTable", EDITOR)
# the table's rows on show, top to bottom: [[sound, file], ...]
SHOWN = """(t => { const by = {}; for (const c of t.contentItem.children) if (c.given !== undefined && c.visible) (by[c.row] = by[c.row] ?? ['', ''])[c.column] = c.children[1].text;
    return Object.keys(by).map(Number).sort((a, b) => a - b).map(r => by[r]); })(%s)""" % TABLE


def check_panel_sounds_lists_every_sound(rig):
    """The table of sounds with files of your own has every sound the shell
    plays, one with none chosen showing the file it plays all the same; a
    name typed finds its row; SET gives it a file and the bin its usual one
    back, the table staying where it is; a name that is no sound is not
    taken, nor its usual file as a choice."""
    mark = rig.mark()
    own = "Config.sounds.own"
    try:
        _open(rig, "sounds", (1300, 900))
        rig.wait_probe(EDITOR + " !== null", True, 10)
        names = rig.probe("Sounds.names")
        assert rig.probe(EDITOR + ".keys") == names and rig.probe(TABLE + ".rows") == len(names) > 90, names
        seen = rig.wait_for(lambda: rig.probe(SHOWN), 5, what="the table's rows")
        assert len(seen) >= 8 and [s[0] for s in seen] == names[:len(seen)], seen
        optional = rig.probe("Sounds.optional")
        assert all(f == ("none: a shared sound plays" if n in optional else n + ".wav") for n, f in seen), seen
        _keep(rig, "sounds-panel")

        _press(rig, "mapKey", EDITOR)
        rig._wtype(["-s", "300", "-d", "15", "toast-w", "-s", "300"])
        rig.wait_for(lambda: "toast-warn" in [s[0] for s in rig.probe(SHOWN)], 5, what="the row of toast-warn")
        assert rig.probe(_item("mapSet", EDITOR) + ".enabled") is False, "a name that is no sound can be set"
        rig._wtype(["-d", "15", "arn", "-s", "300"])
        rig.wait_probe(_item("mapValue", EDITOR) + ".text", "toast-warn.wav", 5)
        assert rig.probe(_item("mapDrop", EDITOR) + ".enabled") is False
        at = rig.probe(TABLE + ".contentY")
        assert at > 0

        # its usual file is no choice; another is
        rig.probe("(%s.put('toast-warn', 'toast-warn.wav'), %s.put('nonesuch', 'bell.wav'), true)" % (EDITOR, EDITOR))
        rig.settle(0.8)
        assert rig.probe(own) == {}, rig.probe(own)
        rig.probe("(f => { f.text = 'bell.wav'; return true; })(%s)" % _item("mapValue", EDITOR))
        _press(rig, "mapSet", EDITOR)
        rig.wait_probe(own, {"toast-warn": "bell.wav"}, 10)
        rig.wait_for(lambda: ["toast-warn", "bell.wav"] in rig.probe(SHOWN), 5, what="the file in its row")
        assert rig.probe(TABLE + ".contentY") == at, "the table went from %s to %s" % (at, rig.probe(TABLE + ".contentY"))
        rig.wait_probe("Sounds.standing('toast-warn')", "own", 20)
        _keep(rig, "sounds-panel-set")
        _press(rig, "mapDrop", EDITOR)
        rig.wait_probe(own, {}, 10)
        rig.wait_for(lambda: ["toast-warn", "toast-warn.wav"] in rig.probe(SHOWN), 5, what="its usual file back")
        assert rig.probe(TABLE + ".contentY") == at, "the table went from %s to %s" % (at, rig.probe(TABLE + ".contentY"))
        # stepped to with the arrows, a row comes into view
        for row in (40, 7, len(names) - 1):
            rig.probe("(e => { e.pick(%d); return true; })(%s)" % (row, EDITOR))
            rig.wait_for(lambda: names[row] in [s[0] for s in rig.probe(SHOWN)], 5, what="row %d in view" % row)

        # a map with no list of names to go by has only the rows it has
        rig.probe("((e, t) => { t.contentY = 0; e.names = []; e.map = {a: '1', b: '2'}; return true; })(%s, %s)" % (EDITOR, TABLE))
        rig.wait_probe(SHOWN, [["a", "1"], ["b", "2"]], 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_muted_sounds_are_picked_from_a_list(rig):
    """The muted list offers every sound and the starts several share
    (toast-…); typed, the box finds one, Enter adds it and clears the box,
    and a start of no more than that is taken as it is."""
    muted = "Config.sounds.muted"
    box = _item("listOffered")
    try:
        _open(rig, "sounds", (1300, 900))
        rig.wait_probe(box + " !== null", True, 10)
        rows = rig.probe(box + ".rows.map(r => r.v)")
        names = rig.probe("Sounds.names")
        assert set(names) < set(rows) and {"toast-", "geiger-"} < set(rows) - set(names), rows
        assert "osk-" not in rows, "a start only one sound has is offered"
        _press(rig, "listOffered")
        rig._wtype(["-s", "300", "-d", "30", "toast", "-s", "200", "-k", "Return", "-s", "300"])
        rig.wait_probe(muted, ["toast-"], 10)
        assert rig.probe(box + ".editText") == "" and "toast-" not in rig.probe(box + ".rows.map(r => r.v)")
        assert rig.probe("['toast-error', 'toast-ok', 'tick'].map(n => Sounds.allowed(n))") == [False, False, True]
        rig._wtype(["-d", "30", "tick", "-s", "200", "-k", "Return", "-s", "300"])
        rig.wait_probe(muted, ["toast-", "tick"], 10)
        _keep(rig, "sounds-muted")
        # picked with the pointer, then ADD
        rig.probe("(b => { b.activated(b.rows.findIndex(r => r.v === 'bell')); return true; })(%s)" % box)
        _press(rig, "listAdd")
        rig.wait_probe(muted, ["toast-", "tick", "bell"], 10)
    finally:
        _shut(rig)
        rig.write_config({"sounds": {"muted": []}})
        rig.wait_probe(muted, [], 10)


def check_your_sounds_fits_a_narrow_window(rig):
    """At a small window and at text scale 1.2 a row's boxes and keys stay
    in the list, clear of each other (the file under the key where they do
    not fit side by side), and so does the question."""
    try:
        for size, scale in (((1500, 900), 1), ((720, 640), 1), ((720, 640), 1.2)):
            _sounds(rig, size, scale)
            what = "%s at text scale %s" % (size, scale)
            _find(rig, "toast-error")
            rig.probe("(%s.ask('toast-error', 'file', '~/Music/a folder with a long name/another one/a sound file with a long name.ogg'), true)" % PAGE)
            rig.settle(0.4)
            row = _row("toast-error")
            names = ["soundPlay", "soundKey", "soundFile", "soundBrowse", "soundDefault", "soundSure"]
            got = {n: _box(rig, n, row) for n in names}
            assert all(got.values()), (what, got)
            whole = _box(rig, "sound-toast-error")
            for i, a in enumerate(names):
                b = got[a]
                assert b[0] >= whole[0] and b[0] + b[2] <= whole[0] + whole[2] and b[1] + b[3] <= whole[1] + whole[3], "%s: %s runs out of its row: %s" % (what, a, got)
                for c in names[i + 1:]:
                    assert _apart(b, got[c]), "%s: %s lies over %s: %s" % (what, a, c, got)
            assert got["soundFile"][2] >= 150 * scale and got["soundKey"][2] >= 120 * scale, (what, got)
            _keep(rig, "sounds-%dx%d-%s" % (size[0], size[1], scale))
            # asked about a row at the foot of the list: its question comes
            # into view
            rig.probe("(%s.asking = null, true)" % PAGE)
            rig.probe("(f => { f.text = ''; return true; })(%s)" % _item("soundFind"))
            rig.wait_for(lambda: rig.probe(ROWS + ".count") > 80, 5, what="every sound again")
            rig.settle(0.3)
            down = "((l, d) => l.itemAtIndex(l.indexAt(5, l.contentY + l.height - d)).name)(%s, 12)" % ROWS
            last = rig.probe(down)
            rig.probe("(%s.ask(%s, 'file', '~/horn.wav'), true)" % (PAGE, json.dumps(last)))
            rig.settle(0.4)
            sure, seen = _box(rig, "soundSure", _row(last)), _box(rig, "soundRows")
            assert sure[1] + sure[3] <= seen[1] + seen[3] + 1, "%s: the question of %s is out of view: %s in %s" % (what, last, sure, seen)
            _shut(rig)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def check_a_right_click_in_a_field_is_the_fields(rig):
    """A right click in a setting's text field brings up the field's menu
    and is not the row's: the details are not held on it, nor its value
    put back."""
    rect = _open(rig, "editor", (1500, 900))
    try:
        field = """(rows => { for (const k of Object.keys(rows)) {
            const v = root.find(rows[k], 'objectName', 'vimField');
            if (v && v.visible && v.width > 80 && v.mapToItem(null, 0, 0).y < 700 && v.mapToItem(null, 0, 0).y > 100) return v;
        } return null; })(%s.shows.rows)""" % WIN
        at = rig.wait_for(lambda: rig.probe("root.spot(%s)" % field), 5, what="a text field among the settings")
        before = rig.read_config()
        rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]), button="right")
        rig.wait_probe("(%s).fieldMenu.up" % field, True, 4)
        rig.settle(0.3)
        assert rig.probe(WIN + ".shows.heldKey") == "", "the row was held by a click in its field"
        _keep(rig, "settings-field-menu")
        rig.key("Escape")
        rig.wait_probe("(%s).fieldMenu.up" % field, False, 4)
        assert rig.probe(TOP + " !== null") and rig.read_config() == before
    finally:
        _shut(rig)


def check_the_keys_go_with_the_pointer(rig):
    """Between the outline's tree and what is beside it the keys go with
    the pointer, with no click, and the part that has them is lit: the
    table of everything, whose arrows walk it, or the pages, which only
    take them off the tree. A line to filter by lets them go; a setting
    half typed keeps them, and is not taken as it stands."""
    import subprocess
    from rig import tool
    mark = rig.mark()
    tree, table = _item("settingsTree"), _item("settingsTable")
    # (an edge that is out is not found: root.find passes over what is not on show)
    state = "[%s.hasKeys, %s?.hasKeys ?? false, %s?.on ?? false, %s?.on ?? false]" % (tree, table, _item("treeEdge"), _item("tableEdge"))
    # (a keyboard that stays: wtype's goes as it ends, and nothing in the
    # window has the keys then)
    held = subprocess.Popen([tool("wtype"), "-s", "170000"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def to(rect, name, at=(0.5, 0.5)):
        x, y, w, h = rig.wait_for(lambda: _box(rig, name), 5, what=name)
        x, y = round(rect[0] + x + w * at[0]), round(rect[1] + y + h * at[1])
        rig.move(x - 5, y)
        rig.move(x, y)

    try:
        rect = _open(rig, "all", (1500, 900), 1.35)
        _out(rig, True)
        _trays(rig, 1, 1)
        rig.settle(0.4)
        rig.move(*REST)
        # the table, and its arrows
        to(rect, "settingsTable")
        rig.wait_probe(state, [False, True, False, True], 5)
        rig.key_until("Down", lambda: rig.probe(table + ".current") == 0, what="the table's first row, by its arrow")
        # the tree, and its arrows
        to(rect, "settingsTree")
        rig.wait_probe(state, [True, False, True, False], 5)
        row = "root.find(%s, 'keyNavigationEnabled', true).currentIndex" % tree
        was = rig.probe(row)
        rig.key_until("Down", lambda: rig.probe(row) == was + 1, what="the tree's next row, by its arrow")
        assert rig.probe(table + ".current") == 0
        # the line to filter by has them by a click, and lets them go
        _press(rig, "tableFilter")
        rig.wait_probe(_item("tableFilter") + ".activeFocus", True, 5)
        rig.type("bar")
        to(rect, "settingsTable")
        rig.wait_probe(state, [False, True, False, True], 5)
        assert rig.probe(_item("tableFilter") + ".text") == "bar"
        _shut(rig)

        # the pages take them off the tree, and no more
        rect = _open(rig, "editor", (1500, 900), 1.35)
        _out(rig, True)
        _trays(rig, 1, 1)
        rig.settle(0.4)
        rig.move(*REST)
        to(rect, "settingsTree")
        rig.wait_probe(state, [True, False, True, False], 5)
        vim = """(rows => { for (const k of Object.keys(rows)) {
            const v = root.find(rows[k], 'objectName', 'vimField');
            if (v && v.visible && v.width > 80 && v.mapToItem(null, 0, 0).y < 700 && v.mapToItem(null, 0, 0).y > 100) return v;
        } return null; })(%s.shows.rows)""" % WIN
        at = rig.wait_for(lambda: rig.probe("root.spot(%s)" % vim), 5, what="a text field among the settings")
        at = round(rect[0] + at[0]), round(rect[1] + at[1])
        rig.move(at[0] - 5, at[1])
        rig.move(*at)
        rig.wait_probe(state, [False, False, False, False], 5)
        # a setting half typed keeps them, and is not taken as it stands
        field = "(%s).parent" % vim
        before = rig.read_config()
        rig.click(*at)
        rig.wait_probe(field + ".activeFocus", True, 5)
        rig.type("zz")
        rig.wait_for(lambda: rig.probe(field + ".text").endswith("zz"), 5, what="the field typed in")
        to(rect, "settingsTree")
        rig.settle(0.5)
        assert rig.probe(state) == [False, False, False, False] and rig.probe(field + ".activeFocus") is True, rig.probe(state)
        assert rig.read_config() == before, "the half typed setting was taken"
        # put back, the keys go with the pointer again
        rig.key_until("Escape", lambda: not rig.probe(field + ".text").endswith("zz"), what="the field put back")
        rig.settle(0.3)
        assert rig.read_config() == before
        rig.move(*at)
        to(rect, "settingsTree")
        rig.wait_probe(state, [True, False, True, False], 5)
        assert rig.read_config() == before
        # the field's menu up over the window: they stay
        rig.move(at[0] + 3, at[1])
        rig.wait_probe(state, [False, False, False, False], 5)
        rig.click(*at, button="right")
        rig.wait_probe("(%s).fieldMenu.up" % vim, True, 4)
        to(rect, "settingsTree")
        rig.settle(0.5)
        assert rig.probe(state) == [False, False, False, False] and rig.probe("(%s).fieldMenu.up" % vim) is True, rig.probe(state)
        rig.key("Escape")
        rig.wait_probe("(%s).fieldMenu.up" % vim, False, 4)
        # and go with the pointer once it is down
        rig.move(*at)
        to(rect, "settingsTree")
        rig.wait_probe(state, [True, False, True, False], 5)
        assert rig.read_config() == before
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        held.terminate()
        held.wait()
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


# ---- the settings switched off until tried -------------------------------

def _tag(rig, key, name):
    """The box of a tag on a setting's row (hostTag, trialTag), or None."""
    return rig.probe("(i => { if (!i || !i.visible) return null; const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; })"
                     "(root.find(%s.shows.rows[%s] ?? null, 'objectName', %s))" % (WIN, json.dumps(key), json.dumps(name)))


def check_the_trials_have_one_page(rig):
    """Every setting with a line in Schema's `trials` (merged switched off
    until tried) is a setting there is, and stands on one page, To try: a
    box each, with its own control, which sets it, and under it what to
    try, all of it inside the box at the user's text size too. Where it
    lives it carries a TRIAL tag, clear of its control, and its details say
    what to try; a setting without a line has neither."""
    mark = rig.mark()
    shows = WIN + ".shows"
    key = "border.toolsRelease"
    try:
        for size, scale in (((1300, 900), 1), ((900, 800), 1.35)):
            what = "at %s, text scale %s" % (size, scale)
            rect = _open(rig, "trials", size, scale)
            rig.wait_probe("%s.here?.id ?? ''" % shows, "trials", 10)
            rig.wait_probe("%s.rows[%s] !== undefined" % (shows, json.dumps(key)), True, 10)
            schema = "%s.rows[%s].store.schema" % (shows, json.dumps(key))
            schema = "(%s ?? Object.values(%s.rows)[0].store.schema)" % (schema.replace("].store", "]?.store"), shows)
            trials = rig.probe("%s.trials" % schema)
            assert len(trials) >= 2 and key in trials and "recording.sharePicker" in trials, trials
            unknown = rig.probe("Object.keys(%s.trials).filter(k => !%s.byKey[k])" % (schema, schema))
            assert not unknown, "trials names settings there are not: %s" % unknown
            groups = rig.probe("%s.groups.map(g => [g.fields.map(fd => fd.k), g.note])" % shows)
            assert sorted(g[0][0] for g in groups) == sorted(trials), "the page lists %s, not every trial" % groups
            assert all(len(g[0]) == 1 and g[1] == trials[g[0][0]] for g in groups), groups
            rig.wait_probe("Object.keys(%s.rows).length" % shows, len(trials), 10)
            # what to try, under each, inside its box and the window
            notes = rig.probe("""(d => Object.keys(d.rows).map(k => { const row = d.rows[k]; let g = row; while (g && g.title === undefined) g = g.parent;
                const n = root.find(g, 'objectName', 'trialNote'), p = n.mapToItem(null, 0, 0), q = g.mapToItem(null, 0, 0), r = row.mapToItem(null, 0, 0);
                return {k: k, text: n.text, shown: n.visible, lines: n.lineCount, cut: n.truncated, note: [p.x, p.y, n.width, n.height], box: [q.x, q.y, g.width, g.height], row: [r.x, r.y, row.width, row.height]}; }))(%s)""" % shows)
            for n in notes:
                assert n["shown"] and n["text"] == trials[n["k"]] and not n["cut"], (what, n)
                assert n["note"][1] >= n["row"][1] + n["row"][3] - 0.5, "%s: the line lies over its setting: %s" % (what, n)
                assert n["note"][1] + n["note"][3] <= n["box"][1] + n["box"][3] + 0.5, "%s: the line runs out of its box: %s" % (what, n)
                assert n["note"][0] >= n["box"][0] and n["note"][0] + n["note"][2] <= n["box"][0] + n["box"][2] + 0.5, "%s: the line is wider than its box: %s" % (what, n)
                assert n["box"][0] + n["box"][2] <= rect[2] + 0.5, (what, n)
            # its own control sets it
            assert rig.probe("Config.border.toolsRelease") is False
            at = rig.probe("(c => { const p = c.mapToItem(null, 0, 0); return [p.x + Math.min(c.item.width, c.item.implicitWidth) / 2, p.y + c.height / 2]; })"
                           "(root.find(%s.rows[%s], 'objectName', 'fieldControl'))" % (shows, json.dumps(key)))
            rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))
            rig.wait_probe("Config.border.toolsRelease", True, 5)
            assert rig.read_config()["border"]["toolsRelease"] is True
            assert _tag(rig, key, "trialTag") is None, "the page of trials tags each of them too"
            # where it lives: the tag, clear of the control, and the details
            rig.probe("(%s.reveal(%s), true)" % (shows, json.dumps(key)))
            home = rig.probe("%s.sections[%s.byKey[%s].section].id" % (schema, schema, json.dumps(key)))
            assert home != "trials", home
            rig.wait_probe("%s.here?.id ?? ''" % shows, home, 5)
            rig.wait_for(lambda: _tag(rig, key, "trialTag"), 5, what="the TRIAL tag at home")
            tag = _tag(rig, key, "trialTag")
            ctl = rig.probe("(c => { const p = c.mapToItem(null, 0, 0); return [p.x, p.y, c.width, c.height]; })(root.find(%s.rows[%s], 'objectName', 'fieldControl'))" % (shows, json.dumps(key)))
            row = _setting(rig, key)
            assert tag[0] + tag[2] <= ctl[0] + 0.5, "%s: the tag lies over the control: %s, %s" % (what, tag, ctl)
            assert tag[0] >= row[0] and tag[1] >= row[1] - 0.5 and tag[1] + tag[3] <= row[1] + row[3] + 0.5, (what, tag, row)
            if size[0] >= 1300:
                # (room for the details beside the tablet)
                _out(rig, True)
                rig.probe("(d => { d.readKey = %s; return true; })(%s)" % (json.dumps(key), shows))
                rig.wait_probe("%s.shownField?.k ?? ''" % shows, key, 5)
                rig.wait_for(lambda: trials[key] in (rig.probe("%s?.text ?? ''" % _item("settingsTrial")) or ""), 5, what="what to try, in the details")
                _out(rig, False)
            other = rig.probe("Object.keys(%s.rows).find(k => k !== %s)" % (shows, json.dumps(key)))
            assert other and other not in trials and _tag(rig, other, "trialTag") is None, other
            _keep(rig, "settings-trials-%s" % scale)
            rig.write_config({"border": {"toolsRelease": False}})
            rig.wait_probe("Config.border.toolsRelease", False, 5)
            _shut(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"border": {"toolsRelease": False}, "appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


# ---- the table of every setting, while it is not on show ----------------

def check_the_table_is_laid_out_only_on_show(rig):
    """The table of every setting follows the window's size only while it
    is shown (a hidden one laid every cell out again at each step of a
    resize): before it is first shown it has no size and no cells; shown,
    it and its header fill their place and the columns the table; hidden
    again it keeps its size and where it was scrolled to while the window
    is resized; and shown again it fills its place at the new size, the
    columns with it, still scrolled to where it was. At the user's text
    size too."""
    mark = rig.mark()
    # (hidden parts and all: root.find passes over what is not shown)
    part = ("(n => { const at = i => { if (i.objectName === n) return i; const kids = Array.prototype.slice.call(i.children || []);"
            " if (i.contentItem && i.contentItem !== i && !kids.includes(i.contentItem)) kids.push(i.contentItem);"
            " for (const c of kids) { const f = at(c); if (f) return f; } return null; }; return at(%s); })" % TOP)
    view, whole = part + "('allTableView')", part + "('settingsTable')"
    size = lambda: rig.probe("(v => [v.width, v.height, v.contentY])(%s)" % view)
    cols = lambda: rig.probe("(v => [0, 1, 2, 3].reduce((w, c) => w + v.columnWidth(c), 0))(%s)" % view)

    def shown():
        rig.ipc("settings", "section", "all")
        rig.wait_probe("%s.shows.all" % WIN, True, 5)
        place = rig.probe("(t => [t.width, t.height])(%s)" % whole)
        rig.wait_for(lambda: abs(size()[0] - (place[0] - 2)) < 0.5 and size()[1] > 0, 5, what="the table as wide as its place (%s): %s" % (place, size()))
        got = size()
        header = rig.probe("%s.parent.children[0].width" % view)
        assert abs(header - place[0]) < 0.5, "the header is %s wide in a place of %s" % (header, place)
        assert got[1] <= place[1] and got[1] > place[1] - 40, "the table is %s high in a place of %s" % (got, place)
        rig.wait_for(lambda: abs(cols() - got[0]) < 1.5, 5, what="the columns as wide as the table (%s): %s" % (got[0], cols()))
        assert rig.probe("%s.rows" % view) > 100 and rig.probe("%s.contentItem.children.length" % view) > 20, "the table shown has no cells"
        return got

    try:
        for scale in (1, 1.35):
            _open(rig, "common", (1300, 900), scale)
            assert size()[:2] == [0, 0], "the table has a size (%s) before it was ever shown" % size()
            assert rig.probe("%s.contentItem.children.length" % view) < 8, "the table holds cells before it was ever shown"
            first = shown()
            rig.probe("(v => { v.contentY = 220; return true; })(%s)" % view)
            rig.ipc("settings", "section", "common")
            rig.wait_probe("%s.shows.all" % WIN, False, 5)
            _resize(rig, 1100, 760)
            rig.settle(0.4)
            assert size() == [first[0], first[1], 220], "hidden, the table went from %s to %s as the window was resized" % (first, size())
            again = shown()
            assert again[0] < first[0] - 100 and again[1] < first[1] - 60, "shown again the table is %s, as it was (%s) before the window was made smaller" % (again, first)
            assert again[2] == 220, "the table lost where it was scrolled to: %s" % again
            _keep(rig, "settings-table-again-%s" % scale)
            _shut(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig) if rig.probe(TOP + " !== null") else None
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)

