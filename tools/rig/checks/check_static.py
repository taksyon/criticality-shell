# tools/rig/checks/check_static.py
"""Checks of the tree itself: no rig, no shell."""

import json
import os
import subprocess
import sys

from rig import ALARM_BOARD, REPO, Skip, tool

# no rig is started for this file
RIG = None


def qml_files():
    out = []
    for top in ("shell.qml", "apps", "assets", "components", "config", "modules", "services"):
        path = os.path.join(REPO, top)
        if os.path.isfile(path):
            out.append(path)
        for d, _, fs in os.walk(path):
            # (an app process's services folder is links: apps/)
            out += [os.path.join(d, f) for f in fs if f.endswith(".qml") and not os.path.islink(os.path.join(d, f))]
    return sorted(out)


def check_settings_script():
    """tools/check-settings.py passes."""
    r = subprocess.run([sys.executable, "-B", os.path.join(REPO, "tools", "check-settings.py")], cwd=REPO,
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=110)
    assert r.returncode == 0, "check-settings.py failed (%d):\n%s" % (r.returncode, r.stdout[-3000:])


def check_ipc_script():
    """tools/check-ipc.py passes: docs/crit-shell.txt's list of IPC calls is
    made from the IpcHandlers as they are."""
    r = subprocess.run([sys.executable, "-B", os.path.join(REPO, "tools", "check-ipc.py")], cwd=REPO,
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=110)
    assert r.returncode == 0, "check-ipc.py failed (%d):\n%s" % (r.returncode, r.stdout[-3000:])


def check_map_script():
    """tools/check-map.py passes: docs/map.md is the tree's files with what
    each says of itself, and no QML file is without its comment."""
    r = subprocess.run([sys.executable, "-B", os.path.join(REPO, "tools", "check-map.py")], cwd=REPO,
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=110)
    assert r.returncode == 0, "check-map.py failed (%d):\n%s" % (r.returncode, r.stdout[-3000:])


def check_qml_syntax():
    """qmllint finds no syntax error in any .qml of the tree."""
    try:
        qmllint = tool("qmllint")
    except Exception as e:
        raise Skip(str(e))
    files = qml_files()
    assert len(files) > 100, "only %d .qml files found" % len(files)
    # --bare: no import is resolved, so only the parse is judged (and the
    # run takes seconds); every file is read even when one does not parse
    r = subprocess.run([qmllint, "--bare", "--json", "-"] + files, cwd=REPO, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, text=True, timeout=110)
    try:
        report = json.loads(r.stdout)["files"]
    except (ValueError, KeyError):
        raise AssertionError("qmllint gave no report (%d): %s" % (r.returncode, (r.stderr or r.stdout)[-1000:]))
    assert len(report) == len(files), "qmllint read %d of %d files" % (len(report), len(files))
    bad = []
    for entry in report:
        for w in entry["warnings"]:
            # "syntax" is a file that does not parse. Not "syntax.duplicate-ids":
            # with no import resolved qmllint cannot tell a delegate is a
            # component of its own, and calls an id used in two of them a
            # duplicate (FieldRow.qml, PerformancePage.qml)
            if w.get("id") == "syntax":
                bad.append("%s:%s:%s: %s" % (os.path.relpath(entry["filename"], REPO), w.get("line"), w.get("column"), w.get("message")))
    assert not bad, "%d syntax errors:\n%s" % (len(bad), "\n".join(bad[:30]))


