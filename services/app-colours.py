# services/app-colours.py
"""The colours of the programs outside the shell, for services/AppColours.qml.

    app-colours.py apply JSON   the scheme's roles ({"primary": "#ff474c", ...,
                                "light": false}): write what other programs read
    app-colours.py off          take it back

What it writes, in $XDG_STATE_HOME/criticality/app-colours:

    gtk.css        GTK 3 and 4's named colours
    qt.colors      a KDE colour scheme, for qtengine
    hyprland.lua   a table of the scheme's colours, for a Hyprland Lua config
    state.json     what dconf held before, what was put there, and which
                   files were told of as left alone

and, for GTK's light or dark preference, its theme and the icon theme,
three dconf keys. ~/.config/gtk-{3,4}.0/gtk.css is made only where there is
none: it takes gtk.css in, and goes again with `off`.

Every file it makes says so in its first line, and only such a file is ever
written over or taken away; a gtk.css of its own that has had lines added is
its owner's from then on. The one other it takes the place of is a file
that offers itself (SEED in its first line: qt.colors, put there by whoever
set qtengine up so that the path is never empty): a copy is kept beside it
and put back by `off`.

Files are written whole (a new one renamed over the old) and only when what
they say changes: qtengine has every open program read its colours again at
each write.

One line of JSON comes back: "changed" (the files written or taken away),
"refused" (paths left alone, for they are not the shell's), "news" (those of
them not told of before), "gtk3", "gtk4" and "qt" (how each is hooked up:
"made", "reads it", "not the shell's", "can't be made", "none") and "theme"
(what the three keys were set to; null where dconf did not do it).
"""

import json
import os
import re
import subprocess
import sys

MADE = "Made by criticality-shell"
SEED = "criticality-shell's default"

HOME = os.environ.get("HOME", "")


def xdg(name, default):
    return os.environ.get(name) or os.path.join(HOME, default)


CONFIG = xdg("XDG_CONFIG_HOME", ".config")
DIR = os.path.join(xdg("XDG_STATE_HOME", ".local/state"), "criticality", "app-colours")
# how a program's own file is known to take one of these in, however it
# writes the way there
MARK = "criticality/app-colours/"

INTERFACE = "/org/gnome/desktop/interface/"

report = {"changed": [], "refused": [], "news": [], "gtk3": "none", "gtk4": "none", "qt": "none", "theme": None}


# ---- files ---------------------------------------------------------------


def text_of(path):
    """What a file holds; None for none, or for one that can't be read."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def first_line(path):
    return (text_of(path) or "").split("\n", 1)[0]


def ours(path):
    """A plain file (never a link) that says the shell made it."""
    return os.path.isfile(path) and not os.path.islink(path) and MADE in first_line(path)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    new = "%s.new.%d" % (path, os.getpid())
    try:
        with open(new, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(new, path)
    except OSError:
        if os.path.exists(new):
            os.unlink(new)
        raise


def put(name, text):
    """One of the shell's own files, in its state directory."""
    path = os.path.join(DIR, name)
    if os.path.lexists(path) and not ours(path):
        # an empty one has nothing to lose
        if os.path.islink(path) or not os.path.isfile(path) or (os.path.getsize(path) > 0 and SEED not in first_line(path)):
            report["refused"].append(path)
            return
        if os.path.getsize(path) > 0:
            write(path + ".default", text_of(path))
    if text_of(path) != text:
        write(path, text)
        report["changed"].append(name)


def take_back(name):
    path = os.path.join(DIR, name)
    default = text_of(path + ".default")
    if default:
        if ours(path) or not os.path.lexists(path):
            write(path, default)
            report["changed"].append(name)
        os.unlink(path + ".default")
    # qtengine is told a path, and Qt's colours without that file are KDE's
    # light ones: with nothing to put back, the last colours stay
    elif ours(path) and name != "qt.colors":
        os.unlink(path)
        report["changed"].append(name)


# adw-gtk3's GTK 4 half pins this to a blue of its own, whatever accent_bg_color
# is. (Its own line, for GTK 3 has no such variables and would grumble.)
ACCENT = ":root { --accent-bg-color: @accent_bg_color; }"


