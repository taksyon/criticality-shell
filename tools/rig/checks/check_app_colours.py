# tools/rig/checks/check_app_colours.py
"""The colours of other programs (colours.apps, AppColours): what is written
for GTK, Qt and Hyprland as the scheme changes, what is left alone, and what
comes back when it is turned off. dconf is the rig's stand-in; whether GTK, Qt
and Hyprland take the files is not tried here."""

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile

from rig import HERE, REPO, on_rig, static

SCRIPT = os.path.join(REPO, "services", "app-colours.py")
INTERFACE = "/org/gnome/desktop/interface/"
DEFAULT = "# somebody's (criticality-shell's default)\n[General]\nName=Before\n"
OWN = "/* my own */\n@define-color accent_color #123456;\n"
THEMES = {
    "themes": ["adw-gtk3", "adw-gtk3-dark"],
    "icons": ["Papirus", "Papirus-Dark", "Papirus-Light"],
}
DCONF = {
    INTERFACE + "gtk-theme": "'adw-gtk3-dark'",
    INTERFACE + "icon-theme": "'Papirus-Dark'",
    INTERFACE + "color-scheme": "'prefer-dark'",
}

RIG = {
    "group": "app-colours",
    "timeout": 180,
    "files": {
        # GTK 4's is somebody's own; GTK 3 has none
        "config/gtk-4.0/gtk.css": OWN,
        "config/qtengine/config.json": '{"theme": {"colorScheme": "~/.local/state/criticality/app-colours/qt.colors"}}\n',
        "state/criticality/app-colours/qt.colors": DEFAULT,
        "dconf.json": json.dumps(DCONF),
        **{"data/%s/%s/index.theme" % (kind, name): "" for kind, names in THEMES.items() for name in names},
    },
}


def _path(rig, *parts):
    return os.path.join(rig.dir, *parts)


def _files(rig):
    return _path(rig, "state", "criticality", "app-colours")


def _text(path):
    try:
        with open(path) as f:
            return f.read()
    except FileNotFoundError:
        return None


def _dconf(rig):
    return json.loads(_text(_path(rig, "dconf.json")))


def _evals(rig):
    return [e for e in json.loads(rig.ctl("evals")) if "criticalityRecolour" in e]


def _idle(rig):
    rig.wait_probe("AppColours.busy", False, 15)


def _turn(rig, on):
    rig.write_config({"colours": {"apps": on}})
    rig.wait_probe("Config.colours.apps", on, 10)
    _idle(rig)


def _scheme(rig, name):
    rig.probe("Colours.setScheme(%r)" % name)
    rig.wait_probe("Colours.current", name)
    _idle(rig)


def _says(rig, scheme):
    """Every file has the scheme's colours, and dconf its light or dark."""
    with open(os.path.join(REPO, "assets", "scheme", scheme)) as f:
        want = {k: "#" + v for k, v in (line.split() for line in f if line.strip() and line[0] != "#")}
    gtk, qt, lua = (_text(os.path.join(_files(rig), n)) or "" for n in ("gtk.css", "qt.colors", "hyprland.lua"))
    for text in (gtk, qt, lua):
        assert "Made by criticality-shell" in text.split("\n")[0], text[:200]
    assert "@define-color window_bg_color %s;" % want["background"] in gtk, gtk
    assert "@define-color accent_bg_color %s;" % want["primary"] in gtk, gtk
    view = qt[qt.index("[Colors:View]"):].split("\n\n")[0]
    assert "BackgroundNormal=" + want["background"] in view and "ForegroundNormal=" + want["onSurface"] in view, view
    assert 'primary = "%s"' % want["primary"][1:] in lua, lua
    # (no name left out for want of a role)
    assert "None" not in gtk + qt + lua and "undefined" not in gtk + qt + lua