def check_no_type_name_means_two_files():
    """No QML file uses a type whose name two of the directories it reads
    from have: its own, and each it imports (`import qs.modules.settings`,
    `import "../x"`). An import wins over the file beside it, and git and
    qmllint say nothing, so two branches that each add a PaneHeader.qml
    join into a shell that does not start. (apps/ is left out: `qs.` is
    another tree there.)"""
    import re
    # an import given a name (`as X`) puts no bare name in reach
    module = re.compile(r"^import qs\.([\w.]+)[ \t]*(?://.*)?$", re.M)
    beside = re.compile(r"^import \"([^\"]+)\"[ \t]*(?://.*)?$", re.M)
    unsaid = re.compile(r"\"(?:\\.|[^\"\\\n])*\"|//[^\n]*|/\*.*?\*/", re.S)
    held = {}

    def types(d):
        if d not in held:
            held[d] = {f[:-4] for f in os.listdir(d) if f.endswith(".qml") and f[0].isupper()} if os.path.isdir(d) else set()
        return held[d]

    two, read = [], 0
    for path in qml_files():
        if os.path.relpath(path, REPO).startswith("apps" + os.sep):
            continue
        with open(path, encoding="utf-8") as f:
            text = f.read()
        own = os.path.dirname(path)
        dirs = {own} | {os.path.join(REPO, *m.split(".")) for m in module.findall(text)}
        dirs |= {os.path.normpath(os.path.join(own, d)) for d in beside.findall(text)}
        read += len(dirs) > 1
        words = set(re.findall(r"\b[A-Z]\w*", unsaid.sub(" ", text)))
        for name in sorted(words):
            where = sorted(os.path.relpath(d, REPO) for d in dirs if name in types(d))
            if len(where) > 1:
                two.append("%s: %s is in %s" % (os.path.relpath(path, REPO), name, " and ".join(where)))
    assert read > 100, "only %d files import a directory: has the import changed its form?" % read
    assert not two, "one name for two types (rename one):\n  " + "\n  ".join(two)


def check_alarm_board_list():
    """ALARM_BOARD in rig.py (the annunciator windows a rig starts with
    switched off) names every window docs/config.md lists for
    alarms.disabled, so none of them reads the real machine on a rig."""
    with open(os.path.join(REPO, "docs", "config.md")) as f:
        text = f.read()
    table = text.split("\nThe windows:\n", 1)[1].strip().split("\n\n")[0]
    keys = [line.split("`")[1] for line in table.splitlines()[2:] if line.startswith("| `")]
    assert len(keys) >= 18, "only %d windows read from docs/config.md" % len(keys)
    assert sorted(keys) == sorted(ALARM_BOARD), "ALARM_BOARD and docs/config.md differ: %s" % sorted(set(keys) ^ set(ALARM_BOARD))


def check_sounds_named_exist():
    """Every sound the QML plays by a name written out (Sounds.play("x"),
    Sounds.move(on ? "x" : "y"), or the `sound:` of a chip or a held key) is
    in assets/sounds (gen-sounds.py made it): a name with no file is a sound
    that never plays, and no error says so."""
    import re
    have = {f[:-4] for f in os.listdir(os.path.join(REPO, "assets", "sounds")) if f.endswith(".wav")}
    call = re.compile(r"\bSounds\.(?:play|over|move|loop|lead|leadMove)\((.*)")
    # the name first, or one of two: Sounds.play(on ? "lever-on" : "lever-off")
    first = re.compile(r"^\s*\"([^\"]+)\"")
    either = re.compile(r"\?\s*\"([^\"]+)\"\s*:\s*\"([^\"]+)\"")

    def named(line):
        for args in call.findall(line):
            one, two = first.match(args), either.search(args)
            yield from [one.group(1)] if one else two.groups() if two else []

    # (a property of the part's: a Drive's `sound` is the start of two names)
    given = re.compile(r"^( *)(?:ChipKey|HoldButton) \{\n(?:\1 .*\n|\n)*?\1    sound: \"([^\"]+)\"", re.M)
    missing = []
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            text = f.read()
            missing += ["%s: %s" % (os.path.relpath(path, REPO), m.group(2)) for m in given.finditer(text) if m.group(2) not in have]
            for i, line in enumerate(text.splitlines(), 1):
                missing += ["%s:%d %s" % (os.path.relpath(path, REPO), i, n) for n in named(line) if n not in have]
    assert not missing, "sounds with no file in assets/sounds:\n  " + "\n  ".join(missing)