def untouched(path):
    """A gtk.css as hook() makes it. One with more in it has been taken over
    by its owner, who left our first line standing."""
    if not ours(path):
        return False
    lines = [n.strip() for n in text_of(path).split("\n")[1:]]
    return all(n in ("", ACCENT) or re.fullmatch(r'@import url\("file://[^"]*%sgtk\.css"\);' % MARK, n) for n in lines)


def hook(version):
    """~/.config/gtk-N.0/gtk.css, which a program reads as it starts."""
    path = os.path.join(CONFIG, "gtk-%d.0" % version, "gtk.css")
    text = (
        "/* %s (colours.apps): made because there was none, and taken away when that is turned off. "
        "Add to it or put your own in its place, and it is yours; keep the import for the shell's colours. */\n"
        '@import url("file://%s");\n' % (MADE, os.path.join(DIR, "gtk.css"))
    ) + (ACCENT + "\n" if version == 4 else "")
    if untouched(path) or not os.path.lexists(path):
        try:
            if text_of(path) != text:
                write(path, text)
        except OSError:
            # a folder that can't be written in (one linked from the Nix
            # store): the rest goes on without it
            report["refused"].append(path)
            return "can't be made"
        return "made"
    if MARK + "gtk.css" in (text_of(path) or ""):
        return "reads it"
    report["refused"].append(path)
    return "not the shell's"


def qt_hook():
    config = text_of(os.path.join(CONFIG, "qtengine", "config.json"))
    if config is None:
        return "none"
    return "reads it" if MARK + "qt.colors" in config else "not the shell's"


# ---- what they say -------------------------------------------------------


def gtk_css(c):
    """GTK's named colours: libadwaita's, which adw-gtk3 has for GTK 3 and
    plain GTK, and the older theme_* ones."""
    names = [
        ("accent_color", c["primary"]),
        ("accent_bg_color", c["primary"]),
        ("accent_fg_color", c["onPrimary"]),
        ("window_bg_color", c["background"]),
        ("window_fg_color", c["onSurface"]),
        ("view_bg_color", c["background"]),
        ("view_fg_color", c["onSurface"]),
        ("headerbar_bg_color", c["background"]),
        ("headerbar_fg_color", c["onSurface"]),
        ("headerbar_backdrop_color", c["background"]),
        ("popover_bg_color", c["background"]),
        ("popover_fg_color", c["onSurface"]),
        ("dialog_bg_color", c["background"]),
        ("dialog_fg_color", c["onSurface"]),
        ("card_bg_color", c["background"]),
        ("card_fg_color", c["onSurface"]),
        ("thumbnail_bg_color", c["background"]),
        ("thumbnail_fg_color", c["onSurface"]),
        ("sidebar_bg_color", c["background"]),
        ("sidebar_fg_color", c["onSurface"]),
        ("sidebar_border_color", c["background"]),
        ("sidebar_backdrop_color", c["background"]),
        ("secondary_sidebar_bg_color", c["background"]),
        ("secondary_sidebar_fg_color", c["onSurface"]),
        ("secondary_sidebar_border_color", c["background"]),
        ("secondary_sidebar_backdrop_color", c["background"]),
        ("destructive_color", c["error"]),
        ("destructive_bg_color", c["error"]),
        ("destructive_fg_color", c["onError"]),
        ("error_color", c["error"]),
        ("error_bg_color", c["error"]),
        ("error_fg_color", c["onError"]),
        ("warning_color", c["tertiary"]),
        ("warning_bg_color", c["tertiary"]),
        ("warning_fg_color", c["onTertiary"]),
        ("success_color", c["success"]),
        ("success_bg_color", c["success"]),
        ("success_fg_color", c["onSuccess"]),
        ("theme_bg_color", c["background"]),
        ("theme_fg_color", c["onSurface"]),
        ("theme_base_color", c["background"]),
        ("theme_text_color", c["onSurface"]),
        ("theme_selected_bg_color", "alpha(%s, 0.15)" % c["primary"]),
        ("theme_selected_fg_color", c["primary"]),
        # the shell's own: a plate on that background, for a style sheet
        # that wants one (Thunar's in the author's dotfiles)
        ("criticality_plate", c["surfaceContainerLow"]),
    ]
    return "/* %s (colours.apps): GTK's colours, written again as the scheme changes. */\n%s" % (
        MADE,
        "".join("@define-color %s %s;\n" % n for n in names),
    )


