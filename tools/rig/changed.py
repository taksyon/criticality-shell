#!/usr/bin/env python3
# tools/rig/changed.py
"""Which checks a change can break: what `tools/rig/run --changed [BASE]`
runs.

The files changed against BASE (by default the merge-base with
origin/main, and what is staged, unstaged or untracked in the work tree)
pick the checks. Every file is first looked up in RULES, the one table of
this choice:

    full    the whole suite. The file is shared (components/, config/,
            the frame, the bar, the singletons every part reads, the
            plugin, nix/, the rig itself), or nothing says where it is used
    own     a check file: all of its checks, and the checks that share a
            rig with them (what one leaves behind meets the next)
    named   no rig check runs it (docs, packaging, the Hyprland plugin and
            config, a generator, a sound, a check's helper): the checks whose text
            names the file, if any
    area    a file of the shell (modules/, services/, assets/, hypr/):
            the checks that name it or what it is part of, as below

A file that no rule knows gives the whole suite.

For an area file the choice spreads through the tree, by what the QML
itself says:

1. The file, and every QML file that uses it, as far up as the uses go:
   a type used where it can be seen (the same folder, or a folder it
   imports), a singleton, a file named in a string ("../radios/X.qml",
   "Maths.js", "qs.modules.files.FilesWindow", an asset's name). A use
   from a shared file (the frame, shell.qml, the registry of apps) ends
   the climb there: such a file holds the feature but does not add its
   own words. An asset (a picture, a sound, a scheme) used by a shared
   file is part of what every check sees, so that gives the whole suite,
   and so does a file that met a shared file on the way up when no rig
   check has any of its words (a singleton read only by the bar's logo
   and the background's core, until a check names it). A file that is not QML which
   nothing in the shell names gives the whole suite too, unless a check
   names the file itself (a word of its stem by chance does not count).
2. The words of each file reached: its type name, its folder
   (modules/planner gives "planner"), the IPC targets it says, and for a
   window of an app in services/ShellApps.qml that entry's key, IPC
   target, command and title (and "ShellApps", for the checks that go
   through every entry). The changed file itself gives more: its titles
   and objectNames, the properties, functions and signals it declares
   (names of two parts or more: "panelFaceFixed", not "shown"), and the
   singletons of its own it reads (one used by few parts).
3. A check is picked when its text has one of those words: the check's
   own source, the helpers and constants of its file it uses (as far as
   they go), the values a generated check was made with, and its rig's
   options. Words are compared as runs of lower-case parts, so
   "plant-room", "plantRoom" and "Plant room" are the same word.

Always picked: the static checks (no rig), and whenever a file of the
shell changed, the checks in ALWAYS, which hold the whole shell to
something (check_load.py: it comes up with no error line; and it writes
nothing outside the scratch dir). A change that stops the shell from
coming up fails check_load.py, whatever else it breaks. And with any
check picked, the checks of its rig that read the rig's whole log or
start its shell again (WHOLE_RIG): they meet what every check before
them there did.

Leaving out a check that could break is the one thing this must not do,
so where it cannot tell it runs more. What it does not see: two checks on
one rig, where a change makes the first leave something behind for the
second that it would not before; and an error line from a timer of the
changed part, which lands on whatever check runs then. Run the whole
suite before a merge.

    tools/rig/changed.py [--repo DIR] [--base BASE] [--json] [PATH...]

prints the choice for the paths (default: the changed files), without
running anything. `tools/rig/run --changed --list` is the usual way.
"""

import argparse
import fnmatch
import importlib.machinery
import importlib.util
import inspect
import json
import os
import re
import subprocess
import sys
import types

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))

FULL, OWN, NAMED, AREA = "full", "own", "named", "area"

