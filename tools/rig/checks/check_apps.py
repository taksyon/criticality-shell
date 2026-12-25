# tools/rig/checks/check_apps.py
"""The shell's own apps, as services/ShellApps.qml lists them once: the
list holds together (keys, windows, the modules shell.qml imports), the
global shortcuts agree with hypr/criticality.lua, and in the shell every
app is where the list says (the rack, the launcher's commands, the IPC
targets) and every window of one opens and closes."""

import json
import os
import re

from rig import REPO, static

RIG = {"group": "apps", "timeout": 240}

APPS = os.path.join(REPO, "services", "ShellApps.qml")


def _entries():
    """The registry's entries as written: [{field: text}], in order."""
    with open(APPS) as f:
        text = f.read()
    out = []
    for block in re.finditer(r"\n        ShellApp \{\n(.*?)\n        \}", text, re.S):
        fields = {}
        for name, value in re.findall(r"^            (\w+): (.*)$", block.group(1), re.M):
            fields[name] = value.strip()
        out.append(fields)
    return out


def _text(value):
    m = re.fullmatch(r'"([^"]*)"', value or "")
    return m.group(1) if m else None


def _shortcuts():
    """Every GlobalShortcut name in the tree's QML: {name: file}."""
    found = {}
    for top in ("shell.qml", "services", "modules", "components", "config"):
        path = os.path.join(REPO, top)
        files = [path] if os.path.isfile(path) else [os.path.join(d, f) for d, _, fs in os.walk(path) for f in fs if f.endswith(".qml")]
        for f in files:
            with open(f) as fh:
                text = fh.read()
            for block in re.finditer(r"GlobalShortcut\s*\{(.*?)\n\s*\}", text, re.S):
                m = re.search(r'\bname:\s*"([^"]+)"', block.group(1))
                assert m, "a GlobalShortcut with no plain name in " + os.path.relpath(f, REPO)
                found[m.group(1)] = os.path.relpath(f, REPO)
    return found


def _lua_keys():
    with open(os.path.join(REPO, "hypr", "criticality.lua")) as f:
        lua = f.read()
    start = lua.index("M.keys = {")
    return set(re.findall(r"^    (\w+)\s*=", lua[start:lua.index("\n}\n", start)], re.M))


@static
def check_registry_holds_together():
    """Every app has a key of its own and a name and icon; a window names a
    module whose file is there and that shell.qml imports; commands and
    IPC targets are each one app's."""
    apps = _entries()
    assert len(apps) > 30, "only %d apps read from services/ShellApps.qml" % len(apps)
    keys = [_text(a.get("key")) for a in apps]
    assert all(keys) and len(set(keys)) == len(keys), keys
    with open(os.path.join(REPO, "shell.qml")) as f:
        imports = set(re.findall(r"^import (qs\.modules\.\w+)$", f.read(), re.M))
    for a in apps:
        key = _text(a["key"])
        assert _text(a.get("name")) and _text(a.get("icon")), "%s: no name or icon" % key
        window = _text(a.get("window"))
        if window:
            module, _, type_name = window.rpartition(".")
            path = os.path.join(REPO, *module.split(".")[1:], type_name + ".qml")
            assert module.startswith("qs.modules.") and os.path.isfile(path), "%s: no file for its window %s" % (key, window)
            assert module in imports, "%s: shell.qml doesn't import %s, so the shell has no such module" % (key, module)
        if a.get("isOpen") is None and a.get("holder") and not a.get("flag"):
            raise AssertionError("%s: a holder and no flag" % key)
    for field in ("command", "ipc"):
        named = [_text(a[field]) for a in apps if field in a]
        assert all(named) and len(set(named)) == len(named), (field, named)


def _window_file(window):
    """The file of a window named as the registry names it."""
    module, _, type_name = window.rpartition(".")
    return os.path.join(REPO, *module.split(".")[1:], type_name + ".qml")


def _root(text):
    """The type a QML file's root object is."""
    return re.search(r"^(\w+) \{$", text, re.M).group(1)


def _title(value):
    """An entry's title as text: written plainly, or bound to a constant
    of a service (`Assistant.windowTitle`), which is read from its file."""
    if _text(value) is not None:
        return _text(value)
    m = re.fullmatch(r"(\w+)\.(\w+)", value)
    assert m, "a title that is neither a text nor a service's constant: %s" % value
    with open(os.path.join(REPO, "services", m.group(1) + ".qml")) as f:
        const = re.search(r'^    readonly property string %s: "([^"]*)"$' % m.group(2), f.read(), re.M)
    assert const, "%s is not a constant text in services/%s.qml" % (value, m.group(1))
    return const.group(1)