def kde_colours(c):
    """A KDE colour scheme (KColorScheme): what qtengine makes Qt's palette of."""
    base = {
        "DecorationFocus": "primary",
        "DecorationHover": "primary",
        "ForegroundActive": "onSurface",
        "ForegroundInactive": "outline",
        "ForegroundLink": "blue",
        "ForegroundNegative": "red",
        "ForegroundNeutral": "tertiary",
        "ForegroundNormal": "onSurface",
        "ForegroundPositive": "success",
        "ForegroundVisited": "mauve",
    }
    quiet = {"ForegroundNormal": "onSurfaceVariant"}
    header = {"BackgroundAlternate": "surfaceContainer", "BackgroundNormal": "surfaceContainer", **quiet}
    groups = {
        "Colors:Button": {"BackgroundAlternate": "outlineVariant", "BackgroundNormal": "surfaceContainerHigh"},
        "Colors:Complementary": {"BackgroundAlternate": "background", "BackgroundNormal": "surfaceContainer", **quiet},
        "Colors:Header": header,
        "Colors:Header][Inactive": header,
        "Colors:Selection": {
            "BackgroundAlternate": "primary",
            "BackgroundNormal": "primary",
            "DecorationHover": "secondary",
            "ForegroundActive": "onPrimary",
            "ForegroundInactive": "onPrimary",
            "ForegroundNormal": "onPrimary",
        },
        "Colors:Tooltip": {"BackgroundAlternate": "outlineVariant", "BackgroundNormal": "surfaceContainer"},
        "Colors:View": {
            "BackgroundAlternate": "surfaceContainer",
            "BackgroundNormal": "background",
            "DecorationHover": "inversePrimary",
        },
        "Colors:Window": {
            "BackgroundAlternate": "outlineVariant",
            "BackgroundNormal": "surfaceContainer",
            "ForegroundActive": "blue",
            **quiet,
        },
    }
    out = ["# %s (colours.apps): Qt's colours, written again as the scheme changes." % MADE]

    def group(name, rows):
        out.extend(["[%s]" % name, *("%s=%s" % r for r in rows), ""])

    group("ColorEffects:Disabled", [
        ("Color", c["surfaceContainer"]), ("ColorAmount", 0.5), ("ColorEffect", 3), ("ContrastAmount", 0),
        ("ContrastEffect", 0), ("IntensityAmount", 0), ("IntensityEffect", 0),
    ])
    group("ColorEffects:Inactive", [
        ("ChangeSelectionColor", "true"), ("Color", c["background"]), ("ColorAmount", 0.025), ("ColorEffect", 0),
        ("ContrastAmount", 0.1), ("ContrastEffect", 0), ("Enable", "true"), ("IntensityAmount", 0), ("IntensityEffect", 0),
    ])
    for name, own in groups.items():
        group(name, sorted((k, c[role]) for k, role in {**base, **own}.items()))
    group("General", [("ColorScheme", "Criticality"), ("Name", "Criticality"), ("shadeSortColumn", "true")])
    group("KDE", [("contrast", 4)])
    group("WM", [
        ("activeBackground", c["surfaceContainerHighest"]), ("activeBlend", c["onSurface"]),
        ("activeForeground", c["onSurface"]), ("inactiveBackground", c["surfaceContainer"]),
        ("inactiveBlend", c["onSurfaceVariant"]), ("inactiveForeground", c["onSurfaceVariant"]),
    ])
    return "\n".join(out)


HYPRLAND = ["primary", "onPrimary", "inversePrimary", "secondary", "outline", "onSurfaceVariant", "surfaceContainer", "shadow"]


def hyprland_lua(c):
    """The scheme as hex without its '#', as Hyprland writes a colour."""
    return "-- %s (colours.apps): the scheme's colours, written again as it changes.\nreturn {\n%s}\n" % (
        MADE,
        "".join('    %s = "%s",\n' % (n, c[n].lstrip("#")) for n in HYPRLAND),
    )


# ---- the desktop's preference, over dconf --------------------------------