# (pattern, kind, why[, more words to look for]). The first pattern that
# matches a path (fnmatch, where * also matches /) says what it is.
RULES = [
    # the shell's shared parts: every check runs on them
    ("shell.qml", FULL, "the shell's root, which every check starts from"),
    ("components/*", FULL, "a shared component, used all over the shell"),
    ("config/*", FULL, "Config, Tokens or Assets, which every part reads"),
    ("modules/drawers/*", FULL, "the frame window, which holds every plate and panel"),
    ("modules/bar/*", FULL, "the bar, on show under every check"),
    ("modules/background/*", FULL, "the desktop's background, under every picture"),
    ("modules/rig/*", FULL, "the rig's probe, which every check reads through"),
    ("services/ShellState.qml", FULL, "ShellState, the state every part shares"),
    ("services/ShellApps.qml", FULL, "the registry of the shell's apps"),
    ("services/ShellApp.qml", FULL, "an entry of the registry of apps"),
    ("services/ShellPlates.qml", FULL, "the registry of the frame's plates"),
    ("services/ShellPlate.qml", FULL, "an entry of the registry of plates"),
    ("services/ShellJson.qml", FULL, "the reading and writing of shell.json"),
    ("services/StateFile.qml", FULL, "the reading and writing of every state file"),
    ("services/Windows.qml", FULL, "the keepers of every app's window"),
    ("services/WindowKeep.qml", FULL, "the keeper of an app's window"),
    ("services/Hypr.qml", FULL, "the shell's view of Hyprland"),
    ("services/Stacking.qml", FULL, "the stacking of every plate"),
    ("services/Toasts.qml", FULL, "the toasts, which any part raises"),
    ("services/FrameTools.qml", FULL, "the frame's tools, on show under every check"),
    ("services/Scroll.qml", FULL, "scrolling, shared by many parts"),
    ("services/Time.qml", FULL, "the clock, read by many parts"),
    # what anything can feed: another program over D-Bus, the assistant,
    # a check's own notify-send, every Hyprland event and every panel
    ("modules/notifications/*", FULL, "the notifications, which any program or part can post"),
    ("services/Look.qml", FULL, "the two looks, which every shared component asks"),
    ("services/LookSet.qml", FULL, "what a look says, which every shared component asks"),
    ("services/Notifs.qml", FULL, "the notifications, which any program or part can post"),
    ("services/Logging.qml", FULL, "the shell's log, fed by every Hyprland event and every panel asked for"),
    ("assets/shell.default.json", FULL, "the defaults of every setting"),
    ("assets/scheme/criticality-dark.txt", FULL, "the default colour scheme, in every picture"),
    ("plugin/*", FULL, "the C++ plugin, built into the package"),
    ("helper/*", FULL, "a helper built into the package"),
    ("nix/*", FULL, "the package and the rig's tools are built from nix/"),
    ("CMakeLists.txt", FULL, "the plugin's build"),
    ("flake.nix", FULL, "the flake"),
    ("flake.lock", FULL, "the flake's inputs"),
    ("tools/fake-hyprland.py", FULL, "the rig's fake Hyprland"),
    # the rig and its checks
    # (its measuring checks are in no run but `tools/rig/run --cpu`, so
    # this picks nothing but the static checks, its own among them)
    ("tools/rig/checks/check_cpu.py", NAMED, "the CPU checks, which run alone (tools/rig/run --cpu)"),
    ("tools/rig/checks/cpu_baseline.json", NAMED, "the CPU checks' budgets, which only tools/rig/run --cpu measures against"),
    ("tools/rig/checks/check_*.py", OWN, "a check file"),
    ("tools/rig/checks/*", NAMED, "a check's helper"),
    ("tools/rig/README.md", NAMED, "the rig's docs"),
    # (only a tab whose engine is codex runs it)
    ("tools/rig/fake_codex.py", NAMED, "the rig's codex", ["codex"]),
    ("tools/rig/changed.py", NAMED, "this choice (its own check is static)"),
    ("tools/rig/remote.py", NAMED, "the run on another machine (its own check is static)"),
    ("tools/rig/*", FULL, "the rig itself"),
    # the root of an app process, its links and its stand-ins for the core's
    # services: the core loads none of them, and the checks that start an
    # app say so (their own names would pick half the suite: "Hypr"), the
    # editor's by its setting
    ("apps/*", NAMED, "part of an app process, which the shell itself does not load", ["app process", "AppProcess", "ownProcess"]),
    # what no rig check runs
    ("tools/gen-*.py", NAMED, "a generator, run by hand"),
    ("tools/check-settings.py", NAMED, "a static check's script"),
    ("tools/check-ipc.py", NAMED, "a static check's script"),
    ("tools/check-map.py", NAMED, "a static check's script"),
    ("tools/check-hover-links.py", NAMED, "looks the hover card's links up on the network, run by hand", ["hoverCard"]),
    ("CLAUDE.md", NAMED, "docs"),
    ("docs/*", NAMED, "docs"),
    ("README.md", NAMED, "docs"),
    ("LICENSE", NAMED, "the licence"),
    (".gitignore", NAMED, "git's ignore list"),
    (".luarc.json", NAMED, "the Lua language server's settings"),
    ("packaging/criticality-reader.desktop", NAMED, "the reader's .desktop entry, installed by the package"),
    ("packaging/criticality-soundtrim.desktop", NAMED, "the sound trimmer's .desktop entry, installed by the package", ["soundtrim"]),
    ("packaging/criticality.portal", NAMED, "the file chooser portal's own file, installed by the package", ["portal"]),
    ("packaging/criticality-portal.service.in", NAMED, "what D-Bus starts for the file chooser portal", ["portal"]),
    ("packaging/*", NAMED, "packaging, not used by the rig"),
    ("hyprland-plugin/*", NAMED, "the shell's Hyprland plugin, which the rig has no Hyprland for"),
    ("assets/words/README.md", NAMED, "docs"),
    ("assets/docs/*", NAMED, "what the editor's hover card says of a word", ["assets/docs", "hoverCard"]),
    ("assets/links/*", NAMED, "what the link window's Firefox is told", ["links.open", "Links"]),
    # every change adds an entry to it: only the checks of the file itself
    ("assets/NEWS.md", NAMED, "what is new, which the handover plate lists", ["assets/NEWS.md"]),
    # there is no sound in a rig: only the static check of their names
    ("assets/sounds/*", NAMED, "a sound, and the rig has none"),
    # a colour scheme other than the default: the checks of the schemes
    ("assets/scheme/*", NAMED, "a colour scheme, on show only when it is picked", ["scheme", "schemes"]),
    ("hypr/restart.sh", NAMED, "run by Hyprland, not by the shell"),
    ("hypr/standins/*", NAMED, "run by hypr/restart.sh, for a Hyprland the rig has not"),
    ("hypr/tests/*", NAMED, "the restart's tests in a VM"),
    ("hypr/share-picker.sh", NAMED, "run by the screen-share portal, not by the shell"),
    # (the shell names it only in comments, and the fake Hyprland reads none)
    ("hypr/criticality.lua", NAMED, "the Hyprland config, which the rig has no Hyprland for"),
    # the shell's own files
    ("modules/*", AREA, ""),
    ("services/*", AREA, ""),
    ("assets/*", AREA, ""),
    ("hypr/*", AREA, ""),
]