def _tool_windows():
    """The tool rack's windows, which have no entry: their files."""
    folder = os.path.join(REPO, "modules", "tools")
    return sorted(os.path.join(folder, n) for n in os.listdir(folder) if n.endswith("Window.qml"))


def _widget_titles():
    """The desk widgets' window titles: the prefix every one starts with
    (services/Hypr.qml) and each one's name in services/Widgets.qml's list,
    which components/WidgetWindow.qml puts together."""
    with open(os.path.join(REPO, "services", "Hypr.qml")) as f:
        prefix = re.search(r'^    readonly property string widgetPrefix: "([^"]+)"$', f.read(), re.M)
    assert prefix, "services/Hypr.qml: no plain widgetPrefix"
    with open(os.path.join(REPO, "services", "Widgets.qml")) as f:
        names = re.findall(r'^            name: "([^"]+)",$', f.read(), re.M)
    assert len(names) >= 6, names
    return [prefix.group(1) + n for n in names]


@static
def check_windows_have_titles():
    """Every app whose window is a window of its own (a FloatingWindow, or
    the frame of them, components/AppWindow.qml) says its title in the
    registry; the layer surfaces (the mimic panel, the cheatsheet) have
    none. No two windows of the shell have one title: not two apps', and
    not an app's and a tool rack window's, the screenshot preview's or a
    desk widget's (and no app's title starts as a widget's does)."""
    titles = []
    for a in _entries():
        key = _text(a["key"])
        window = _text(a.get("window"))
        if not window:
            assert "title" not in a, "%s: a title and no window" % key
            continue
        with open(_window_file(window)) as f:
            root = _root(f.read())
        if root in ("FloatingWindow", "AppWindow"):
            assert a.get("title"), "%s: its window (%s) has no title in the registry" % (key, window)
            assert _title(a["title"]), "%s: an empty title" % key
            titles.append(_title(a["title"]))
        else:
            assert "title" not in a, "%s: a title, and its window is a %s" % (key, root)
    assert len(titles) >= 15, titles
    # (the preview's window is not its file's root: it sits deeper)
    others = [(path, "    ") for path in _tool_windows()] + [(os.path.join(REPO, "modules", "shutter", "Preview.qml"), "            ")]
    for path, indent in others:
        with open(path) as f:
            own = re.search(r'^%stitle: "([^"]+)"$' % indent, f.read(), re.M)
        assert own, "%s: no plain title" % os.path.relpath(path, REPO)
        titles.append(own.group(1))
    assert len(titles) >= 22, titles
    widgets = _widget_titles()
    prefix = os.path.commonprefix(widgets)
    assert prefix.endswith(": "), widgets
    assert not [t for t in titles if t.startswith(prefix)], "a window titled as a desk widget: %s" % sorted(titles)
    titles += widgets
    assert len(set(titles)) == len(titles), "a title said twice: %s" % sorted(titles)


