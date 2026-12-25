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


@static
def check_windows_have_titles():
    """Every app whose window is a window of its own (a FloatingWindow, or
    the frame of them, components/AppWindow.qml) says its title in the
    registry; the layer surfaces (the mimic panel, the cheatsheet) have
    none. No two windows of the shell have one title: not two apps', and
    not an app's and a tool rack window's or the screenshot preview's."""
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
    assert len(set(titles)) == len(titles), "a title said twice: %s" % sorted(titles)


@static
def check_app_windows_use_the_frame():
    """Every window of an app and of the tool rack starts at the frame
    (components/AppWindow.qml). An app's says its key (`app`) and no title
    or size of its own (a first size is `firstWidth`, `firstHeight`: the
    size it opens at is the frame's and its keeper's); none says the
    frame's colour or `share` again, or hides itself; and only the frame
    and the screenshot preview are a FloatingWindow themselves."""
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
    assert sorted(floating) == ["components/AppWindow.qml", "modules/shutter/Preview.qml"], floating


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


# Windows whose content scrolls or flexes down to a short window: their
# least height is held low, so at text scale 1.2 they still fit a short
# screen or a half tile. Measured: each draws whole at Tokens.t(380).
SHORT_WINDOWS = ["modules/units/UnitsWindow.qml", "modules/displays/DisplaysWindow.qml",
                 "modules/storage/StorageWindow.qml", "modules/netmon/NetMonWindow.qml"]


@static
def check_short_windows_stay_short():
    """These windows' least height is at most Tokens.t(380): their lists
    scroll, so they never demand the height of their content."""
    for rel in SHORT_WINDOWS:
        with open(os.path.join(REPO, rel)) as f:
            m = re.search(r"minimumSize: Qt\.size\(Tokens\.t\((\d+)\), Tokens\.t\((\d+)\)\)", f.read())
        assert m, rel
        assert int(m.group(2)) <= 380, (rel, m.group(2))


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