# Checks that hold the whole shell to something, run for any change to the
# shell: it comes up with no error line and its parts answer
# (check_load.py), and it keeps every file it writes in the scratch dir
ALWAYS = ["check_load.*", "check_settings.check_state_lands_in_the_scratch_dir"]

# tools/rig/run --smoke: a quick look at the whole shell, about 20 s: it
# starts and reads its settings, one window, one panel, one layer, and a
# shell that comes back after it is killed
SMOKE = ["check_static.*", "check_load.*", "check_windows.check_window_opens_at_its_size", "check_windows.check_bar_battery",
         "check_windows.check_layer_cheatsheet", "check_rig.check_restart"]

# what a check does that meets all that the checks before it on its rig
# did: the whole log read, or the shell started again
WHOLE_RIG = re.compile(r"\blog_errors\(\s*\)|\b(restart_shell|start_shell|stop_shell)\(")

# A singleton of services/ that this many module folders or more use is
# shared: the whole suite (beside the ones RULES names)
SHARED_USERS = 10
# singletons a file reads that count as its own words: those that fewer
# module folders than this use
OWN_SINGLETON_USERS = 6

# where the shell's QML is
QML_TOPS = ("shell.qml", "components", "config", "modules", "services")
# what a QML file may name in a string (pictures, scripts, data)
TREE_TOPS = ("assets", "components", "config", "hypr", "modules", "services", "shell.qml")

# single words too common to pick a check by
STOP = {"window", "open", "close", "toggle", "show", "content", "wrapper", "panel", "pane", "plate", "item", "list",
        "row", "button", "key", "keys", "menu", "header", "view", "page", "field", "box", "text", "label", "icon",
        "rig", "shell", "check", "state", "root", "main", "model", "card", "bar", "tab", "line", "entry", "section",
        "log", "error", "errors", "name", "names", "time", "ready", "done", "run", "file", "files", "tools"}