@static
def check_app_windows_use_the_frame():
    """Every window of an app and of the tool rack starts at the frame
    (components/AppWindow.qml). An app's says its key (`app`) and no title
    or size of its own (a first size is `firstWidth`, `firstHeight`: the
    size it opens at is the frame's and its keeper's); none says the
    frame's colour or `share` again, or hides itself; and only the frame,
    the desk widgets' frame (components/WidgetWindow.qml) and the
    screenshot preview are a FloatingWindow themselves."""
    seen = 0
    for a in _entries():
        key = _text(a["key"])
        window = _text(a.get("window"))
        if not window or "title" not in a:
            continue
        name = os.path.relpath(_window_file(window), REPO)
        with open(_window_file(window)) as f:
            text = f.read()
        assert _root(text) == "AppWindow", "%s: the root is a %s, not AppWindow" % (name, _root(text))
        assert re.findall(r"^    app: (.*)$", text, re.M) == ['"%s"' % key], '%s: it does not say app: "%s"' % (name, key)
        assert not re.search(r"^    title:", text, re.M), "%s: a title of its own (its entry says it)" % name
        assert not re.search(r"^    implicit(Width|Height):", text, re.M), "%s: a size of its own (firstWidth and firstHeight say the one it starts at)" % name
        seen += 1
    assert seen >= 15, seen
    tools = _tool_windows()
    assert len(tools) >= 6, tools
    for path in tools:
        name = os.path.relpath(path, REPO)
        with open(path) as f:
            text = f.read()
        assert _root(text) == "AppWindow", "%s: the root is a %s, not AppWindow" % (name, _root(text))
        assert not re.search(r"^    app:", text, re.M), "%s: an app, and the tool rack's windows have no entry" % name
    floating = []
    for top in ("shell.qml", "services", "modules", "components", "config"):
        path = os.path.join(REPO, top)
        files = [path] if os.path.isfile(path) else [os.path.join(d, f) for d, _, fs in os.walk(path) for f in fs if f.endswith(".qml")]
        for f in files:
            with open(f) as fh:
                text = fh.read()
            name = os.path.relpath(f, REPO)
            if re.search(r"\bFloatingWindow \{", text):
                floating.append(name)
            if re.search(r"^AppWindow \{$", text, re.M):
                assert not re.search(r"^    color: Colours\.base$", text, re.M), "%s: the frame's colour said again" % name
                assert not re.search(r"^    (readonly )?property \w+ share\b", text, re.M), "%s: a `share` of its own (the frame has one)" % name
                # (hidden, it would be open and out of sight: Escape did that)
                assert not re.search(r"\bwin\.visible\s*=\s*false", text), "%s: it hides itself (win.visible = false) where it should stay or close" % name
    assert sorted(floating) == ["components/AppWindow.qml", "components/WidgetWindow.qml", "modules/shutter/Preview.qml"], floating


@static
def check_windows_open_through_their_entry():
    """No file opens an app's window by setting its flag: that goes
    through the entry (ShellApps.find(key).open() or toggle()) or the
    keeper (Windows.summon), so the window follows you from wherever it
    is asked for. The flag is set true in ShellApp.raise() alone (a
    window put back after a restart goes through it too)."""
    flags = set()
    for a in _entries():
        if "title" in a and _text(a.get("flag")):
            flags.add(_text(a["flag"]))
    assert len(flags) >= 9, flags
    # (`open` is the storage window's, and too plain a word to look for
    # anywhere but in its own service, or as Storage.open)
    named = "|".join(sorted(flags - {"open"}))
    found = []
    for top in ("shell.qml", "services", "modules", "components", "config"):
        path = os.path.join(REPO, top)
        files = [path] if os.path.isfile(path) else [os.path.join(d, f) for d, _, fs in os.walk(path) for f in fs if f.endswith(".qml")]
        for f in files:
            name = os.path.relpath(f, REPO)
            with open(f) as fh:
                lines = fh.read().split("\n")
            for n, line in enumerate(lines, 1):
                if (re.search(r"\b(%s)\s*=\s*(true\b|!)" % named, line) or re.search(r"\bStorage\.open\s*=\s*(true\b|!)", line)
                        or (name == "services/Storage.qml" and re.search(r"(^\s*|\broot\.)open\s*=\s*(true\b|!)", line))):
                    found.append("%s:%d: %s" % (name, n, line.strip()))
    assert not found, "a window's flag set by hand:\n" + "\n".join(found)


@static
def check_shortcuts_agree_with_the_lua():
    """Every global shortcut of the shell has its name in
    hypr/criticality.lua's M.keys, and every name there is a shortcut
    (but kill, restart and restoreLock, which the Lua does itself, and
    switcherCommit, which the switcher binds on its own)."""
    names = set(_shortcuts())
    keys = _lua_keys()
    assert names - keys == {"switcherCommit"}, "shortcuts with no key in criticality.lua: %s" % sorted(names - keys - {"switcherCommit"})
    assert keys - names == {"kill", "restart", "restoreLock"}, "keys in criticality.lua with no shortcut: %s" % sorted(keys - names - {"kill", "restart", "restoreLock"})