def check_sounds_only_a_user_has():
    """The names Sounds.pick() looks for with no bundled file, the pairs a
    Drive or a SlotDrawer is given (`sound: "x"`: x-out and x-in) and
    those carry() loops are the list in services/Sounds.qml (`optional`),
    which the settings page shows, and none of the list is bundled or
    played by nothing."""
    import re
    have = {f[:-4] for f in os.listdir(os.path.join(REPO, "assets", "sounds")) if f.endswith(".wav")}
    asked, listed = set(), None
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            text = f.read()
        asked.update(re.findall(r"\bSounds\.(?:pick|carry)\(\"([a-z0-9-]+)\"", text))
        for block in re.findall(r"\bDrive \{\n(.*?)\n    \}", text, re.S) + re.findall(r"^SlotDrawer \{\n(.*?)\n\}", text, re.M | re.S):
            for name in re.findall(r"^\s*sound: \"([a-z0-9-]+)\"", block, re.M):
                asked.update((name + "-out", name + "-in"))
        if path.endswith("services/Sounds.qml"):
            # (its own calls go without the name)
            asked.update(re.findall(r"\bpick\(\"([a-z0-9-]+)\"", text))
            listed = set(re.findall(r"\"([a-z0-9-]+)\"", re.search(r"property var optional: \[(.*?)\]", text).group(1)))
    assert listed, "no `optional` list in services/Sounds.qml"
    assert not listed & have, "bundled, so not optional: %s" % sorted(listed & have)
    assert asked - have == listed, "asked for and not in Sounds.optional: %s; in it and asked for by nothing: %s" % (sorted(asked - have - listed), sorted(listed - asked))


def check_the_sounds_listed_are_those_played():
    """The settings list the shell's sounds by name (services/Sounds.qml,
    `played`): each has a file in assets/sounds and is named somewhere in
    the code, and every file there is in the list but those nothing plays."""
    import re
    unplayed = {"red-alert"}
    have = {f[:-4] for f in os.listdir(os.path.join(REPO, "assets", "sounds")) if f.endswith(".wav")}
    lists = re.compile(r"property var (?:played|optional|unremarkable): \[.*?\]")
    listed, named = [], set()
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            text = f.read()
        if path.endswith("services/Sounds.qml"):
            listed = re.findall(r"\"([a-z0-9-]+)\"", re.search(r"property var played: \[(.*?)\]", text).group(1))
            text = lists.sub("", text)
        named.update(re.findall(r"\"([a-z0-9-]+)\"", text))
    # (made up as they are played: Sounds.toast(level), Sounds.count())
    named.update("toast-" + level for level in ("info", "ok", "warn", "error"))
    named.update("geiger-%d" % n for n in (1, 2, 3))
    assert listed == sorted(set(listed)), "not in order, or one twice: %s" % listed
    assert set(listed) == have - unplayed, "in assets/sounds and not in Sounds.played: %s; in it with no file: %s" % (sorted(have - unplayed - set(listed)), sorted(set(listed) - have))
    assert not set(listed) - named, "listed, but nothing plays: %s" % sorted(set(listed) - named)
    assert not unplayed & named, "played after all: %s" % sorted(unplayed & named)


def check_release_tick_is_for_caps_that_travel():
    """key-up, played as a press is let go, is the sound of a cap coming
    back up: only a file that draws its key on a skirt (components/Key.qml,
    the apparatus rack's keys, the service bay's) plays it there. A flat
    button, which only lights (SetButton, SetToolButton), clicks once."""
    import re
    released = re.compile(r"onReleased:\s*Sounds\.play\(\"key-up\"")
    flat, some = [], 0
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            text = f.read()
        if released.search(text):
            some += 1
            if "skirt" not in text:
                flat.append(os.path.relpath(path, REPO))
    assert some >= 3, "only %d files play key-up on release: has the call changed its form?" % some
    assert not flat, "a release tick on a key with no skirt to come back up from:\n  " + "\n  ".join(flat)


def check_a_part_that_zooms_has_its_own_pinch():
    """What an app window holds takes a pinch with an OwnPinch, never a
    bare PinchHandler (or a PinchArea): Qt tells the window's handler of the
    same pinch, which would magnify the window as well. The few that are
    in no app window, or are the window's own, are listed here."""
    import re
    apart = {"components/AppWindow.qml", "components/OwnPinch.qml",
             # a plate of the frame's own lens; a layer surface of its own
             "modules/assistant/AssistantPlate.qml", "modules/cheatsheet/Cheatsheet.qml"}
    seen, bare = set(), []
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            text = re.sub(r"//[^\n]*", "", f.read())
        if re.search(r"\bPinch(Handler|Area)\s*\{", text):
            name = os.path.relpath(path, REPO)
            (seen.add if name in apart else bare.append)(name)
    assert seen == apart, "listed here, with no PinchHandler left: %s" % sorted(apart - seen)
    assert not bare, "a pinch the window would take too (use OwnPinch):\n  " + "\n  ".join(bare)