TOKEN = re.compile(r"[A-Z]+(?=[A-Z][a-z])|[A-Z]?[a-z]+|[A-Z]+|\d+")


def words(text):
    """The lower-case parts of a text: "plantRoomOpen" -> plant room open."""
    return [t.lower() for t in TOKEN.findall(text)]


def phrase(text):
    """A word as it is looked for: its parts between spaces."""
    w = words(text)
    return " " + " ".join(w) + " " if w else ""


def rule_for(path):
    """(kind, why, more words) of the first rule for a path."""
    for rule in RULES:
        if fnmatch.fnmatchcase(path, rule[0]):
            return rule[1], rule[2], (rule[3] if len(rule) > 3 else [])
    return FULL, "a file no rule of tools/rig/changed.py knows", []


# ---- the files changed ------------------------------------------------


def _git(repo, *args):
    r = subprocess.run(["git", "-C", repo] + list(args), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, text=True)
    if r.returncode != 0:
        raise RuntimeError("git %s: %s" % (" ".join(args), r.stderr.strip()))
    return r.stdout


def changed_paths(base=None, repo=REPO):
    """(paths, what they are against): the files that differ between the
    merge-base of HEAD and BASE (origin/main by default) and the work
    tree, staged or not, and the untracked ones. A renamed file counts
    under both names."""
    base = base or "origin/main"
    mb = _git(repo, "merge-base", "HEAD", base).strip()
    out = _git(repo, "diff", "--name-only", "--no-renames", "-z", mb)
    out += _git(repo, "ls-files", "--others", "--exclude-standard", "-z")
    paths = sorted({p for p in out.split("\0") if p})
    return paths, "%s (the merge-base with %s)" % (mb[:10], base)


# ---- the shell's tree -------------------------------------------------