def check_apps_where_the_registry_says(rig):
    """The rack stands in the registry's order, the launcher has a command
    for each app that names one, the IPC targets are made, and an app's
    part of the shell turned off takes its key and command away, live."""
    rack = rig.probe("ShellApps.onRack.map(a => a.key)")
    assert rig.probe("root.panel('apps', '').rack.apps.map(a => a.key)") == rack
    assert rig.probe("root.panel('apps', '').rack.available.map(a => a.key)") == rig.probe("ShellApps.onRack.filter(a => a.on).map(a => a.key)")
    targets = rig.probe("ShellApps.targets.map(a => a.ipc)")
    shown = rig.ipc_show()
    for t in targets:
        assert sorted(shown.get(t, [])) == ["function close(): void", "function open(): void", "function toggle(): void"], (t, shown.get(t))
    rig.ipc("launcher", "open")
    rig.wait_plate("launcher")
    try:
        rig.type(":ti")
        found = "(() => { function w(i){ if(!i) return null; if (i.commands !== undefined && i.schemeNotes !== undefined) return i;" \
                " for (const k of (i.children||[])) { const f = w(k); if (f) return f; }" \
                " if (i.contentItem && i.contentItem!==i) return w(i.contentItem); return null; }" \
                " return w(root.panel('launcher', '')); })()"
        names = found + ".commands.map(c => c.name)"
        listed = rig.probe(names)
        assert listed[:6] == ["wallpaper", "scheme", "nix", "pass", "log", "wo"], listed
        assert listed[6:] == rig.probe("ShellApps.commands.map(a => a.command)"), listed
        rig.wait_for(lambda: "timer" in rig.probe(found + ".results.map(c => c.name)"), 5, what=":timer offered")
        rig.write_config({"timer": {"enabled": False}})
        rig.wait_for(lambda: "timer" not in rig.probe("root.panel('apps', '').rack.available.map(a => a.key)"), 5, what="the timer's key gone")
        assert "stopwatch" not in rig.probe("root.panel('apps', '').rack.available.map(a => a.key)")
        rig.wait_for(lambda: "timer" not in rig.probe(found + ".results.map(c => c.name)"), 5, what=":timer gone")
    finally:
        rig.write_config({"timer": {"enabled": True}})
        rig.ipc("launcher", "close")


def check_every_app_window_opens_and_closes(rig):
    """Every app with a window opens it from the tool rack's `run` (the
    way the rack and the launcher go) and from the registry, and closes it
    again; nothing is said in the log."""
    mark = rig.mark()
    # (no size kept from an earlier check: sway tiles a window, which to
    # the shell is a size it was given)
    rig.probe("Windows.forget('')")
    keys = rig.probe("ShellApps.windowed.map(a => a.key)")
    assert len(keys) >= 15, keys
    for key in keys:
        app = "ShellApps.find('%s')" % key
        rig.ipc("tools", "run", key)
        rig.wait_probe(app + ".isOpen", True)
        rig.probe(app + ".close()")
        rig.wait_probe(app + ".isOpen", False)
        rig.probe(app + ".open()")
        rig.wait_probe(app + ".isOpen", True)
        rig.probe(app + ".close()")
        rig.wait_probe(app + ".isOpen", False)
    titles = [w["title"] for w in rig.windows()]
    assert not titles, "windows left open: %s" % titles
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


# Every app window's least height, at text scale 1.2 on the user's
# screen (1800 x 1125 at a scale of 1.6, where Tokens.ui is 1.1), is under
# a quarter tile's 520: what is taller than that scrolls or flexes in the
# window, and the window never demands the height of its content.
# Measured in a rig by hand, each draws whole at its least height.
LEAST_HEIGHT = {"t": 380, "s": 460}
# windows made by shell.qml or a module whose least size is not written as
# one Qt.size(Tokens.x(w), Tokens.x(h)): none today
LEAST_FREE = set()


def _least_sizes():
    """{file: (unit, width, height)} for every `minimumSize: Qt.size(...)`
    of a window under modules/."""
    found = {}
    for top, _dirs, files in os.walk(os.path.join(REPO, "modules")):
        for name in files:
            if not name.endswith(".qml"):
                continue
            path = os.path.join(top, name)
            with open(path) as f:
                text = f.read()
            m = re.search(r"^    minimumSize: Qt\.size\(.*$", text, re.M)
            if not m:
                continue
            rel = os.path.relpath(path, REPO)
            got = re.fullmatch(r"    minimumSize: Qt\.size\(Tokens\.([st])\((\d+)\), Tokens\.\1\((\d+)\)\)", m.group(0))
            found[rel] = (got.group(1), int(got.group(2)), int(got.group(3))) if got else None
    return found