def check_off_is_nothing(rig):
    """Off, as it comes: nothing is written, set or sent."""
    assert rig.probe("Config.colours.apps") is False
    _idle(rig)
    assert os.listdir(_files(rig)) == ["qt.colors"] and _text(os.path.join(_files(rig), "qt.colors")) == DEFAULT
    assert not os.path.exists(_path(rig, "config", "gtk-3.0"))
    assert _dconf(rig) == DCONF and not rig.stub_calls("dconf")
    assert not _evals(rig)
    assert rig.ipc("colours", "apps").startswith("off")


def check_on_the_colours_are_out(rig):
    """On, every file has the scheme's colours, a gtk.css is made where there
    was none and one of the user's own is left alone, which is said."""
    mark = rig.mark()
    _turn(rig, True)
    _says(rig, "criticality-dark.txt")
    made = _text(_path(rig, "config", "gtk-3.0", "gtk.css"))
    assert made and '@import url("file://%s/gtk.css");' % _files(rig) in made, made
    assert _text(_path(rig, "config", "gtk-4.0", "gtk.css")) == OWN
    assert _text(os.path.join(_files(rig), "qt.colors.default")) == DEFAULT
    said = rig.ipc("colours", "apps")
    assert "GTK 3: set, by a gtk.css the shell made" in said, said
    assert "GTK 4: not set" in said and "Qt: set, through qtengine" in said and "Hyprland: set" in said, said
    assert "left alone: " + _path(rig, "config", "gtk-4.0", "gtk.css") in said, said
    assert rig.probe("Toasts.toasts.some(t => t.title === \"OTHER PROGRAMS' COLOURS\" && t.message.includes('gtk-4.0/gtk.css'))")
    # dark already: dconf is as it was
    assert _dconf(rig) == DCONF
    # Hyprland is told, once the file is there
    rig.wait_for(lambda: _evals(rig), 10, what="the eval that has Hyprland take the colours")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_light_scheme(rig):
    """A light scheme: its colours, GTK's preference for light, and the light
    ones of the pairs of themes; a dark one puts them back."""
    _turn(rig, True)
    try:
        before = len(_evals(rig))
        _scheme(rig, "gruvbox-light")
        _says(rig, "gruvbox-light.txt")
        assert _dconf(rig) == {
            INTERFACE + "gtk-theme": "'adw-gtk3'",
            INTERFACE + "icon-theme": "'Papirus-Light'",
            INTERFACE + "color-scheme": "'prefer-light'",
        }, _dconf(rig)
        rig.wait_for(lambda: len(_evals(rig)) > before, 10, what="the eval for the new scheme")
        primary = rig.probe("String(Colours.primary)")[1:]
        assert 'active_border = "rgba(%s80)"' % primary in _evals(rig)[-1], _evals(rig)[-1]
        _scheme(rig, "tokyo-night")
        _says(rig, "tokyo-night.txt")
        assert _dconf(rig) == DCONF, _dconf(rig)
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")
        _idle(rig)


def check_a_scheme_tried_out_is_written_once(rig):
    """Forty changes one after another (the editor's wheel) are one write and
    one eval, of the last; and what comes to the same as before is none."""
    _turn(rig, True)
    runs, evals = rig.probe("AppColours.runs"), len(_evals(rig))
    qt = os.path.join(_files(rig), "qt.colors")
    try:
        for i in range(40):
            rig.probe("Colours.override('primary', '#%02x4080')" % (0x80 + i))
        rig.wait_probe("AppColours.done.includes('#a74080')", True, 15)
        _idle(rig)
        assert 'primary = "a74080"' in _text(os.path.join(_files(rig), "hyprland.lua"))
        # (a probe held up for longer than it waits may let one more by)
        ran = rig.probe("AppColours.runs") - runs
        assert ran <= 3, "%d writes for forty quick changes" % ran
        rig.wait_for(lambda: len(_evals(rig)) > evals, 10, what="the eval")
        assert len(_evals(rig)) - evals <= 3, _evals(rig)[evals:]
        # the same colours again: the file is not touched, so qtengine does
        # not have every program read it for nothing
        was = os.stat(qt)
        rig.probe("AppColours.write()")
        _idle(rig)
        now = os.stat(qt)
        assert (was.st_ino, was.st_mtime_ns) == (now.st_ino, now.st_mtime_ns)
        assert rig.probe("AppColours.report.changed") == []
    finally:
        rig.probe("Colours.overrides = ({})")
        _idle(rig)