class Tree:
    """The QML of a tree and who uses what."""

    def __init__(self, repo):
        self.repo = repo
        self.text = {}
        for top in QML_TOPS:
            full = os.path.join(repo, top)
            if os.path.isfile(full):
                self.text[top] = self._read(full)
            for d, _, fs in os.walk(full):
                for f in fs:
                    if f.endswith((".qml", ".js")):
                        p = os.path.relpath(os.path.join(d, f), repo)
                        self.text[p] = self._read(os.path.join(d, f))
        # what each file says, its comments left out: its names and imports
        self.code = {p: strip_comments(t) for p, t in self.text.items()}
        self.idents = {p: set(re.findall(r"[A-Za-z_]\w*", c)) for p, c in self.code.items()}
        self.imports = {p: dict(re.findall(r"^\s*import (qs\.[\w.]+)[ \t]*(?:as[ \t]+(\w+))?", c, re.M)) for p, c in self.code.items()}
        stems = {}
        for p in self.text:
            if p.endswith(".qml"):
                stems.setdefault(stem(p), []).append(p)
        self.unique = {s for s, ps in stems.items() if len(ps) == 1}
        # every singleton (services/, and the few in modules/) and the
        # module folders that use it
        self.module_users = {}
        for p in self.text:
            if p.endswith(".qml") and (p.startswith("services/") or re.search(r"^pragma Singleton", self.code[p], re.M)):
                self.module_users[p] = {folder(u) for u in self.users(p) if u.startswith("modules/")} - {folder(p)}
        self.apps = self._apps()

    @staticmethod
    def _read(path):
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return ""

    def _apps(self):
        """The entries of services/ShellApps.qml: [{field: value}]."""
        text = self.text.get("services/ShellApps.qml", "")
        out = []
        for block in re.split(r"\n\s*ShellApp \{", text)[1:]:
            fields = dict(re.findall(r'^\s*(key|ipc|command|title|window|name): "([^"]*)"', block, re.M))
            if fields:
                out.append(fields)
        return out

    def shared(self, path):
        """Why a file is shared, or None."""
        kind, why, _more = rule_for(path)
        if kind == FULL:
            return why
        users = self.module_users.get(path)
        if users is not None and len(users) >= SHARED_USERS:
            return "a singleton that %d module folders use" % len(users)
        return None

    def users(self, path):
        """The QML and JS files that use this one (comments do not count)."""
        name = os.path.basename(path)
        s = stem(path)
        here = os.path.dirname(path)
        mod = module_of(path) if path.endswith(".qml") else None
        out = set()
        for p, code in self.code.items():
            if p == path:
                continue
            if name in code:
                out.add(p)
            elif mod is None:
                continue
            elif s in self.idents[p] and (os.path.dirname(p) == here or mod in self.imports[p]):
                # a type is seen in its own folder, and where its module is imported
                out.add(p)
            elif (mod + "." + s) in code:
                out.add(p)
            elif self.imports[p].get(mod) and (self.imports[p][mod] + "." + s) in code:
                # import qs.modules.x as X, then X.Type
                out.add(p)
        return out

    def referrers(self, path):
        """The QML and JS files that name a file that is not QML (an asset,
        a script): by its name, or for a sound or a picture by its stem."""
        name = os.path.basename(path)
        s = stem(path) if path.startswith("assets/") and len(stem(path)) > 3 else None
        out = set()
        for p, text in self.code.items():
            if name in text or (s and re.search(r"[\"/]%s[\".]" % re.escape(s), text)):
                out.add(p)
        if not out:
            # a folder of pictures named as a whole: "assets/core/"
            d = os.path.dirname(path)
            if d and d not in TREE_TOPS:
                for p, text in self.code.items():
                    if "/" + d + "/" in text or '"' + d + "/" in text or "/" + os.path.basename(d) + "/" in text:
                        out.add(p)
        return out

    def keywords(self, path, changed=True):
        """[(word, where it comes from)] of one file of the shell. A file
        the change reached without being changed itself gives the words
        that say which part it is (its type, folder, IPC targets and app),
        not the titles, objectNames and singletons it holds."""
        out = []
        s = stem(path)
        if path.endswith(".qml") and (s in self.unique or path.startswith("services/")):
            out.append((s, "its type"))
        if path.startswith("modules/"):
            out.append((path.split("/")[1], "its folder"))
        text = self.code.get(path, "")
        for t in re.findall(r'\btarget:\s*"([^"]+)"', text):
            out.append((t, "IPC target"))
        for t in re.findall(r'\bobjectName:\s*"([^"]+)"', text) if changed else ():
            out.append((t, "objectName", True))
        for t in re.findall(r'\btitle:\s*"([^"]+)"', text) if changed else ():
            out.append((t, "title", True))
        if changed:
            # what it declares, which a check reads or calls through the
            # probe: a name of two parts or more ("panelFaceFixed"; one of a
            # single part, "shown" or "open", says too little)
            decl = re.findall(r"^\s*(?:(?:readonly|required|default)\s+)*property\s+[\w<>.]+\s+(\w+)", text, re.M)
            decl += re.findall(r"^\s*function\s+(\w+)\s*\(", text, re.M)
            decl += re.findall(r"^\s*signal\s+(\w+)", text, re.M)
            for t in sorted(set(decl)):
                if len(words(t)) > 1:
                    out.append((t, "a name it declares"))
        if path.endswith(".qml") and changed:
            for sp, mods in self.module_users.items():
                ss = stem(sp)
                if sp != path and len(mods) < OWN_SINGLETON_USERS and not self.shared(sp) and re.search(r"\b%s\." % ss, text):
                    out.append((ss, "a singleton it reads"))
        here = folder(path)
        for app in self.apps:
            win = app.get("window", "")
            if not win:
                continue
            wpath = win.replace("qs.", "", 1).replace(".", "/") + ".qml"
            if wpath == path or (here.startswith("modules/") and folder(wpath) == here):
                for field in ("key", "ipc", "command", "title"):
                    if app.get(field):
                        out.append((app[field], "its app's %s" % field))
                out.append(("ShellApps", "a window of an app"))
        return [(k[0], k[1], k[2] if len(k) > 2 else False) for k in out if phrase(k[0])]


def strip_comments(text):
    """QML or JS without its comment lines: a line that starts with //, and
    a /* */ block that starts a line. A comment after code on a line is
    kept, so that nothing that is code can be lost (a "//" in a string,
    a quote in a regular expression)."""
    out = []
    in_block = False
    for line in text.split("\n"):
        if in_block:
            j = line.find("*/")
            if j < 0:
                continue
            in_block = False
            line = line[j + 2:]
        s = line.lstrip()
        if s.startswith("//"):
            continue
        if s.startswith("/*"):
            j = s.find("*/", 2)
            if j < 0:
                in_block = True
                continue
            line = s[j + 2:]
        out.append(line)
    return "\n".join(out)