@static
def check_short_windows_stay_short():
    """Every window's least height is at most Tokens.t(380), or
    Tokens.s(460) in a window sized by the UI scale: their lists scroll,
    so they never demand the height of their content, and they fit a
    quarter of the screen at text scale 1.2."""
    sizes = _least_sizes()
    assert len(sizes) >= 20, sorted(sizes)
    for rel, got in sorted(sizes.items()):
        if rel in LEAST_FREE:
            continue
        assert got, "%s: its least size is not Qt.size(Tokens.x(w), Tokens.x(h))" % rel
        unit, _w, h = got
        assert h <= LEAST_HEIGHT[unit], "%s: least height Tokens.%s(%d), more than %d" % (rel, unit, h, LEAST_HEIGHT[unit])


# panes made at their window's least size, in a window of their own (a
# positioner lays out only in a window that draws), held at that size
SHORT_PANE = ("import QtQuick\nimport Quickshell\nimport qs.config\nimport qs.modules.%s\n"
              "FloatingWindow { objectName: '%s'; title: 'rig %s'; visible: true; color: 'black';"
              " minimumSize: Qt.size(Tokens.t(%d), Tokens.t(380)); maximumSize: minimumSize;"
              " implicitWidth: Tokens.t(%d); implicitHeight: Tokens.t(380); %s { objectName: '%sPane'; anchors.fill: parent } }")


def _made(rig, name, module, width, pane):
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(SHORT_PANE % (module, name, name, width, width, pane, name)))
    return "root.find(root.made.find(o => o.objectName === '%s').contentItem, 'objectName', '%sPane')" % (name, name)


def _unmake(rig, name):
    rig.probe("(() => { const o = root.made.find(m => m.objectName === '%s'); root.made = root.made.filter(m => m !== o);"
              " if (o) o.destroy(); return true; })()" % name)


def check_short_panes_scroll(rig):
    """At their window's least height the penetrations window's list of
    buses and the plant room's waste disposal box end inside the pane and
    scroll what does not fit (the buses ran past the foot, SURVEY and
    COLLECT hung out of their box), and the network window's keys at its
    least width, text scale 1.2, lie clear of its title."""
    hw = _made(rig, "shortHardware", "hardware", 860, "HardwarePane")
    try:
        buses = "root.find(%s, 'objectName', 'busList')" % hw
        # (as many buses as a laptop has, without the survey, which runs
        # only for the window)
        rig.probe("(() => { Hardware.groups = %s; return true; })()" % json.dumps(
            [{"key": "bus%d" % i, "title": "BUS %d" % i, "cards": []} for i in range(10)]))
        rig.wait_for(lambda: rig.probe("%s.contentHeight > Tokens.t(300)" % buses) is True, 5, what="the buses listed")
        got = rig.probe("(b => [b.mapToItem(%s, 0, b.height).y, %s.height, b.contentHeight, b.height])(%s)" % (hw, hw, buses))
        assert got[0] <= got[1], "the buses run past the pane's foot: %r" % got
        assert got[2] > got[3], "ten buses fit a short pane: nothing tried %r" % got
        # (one window at a time: one under another draws nothing, and its
        # columns are not laid out)
        _unmake(rig, "shortHardware")
        plant = _made(rig, "shortPlant", "plantroom", 900, "PlantPane")
        waste = "root.find(%s, 'objectName', 'wasteView')" % plant
        rig.wait_for(lambda: rig.probe("%s.contentHeight > 0" % waste) is True, 5, what="the waste box laid out")
        got = rig.probe("(v => [v.mapToItem(%s, 0, v.height).y, %s.height])(%s)" % (plant, plant, waste))
        assert got[0] <= got[1], "the waste box runs past the pane's foot: %r" % got
        _unmake(rig, "shortPlant")
        rig.write_config({"appearance": {"fontScale": 1.2}})
        rig.wait_probe("Tokens.font.scale", 1.2, 15)
        net = _made(rig, "shortNetwork", "radios", 760, "NetworkPane")
        keys = "root.find(%s, 'objectName', 'networkKeys')" % net
        titles = "root.find(%s, 'objectName', 'networkTitles')" % net
        rig.wait_for(lambda: rig.probe("%s.width > 0" % keys) is True, 5, what="the network keys laid out")
        got = rig.probe("((k, t, p) => { const a = k.mapToItem(p, 0, 0), b = t.mapToItem(p, 0, 0);"
                        " return [a.x, a.y, k.width, k.height, b.x, b.y, t.width, t.height]; })(%s, %s, %s)" % (keys, titles, net))
        kx, ky, kw, kh, tx, ty, tw, th = got
        clear = kx >= tx + tw or ky >= ty + th
        assert clear, "the network keys lie over the title: keys %r, title %r" % (got[:4], got[4:])
        assert kx >= 0 and kx + kw <= rig.probe("%s.width" % net) + 1, "the network keys run off the pane: %r" % got
    finally:
        for name in ("shortHardware", "shortPlant", "shortNetwork"):
            _unmake(rig, name)
        rig.probe("(() => { Hardware.groups = []; return true; })()")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def _ends_inside(rig, pane, item, what):
    """`item` (a find in `pane`) ends inside the pane, and lies inside it
    left to right."""
    got = rig.probe("((it, p) => { const a = it.mapToItem(p, 0, 0); return [a.x, a.y + it.height, a.x + it.width, p.width, p.height]; })(%s, %s)"
                    % (item, pane))
    assert got[1] <= got[4] + 1, "%s runs past the pane's foot: %r" % (what, got)
    assert got[0] >= -1 and got[2] <= got[3] + 1, "%s runs off the pane's side: %r" % (what, got)
    return got