# The app windows, each said to be one of four things
# (docs/dev/components.md, "Focus"). A new one goes in the list that is true
# of it.
#
# Of several parts, and the keys go with the pointer: the files its
# HoverFocus is in.
KEYS_BY_POINTER = {
    "modules/editor/EditorWindow.qml": ["modules/editor/EditorPane.qml"],
    "modules/files/FilesWindow.qml": ["modules/files/FilePane.qml"],
    "modules/maps/MapsWindow.qml": ["modules/maps/MapsPane.qml"],
    "modules/planner/PlannerWindow.qml": ["modules/planner/PlannerPane.qml"],
    # (the outline's tree and what is beside it: the ALL table, or the
    # pages, which only take the keys off the tree)
    "modules/settings/SettingsWindow.qml": ["modules/settings/SettingsWindow.qml"],
    "modules/spreadsheet/SpreadsheetWindow.qml": ["modules/spreadsheet/SpreadsheetPane.qml"],
    "modules/units/UnitsWindow.qml": ["modules/units/UnitsPane.qml"],
}
# Of several parts, and the keys wait for a press by a choice made: why.
KEYS_BY_PRESS = {
    # (EditorPane's keysHeld; the user, 2026-12-30: "i think assistant
    # should stay press only, not totally sure though. we will see")
    "modules/assistant/AssistantWindow.qml": "a message half written to Claude keeps the keys from the editor's bay beside it",
}
# Of several parts, and the keys still wait for a click: the files a
# HoverFocus would go in, and the parts. One that gets it moves to the first
# list. (None is owed now.)
KEYS_OWED = {}
# Of one part, and why.
ONE_PART = {
    "modules/annunciator/AlarmHistory.qml": "one list, its search line sends the arrows on to it; the report is read only",
    "modules/diff/DiffWindow.qml": "one view with the keys, under a row of fields",
    "modules/displays/DisplaysWindow.qml": "a form; the map of screens is the pointer's",
    "modules/gitconsole/GitConsoleWindow.qml": "a form; no list takes a key",
    "modules/grapher/Grapher.qml": "a column of fields; the paper takes no key",
    "modules/hardware/HardwareWindow.qml": "the pane has every key",
    "modules/journal/JournalWindow.qml": "one list and its filter",
    "modules/netmon/NetMonWindow.qml": "one search line; the list is the pointer's",
    # (Escape in a field and a press on a page are the way back to them)
    "modules/pdf/PdfWindow.qml": "the pages have the keys; the header's fields are a form",
    # (FilePane turns its own HoverFocus off in a picker: a name may be
    # half typed under the pointer)
    "modules/pictures/PictureWindow.qml": "the picture has every key",
    "modules/picker/PickerWindow.qml": "one directory, and a name under it reached by Tab",
    "modules/plantroom/PlantRoom.qml": "the pane has every key",
    "modules/processes/ProcessesWindow.qml": "one search line; the list is the pointer's",
    "modules/radios/BluetoothWindow.qml": "a form",
    "modules/radios/NetworkWindow.qml": "a form; the list of profiles is the pointer's",
    "modules/reader/ReaderWindow.qml": "the page and the box to edit it in take each other's place",
    "modules/shiftlog/ShiftLogWindow.qml": "three pages, each a form or one editor",
    "modules/storage/StorageWindow.qml": "the pane has every key",
    "modules/sysmon/SysmonWindow.qml": "the pane has every key",
    "modules/tools/ArchiveWindow.qml": "the grid and the viewer take each other's place",
    "modules/tools/ConverterWindow.qml": "a form",
    "modules/tools/HashWindow.qml": "a form",
    "modules/tools/QrWindow.qml": "nothing to type in",
    # (the pattern and the sample: two fields that both only take typing)
    "modules/tools/RegexWindow.qml": "a form of two fields",
    "modules/tools/ScratchWindow.qml": "one editor; the result is read only",
    "modules/tools/SoundTrimWindow.qml": "the deck has every key",
    "modules/tools/TrimWindow.qml": "the deck has every key",
    "modules/touchtest/TouchTestWindow.qml": "nothing to type in or walk: a pad for the fingers, and readings",
}