def stem(path):
    return os.path.splitext(os.path.basename(path))[0]


def folder(path):
    """modules/<m>, or the file itself for one outside modules/."""
    parts = path.split("/")
    return "/".join(parts[:2]) if parts[0] == "modules" and len(parts) > 2 else path


def module_of(path):
    """The QML module a file is in: qs.modules.x, qs.services, ..."""
    parts = path.split("/")
    if parts[0] == "modules" and len(parts) == 3:
        return "qs.modules." + parts[1]
    if parts[0] in ("services", "components", "config") and len(parts) == 2:
        return "qs." + parts[0]
    return None


# ---- the checks' own words --------------------------------------------


def _source(obj):
    try:
        return inspect.getsource(obj)
    except (OSError, TypeError):
        return ""


def _codes(code):
    yield code
    for c in code.co_consts:
        if isinstance(c, types.CodeType):
            yield from _codes(c)


def check_text(check):
    """All that a check's run depends on in its file, as text: its source,
    the helpers and constants it uses (and theirs), the values it was
    made with, its name, its doc and its rig's options."""
    module = check.module
    glob = vars(module)
    parts = [check.name, check.fn.__doc__ or "", json.dumps(check.options, default=str, sort_keys=True)]
    if check.known_bug:
        parts.append(str(check.known_bug[0]))
    seen = set()
    todo = [check.fn]
    while todo:
        obj = todo.pop()
        if id(obj) in seen:
            continue
        seen.add(id(obj))
        if inspect.isfunction(obj):
            parts.append(_source(obj))
            for cell in obj.__closure__ or ():
                try:
                    todo.append(cell.cell_contents)
                except ValueError:
                    pass
            for d in obj.__defaults__ or ():
                todo.append(d)
            for code in _codes(obj.__code__):
                for n in code.co_names:
                    if n in glob:
                        todo.append(glob[n])
        elif inspect.isclass(obj):
            if getattr(obj, "__module__", None) == module.__name__:
                parts.append(_source(obj))
        elif isinstance(obj, str):
            # (quoted too, for the words looked for as a string: "log")
            parts.append(obj + " " + repr(obj) + " " + json.dumps(obj))
        elif isinstance(obj, (int, float, bytes)):
            parts.append(str(obj))
        elif isinstance(obj, (list, tuple, set, frozenset)):
            todo.extend(obj)
        elif isinstance(obj, dict):
            todo.extend(obj.keys())
            todo.extend(obj.values())
    text = "\n".join(parts)
    # where the tree is says nothing of the check (a checkout in
    # /tmp/agenda would pick every check that names a file of the rig for
    # a change to Agenda), and the path of the rig's own folder is in many
    # checks and names no part of the shell
    top = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(module.__file__)))))
    # (and the tree's path alone, where a check names REPO bare)
    text = text.replace(top + os.sep, "").replace(top, "")
    return Text(phrase(text).replace(" tools rig ", " "), text)


class Text:
    """A check's text: its words as runs of parts, and as written."""

    def __init__(self, words, raw):
        self.words = words
        self.raw = raw
        self.lower = raw.lower()

    def has(self, word, exact=False):
        """A word as a run of its parts; one that is too common alone
        ("log", "open"), and a title or an objectName, only as a whole
        string: "log" or 'log', in any case."""
        ph = phrase(word)
        if not ph:
            return False
        if not exact and ph.strip() not in STOP and ph in self.words:
            return True
        w = word.lower()
        return ('"%s"' % w) in self.lower or ("'%s'" % w) in self.lower


# ---- the choice -------------------------------------------------------


class Choice:
    def __init__(self):
        self.full = []          # [(path, why)]
        self.picked = {}        # check name -> [why]
        self.files = []         # [(path, kind, what was found, [check names])]

    def pick(self, name, why):
        self.picked.setdefault(name, [])
        if why not in self.picked[name]:
            self.picked[name].append(why)