def check_new_short_panes_scroll(rig):
    """The channel check, configuration control, records room and sequence
    of events panes at their window's least size, text scale 1.2, and the
    converter at its own: the view at the foot of each ends inside the
    pane, the configuration control keeps rows for its changes over a
    commit box that gives way, and its branch keys stay in their column,
    and the converter's page scrolls (its least height was 520 or more
    before, and at 380 the converter's list was a row or none)."""
    import check_gitconsole as gitc
    import check_journal as jour
    import check_pdf as pdfc
    rig.write_config({"appearance": {"fontScale": 1.2}})
    rig.wait_probe("Tokens.font.scale", 1.2, 15)
    try:
        diff = _made(rig, "shortDiff", "diff", 720, "DiffPane")
        rows = "root.find(%s, 'objectName', 'diffRows')" % diff
        rig.wait_for(lambda: rig.probe("%s.height > 0" % rows) is True, 5, what="the diff rows laid out")
        _ends_inside(rig, diff, rows, "the diff's rows")
        _unmake(rig, "shortDiff")

        rig.ipc("pdf", "open", pdfc._document(rig))
        rig.wait_for(lambda: rig.probe("PdfReader.pages > 0") is True, 10, what="the document read")
        rig.ipc("pdf", "close")
        pdf = _made(rig, "shortPdf", "pdf", 760, "PdfPane")
        pages = "root.find(%s, 'objectName', 'pdfPages')" % pdf
        rig.wait_for(lambda: rig.probe("%s.height > 0" % pages) is True, 5, what="the pages laid out")
        _ends_inside(rig, pdf, pages, "the pages")
        # (at the least width the search field lay over FIT WIDTH and hid
        # FIT PAGE: it goes under the page keys there)
        got = rig.probe("((n, s, p) => { const a = n.mapToItem(p, 0, 0), b = s.mapToItem(p, 0, 0);"
                        " return [a.x, a.y, n.width, n.height, b.x, b.y, s.width, s.height]; })"
                        "(root.find(%s, 'objectName', 'pdfNav'), root.find(%s, 'objectName', 'pdfSearchRow'), %s)" % (pdf, pdf, pdf))
        nx, ny, nw, nh, sx, sy, sw, sh = got
        assert sx >= nx + nw or sy >= ny + nh, "the PDF search lies over the page keys: %r" % (got,)
        assert sx >= 0 and sy + sh <= rig.probe("%s.mapToItem(%s, 0, 0).y" % (pages, pdf)), "the PDF search runs out of its bar: %r" % (got,)
        _unmake(rig, "shortPdf")

        jour._feed(rig, [jour._entry(n) for n in range(40)])
        rig.ipc("journal", "open")
        rig.wait_probe("Journal.lines.count", 40, 10)
        jr = _made(rig, "shortJournal", "journal", 760, "JournalPane")
        lines = "root.find(%s, 'objectName', 'journalLines')" % jr
        rig.wait_for(lambda: rig.probe("%s.contentHeight > 0" % lines) is True, 5, what="the lines laid out")
        _ends_inside(rig, jr, lines, "the journal's lines")
        assert rig.probe("%s.contentHeight > %s.height" % (lines, lines)) is True, "forty lines fit a short pane"
        _unmake(rig, "shortJournal")
        rig.ipc("journal", "close")

        # (the console reads its repository only while its window is open)
        top = gitc._make_repo(rig)
        for i in range(10):
            with open(os.path.join(top, "f%d.txt" % i), "w") as f:
                f.write("x\n")
        gitc._git(top, "branch", "fix/a")
        rig.ipc("gitconsole", "open", top)
        rig.wait_probe("GitConsole.files.length", 10, 10)
        git = _made(rig, "shortGit", "gitconsole", 900, "GitConsolePane")
        changes = "root.find(%s, 'objectName', 'gitChanges')" % git
        rig.wait_for(lambda: rig.probe("%s.contentHeight > 0" % changes) is True, 5, what="the changes listed")
        _ends_inside(rig, git, "root.find(%s, 'objectName', 'gitCommitBay')" % git, "the commit box")
        got = rig.probe("(v => [v.height, v.contentHeight, Tokens.t(84)])(%s)" % changes)
        assert got[0] >= got[2], "the changes keep less than three rows: %r" % got
        assert got[1] > got[0], "ten changes fit a short pane: nothing tried %r" % got
        rig.probe("(p => { p.page = 'branches'; p.pickedBranch = 'fix/a'; return true; })(%s)" % git)
        page = "root.find(%s, 'objectName', 'gitBranchPage')" % git
        rig.wait_for(lambda: rig.probe("%s.visible && %s.height > 0" % (page, page)) is True, 5, what="the branch page")
        _ends_inside(rig, git, page, "the branch page")
        _ends_inside(rig, page, "root.find(%s, 'objectName', 'gitDeleteBranch')" % git, "DELETE BRANCH, in its column,")
        _unmake(rig, "shortGit")
        rig.ipc("gitconsole", "close")

        # (the converter is a window, not a pane in one: made at its least size)
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(
            "import QtQuick\nimport qs.config\nimport qs.modules.tools\nConverterWindow { objectName: 'shortConv'; visible: true;"
            " maximumSize: minimumSize; implicitWidth: Tokens.s(560); implicitHeight: Tokens.s(460) }"))
        page = "root.find(root.made.find(o => o.objectName === 'shortConv').contentItem, 'objectName', 'converterPage')"
        rig.wait_for(lambda: rig.probe("(f => !!f && f.height > 0)(%s)" % page) is True, 10, what="the converter laid out")
        got = rig.probe("(f => [f.height, f.contentHeight, f.mapToItem(null, 0, f.height).y, f.Window.height])(%s)" % page)
        assert got[2] <= got[3] + 1, "the converter's page runs past the window's foot: %r" % got
        assert (got[1] or 0) > got[0], "the converter's page does not scroll in a short window: %r" % got
    finally:
        for name in ("shortDiff", "shortPdf", "shortJournal", "shortGit", "shortConv"):
            _unmake(rig, name)
        for app in ("journal", "gitconsole"):
            rig.ipc(app, "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


# the units' pane, made at the least size of its window (UnitsWindow.qml)
UNITS_PANE = ("import QtQuick\nimport qs.config\nimport qs.modules.units\n"
              "Item { objectName: 'shortUnits'; width: Tokens.t(860); height: Tokens.t(380); UnitsPane { anchors.fill: parent } }")


def check_units_journal_keeps_room_in_a_short_window(rig):
    """The units window at its least size, with a unit picked whose
    `systemctl status` is long: the status gives way, so the journal under
    it keeps room for several lines (at its full height the status left
    it one)."""
    made = "root.made.find(o => o.objectName === 'shortUnits')"
    journal = "root.find(%s, 'atEnd', true)" % made
    status = "\n".join("status line %d" % i for i in range(20))
    try:
        rig.probe("(() => { Units.picked = 'rig-short.service'; Units.status = %s; root.make(%s); return true; })()"
                  % (json.dumps(status), json.dumps(UNITS_PANE)))
        rig.wait_for(lambda: rig.probe("%s.height >= Tokens.t(60)" % journal) is True, 5, what="room for the journal")
        # (and the status still shows its first lines: it is not squeezed out)
        assert rig.probe("root.find(%s, 'text', Units.status).parent.height >= Tokens.t(48)" % made) is True
    finally:
        rig.probe("(() => { const o = %s; root.made = root.made.filter(m => m !== o); if (o) o.destroy(); "
                  "Units.picked = ''; Units.status = ''; return true; })()" % made)