def check_an_app_window_says_how_its_keys_go():
    """Every app window (a file under modules/ with an AppWindow) is in one
    of the four lists above: its keys go with the pointer (and the files
    named have a HoverFocus), they wait for a press by a choice made, they
    are owed the pointer (and the files named have no HoverFocus yet), or
    it is of one part. So a new window cannot leave
    hover-to-focus out unsaid."""
    import re

    def bare(name):
        with open(os.path.join(REPO, name), encoding="utf-8") as f:
            return re.sub(r"//[^\n]*", "", f.read())

    def hovers(name):
        return re.search(r"\bHoverFocus\s*\{", bare(name)) is not None

    windows = set()
    for path in qml_files():
        name = os.path.relpath(path, REPO)
        if name.startswith("modules" + os.sep) and re.search(r"\bAppWindow\s*\{", bare(name)):
            windows.add(name)
    assert len(windows) > 20, "only %d app windows found: has AppWindow changed its name?" % len(windows)
    lists = (KEYS_BY_POINTER, KEYS_BY_PRESS, KEYS_OWED, ONE_PART)
    said = [name for names in lists for name in names]
    twice = sorted(set(name for name in said if said.count(name) > 1))
    assert not twice, "in two of the lists: %s" % twice
    unsaid = sorted(windows - set(said))
    assert not unsaid, ("an app window in none of the lists of check_static.py (KEYS_BY_POINTER if it has parts, "
                        "each with a HoverFocus; ONE_PART if it has one; docs/dev/components.md, \"Focus\"):\n  "
                        + "\n  ".join(unsaid))
    gone = sorted(set(said) - windows)
    assert not gone, "listed, and no app window now: %s" % gone
    without = ["%s: %s" % (name, part) for name, parts in sorted(KEYS_BY_POINTER.items())
               for part in parts if not hovers(part)]
    assert not without, "said to have a HoverFocus, and has none:\n  " + "\n  ".join(without)
    paid = [name for name, (parts, _) in sorted(KEYS_OWED.items()) if any(hovers(part) for part in parts)]
    assert not paid, "has a HoverFocus now: move it from KEYS_OWED to KEYS_BY_POINTER: %s" % paid


def check_buttons_without_words_have_a_hint():
    """A button that shows only an icon says what it does to a pointer
    resting on it: `tip:` on a Key, SetButton, SetToolButton or HeadKey, a
    SetTip (or the darkroom's win.hint) in anything else that is clicked."""
    import re
    apart = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|`(?:\\.|[^`\\])*`', re.S)

    def blank(m):
        # (braces in strings and comments are not the tree's)
        s = m.group(0)
        return s[0] + re.sub(r"[{}]", "_", s[1:-1]) + s[-1] if s[0] in "\"'`" else re.sub(r"[^\n]", " ", s)

    class Block:
        def __init__(self, kind, start, up):
            self.kind, self.start, self.up, self.kids, self.end = kind, start, up, [], None

        def under(self):
            for k in self.kids:
                yield k
                yield from k.under()

    keys = {"Key": "icon", "SquareKey": "icon", "HeadKey": "icon", "SetButton": "glyph", "StepKey": "glyph", "SetToolButton": "glyph"}
    bare, some = [], 0
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            raw = f.read()
        text = apart.sub(blank, raw)
        here, blocks = Block("", 0, None), []
        for m in re.finditer(r"[{}]", text):
            if m.group() == "{":
                kind = re.search(r"([\w.]+)\s*$", text[max(0, m.start() - 80):m.start()])
                here = Block(kind.group(1) if kind else "", m.start(), here)
                here.up.kids.append(here)
                blocks.append(here)
            elif here.up:
                here.end = m.start()
                here = here.up
        for b in blocks:
            whole = text[b.start:b.end]
            if b.kind in keys:
                own = whole
                for k in b.kids:
                    own = own.replace(text[k.start:k.end], "")
                icon = re.search(r"(?:^|\n)\s*%s: *(.*)" % keys[b.kind], own)
                words = re.search(r"(?:^|\n)\s*text: *(.*)", own)
                legend = re.sub(r"\([^()]*\)", "", words.group(1)).strip() if words else '""'
                if not icon or (legend != '""' and not re.search(r'(?<!\?)[?:] ""', legend)):
                    continue
                some += 1
                named = re.search(r"(?:^|\n)\s*id: *(\w+)", own)
                # (a tip beside it, for one that is to say so while grey too)
                told = re.search(r"(?:^|\n)\s*tip:", own) or named and any(k.kind == "SetTip" and re.search(r"\b%s\b" % named.group(1), text[k.start:k.end]) for k in b.up.kids)
            elif b.kind in ("MouseArea", "TapHandler") and re.search(r"on(Clicked|Tapped|Pressed)\s*:", whole):
                # its own children, or its neighbours', if it has no icon
                b = b if any(k.kind == "Icon" for k in b.under()) else b.up
                kinds = {k.kind for k in b.under()}
                if "Icon" not in kinds or kinds & {"Txt", "Text", "T.TextField", "TextInput"}:
                    continue
                whole, told = text[b.start:b.end], None
            else:
                continue
            # (a box to tick is no button: it says so in a comment)
            if not told and not re.search(r"SetTip|win\.hint|\btip\b", whole) and "no hint:" not in raw[b.start:b.end]:
                bare.append("%s:%d" % (os.path.relpath(path, REPO), text.count("\n", 0, b.start) + 1))
    assert some > 60, "only %d buttons without words found: has the way they are written changed?" % some
    assert not bare, "only an icon, and nothing says what it does:\n  " + "\n  ".join(sorted(set(bare)))