def select(paths, checks, repo=REPO, tree=None, texts=None):
    """The Choice for these changed paths among these checks (the
    runner's Check objects). tree and texts may be kept from one call to
    the next, for the same tree and checks."""
    tree = tree or Tree(repo)
    choice = Choice()
    texts = {} if texts is None else texts

    def text_of(c):
        if c.name not in texts:
            texts[c.name] = check_text(c)
        return texts[c.name]

    def by_words(kws):
        """{check name: [word]} for the checks whose text has a word."""
        hits = {}
        for c in checks:
            hay = text_of(c)
            for w, _why, exact in kws:
                if hay.has(w, exact):
                    hits.setdefault(c.name, [])
                    if w not in hits[c.name]:
                        hits[c.name].append(w)
        return hits

    static = {c.name for c in checks if c.static}
    shell_changed = False
    for path in paths:
        kind, why, more = rule_for(path)
        if kind == AREA and tree.shared(path):
            kind, why = FULL, tree.shared(path)
        if kind in (FULL, AREA):
            shell_changed = True
        if kind == FULL:
            choice.full.append((path, why))
            choice.files.append((path, kind, why, []))
            continue
        if kind == OWN:
            mod = stem(path)
            own = [c for c in checks if c.module.__name__ == mod]
            # a check file that imports this one
            for c in checks:
                src = _source(c.module) if c.module.__name__ != mod else ""
                if re.search(r"^\s*(from %s import|import %s\b)" % (mod, mod), src, re.M):
                    own.append(c)
            groups = {c.group for c in own if not c.static}
            mates = [c for c in checks if c.group in groups and c not in own]
            names = []
            for c in own:
                choice.pick(c.name, path + " is its file")
                names.append(c.name)
            for c in mates:
                choice.pick(c.name, "shares a rig with the checks of " + path)
                names.append(c.name)
            choice.files.append((path, kind, "%s of its own, %d on the same rig" % (checks_n(len(own)), len(mates)), names))
            continue
        if kind == NAMED:
            # (apps/ has files named as the core's own: shell.qml, Hypr.qml)
            kws = [(path if path.startswith("apps/") else os.path.basename(path), "its name", False)]
            kws += [(w, why, False) for w in more]
            hits = by_words(kws)
            for name in hits:
                choice.pick(name, "names " + path)
            choice.files.append((path, kind, why, sorted(hits)))
            continue
        # an area file: what it reaches, and the words of each
        reached, found_full, met = spread(tree, path)
        if found_full:
            choice.full.append((path, found_full))
            choice.files.append((path, FULL, found_full, []))
            continue
        kws = [(os.path.basename(path), path, False)]
        if path.startswith("assets/") and len(stem(path)) > 3:
            # (a picture or a sound is named by its stem)
            kws.append((stem(path), path, False))
        for p in sorted(reached):
            kws += [(w, "%s: %s" % (p, why), exact) for w, why, exact in tree.keywords(p, changed=p == path)]
        if not reached and not path.endswith(".qml"):
            # no file of the shell names it, so where it is used is not
            # known (a name built at run time, as "core/core-NN.png"): only
            # a check that names the file itself can tell, a word of its
            # stem by chance cannot ("corner" in "hot corner"); a static
            # check runs anyway and does not say where the shell uses it
            named = [c.name for c in checks if not c.static and os.path.basename(path) in text_of(c).raw]
            if not named:
                why = "nothing in the shell or the checks names it, so where it is used is not known"
                choice.full.append((path, why))
                choice.files.append((path, FULL, why, []))
                continue
        hits = by_words(kws)
        if met and not any(n for n in hits if n not in static):
            # what it does is seen only through a shared part (a singleton
            # read by the bar's logo and the background's core alone),
            # which every check sees, and no check names it
            why = "used by %s, which is shared (%s), and no rig check names it" % (met[0], tree.shared(met[0]))
            choice.full.append((path, why))
            choice.files.append((path, FULL, why, []))
            continue
        where = {}
        for w, src, _exact in kws:
            where.setdefault(w, src)
        for name, ws in hits.items():
            choice.pick(name, "%s: %s" % (path, ", ".join("%r (%s)" % (w, where[w]) for w in ws[:3])))
        reached_text = ", ".join(sorted(reached - {path})[:8]) + (" and %d more" % (len(reached) - 9) if len(reached) > 9 else "")
        choice.files.append((path, kind, ("reaches " + reached_text) if reached_text else "", sorted(hits)))

    # A check that reads the whole log of its rig, or starts its shell
    # again (which then reads every state file the checks before it left),
    # meets what every check before it on that rig did: it comes with any
    # of them.
    groups = {c.group for c in checks if c.name in choice.picked and not c.static}
    for c in checks:
        if c.group in groups and c.name not in choice.picked and WHOLE_RIG.search(text_of(c).raw):
            choice.pick(c.name, "it reads all that the checks before it on its rig left (the whole log, or the state a new shell reads)")
    for c in checks:
        if c.static:
            choice.pick(c.name, "a static check, always run")
        elif shell_changed and any(fnmatch.fnmatchcase(c.name, a) for a in ALWAYS):
            choice.pick(c.name, "it holds the whole shell to something: run for any change to the shell")
    if choice.full:
        for c in checks:
            choice.pick(c.name, "the whole suite: " + choice.full[0][0])
    return choice