def dconf(*args):
    """dconf's answer, stripped; None where it can't be asked. (Not
    gsettings: it needs the schemas on XDG_DATA_DIRS, which NixOS leaves out.)"""
    try:
        r = subprocess.run(["dconf", *args], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def installed(kind, name):
    data = [xdg("XDG_DATA_HOME", ".local/share")]
    data += (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    places = [os.path.join(HOME, "." + kind)] + [os.path.join(d, kind) for d in data if d]
    return any(os.path.isdir(os.path.join(p, name)) for p in places)


def sibling(kind, name, light):
    """The light or dark one of a pair of themes, by how they are named
    ("adw-gtk3" and "adw-gtk3-dark", "Papirus-Light" and "Papirus-Dark"); the
    same one where there is no such other installed."""
    m = re.fullmatch(r"(.+)[-_](dark|light)", name, re.I)
    base, now = (m[1], m[2].lower()) if m else (name, "")
    want = "light" if light else "dark"
    # (one that names neither is taken for the light one)
    if now == want or (light and not now):
        return name
    for other in [base + "-" + want, base + "-" + want.title(), base + "_" + want] + ([base] if light else []):
        if installed(kind, other):
            return other
    return name


def unquote(value):
    return value[1:-1] if value and value[0] == value[-1] == "'" else value


STATE = os.path.join(DIR, "state.json")


def state():
    try:
        s = json.loads(text_of(STATE) or "")
        return s if isinstance(s.get("before"), dict) and isinstance(s.get("put"), dict) else None
    except (ValueError, AttributeError):
        return None


def keep(kept):
    text = json.dumps({"made": MADE, "before": kept["before"], "put": kept["put"], "told": kept.get("told", [])}) + "\n"
    if text_of(STATE) != text:
        write(STATE, text)


def set_theme(light):
    keys = ["color-scheme", "gtk-theme", "icon-theme"]
    now = {k: dconf("read", INTERFACE + k) for k in keys}
    if None in now.values():
        return
    kept = state()
    want = {"color-scheme": "'prefer-light'" if light else "'prefer-dark'"}
    for key, kind, unset in [("gtk-theme", "themes", "Adwaita"), ("icon-theme", "icons", "")]:
        name = unquote(now[key]) or unset
        other = sibling(kind, name, light) if name else ""
        if other != name:
            want[key] = "'%s'" % other
    # what was there is written down before anything is changed
    for key in keys:
        kept["before"].setdefault(key, now[key])
        if now[key] != kept["put"].get(key, now[key]):
            # set to something else since, by its owner: that is what `off`
            # leaves
            kept["before"][key] = now[key]
        kept["put"][key] = want.get(key, now[key])
    keep(kept)
    # (it reads without its service, but cannot write)
    done = [dconf("write", INTERFACE + k, v) for k, v in want.items() if now[k] != v]
    if None not in done:
        report["theme"] = {k: unquote(v) for k, v in kept["put"].items()}


def restore_theme():
    """False where dconf did not do it."""
    kept = state()
    if not kept:
        return True
    done = []
    for key, was in kept["before"].items():
        now = dconf("read", INTERFACE + key)
        done.append(now)
        # only what still says what the shell put there
        if now is not None and now == kept["put"].get(key) != was:
            done.append(dconf("write", INTERFACE + key, was) if was else dconf("reset", INTERFACE + key))
    return None not in done


# --------------------------------------------------------------------------


def apply(c):
    # first of all: while it is there the shell knows there is something to
    # take back, whatever stops this half way
    keep(state() or {"before": {}, "put": {}})
    put("gtk.css", gtk_css(c))
    put("qt.colors", kde_colours(c))
    put("hyprland.lua", hyprland_lua(c))
    report["gtk3"] = hook(3)
    report["gtk4"] = hook(4)
    report["qt"] = qt_hook()
    set_theme(bool(c["light"]))
    kept = state()
    report["news"] = [p for p in report["refused"] if p not in kept.get("told", [])]
    keep({**kept, "told": report["refused"]})


def off():
    restored = restore_theme()
    for version in (3, 4):
        path = os.path.join(CONFIG, "gtk-%d.0" % version, "gtk.css")
        if untouched(path):
            os.unlink(path)
    for name in ("gtk.css", "qt.colors", "hyprland.lua"):
        take_back(name)
    # what the three keys were is kept until they are that again: the shell
    # tries once more at its next start
    if restored and os.path.exists(STATE):
        os.unlink(STATE)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "apply":
        apply(json.loads(sys.argv[2]))
    elif sys.argv[1:] == ["off"]:
        off()
    else:
        sys.exit("app-colours.py apply JSON | off")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