# The keys that take their glyph by name and lay a CrossGlow behind a ✕
# (the file each is written in), and the rows of a menu, which light whole.
CROSS_KEYS = {
    "Key": "components/Key.qml",
    "SquareKey": "components/Key.qml",
    "HoldButton": "components/HoldButton.qml",
    "SetButton": "modules/settings/SetButton.qml",
    "StepKey": "modules/settings/SetButton.qml",
    "SetToolButton": "modules/settings/SetToolButton.qml",
    "HeadKey": "modules/apps/Apparatus.qml",
}
CROSS_ROWS = ("Act", "MenuAct")


def check_every_cross_glows():
    """A ✕ (the glyph "close") is never a bare Icon: it is a Cross, which
    glows red under the pointer, or the glyph of a key that lays a
    CrossGlow behind it (CROSS_KEYS), or of a menu's row. So a new one
    glows as the rest do."""
    import re
    for name, path in CROSS_KEYS.items():
        with open(os.path.join(REPO, path), encoding="utf-8") as f:
            assert "CrossGlow {" in f.read(), "%s takes a ✕ by name and %s lays no CrossGlow behind it" % (name, path)
    with open(os.path.join(REPO, "components", "Cross.qml"), encoding="utf-8") as f:
        assert "CrossGlow {" in f.read(), "components/Cross.qml has no CrossGlow"
    bare, some = [], 0
    for path in qml_files():
        rel = os.path.relpath(path, REPO)
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
        for n, line in enumerate(lines):
            m = re.match(r"(\s*)(text|icon|glyph): .*\"close\"", line)
            if not m or rel == "components/Cross.qml":
                continue
            # the object the line is written in: the nearest line above,
            # less indented, that opens one
            kind = ""
            for above in reversed(lines[:n]):
                o = re.match(r"(\s*)(?:[\w.]+: )?([A-Z]\w*) \{$", above)
                if o and len(o.group(1)) < len(m.group(1)):
                    kind = o.group(2)
                    break
            some += 1
            if m.group(2) == "text" and kind == "Icon":
                bare.append("%s:%d: a ✕ written as a bare Icon: make it a Cross" % (rel, n + 1))
            elif m.group(2) != "text" and kind not in CROSS_KEYS and kind not in CROSS_ROWS:
                bare.append("%s:%d: a ✕ on a %s, which lays no CrossGlow behind its glyph (CROSS_KEYS)" % (rel, n + 1, kind or "?"))
    assert some >= 10, "only %d ✕ found: the pattern has gone stale" % some
    assert not bare, "\n".join(bare)
    uses = 0
    for path in qml_files():
        with open(path, encoding="utf-8") as f:
            uses += len(re.findall(r"^\s*Cross \{$", f.read(), re.M))
    assert uses >= 10, "only %d Cross marks in the tree" % uses