def spread(tree, path):
    """(the files a change to path reaches, why it is the whole suite or
    None, the shared files the climb met). See the docstring at the top."""
    if not path.endswith((".qml", ".js")):
        refs = tree.referrers(path)
        shared = sorted(r for r in refs if tree.shared(r))
        if shared:
            return set(), "used by %s, which is shared (%s)" % (shared[0], tree.shared(shared[0])), shared
        start = refs
    else:
        start = {path}
    reached = set()
    met = set()
    todo = list(start)
    while todo:
        p = todo.pop()
        if p in reached:
            continue
        if tree.shared(p):
            # the climb ends at a shared file, which adds no words
            met.add(p)
            continue
        reached.add(p)
        todo.extend(tree.users(p))
    return reached, None, sorted(met)


def checks_n(n):
    """"1 check", "2 checks"."""
    return "%d check%s" % (n, "" if n == 1 else "s")


def report(choice, checks, say=print):
    """Say what was chosen and why: a paragraph a changed file."""
    names = [c.name for c in checks]
    picked = [n for n in names if n in choice.picked]
    static = {c.name for c in checks if c.static}
    for path, kind, what, hits in choice.files:
        line = "  %s [%s]" % (path, kind)
        if what:
            line += ": " + what
        say(line)
        if kind != FULL:
            files = {}
            for n in hits:
                if n in static:
                    # (they run anyway, and are counted once below)
                    continue
                files.setdefault(n.split(".")[0], []).append(n)
            if files:
                say("      pulls in " + ", ".join("%s (%d)" % (f, len(ns)) for f, ns in sorted(files.items())))
            else:
                say("      pulls in no rig check by itself")
    if choice.full:
        path, why = choice.full[0]
        say("the whole suite, for %s: %s" % (path, why))
    say("%d of %s (%d static, always run)" % (len(picked), checks_n(len(names)), len([n for n in picked if n in static])))
    return picked


def load_checks(repo):
    """The checks of a tree, as its own runner finds them."""
    run_path = os.path.join(repo, "tools", "rig", "run")
    sys.path.insert(0, os.path.join(repo, "tools", "rig"))
    loader = importlib.machinery.SourceFileLoader("rig_runner", run_path)
    spec = importlib.util.spec_from_loader("rig_runner", loader)
    runner = importlib.util.module_from_spec(spec)
    loader.exec_module(runner)
    return runner.discover()


def main():
    ap = argparse.ArgumentParser(prog="tools/rig/changed.py", description="Which checks a change can break.")
    ap.add_argument("paths", nargs="*", help="changed paths (default: the files changed against BASE)")
    ap.add_argument("--repo", default=REPO, help="the tree whose checks and QML to read (default: this one)")
    ap.add_argument("--base", help="what to compare with (default: origin/main)")
    ap.add_argument("--json", action="store_true", help="the choice as JSON")
    args = ap.parse_args()
    repo = os.path.abspath(args.repo)
    if args.paths:
        paths, against = args.paths, None
    else:
        paths, against = changed_paths(args.base, repo)
    checks = load_checks(repo)
    choice = select(paths, checks, repo)
    if args.json:
        json.dump({"paths": paths, "full": choice.full, "picked": sorted(choice.picked),
                   "all": [c.name for c in checks], "groups": {c.name: c.group for c in checks},
                   "why": choice.picked}, sys.stdout, indent=1)
        print()
        return 0
    if against:
        print("changed against %s: %d files" % (against, len(paths)))
    report(choice, checks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