def check_frame_borders_go_over_them(rig):
    """With appearance.windowBorders the frame's line colour stays on the
    borders: it comes last in the same eval."""
    try:
        rig.write_config({"appearance": {"windowBorders": True}})
        rig.wait_probe("Hypr.bordersWanted", True, 10)
        lua = rig.probe("Hypr.coloursLua")
        assert lua.endswith("; " + rig.probe("Hypr.bordersLua")), lua
    finally:
        rig.write_config({"appearance": {"windowBorders": False}})
        rig.wait_probe("Hypr.bordersWanted", False, 10)


def check_turned_off_it_all_comes_back(rig):
    """Turned off: dconf, qtengine's colours and the config directory are as
    they were, and Hyprland is told."""
    _turn(rig, True)
    _scheme(rig, "light")
    assert _dconf(rig)[INTERFACE + "color-scheme"] == "'prefer-light'"
    evals = len(_evals(rig))
    try:
        _turn(rig, False)
        assert _dconf(rig) == DCONF, _dconf(rig)
        assert os.listdir(_files(rig)) == ["qt.colors"], os.listdir(_files(rig))
        assert _text(os.path.join(_files(rig), "qt.colors")) == DEFAULT
        assert os.listdir(_path(rig, "config", "gtk-3.0")) == []
        assert _text(_path(rig, "config", "gtk-4.0", "gtk.css")) == OWN
        rig.wait_for(lambda: len(_evals(rig)) > evals, 10, what="the eval that gives Hyprland its own back")
        assert "reload config-only" in _evals(rig)[-1], _evals(rig)[-1]
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")
        _idle(rig)


def check_turned_off_while_the_shell_was_away(rig):
    """On as the shell went and off as it comes back: the colours are taken
    back then."""
    _turn(rig, True)
    _scheme(rig, "light")
    try:
        # (saved with the shell stopped, or it would see the change)
        rig.stop_shell()
        rig.write_config({"colours": {"apps": False}})
        rig.start_shell()
        rig.wait_for(lambda: os.listdir(_files(rig)) == ["qt.colors"], 20, what="the files to be gone")
        _idle(rig)
        assert _dconf(rig) == DCONF, _dconf(rig)
        assert _text(os.path.join(_files(rig), "qt.colors")) == DEFAULT
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")


def check_a_file_left_alone_is_told_of_once(rig):
    """The toast about the user's own gtk.css does not come again each time
    the shell starts."""
    said = "Toasts.toasts.filter(t => t.message.includes('gtk-4.0/gtk.css')).length"
    _turn(rig, True)
    rig.restart_shell()
    rig.wait_probe("AppColours.report !== null", True, 15)
    assert rig.probe("AppColours.report.refused.length") == 1
    assert rig.probe(said) == 0


@on_rig(lua=False, group="app-colours-late", files=RIG["files"])
def check_hyprland_that_answers_late_is_told(rig):
    """Turned off before Hyprland had said that it takes Lua: it is told as
    soon as it has. (Here it never does, and the check says it for it.)"""
    _turn(rig, True)
    _turn(rig, False)
    assert not _evals(rig)
    rig.probe("(Reserved.compositor = true, Hypr.applyHeld())")
    rig.wait_for(lambda: _evals(rig), 10, what="the eval that was owed")
    assert "reload config-only" in _evals(rig)[-1], _evals(rig)[-1]
    n = len(_evals(rig))
    rig.probe("Hypr.applyHeld()")
    rig.settle(1)
    assert len(_evals(rig)) == n


# ---- the script by itself ------------------------------------------------


