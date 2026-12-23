# tools/rig/checks/check_apps.py
"""The shell's own apps, as services/ShellApps.qml lists them once: the
list holds together (keys, windows, the modules shell.qml imports), the
global shortcuts agree with hypr/criticality.lua, and in the shell every
app is where the list says (the rack, the launcher's commands, the IPC
targets) and every window of one opens and closes."""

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


@static
def check_windows_have_titles():
    """Every app whose window is a window of its own (a FloatingWindow, or
    the frame of them, components/AppWindow.qml) says its title in the
    registry, and no two say the same; the layer surfaces (the mimic
    panel, the cheatsheet) have none."""
    plain = []
    for a in _entries():
        key = _text(a["key"])
        window = _text(a.get("window"))
        if not window:
            assert "title" not in a, "%s: a title and no window" % key
            continue
        module, _, type_name = window.rpartition(".")
        with open(os.path.join(REPO, *module.split(".")[1:], type_name + ".qml")) as f:
            root = re.search(r"^(\w+) \{$", f.read(), re.M).group(1)
        if root in ("FloatingWindow", "AppWindow"):
            assert a.get("title"), "%s: its window (%s) has no title in the registry" % (key, window)
            if _text(a["title"]) is not None:
                assert _text(a["title"]), "%s: an empty title" % key
                plain.append(_text(a["title"]))
        else:
            assert "title" not in a, "%s: a title, and its window is a %s" % (key, root)
    assert len(plain) >= 13, plain
    assert len(set(plain)) == len(plain), "a title said twice: %s" % sorted(plain)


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