def _script(d, *args):
    e = {"HOME": d, "PATH": os.path.join(d, "bin") + ":" + os.environ.get("PATH", ""), "PYTHONDONTWRITEBYTECODE": "1", "XDG_DATA_DIRS": "/nonexistent"}
    r = subprocess.run([sys.executable, SCRIPT, *args], env=e, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)


def _home():
    """A scratch home with the stand-in dconf on its PATH."""
    d = tempfile.mkdtemp(prefix="crit-app-colours-")
    os.makedirs(os.path.join(d, "bin"))
    with open(os.path.join(HERE, "stub.py")) as f:
        text = f.read()
    _put(os.path.join(d, "bin", "dconf"), "#!%s -I\n%s" % (sys.executable, text))
    os.chmod(os.path.join(d, "bin", "dconf"), 0o755)
    return d


def _put(path, text):
    with open(path, "w") as f:
        f.write(text)


def _roles(light):
    names = """primary onPrimary inversePrimary secondary tertiary onTertiary error onError success onSuccess red blue mauve
        background surfaceContainerLow surfaceContainer surfaceContainerHigh surfaceContainerHighest onSurface
        onSurfaceVariant outline outlineVariant shadow""".split()
    return json.dumps({**{n: "#1020%02x" % i for i, n in enumerate(names)}, "light": light})


@static
def check_only_its_own_files_are_written_over():
    """app-colours.py leaves a file, a link and a gtk.css that are not the
    shell's as they are, mends an empty or half-written one of its own, and
    puts back only what it set in dconf."""
    d = _home()
    try:
        state = os.path.join(d, ".local/state/criticality/app-colours")
        os.makedirs(state)
        lua, css, qt = (os.path.join(state, n) for n in ("hyprland.lua", "gtk.css", "qt.colors"))
        with open(lua, "w") as f:
            f.write("return {}\n")
        os.symlink("/nonexistent/theirs", css)
        with open(qt, "w"):
            pass
        os.makedirs(os.path.join(d, ".config/gtk-3.0"))
        os.symlink("/nonexistent/theirs", os.path.join(d, ".config/gtk-3.0/gtk.css"))

        r = _script(d, "apply", _roles(True))
        assert sorted(r["refused"]) == sorted([lua, css, os.path.join(d, ".config/gtk-3.0/gtk.css")]), r
        assert r["changed"] == ["qt.colors"] and r["gtk4"] == "made" and r["qt"] == "none", r
        assert _text(lua) == "return {}\n" and os.readlink(css) == "/nonexistent/theirs"
        # no such themes installed: only the preference is set
        with open(os.path.join(d, "bin", "dconf.json")) as f:
            assert json.load(f) == {INTERFACE + "color-scheme": "'prefer-light'"}

        # cut short, its first line still says whose it is
        whole = _text(qt)
        with open(qt, "w") as f:
            f.write(whole[:200])
        assert _script(d, "apply", _roles(True))["changed"] == ["qt.colors"] and _text(qt) == whole
        assert _script(d, "apply", _roles(True))["changed"] == []

        # a preference its owner has set since is theirs, and stays
        subprocess.run([os.path.join(d, "bin", "dconf"), "write", INTERFACE + "color-scheme", "'default'"], check=True)
        r = _script(d, "off")
        assert _text(lua) == "return {}\n" and os.path.islink(css) and not os.path.exists(os.path.join(d, ".config/gtk-4.0/gtk.css"))
        # (qtengine's path never goes empty)
        assert _text(qt) == whole and not os.path.exists(os.path.join(state, "state.json"))
        with open(os.path.join(d, "bin", "dconf.json")) as f:
            assert json.load(f) == {INTERFACE + "color-scheme": "'default'"}
    finally:
        shutil.rmtree(d)


@static
def check_a_gtk_css_added_to_is_its_owners():
    """Lines added to a gtk.css the shell made, under its first line, are
    neither written over by the next scheme nor taken away with `off`."""
    d = _home()
    try:
        css = [os.path.join(d, ".config/gtk-%d.0/gtk.css" % n) for n in (3, 4)]
        r = _script(d, "apply", _roles(True))
        assert (r["gtk3"], r["gtk4"]) == ("made", "made"), r
        mine = _text(css[0]) + "button { color: red; }\n"
        _put(css[0], mine)
        r = _script(d, "apply", _roles(False))
        assert (r["gtk3"], r["gtk4"], r["refused"]) == ("reads it", "made", []), r
        assert _text(css[0]) == mine
        # adw-gtk3's own blue is over GTK 4's accent without this
        assert "--accent-bg-color: @accent_bg_color" in _text(css[1])
        _script(d, "off")
        assert _text(css[0]) == mine and not os.path.exists(css[1])
    finally:
        shutil.rmtree(d)


@static
def check_one_thing_that_fails_does_not_stop_the_rest():
    """A folder that can't be written in: said, once, and the rest is done. A
    dconf that does nothing is not reported as set, and what was there before
    is kept until it can be put back."""
    d = _home()
    try:
        state = os.path.join(d, ".local/state/criticality/app-colours")
        store, dconf = os.path.join(d, "bin", "dconf.json"), os.path.join(d, "bin", "dconf")
        _put(store, json.dumps({INTERFACE + "color-scheme": "'prefer-dark'"}))
        # (no folder but a file, so that it fails for root too)
        os.makedirs(os.path.join(d, ".config"))
        _put(os.path.join(d, ".config/gtk-3.0"), "")
        css = os.path.join(d, ".config/gtk-3.0/gtk.css")
        r = _script(d, "apply", _roles(True))
        assert r["gtk3"] == "can't be made" and r["refused"] == r["news"] == [css], r
        assert r["gtk4"] == "made" and "hyprland.lua" in r["changed"] and r["theme"]["color-scheme"] == "prefer-light", r
        r = _script(d, "apply", _roles(True))
        assert r["refused"] == [css] and r["news"] == [], r

        works = _text(dconf)
        _put(dconf, "#!/bin/sh\nexit 1\n")
        _script(d, "off")
        assert os.path.exists(os.path.join(state, "state.json"))
        _put(dconf, works)
        _script(d, "off")
        assert not os.path.exists(os.path.join(state, "state.json"))
        assert json.loads(_text(store)) == {INTERFACE + "color-scheme": "'prefer-dark'"}

        # it reads and can't write, as with no dconf service on the bus
        writes = '    if args[:1] == ["write"]'
        assert writes in works
        _put(dconf, works.replace(writes, writes + ":\n        return 1\n" + writes))
        r = _script(d, "apply", _roles(True))
        assert r["theme"] is None, r
    finally:
        shutil.rmtree(d)


@static
def check_theme_pairs_are_found():
    """The light and dark one of a pair of themes, by the ways they are
    named; with no such other installed, the one that is on."""
    spec = importlib.util.spec_from_file_location("app_colours", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    have = {"adw-gtk3", "adw-gtk3-dark", "Papirus", "Papirus-Dark", "Papirus-Light", "Breeze", "Breeze-Dark", "Adwaita"}
    mod.installed = lambda kind, name: name in have
    for name, light, want in [
        ("adw-gtk3-dark", True, "adw-gtk3"),
        ("adw-gtk3", False, "adw-gtk3-dark"),
        ("adw-gtk3", True, "adw-gtk3"),
        ("Papirus-Dark", True, "Papirus-Light"),
        ("Papirus-Light", False, "Papirus-Dark"),
        ("Papirus", False, "Papirus-Dark"),
        ("Breeze-Dark", True, "Breeze"),
        ("Adwaita", False, "Adwaita"),
        ("Nordic-dark", True, "Nordic-dark"),
        ("Highlight", False, "Highlight"),
    ]:
        assert mod.sibling("themes", name, light) == want, (name, light, mod.sibling("themes", name, light), want)
