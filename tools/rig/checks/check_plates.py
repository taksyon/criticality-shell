# tools/rig/checks/check_plates.py
"""The frame's plates, as services/ShellPlates.qml lists them once.

The registry holds together, the frame (modules/drawers/ContentWindow.qml)
names every plate it has in its `plateItems` and no other, each plate
stacks, takes clicks and has a rig check as its entry says, and in the
shell each entry's functions answer for its real item.

Then each plate is brought out and put away the ways the frame puts all
of them away: what takes the keyboard (and gives it back after `panels
dismiss`), a click elsewhere (the focus grab cleared) and a window going
fullscreen. These pin what the frame does, plate by plate: each has its
own table of what is meant to happen, written out here and not read
from the registry, so a change to the registry that changes what one
plate does fails here."""

import contextlib
import importlib.util
import json
import os
import re
import sys
import time

from rig import REPO, on_rig, static

RIG = {"group": "plates", "timeout": 240}

FRAME = "root.frame('')"
DATA = "Array.from(%s.data)" % FRAME
# the frame's focus grab (HyprlandFocusGrab): a click elsewhere is its
# `cleared`, emitted here by hand
GRAB = DATA + ".find(o => o && o.windows !== undefined && o.active !== undefined && typeof o.cleared === 'function')"

# the two plates that don't stack, found among the frame's children by
# their type
TYPES = {"bench": "EditorBench", "bay": "ServiceBay"}

# How each plate is brought out over IPC. None: not brought out here.
OPEN = {
    "popouts": ("bar", "open", "clock"),
    "dashboard": ("dashboard", "open", "dashboard"),
    "launcher": ("launcher", "open"),
    "controls": ("controls", "open"),
    "apps": ("apps", "open"),
    "emoji": ("emoji", "open"),
    "log": ("notifs", "open"),
    "tools": ("tools", "open"),
    "calc": ("calc", "open"),
    "chrono": ("timer", "open"),
    "checklist": ("checklist", "open"),
    "handover": ("handover", "open"),
    # it comes out only with the assistant plate (`editor bench`), and
    # meets a known binding loop there: check_windows.check_panel_editor_bench
    "bench": None,
    "assistant": ("assistant", "open"),
    "bay": ("bay", "open"),
    "levels": ("osd", "open"),
}

# Out over IPC, the frame wants the keyboard (and after `panels dismiss`
# no longer does). None: not tried (see OPEN).
KEYS = {
    "popouts": True,
    "dashboard": True,
    "launcher": True,
    "controls": True,
    "apps": True,
    "emoji": True,
    "log": True,
    "tools": True,
    "calc": True,
    "chrono": True,
    "checklist": True,
    "handover": True,
    "bench": None,
    "assistant": True,
    # (the bay holds the focus grab while held, but asks for no keys)
    "bay": False,
    "levels": False,
}

# A click elsewhere: "away" it goes, "stays" it is left out, "lets go" it
# gives up the keyboard (the bench, which goes back in with the plate).
CLICK = {
    "popouts": "away",
    "dashboard": "away",
    "launcher": "away",
    "controls": "away",
    "apps": "away",
    "emoji": "away",
    "log": "away",
    "tools": "away",
    "calc": "away",
    "chrono": "away",
    "checklist": "away",
    "handover": "away",
    "bench": "lets go",
    "assistant": "away",
    "bay": "away",
    "levels": "stays",
}

# A window going fullscreen on the screen: "away" or "stays" (the gauges,
# which go by themselves). None: not tried (the bench rides on the
# assistant plate, which goes).
FULLSCREEN = {
    "popouts": "away",
    # (through `available`, which fullscreen turns off)
    "dashboard": "away",
    "launcher": "away",
    "controls": "away",
    "apps": "away",
    "emoji": "away",
    "log": "away",
    "tools": "away",
    "calc": "away",
    "chrono": "away",
    "checklist": "away",
    "handover": "away",
    "bench": None,
    "assistant": "away",
    "bay": "away",
    "levels": "stays",
}

# How each plate is locked once it is out (a probe of its item), None for
# one that can't be. Locked, a plate stays out through the close-window
# key (which says "none" with only it out, and with another out puts that
# one away and takes the locked one's keys) and a click elsewhere (which
# also takes its keys), but not a window going fullscreen.
LOCKED = {
    "popouts": ".setLocked(true)",
    "dashboard": ".setLocked(true)",
    "launcher": ".locked = true",
    "controls": None,
    "apps": ".locked = true",
    "emoji": None,
    "log": None,
    "tools": None,
    "calc": ".locked = true",
    "chrono": ".locked = true",
    "checklist": ".locked = true",
    "handover": None,
    "bench": None,
    "assistant": ".locked = true",
    "bay": None,
    "levels": None,
}

TABLES = {"OPEN": OPEN, "KEYS": KEYS, "CLICK": CLICK, "FULLSCREEN": FULLSCREEN, "LOCKED": LOCKED}


# ---- the registry, the frame and the rig, held together ---------------

PLATES = os.path.join(REPO, "services", "ShellPlates.qml")
PLATE = os.path.join(REPO, "services", "ShellPlate.qml")
WINDOW = os.path.join(REPO, "modules", "drawers", "ContentWindow.qml")
WINDOWS_CHECK = os.path.join(REPO, "tools", "rig", "checks", "check_windows.py")

# The frame's own top-level objects that are no plate, by type, and why.
# Only types of the shell's own that are never a plate go here, not a
# generic one (Item, Loader, Rectangle...), which a new plate could well
# be: those are in NOT_PLATE_OBJECTS one by one.
NOT_PLATE_TYPES = {
    "Behavior": "an animation of the window's own",
    "HyprlandFocusGrab": "the grab that makes a click elsewhere",
    "WheelAway": "a wheel beside every plate taken as a click elsewhere, under them all",
    "IdleInhibitor": "keep awake, the control panel's",
    "Connections": "handlers, not a thing on the screen",
    "Frame": "the frame itself, under every plate",
    "EdgeWake": "a strip of an edge that wakes its slots",
    "SpecialSign": "the special workspace's sign, under the plates",
    "TouchSwipe": "a touch zone",
    "CornerZone": "the touch zones of a corner",
    "ToastStack": "the toasts, over every plate, which nothing puts away",
    "Popups": "the notification cards, over every plate",
    "Shortcut": "the bar panels' Escape, a local job of theirs",
    "HoverHandler": "whether the pointer is on the frame (Hypr.pressedAway)",
}

# The frame's top-level objects of any other type that are no plate, one
# by one: (type, its id, or for one with none a line of its own), and
# why. Each must be found in the frame exactly once; any other object
# there is a plate, and must be in plateItems.
NOT_PLATE_OBJECTS = {
    ("Item", "barArea"): "the bar's area",
    ("Item", "Flipped {"): "the tool edge's flipped twins of the plates' parts, for the input mask",
    ("Item", "visible: win.barLifted"): "the carried bar's cover",
    ("Item", "barLanding"): "the carried bar's landing strips",
    ("Item", "menuHitbox"): "a text field's menu, for the input mask",
    ("Loader", "barGhost"): "the carried bar",
    ("Instantiator", "grips"): "the edge grips of the plates that can be sized, hung on their plates",
    ("Instantiator", "movers"): "what the plates that can be moved are taken hold of by, hung on their plates",
}

# Plates with no _plate line in check_windows.py: the check of their own
# there.
NAMED = {"levels": "check_panel_levels", "bench": "check_panel_editor_bench", "bay": "check_panel_service_bay"}


def _read(path):
    with open(path) as f:
        return f.read()


def _text(value):
    m = re.fullmatch(r'"([^"]*)"', value or "")
    return m.group(1) if m else None


def _entries():
    """The registry's entries as written: [{field: text}], in order."""
    out = []
    for block in re.finditer(r"\n        ShellPlate \{\n(.*?)\n        \}", _read(PLATES), re.S):
        fields = {}
        for name, value in re.findall(r"^            (\w+): (.*)$", block.group(1), re.M):
            assert name not in fields, "a field given twice: %s" % name
            fields[name] = value.strip()
        out.append(fields)
    return out


def _keys():
    return [_text(e.get("key")) for e in _entries()]


def _stacked():
    return [_text(e["key"]) for e in _entries() if e.get("stacks") != "false"]


def _tray_count(entry):
    """How many trays an entry's `trays` gives (p => [p.a, p.b])."""
    m = re.fullmatch(r"p => \[(.*)\]", entry.get("trays", "p => []"))
    assert m, "trays that aren't a plain list: %s" % entry["trays"]
    return len([t for t in m.group(1).split(",") if t.strip()])


def _roster():
    """The frame's plateItems: [(key, id)], in order."""
    m = re.search(r"^    readonly property var plateItems: \(\{\n(.*?)\n        \}\)$", _read(WINDOW), re.M | re.S)
    assert m, "no plateItems in " + os.path.relpath(WINDOW, REPO)
    return re.findall(r"^            (\w+): (\w+),?$", m.group(1), re.M)


def _objects():
    """The frame's top-level objects: [(type, id or None, text)]."""
    text = _read(WINDOW)
    out = []
    for m in re.finditer(r"^    ([A-Z]\w*)\b[^\n]*\{$(.*?)^    \}$", text, re.M | re.S):
        ident = re.match(r"\n        id: (\w+)\n", m.group(2))
        out.append((m.group(1), ident.group(1) if ident else None, m.group(2)))
    return out


def _ipc_handlers():
    """check_settings.ipc_handlers(): every IPC target of the shell."""
    mod = sys.modules.get("check_settings")
    if mod is None:
        spec = importlib.util.spec_from_file_location("check_settings", os.path.join(os.path.dirname(os.path.abspath(__file__)), "check_settings.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
    return mod.ipc_handlers()


@static
def check_registry_holds_together():
    """Every plate has a key of its own and says only what ShellPlate
    declares; the close-window key's two come together; a plate that
    doesn't stack has no trays and isn't the key's; a mirror is a property
    its singleton declares, and an IPC target is one the shell has, with
    an `open`."""
    entries = _entries()
    assert len(entries) >= 12, "only %d plates read from services/ShellPlates.qml" % len(entries)
    keys = _keys()
    assert all(keys) and len(set(keys)) == len(keys), keys
    declared = set(re.findall(r"^    (?:required )?property \w+ (\w+)", _read(PLATE), re.M))
    assert "key" in declared and "wantsKeys" in declared, declared
    handlers = _ipc_handlers()
    for e in entries:
        key = _text(e["key"])
        unknown = sorted(set(e) - declared)
        assert not unknown, "%s: %s, which ShellPlate doesn't declare" % (key, unknown)
        for name, value in e.items():
            if name not in ("key", "about", "stacks", "mirror", "ipc"):
                assert value.startswith("p => "), "%s: %s isn't a function of the plate (p => ...): %s" % (key, name, value)
        assert ("dismissable" in e) == ("dismiss" in e), "%s: dismissable and dismiss come together" % key
        if e.get("stacks") == "false":
            assert "trays" not in e and "dismissable" not in e, "%s doesn't stack: no trays, not the close-window key's" % key
        mirror = _text(e.get("mirror"))
        if mirror:
            m = re.fullmatch(r"([A-Z]\w+)\.(\w+)", mirror)
            assert m, "%s: a mirror that isn't Singleton.property: %s" % (key, mirror)
            path = os.path.join(REPO, "services", m.group(1) + ".qml")
            assert os.path.isfile(path), "%s: no services/%s.qml for its mirror" % (key, m.group(1))
            assert re.search(r"^    (?:readonly )?property \w+ %s\b" % m.group(2), _read(path), re.M), "%s: services/%s.qml has no property %s" % (key, m.group(1), m.group(2))
        ipc = _text(e.get("ipc"))
        if ipc:
            assert ipc in handlers, "%s: no IPC target %s in the shell" % (key, ipc)
            assert "open" in handlers[ipc]["functions"], "%s: the IPC target %s (%s) has no open" % (key, ipc, handlers[ipc]["file"])


def _not_plate(kind, ident, text):
    """The NOT_PLATE_OBJECTS row the object is, or None."""
    for row in NOT_PLATE_OBJECTS:
        if row[0] == kind and (row[1] == ident if ident else re.search(r"^        %s$" % re.escape(row[1]), text, re.M)):
            return row
    return None


@static
def check_frame_names_every_plate():
    """The frame's plateItems names the registry's keys, in its order, each
    with an id of the frame; and every object of the frame that is no plate
    is of a type NOT_PLATE_TYPES gives a reason for, or one of
    NOT_PLATE_OBJECTS (each found once): a plate the frame has that the
    registry lacks fails, and so does one the registry has that the frame
    lacks."""
    roster = _roster()
    assert [k for k, _ in roster] == _keys(), "the frame's plateItems %s, the registry %s" % ([k for k, _ in roster], _keys())
    ids = [i for _, i, _ in _objects() if i]
    for key, ident in roster:
        assert ident in ids, "plateItems.%s is %s, no object of the frame" % (key, ident)
    named = {i for _, i in roster}
    found = {}
    for kind, ident, text in _objects():
        if kind in NOT_PLATE_TYPES:
            continue
        row = _not_plate(kind, ident, text)
        if row:
            found[row] = found.get(row, 0) + 1
            assert ident not in named, "the frame's %s (%s) is in plateItems and in NOT_PLATE_OBJECTS" % (ident, kind)
            continue
        assert ident, "a %s in the frame with no id: a plate (it isn't in NOT_PLATE_TYPES or NOT_PLATE_OBJECTS), so it needs one, in plateItems and the registry" % kind
        assert ident in named, "the frame's %s (%s) isn't in plateItems: a plate needs an entry in services/ShellPlates.qml, or it a reason in NOT_PLATE_OBJECTS" % (ident, kind)
    for row in NOT_PLATE_OBJECTS:
        assert found.get(row) == 1, "NOT_PLATE_OBJECTS %s is found %d times in the frame, not once" % (row, found.get(row, 0))


@static
def check_stacking_names_are_the_registrys():
    """Every name the frame and the plates give Stacking is a stacked
    plate's; each stacked plate takes its z from its own name once, on its
    own item, with a Raise for its plate and for each tray, and raises
    itself somewhere (a SlotDrawer by its `key`); a plate that doesn't stack
    does none of it."""
    stacked, keys = _stacked(), _keys()
    trays = {_text(e["key"]): _tray_count(e) for e in _entries()}
    roster = dict(_roster())
    layers, raises = {}, {}
    for kind, ident, text in _objects():
        for name in re.findall(r'^        z: win\.layer\("(\w+)"\)$', text, re.M):
            assert roster.get(name) == ident, "the %s (%s) takes its z from %s, which is plateItems' %s" % (ident, kind, name, roster.get(name))
            layers[name] = layers.get(name, 0) + 1
        for name in re.findall(r'\bRaise \{\n\s*name: "(\w+)"', text):
            assert roster.get(name) == ident, "the %s (%s) has a Raise for %s" % (ident, kind, name)
            raises[name] = raises.get(name, 0) + 1
    window = _read(WINDOW)
    for name in re.findall(r'win\.layer\("(\w+)"\)', window):
        assert name in stacked, "win.layer(%r): no stacked plate of that name" % name
    told = {}
    assert re.search(r"\bStacking\.raise\(key\)", _read(os.path.join(REPO, "components", "SlotDrawer.qml"))), "a SlotDrawer doesn't raise its key"
    for top in ("modules", "services"):
        for d, _, files in os.walk(os.path.join(REPO, top)):
            for f in files:
                if f.endswith(".qml"):
                    path = os.path.join(d, f)
                    text = _read(path)
                    for name in re.findall(r'\bStacking\.(?:raise|level)\("(\w+)"\)', text) + re.findall(r'^SlotDrawer \{.*?^    key: "(\w+)"$', text, re.M | re.S):
                        assert name in stacked, "%s: Stacking is told %r, no stacked plate" % (os.path.relpath(path, REPO), name)
                        told[name] = told.get(name, 0) + 1
    for key in keys:
        if key in stacked:
            assert layers.get(key) == 1, "%s: %d `z: win.layer(%r)` in the frame, not one" % (key, layers.get(key, 0), key)
            assert raises.get(key) == 1 + trays[key], "%s: %d Raise in the frame, for a plate and %d trays" % (key, raises.get(key, 0), trays[key])
            assert told.get(key), "%s: nothing calls Stacking.raise(%r)" % (key, key)
        else:
            assert not layers.get(key) and not raises.get(key) and not told.get(key), "%s doesn't stack, and Stacking is told of it" % key


@static
def check_every_plate_is_in_the_mask():
    """Each plate's plate (`hitbox`) and trays are in the frame's input
    mask, by themselves or through their flipped twin on the tool edge:
    a plate missing there gets no clicks."""
    window = _read(WINDOW)
    m = re.search(r"^    mask: Region \{\n(.*?)^    \}$", window, re.M | re.S)
    assert m, "no input mask in the frame"
    masked = set(re.findall(r"^\s*item: ([\w.]+)$", m.group(1), re.M))
    twins = dict((of, ident) for ident, of in re.findall(r"Flipped \{\n\s*id: (\w+)\n\n\s*of: ([\w.]+)\n", window))
    entries = {_text(e["key"]): e for e in _entries()}
    for key, ident in _roster():
        boxes = ["hitbox"] + re.findall(r"p\.(\w+)", entries[key].get("trays", ""))
        for box in boxes:
            part = "%s.%s" % (ident, box)
            assert part in masked or twins.get(part) in masked, "%s: %s isn't in the frame's input mask" % (key, part)


def _reads():
    """What each entry's functions read of the plate: {key: [p.name]}."""
    out = {}
    for e in _entries():
        text = " ".join(v for v in e.values() if v.startswith("p => "))
        out[_text(e["key"])] = sorted(set(re.findall(r"\bp\.(\w+)", text)))
    return out


@static
def check_registry_reads_what_it_should():
    """Each plate that has a lock (LOCKED) is left out of what the
    close-window key counts when it is locked (`!p.locked` in its
    dismissable, 4e0b458), and no other plate's entry reads a lock."""
    entries = {_text(e["key"]): e for e in _entries()}
    for key, lock in LOCKED.items():
        e = entries[key]
        if lock is None:
            assert "p.locked" not in " ".join(e.values()), "%s reads p.locked but LOCKED says it has no lock" % key
            continue
        assert "!p.locked" in e.get("dismissable", ""), "%s has a lock, and its dismissable doesn't leave it out when locked: %s" % (key, e.get("dismissable"))


def _plate_lines():
    """check_windows.py's _plate(...) lines: [(stack, open target, mirror)]."""
    out = []
    for args in re.findall(r"^\s*_plate\((.*)\)$", _read(WINDOWS_CHECK), re.M):
        m = re.match(r'(?:\w+|"\w+"), "(\w+)", \("(\w+)"', args)
        assert m, "a _plate line not read: " + args
        mirror = re.search(r'\bmirror="([^"]+)"', args)
        out.append((m.group(1), m.group(2), mirror.group(1) if mirror else None))
    return out


@static
def check_rig_covers_every_plate():
    """Every plate has a rig check that brings it out and puts it away: a
    _plate line in check_windows.py, with its mirror and over its IPC
    target, or a check of its own there (NAMED); and the tables of the
    checks below have a row for every plate."""
    lines = _plate_lines()
    assert len(lines) >= 12, "only %d _plate lines read" % len(lines)
    keys = _keys()
    stacks = {s for s, _, _ in lines}
    assert stacks | set(NAMED) == set(keys), "the rig's plates %s, the registry's %s" % (sorted(stacks | set(NAMED)), sorted(keys))
    windows = _read(WINDOWS_CHECK)
    for key, fn in NAMED.items():
        assert "\ndef %s(rig)" % fn in windows, "%s: no %s in check_windows.py" % (key, fn)
    entries = {_text(e["key"]): e for e in _entries()}
    for stack, _, mirror in lines:
        want = _text(entries[stack].get("mirror")) or None
        assert mirror in (None, want), "a _plate line of %s watches %s; its entry's mirror is %s" % (stack, mirror, want)
    for key, e in entries.items():
        mirror, ipc = _text(e.get("mirror")), _text(e.get("ipc"))
        if mirror:
            assert any(s == key and m == mirror for s, _, m in lines), "%s: no _plate line watches its mirror %s" % (key, mirror)
        if ipc and key in NAMED:
            fn = windows.split("\ndef %s(rig)" % NAMED[key], 1)[1].split("\ndef ", 1)[0]
            assert 'rig.ipc("%s", "open"' % ipc in fn, "%s: %s doesn't open it over %s" % (key, NAMED[key], ipc)
        elif ipc:
            assert any(s == key and t == ipc for s, t, _ in lines), "%s: no _plate line opens it over %s" % (key, ipc)
    for name, table in TABLES.items():
        assert list(table) == keys, "%s has rows %s, the registry %s" % (name, list(table), keys)


def check_plates_where_the_registry_says(rig):
    """In the shell, the frame's plateItems has every plate of the registry
    and nothing else, its `panels` and the probe's plates() the stacked
    ones; each mirror is off at rest; and each entry's functions answer for
    its real item (a boolean, trays that are items), at rest and with each
    plate out: a misspelt property in one (p => p.pined) is undefined,
    not an error, and the plate would quietly never count."""
    mark = rig.mark()
    keys = rig.probe("ShellPlates.all.map(p => p.key)")
    stacked = rig.probe("ShellPlates.stacked.map(p => p.key)")
    assert keys == _keys(), keys
    assert rig.probe("Object.keys(%s.plateItems)" % FRAME) == keys
    assert rig.probe("Object.values(%s.plateItems).every(v => !!v)" % FRAME) is True, "a plate of plateItems is null"
    assert sorted(rig.probe("Object.keys(%s.panels)" % FRAME)) == sorted(stacked)
    assert sorted(k for k in rig.plates() if k != "current") == sorted(stacked)
    for key, mirror in rig.probe("ShellPlates.all.filter(p => p.mirror).map(p => [p.key, p.mirror])"):
        assert not rig.probe(mirror), "%s: its mirror %s is on at rest" % (key, mirror)
    # every property and function an entry's functions read of the plate
    # is the item's: `!p.lockd` would still answer a boolean
    reads = json.dumps(_reads())
    missing = rig.probe("Object.entries(%s).map(([k, ns]) => ns.filter(n => %s.plateItems[k][n] === undefined).map(n => k + '.' + n))"
                        ".reduce((a, b) => a.concat(b), [])" % (reads, FRAME))
    assert missing == [], "the registry reads what the plates don't have: %s" % missing
    # (the shell's JavaScript has no flatMap)
    answers = ("ShellPlates.all.map(p => ['wantsKeys', 'dismissable'].filter(f => p[f])"
               ".map(f => [p.key, f, typeof p[f](%s.plateItems[p.key])])).reduce((a, b) => a.concat(b), [])" % FRAME)
    trays = "ShellPlates.all.filter(p => p.trays).map(p => [p.key, p.trays(%s.plateItems[p.key]).every(b => !!b && b.width !== undefined)])" % FRAME

    def answer(rig, key, _want):
        _away(rig)
        when = "at rest" if key == "rest" else "with %s out" % key
        if key != "rest":
            _bring(rig, key)
        for plate, fn, kind in rig.probe(answers):
            assert kind == "boolean", "%s: its %s gives %s (%s)" % (plate, fn, kind, when)
        for plate, ok in rig.probe(trays):
            assert ok, "%s: a tray that isn't an item (%s)" % (plate, when)

    try:
        answer(rig, "rest", None)
        _each(rig, OPEN, answer)
    finally:
        _away(rig)
    _errors(rig, mark)


# ---- what the frame does with each plate, pinned ------------------------


def item(key):
    """A probe expression for the plate's item in the frame."""
    if key in TYPES:
        return DATA + ".find(o => String(o).startsWith('%s'))" % TYPES[key]
    return "root.panel('%s', '')" % key


def out(key):
    """A probe expression: the plate is out."""
    return "!!" + item(key) + {"bay": ".shown", "bench": ".out"}.get(key, ".isOpen")


def _away(rig):
    """Every plate put away, locked or not."""
    for call in (("bar", "close"), ("dashboard", "close"), ("launcher", "close"), ("apps", "close"), ("calc", "close"),
                 ("timer", "close"), ("checklist", "close"), ("assistant", "close"), ("bay", "close")):
        rig.ipc(*call)
    rig.probe(item("levels") + ".hide()")
    rig.wait_for(lambda: rig.ipc("panels", "dismiss") == "none", 10, what="nothing left out")
    rig.wait_for(lambda: not any(v is True for v in rig.plates().values()), 10, what="every plate away")
    rig.wait_probe(FRAME + ".wantsKeyboard", False, 5)


def _bring(rig, key):
    """Bring the plate out. The gauges are only set out, so that they
    don't go by themselves (osd.hideDelay) while they are looked at."""
    if key == "levels":
        rig.probe(item(key) + ".isOpen = true")
    else:
        rig.ipc(*OPEN[key])
    rig.wait_probe(out(key), True, 5)


@contextlib.contextmanager
def _bay(rig):
    """The frame's tools as one service bay (border.tools "bay")."""
    was = rig.read_config().get("border", {}).get("tools", "slots")
    rig.write_config({"border": {"tools": "bay"}})
    try:
        rig.wait_probe("FrameTools.bay", True, 10)
        yield
    finally:
        rig.ipc("bay", "close")
        rig.write_config({"border": {"tools": was}})
        rig.wait_probe("FrameTools.mode", was, 10)


def _each(rig, table, fn):
    """fn(rig, key, want) for each plate the table tries, the bay's last,
    with the bay on."""
    for key, want in table.items():
        if want is not None and key != "bay":
            fn(rig, key, want)
    if table["bay"] is not None:
        with _bay(rig):
            fn(rig, "bay", table["bay"])


def _errors(rig, mark):
    lines = rig.log_errors(since=mark)
    assert not lines, "%d error lines:\n%s" % (len(lines), "\n".join(lines[:12]))


def check_each_plate_takes_the_keys(rig):
    """Out over IPC, each plate the table says takes the keyboard makes the
    frame want it, the gauges and the bay don't, and after `panels
    dismiss` the frame wants it no more."""
    mark = rig.mark()

    def one(rig, key, want):
        _away(rig)
        _bring(rig, key)
        rig.wait_for(lambda: rig.probe(FRAME + ".wantsKeyboard") is want, 5,
                     what="the frame %s the keyboard with %s out" % ("to want" if want else "not to want", key))
        said = rig.ipc("panels", "dismiss")
        assert said == ("closed" if want else "none"), "%s out: panels dismiss said %s" % (key, said)
        rig.wait_probe(FRAME + ".wantsKeyboard", False, 5)
        if want:
            rig.wait_probe(out(key), False, 5)

    try:
        _each(rig, KEYS, one)
    finally:
        _away(rig)
    _errors(rig, mark)


def _lock(rig, key):
    """Lock the plate, which is out, as LOCKED says."""
    rig.probe(item(key) + LOCKED[key])
    rig.wait_probe(item(key) + ".locked", True, 5)


def _locked(rig, fn):
    """fn(rig, key) for each plate that can be locked."""
    for key, lock in LOCKED.items():
        if lock is not None:
            fn(rig, key)


def check_locked_plates_stay_out(rig):
    """The close-window key (`panels dismiss`) leaves each locked plate
    out: with only it out it says "none" (and the key goes on to close the
    window, 4e0b458); with the event log out too it puts the log away and
    leaves the locked plate, which gives up the keyboard; the next says
    "none" again."""
    mark = rig.mark()

    def one(rig, key):
        _away(rig)
        _bring(rig, key)
        _lock(rig, key)
        said = rig.ipc("panels", "dismiss")
        assert said == "none", "only a locked %s out: panels dismiss said %s" % (key, said)
        rig.settle(0.4)
        assert rig.probe(out(key)) is True, "panels dismiss put the locked %s away" % key
        rig.ipc("notifs", "open")
        rig.wait_probe(out("log"), True, 5)
        assert rig.probe(out(key)) is True, "the event log put the locked %s away" % key
        said = rig.ipc("panels", "dismiss")
        assert said == "closed", "a locked %s and the event log out: panels dismiss said %s" % (key, said)
        rig.wait_probe(out("log"), False, 5)
        rig.wait_probe(FRAME + ".wantsKeyboard", False, 5)
        assert rig.probe(out(key)) is True, "the locked %s went with the event log" % key
        assert rig.ipc("panels", "dismiss") == "none", "a locked %s counted as out after the log went" % key

    try:
        _locked(rig, one)
    finally:
        _away(rig)
    _errors(rig, mark)


def check_click_elsewhere_puts_plates_away(rig):
    """A click elsewhere (the focus grab cleared) puts each plate away that
    the table says, leaves the gauges and lets the bench go of the keys;
    each locked plate stays out and only gives up the keyboard."""
    mark = rig.mark()
    assert rig.probe("!!" + GRAB) is True, "no focus grab among the frame's children"

    def one(rig, key, want):
        _away(rig)
        if key == "bench":
            # (not out: its keys alone, which the click lets go)
            rig.probe(item(key) + ".engaged = true")
            rig.probe(GRAB + ".cleared()")
            rig.wait_probe(item(key) + ".engaged", False, 5)
            return
        _bring(rig, key)
        rig.probe(GRAB + ".cleared()")
        if want == "away":
            rig.wait_probe(out(key), False, 5)
        else:
            rig.settle(0.4)
            assert rig.probe(out(key)) is True, "a click elsewhere put %s away" % key
            rig.probe(item(key) + ".hide()")

    def locked(rig, key):
        _away(rig)
        _bring(rig, key)
        _lock(rig, key)
        rig.probe(GRAB + ".cleared()")
        rig.wait_probe(FRAME + ".wantsKeyboard", False, 5)
        rig.settle(0.4)
        assert rig.probe(out(key)) is True, "a click elsewhere put the locked %s away" % key

    try:
        _each(rig, CLICK, one)
        _locked(rig, locked)
    finally:
        _away(rig)
    _errors(rig, mark)


def _go(rig, ws):
    rig.ctl("special", "off")
    rig.ctl("workspace", ws)
    rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", ws)


def check_fullscreen_puts_plates_away(rig):
    """A window going fullscreen on the screen puts each plate away that
    the table says, locked too where it can be (LOCKED), and leaves the
    gauges."""
    mark = rig.mark()

    def one(rig, key, want):
        _away(rig)
        _bring(rig, key)
        if LOCKED[key] is not None:
            _lock(rig, key)
        rig.ctl("fullscreen", 1)
        try:
            rig.wait_probe(FRAME + ".fullscreen", True, 5)
            if want == "away":
                rig.wait_probe(out(key), False, 5)
            else:
                rig.settle(0.4)
                assert rig.probe(out(key)) is True, "fullscreen put %s away" % key
                rig.probe(item(key) + ".hide()")
        finally:
            rig.ctl("fullscreen", 0)
            rig.wait_probe(FRAME + ".fullscreen", False, 5)

    # (the fake Hyprland's workspace 2 has windows to make fullscreen)
    _go(rig, 2)
    try:
        _each(rig, FULLSCREEN, one)
    finally:
        rig.ctl("fullscreen", 0)
        _away(rig)
        _go(rig, 1)
    _errors(rig, mark)


# ---- a plate is solid ---------------------------------------------------

# Laid in the frame under every plate and over the bar and the frame's own
# parts: what a plate lets through of a press or a wheel lands here, as it
# would on a plate lying under it.
UNDER = """import QtQuick
MouseArea {
    objectName: "underThePlates"
    property var got: []
    function note(what, x, y) {
        const all = got;
        all.push([what, Math.round(x), Math.round(y)]);
        got = all;
    }
    anchors.fill: parent
    z: -1.5
    acceptedButtons: Qt.AllButtons
    onPressed: mouse => note("press", mouse.x, mouse.y)
    onWheel: wheel => note("wheel", wheel.x, wheel.y)
}"""
GOT = "root.made.filter(m => m.objectName === 'underThePlates').map(m => m.got)[0]"


def _boxes(rig, key):
    """Where the plate takes the pointer, on the screen: its hitbox and
    each of its trays that is out, [[x, y, w, h]]."""
    rect = "(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))"
    boxes = rig.probe("(p => [p.hitbox].concat((ShellPlates.all.find(e => e.key === %s).trays ?? (() => []))(p)).filter(b => b.visible).map(b => %s(b)))(%s)"
                      % (json.dumps(key), rect, _plate(key)))
    return [b for b in boxes if b[2] > 12 and b[3] > 12]


def through(rig, box, across=4, down=4, wheel=True):
    """Press all over a box of the screen, with the middle button (which
    no key of a plate answers to, so nothing is set off), and turn the
    wheel at each place: what came through to under the plates."""
    x0, y0, w, h = box
    rig.probe("(m => { m.got = []; return true; })(root.made.find(m => m.objectName === 'underThePlates'))")
    for j in range(down):
        for i in range(across):
            x, y = round(x0 + 4 + (w - 8) * i / (across - 1)), round(y0 + 4 + (h - 8) * j / (down - 1))
            rig.click(x, y, button="middle")
            if wheel:
                rig.wheel(1)
    rig.settle(0.2)
    return rig.probe(GOT)


def lay_under(rig):
    """Lay the catcher under the frame's plates (once a shell)."""
    if not rig.probe("root.made.some(m => m.objectName === 'underThePlates')"):
        rig.probe("(m => { m.parent = %s.parent; return true; })(root.make(%s))" % (_plate("popouts"), json.dumps(UNDER)))


def _catches(rig, box):
    """The catcher does catch: lifted over the plates for one press on a
    plate that is out (beside the plates the frame's window takes no
    press at all), it has it. Or the check would prove nothing."""
    under = "root.made.find(m => m.objectName === 'underThePlates')"
    x, y = round(box[0] + box[2] / 2), round(box[1] + box[3] / 2)
    rig.probe("(m => { m.got = []; m.z = 10; return true; })(%s)" % under)
    try:
        rig.click(x, y, button="middle")
        rig.wait_for(lambda: rig.probe(GOT) == [["press", x, y]], 5, what="a press to land on the catcher")
    finally:
        rig.probe("(m => { m.z = -1.5; return true; })(%s)" % under)


@on_rig(group="plates-solid")
def check_no_plate_lets_a_press_through(rig):
    """Each plate that stacks, out: a press anywhere on it (its rim, its
    gussets, the room between its parts) and a wheel there stop at the
    plate. Nothing comes through to what lies under it, where another
    plate took it as its own (a line of the checklist ticked through the
    audio panel)."""
    mark = rig.mark()
    _away(rig)
    lay_under(rig)
    leaks = {}
    try:
        for key in _stacked():
            _bring(rig, key)
            rig.settle(0.8)
            boxes = _boxes(rig, key)
            assert boxes, "%s is out and takes the pointer nowhere" % key
            if key == "popouts":
                _catches(rig, boxes[0])
            for box in boxes:
                came = through(rig, box)
                if came:
                    leaks[key] = came
            _away(rig)
    finally:
        _away(rig)
    assert not leaks, "plates that let a press or a wheel through: %s" % json.dumps(leaks)
    _errors(rig, mark)



# ---- the update panel, while its rebuild runs ---------------------------

# The update panel's REBUILD (updates.rebuild), a stand-in for the check:
# it says it has started, asks for a password as sudo would (and writes
# down what it was given), waits for a go, and says it has finished; the
# panel's script (Updates.script()) then waits for Enter, as it does after
# a real rebuild. Never the real one: the default is a sudo nixos-rebuild.
REBUILD = ('touch "$XDG_RUNTIME_DIR/rig-rebuild-started"; printf "Password: "; read -r pw; '
           'printf %s "$pw" > "$XDG_RUNTIME_DIR/rig-rebuild-typed"; echo REBUILDING; '
           'while [ ! -e "$XDG_RUNTIME_DIR/rig-rebuild-go" ]; do sleep 0.1; done; '
           'touch "$XDG_RUNTIME_DIR/rig-rebuild-finished"; echo BUILT')
# the launcher's command line in the default rig (a click there gives it
# the keyboard), as check_desktop has it
LAUNCHER_LINE = (900, 728)


def check_update_panel_stows_on_a_click_elsewhere(rig):
    """The update panel goes on a click elsewhere (the focus grab cleared)
    as the other bar panels do, with no rebuild, while one runs and once
    it has finished (waiting for Enter); the rebuild goes on while the
    panel is away, and the panel shows its terminal again when it comes
    back. Locked, it stays (and only gives up the keyboard). Brought back
    by a hover, it leaves the keyboard where it was (the launcher's line)
    and stays while the pointer is on the terminal; a click there keeps it
    and gives the terminal the keys. Enter at the end closes the terminal
    and the panel, and the next panel has none. Then the default REBUILD,
    a sudo nixos-rebuild, ends at the stand-in sudo (tools/rig/stub.py)."""
    mark = rig.mark()
    marks = {n: os.path.join(rig.run_dir, "rig-rebuild-" + n) for n in ("started", "typed", "go", "finished")}
    for path in marks.values():
        with contextlib.suppress(FileNotFoundError):
            os.remove(path)
    before = rig.read_config().get("updates", {}).get("rebuild")
    P = item("popouts")

    def bring(why):
        rig.ipc("bar", "open", "updates")
        rig.wait_probe("%s.current === 'updates' && %s.reveal > 0.99" % (P, P), True, 5)
        assert rig.probe(P + ".pinned") is True, "the update panel came out unpinned (%s)" % why

    def terminal():
        return rig.probe(P + ".overhang.width > 0")

    # (none on code that has no `run`: there the check fails on what the
    # panel does, not on this probe)
    GRID = "%s.run ? [%s.run.columns, %s.run.rows] : null" % (P, P, P)
    rest = (rig.size[0] * 3 // 4, rig.size[1] // 4)

    def hover_back(why):
        """The pointer to the lamp: the panel out unpinned, the terminal
        on it."""
        rig.move(*rest)
        rig.settle(0.2)
        rig.move(*lamp)
        rig.wait_probe("%s.current === 'updates' && %s.reveal > 0.99 && !%s.pinned" % (P, P, P), True, 5)
        rig.wait_for(terminal, 5, what="the rebuild's terminal out of the hovered panel (%s)" % why)
        # (the keys would go on a callLater)
        rig.settle(0.3)

    def onto_screen(why):
        """From the lamp, across the panel, onto the terminal's screen, as
        a hand would: the panel stays."""
        at = rig.probe("root.spot(%s.run)" % P)
        assert at, "no terminal to go to (%s)" % why
        steps = 12
        for i in range(1, steps + 1):
            rig.move(lamp[0] + (at[0] - lamp[0]) * i // steps, lamp[1] + (at[1] - lamp[1]) * i // steps)
            rig.settle(0.04)
        rig.settle(0.6)
        assert rig.probe(P + ".current") == "updates", "the hovered update panel went with the pointer on its terminal (%s)" % why
        assert rig.probe(P + ".run.screenHovered") is True, "the pointer is not on the terminal's screen (%s)" % why
        return at

    def click_away(why):
        rig.probe(GRAB + ".cleared()")
        rig.wait_for(lambda: rig.probe(out("popouts")) is False, 5,
                     what="a click elsewhere to put the update panel away (%s)" % why)

    def locked_stays(why):
        # (the pointer off the panel, which would hold it once unlocked)
        rig.move(rig.size[0] * 3 // 4, rig.size[1] // 4)
        _lock(rig, "popouts")
        rig.probe(GRAB + ".cleared()")
        rig.wait_probe(FRAME + ".wantsKeyboard", False, 5)
        rig.settle(0.4)
        assert rig.probe(out("popouts")) is True, "a click elsewhere put the locked update panel away (%s)" % why
        # unlocked away from the panel, it goes
        rig.probe(P + ".setLocked(false)")
        rig.wait_for(lambda: rig.probe(out("popouts")) is False, 5, what="the unlocked update panel to go (%s)" % why)

    rig.write_config({"updates": {"rebuild": REBUILD}})
    try:
        rig.wait_probe("Config.updates.rebuild", REBUILD, 5)
        _away(rig)

        # no rebuild
        bring("no rebuild")
        assert not terminal(), "a terminal out of the update panel before any rebuild"
        click_away("no rebuild")
        bring("no rebuild, to lock")
        locked_stays("no rebuild")

        # a run on another screen (the rig has one: made up here), and the
        # panel on this one says where it is, its keys waiting
        rig.probe("(Updates.panelRunScreen = 'DP-9', Updates.panelRun = true)")
        try:
            bring("a run elsewhere")
            rig.wait_for(lambda: rig.spot("text", "RUNNING ON DP-9 · OPEN THIS PANEL THERE"), 5,
                         what="the update panel to say the run is on DP-9")
            assert rig.probe("root.find(%s, 'text', 'REBUILD').enabled" % P) is False, "REBUILD is open to a second run"
            assert not terminal(), "a terminal out of the update panel with the run elsewhere"
        finally:
            rig.probe("(Updates.panelRun = false, Updates.panelRunScreen = '')")
        click_away("a run elsewhere")

        # a rebuild running
        bring("to rebuild")
        at = rig.wait_for(lambda: rig.spot("text", "REBUILD"), 5, what="the REBUILD key")
        rig.click(*at)
        rig.wait_for(lambda: os.path.exists(marks["started"]), 10, what="the rebuild to start")
        rig.wait_for(terminal, 5, what="the rebuild's terminal out of the panel")
        grid = rig.probe(GRID)
        lamp = rig.probe("root.spot(%s.anchorItem)" % P)
        click_away("its rebuild running")
        # (kept, waiting, at the size it had: its lines don't wrap anew)
        assert rig.probe("!!%s.run && %s.run.running" % (P, P)) is True, "the rebuild's terminal went with the panel"
        assert rig.probe(GRID) == grid, "the waiting terminal's grid changed from %s" % grid

        # brought back by a hover, it leaves the launcher the keyboard
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True, 5)
        rig.settle(0.8)
        rig.click(*LAUNCHER_LINE)
        rig.type(":a")
        rig.wait_for(lambda: rig.spot("text", ":a"), 5, what="':a' on the launcher's line")
        hover_back("the launcher open")
        assert rig.probe(P + ".run.hasKeys") is False, "a hover gave the stowed rebuild's terminal the keyboard"
        rig.type("b")
        rig.move(*rest)
        rig.wait_for(lambda: rig.probe(out("popouts")) is False, 5, what="the hovered update panel to go with the pointer")
        rig.type("c")
        rig.wait_for(lambda: rig.spot("text", ":abc"), 5,
                     what="':abc' on the launcher's line (the keys taken by the rebuild's terminal?)")
        assert not os.path.exists(marks["typed"]), "the launcher's typing reached the rebuild"
        rig.ipc("launcher", "close")
        rig.wait_probe("ShellState.launcherOpen", False, 5)
        # (the launcher keeps a line put away: the next check starts on none)
        rig.probe("root.panel('launcher', '').forget()")

        # brought back by a hover, the pointer can go onto its terminal;
        # off it, the panel goes; a click on it keeps the panel, with the
        # keys, to type the password
        hover_back("to reach the terminal")
        onto_screen("first")
        rig.move(*rest)
        rig.wait_for(lambda: rig.probe(out("popouts")) is False, 5, what="the hovered update panel to go once the pointer is off its terminal")
        hover_back("to type in the terminal")
        at = onto_screen("to type")
        rig.click(*at)
        rig.wait_probe("%s.pinned && !%s.locked && %s.run.hasKeys" % (P, P, P), True, 5)
        rig.wait_probe(FRAME + ".wantsKeyboard", True, 5)
        rig.type("hunter2", enter=True)
        rig.wait_for(lambda: os.path.exists(marks["typed"]) and open(marks["typed"]).read() == "hunter2", 5,
                     what="the password typed in the terminal to reach the rebuild")
        click_away("its rebuild running, the password in")
        bring("its rebuild running")
        rig.wait_for(terminal, 5, what="the running rebuild's terminal back with the panel")
        locked_stays("its rebuild running")

        # it goes on while the panel is away, and finishes
        open(marks["go"], "w").close()
        rig.wait_for(lambda: os.path.exists(marks["finished"]), 10, what="the rebuild to go on, and finish, with the panel away")

        # finished, waiting for Enter
        bring("its rebuild finished")
        rig.wait_for(terminal, 5, what="the finished rebuild's terminal back with the panel")
        click_away("its rebuild finished")
        bring("its rebuild finished, for Enter")
        rig.wait_for(terminal, 5, what="the finished rebuild's terminal back again")

        # Enter (in the terminal, which a click gives the keys) closes the
        # terminal and the panel; the next panel has no terminal
        at = rig.wait_for(lambda: rig.spot("name", "nixos-rebuild"), 5, what="the rebuild's terminal")
        rig.click(*at)
        rig.key_until("Return", lambda: rig.probe(out("popouts")) is False)
        rig.wait_probe("%s.run === null && !Updates.panelRun" % P, True, 5)
        bring("after the rebuild")
        rig.settle(0.4)
        assert not terminal(), "the ended rebuild's terminal came back with the panel"
        click_away("after the rebuild")
    finally:
        # (a rebuild left running by a failure: let it end)
        with contextlib.suppress(OSError):
            open(marks["go"], "w").close()
        rig.write_config({"updates": {"rebuild": before}})
        rig.wait_probe("Config.updates.rebuild", before, 5)
    _away(rig)

    # the default REBUILD never reaches the real sudo
    assert before.startswith("sudo nixos-rebuild "), "updates.rebuild in the rig: %s" % before
    n = len(rig.stub_calls("sudo"))
    bring("the default rebuild")
    rig.click(*rig.wait_for(lambda: rig.spot("text", "REBUILD"), 5, what="the REBUILD key"))
    calls = rig.wait_for(lambda: rig.stub_calls("sudo")[n:], 10, what="the default rebuild at the stand-in sudo")
    assert calls[0]["args"][:2] == ["nixos-rebuild", "switch"] and not calls[0]["passed"], calls
    # (it failed: the terminal waits for Enter)
    rig.click(*rig.wait_for(lambda: rig.spot("name", "nixos-rebuild"), 5, what="the default rebuild's terminal"))
    rig.key_until("Return", lambda: rig.probe(out("popouts")) is False)
    rig.wait_probe("%s.run === null && !Updates.panelRun" % P, True, 5)
    _away(rig)
    _errors(rig, mark)


# where the update panel's terminal is drawn, as a move goes: how far the
# plate is out, the plate's visible window and the terminal's near and far
# edge along the way it slides out, all in from the bar's edge of the screen
TRAY = """(p => (c => p.run && p.runSlot && c.visible ? (at => [p.reveal, c.width, p.barRight ? p.width - at.x - at.width : at.x,
    p.barRight ? p.width - at.x : at.x + at.width, p.barRight ? p.width - c.x : c.x + c.width])
    (p.run.mapToItem(p, 0, 0, p.run.width, p.run.height)) : null)
    (root.find(p, 'objectName', 'popoutClip')))(%s)"""


@on_rig(group="plates-tray", config={"appearance": {"animationSpeed": 4}, "updates": {"rebuild": REBUILD}})
def check_the_terminal_goes_in_with_the_panel(rig):
    """The update panel put away with its terminal out takes it along: the
    terminal follows the plate into the bar, on show until it is there,
    and comes out with it again. From a left bar and from a right one;
    from a top bar both go up together. The command runs on."""
    P = item("popouts")
    mark = rig.mark()

    def strokes(opening):
        """[reveal, window, near, far, window's end] through one move."""
        seen, until = [], time.monotonic() + 8
        while time.monotonic() < until:
            r = rig.probe(TRAY % P)
            if r and 0.02 < r[0] < 0.98:
                seen.append(r)
            if rig.probe(P + ".reveal") == (1 if opening else 0):
                break
        assert len(seen) >= 4, "too few looks at the move: %s" % seen
        return seen

    try:
        for side in ("left", "right", "top"):
            rig.write_config({"bar": {"side": side}})
            rig.wait_probe("Config.bar.side", side, 5)
            rig.settle(0.5)
            rig.ipc("bar", "open", "updates")
            rig.wait_probe("%s.current === 'updates' && %s.reveal === 1" % (P, P), True, 8)
            if side == "left":
                rig.click(*rig.wait_for(lambda: rig.spot("text", "REBUILD"), 5, what="the REBUILD key"))
            rig.wait_probe("%s.run !== null && %s.runSlot !== null" % (P, P), True, 8)
            rig.settle(1.5)
            whole = rig.probe(TRAY % P)
            rig.probe(P + ".close()")
            seen = strokes(False)
            if side == "top":
                # (the window is as wide as ever, terminal and all)
                assert all(abs(r[1] - whole[1]) < 1 for r in seen), (side, whole, seen)
            else:
                # the window ends where the terminal's plate does, as at
                # rest, all the way in; and it moves in, never out
                for r in seen:
                    assert abs((r[4] - r[3]) - (whole[4] - whole[3])) <= 6, ("the terminal is cut short", side, whole, r)
                assert all(b[3] <= a[3] + 1 for a, b in zip(seen, seen[1:])), (side, seen)
                assert seen[0][3] < whole[3] and min(r[3] for r in seen) < whole[2], (side, whole, seen)
            assert rig.probe(P + ".run.running") is True, "the command stopped with the panel put away"
            rig.ipc("bar", "open", "updates")
            seen = strokes(True)
            if side != "top":
                for r in seen:
                    assert abs((r[4] - r[3]) - (whole[4] - whole[3])) <= 6, ("the terminal comes out cut short", side, whole, r)
            rig.settle(0.3)
            again = rig.probe(TRAY % P)
            assert all(abs(a - b) < 1 for a, b in zip(again, whole)), ("not where it was", side, whole, again)
            rig.probe(P + ".close(true)")
            rig.wait_probe(P + ".reveal", 0, 8)
    finally:
        open(os.path.join(rig.run_dir, "rig-rebuild-go"), "w").close()
        rig.write_config({"bar": {"side": "left"}})
    _errors(rig, mark)


@on_rig(group="plates-tray-wide", size=(1920, 1200), config={"appearance": {"fontScale": 1.35}, "bar": {"side": "bottom"}, "updates": {"rebuild": REBUILD}})
def check_the_rebuilds_terminal_is_wide(rig):
    """On a laptop's screen at a large text size, off a bar on each edge:
    the update panel's terminal is wide enough for a line of a rebuild (100
    letters and more, where a quarter of the screen gave it under 40) and
    is on the screen, inside the frame, whole. With letters so large that
    such a line has no room, it takes the room there is and no more."""
    mark = rig.mark()
    P = item("popouts")
    go = os.path.join(rig.run_dir, "rig-rebuild-go")
    before = rig.read_config().get("terminal", {}).get("fontSize", 13)
    box = "(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.overhangHitbox)" % P

    def run(what):
        """A rebuild started from the panel: [columns, the tray's box]."""
        with contextlib.suppress(FileNotFoundError):
            os.remove(go)
        rig.ipc("bar", "open", "updates")
        rig.wait_probe("%s.current === 'updates' && %s.reveal > 0.99" % (P, P), True, 5)
        rig.click(*rig.wait_for(lambda: rig.spot("text", "REBUILD"), 5, what="the REBUILD key (%s)" % what))
        rig.wait_probe("!!%s.run && %s.run.running && %s.overhang.width > 0" % (P, P, P), True, 8)
        at = rig.at_rest(lambda: rig.probe(box))
        return rig.probe(P + ".run.columns"), at

    def end():
        open(go, "w").close()
        rig.click(*rig.wait_for(lambda: rig.spot("name", "nixos-rebuild"), 5, what="the rebuild's terminal"))
        rig.key_until("Return", lambda: rig.probe(out("popouts")) is False)
        rig.wait_probe("%s.run === null && !Updates.panelRun" % P, True, 5)

    def inside(at, what):
        edge = rig.probe("Tokens.border.thickness")
        assert at[0] >= edge and at[0] + at[2] <= rig.size[0] - edge, "the terminal runs off the screen or under the frame (%s): %r" % (what, at)

    try:
        for side in ("bottom", "left", "right", "top"):
            rig.write_config({"bar": {"side": side}})
            rig.wait_probe("Config.bar.side", side, 10)
            rig.settle(0.6)
            columns, at = run("bar %s" % side)
            assert columns >= 100, "the rebuild's terminal is %d letters wide (bar %s): %r" % (columns, side, at)
            inside(at, "bar %s" % side)
            end()
        # letters too large for such a line: what room there is
        rig.write_config({"bar": {"side": "bottom"}, "terminal": {"fontSize": 30}})
        rig.wait_probe("Config.terminal.fontSize", 30, 10)
        rig.settle(0.6)
        columns, at = run("large letters")
        room = rig.probe(P + ".trayRoom")
        assert 20 <= columns < 100, columns
        inside(at, "large letters")
        assert at[2] <= room + rig.probe(P + ".gap") + 1, "the terminal is wider than the room it has: %r, room %r" % (at, room)
        assert at[2] >= room - 2, "the terminal does not take the room there is: %r, room %r" % (at, room)
        end()
    finally:
        open(go, "w").close()
        rig.write_config({"bar": {"side": "bottom"}, "terminal": {"fontSize": before}})
    _errors(rig, mark)


# ---- sizing a plate by its edges ---------------------------------------

def _box(rig, key):
    """Where a plate's grips lie on the screen (its `sizing` box, less the
    gussets its `inset` or `margins` leave out): [x, y, w, h]."""
    return rig.probe("(p => (g => (r => [r.x, r.y, r.width, r.height])(g.mapToItem(null, 0, 0, g.width, g.height)))"
                     "(Array.from(p.children).find(c => c.entry !== undefined && c.plate === p)))"
                     "(%s.plateItems[%s])" % (FRAME, json.dumps(key)))


def _size(rig, key):
    return rig.probe("(s => [Math.round(s.width), Math.round(s.height)])"
                     "(ShellPlates.all.find(e => e.key === %s).sizing(%s.plateItems[%s]))"
                     % (json.dumps(key), FRAME, json.dumps(key)))


@on_rig(group="plate-sizes")
def check_plates_size_by_their_edges(rig):
    """Every plate whose entry gives `sizing` has the frame's grips hung on
    it, and none other; the assistant plate, out, is made wider by a drag
    of its free edge and shorter by one of its top edge, the size is kept in
    plates.json and given back after a restart, a double click on the
    edge gives the plate its default width again, and so does a change of
    assistant.width in the settings."""
    sized = rig.probe("ShellPlates.all.filter(e => e.sizing).map(e => e.key)")
    assert "assistant" in sized, sized
    hung = rig.probe("Object.entries(%s.plateItems).filter(([k, v]) => Array.from(v.children)"
                     ".some(c => c.entry !== undefined && c.plate === v)).map(([k, v]) => k)" % FRAME)
    assert sorted(hung) == sorted(sized), "grips on %s, sizing given by %s" % (hung, sized)
    rig.ipc("assistant", "open")
    rig.wait_probe("%s.plateItems.assistant.reveal" % FRAME, 1, timeout=10)
    w0, h0 = _size(rig, "assistant")
    x, y, w, h = _box(rig, "assistant")
    rig.drag((x + 2, y + h / 2), (x - 120, y + h / 2), steps=16)
    rig.wait_for(lambda: _size(rig, "assistant")[0] >= w0 + 100, what="the plate wider by the drag")
    w1 = _size(rig, "assistant")[0]
    nx, _, nw, _ = _box(rig, "assistant")
    assert abs(nx - (x - 122)) <= 6, "the free edge is at %s, the pointer left it at %s" % (nx, x - 120)
    # the top edge: the plate stays level with its slot, so it shrinks by
    # twice what the pointer moved (the top keeps under it)
    x, y, w, h = _box(rig, "assistant")
    rig.drag((x + w / 2, y + 2), (x + w / 2, y + 40), steps=10)
    rig.wait_for(lambda: _size(rig, "assistant")[1] <= h0 - 60, what="the plate shorter by the drag")
    rig.wait_for(lambda: (rig.read_state("plates.json") or {}).get("assistant", {}).get("w") is not None, what="plates.json written")
    # (as it stands, written yet or not: a stop writes what was waiting)
    kept = rig.probe("PlateSizes.sizes.assistant")
    assert kept.get("w") and kept.get("h"), kept
    rig.restart_shell()
    rig.ipc("assistant", "open")
    rig.wait_probe("%s.plateItems.assistant.reveal" % FRAME, 1, timeout=10)
    now = rig.probe("PlateSizes.sizes.assistant")
    assert now == kept, "after a restart %s, %s before" % (now, kept)
    assert abs(_size(rig, "assistant")[0] - w1) <= 2, "after a restart %s wide, %s before" % (_size(rig, "assistant")[0], w1)
    # a double click on the free edge: the default width again
    x, y, w, h = _box(rig, "assistant")
    rig.move(x + 2, y + h / 2)
    rig.click(x + 2, y + h / 2)
    rig.click(x + 2, y + h / 2)
    rig.wait_for(lambda: abs(_size(rig, "assistant")[0] - w0) <= 2, what="the default width back")
    rig.wait_for(lambda: "w" not in rig.read_state("plates.json", {}).get("assistant", {}), what="the width out of plates.json")
    # a width set in the settings after one was dragged is the newer word:
    # the dragged one is let go (or the setting would do nothing)
    x, y, w, h = _box(rig, "assistant")
    rig.drag((x + 2, y + h / 2), (x - 80, y + h / 2), steps=12)
    rig.wait_for(lambda: (rig.probe("PlateSizes.sizes.assistant") or {}).get("w") is not None, what="a width kept again")
    set_width = rig.probe("Config.assistant.width")
    try:
        rig.write_config({"assistant": {"width": set_width + 40}})
        rig.wait_for(lambda: "w" not in (rig.probe("PlateSizes.sizes.assistant") or {}), what="the dragged width let go for the setting's")
    finally:
        rig.write_config({"assistant": {"width": set_width}})
    rig.wait_for(lambda: abs(_size(rig, "assistant")[0] - w0) <= 2, what="the setting's width again")
    rig.ipc("assistant", "close")


# The plates sized like the assistant's: for its width and its height,
# the edge that gives it (as laid out on the screen), how much a px of
# pull outward grows the plate (2 for a centred one, both its sides move),
# the step its size goes in (a row, a glyph's cell; 1 where it is free)
# and which way it is pulled first (in, -1, for a length that is at its
# most to start with: the log is as tall as the frame). Not read from the
# registry: a plate given `sizing` fails here until it is written here as
# well.
EDGES = {
    "log": {"w": ("left", 1, 1, 1), "h": ("bottom", 1, 1, -1)},
    "launcher": {"w": ("right", 2, 1, 1), "h": ("top", 1, 46, 1)},
    "emoji": {"w": ("left", 2, 46, 1), "h": ("top", 1, 46, 1)},
}


def _grip(rig, key, edge):
    """A point on a plate's grip along `edge`, 2 px inside its rim."""
    x, y, w, h = _box(rig, key)
    return {"left": (x + 2, y + h / 2), "right": (x + w - 2, y + h / 2),
            "top": (x + w / 2, y + 2), "bottom": (x + w / 2, y + h - 2)}[edge]


def _pull(rig, key, edge, by):
    """Drag `edge` of the plate outward by `by` px (inward if less than 0),
    the pointer kept on the screen."""
    sx, sy = _grip(rig, key, edge)
    dx, dy = {"left": (-by, 0), "right": (by, 0), "top": (0, -by), "bottom": (0, by)}[edge]
    ex = max(1, min(rig.size[0] - 2, sx + dx))
    ey = max(1, min(rig.size[1] - 2, sy + dy))
    rig.drag((sx, sy), (ex, ey), steps=12)


def _reveal(rig, key, want):
    rig.wait_probe("%s.plateItems[%s].reveal %s" % (FRAME, json.dumps(key), want), True, timeout=10)


@on_rig(group="plate-sizes")
def check_more_plates_size_by_their_edges(rig):
    """The event log, the launcher and the emoji picker are sized as the
    assistant plate is: a drag of the edge of each one's width and of the
    edge of its height sizes it, both ways (the launcher's rows and the
    picker by whole rows and glyphs), never past its most, the size is
    kept in plates.json and given back after a restart, and a double
    click on an edge gives that length back to its default."""
    sized = rig.probe("ShellPlates.all.filter(e => e.sizing).map(e => e.key)")
    assert sorted(sized) == sorted(["assistant"] + list(EDGES)), "sizing given by %s" % sized
    defaults, dragged = {}, {}
    for key, spec in EDGES.items():
        rig.ipc(*OPEN[key])
        _reveal(rig, key, ">= 1")
        defaults[key] = _size(rig, key)
        for i, axis in enumerate("wh"):
            edge, gain, step, way = spec[axis]
            what = "%s's %s by its %s edge" % (key, "width" if axis == "w" else "height", edge)
            # out by 120 px, then back in by 40 (or in, then out)
            _pull(rig, key, edge, 120 * way)
            want = defaults[key][i] + 120 * gain * way
            rig.wait_for(lambda: abs(_size(rig, key)[i] - want) <= step / 2 + 2, what=what + ", pulled")
            _pull(rig, key, edge, -40 * way)
            want -= 40 * gain * way
            rig.wait_for(lambda: abs(_size(rig, key)[i] - want) <= step / 2 + 2, what=what + ", and back")
        # pulled far out, it stops at its most
        edge, gain, step, _ = spec["w"]
        _pull(rig, key, edge, 3000)
        most = rig.probe("ShellPlates.all.find(e => e.key === %s).sizing(%s.plateItems[%s]).most"
                         % (json.dumps(key), FRAME, json.dumps(key)))
        rig.wait_for(lambda: abs(_size(rig, key)[0] - most[0]) <= 2, what="%s as wide as it may be" % key)
        _pull(rig, key, edge, -(most[0] - defaults[key][0] - 100) / gain)
        rig.wait_for(lambda: abs(_size(rig, key)[0] - defaults[key][0] - 100) <= step / 2 + 2, what="%s narrower again" % key)
        assert rig.probe("PlateSizes.held") == "", "an edge still held after the drag"
        dragged[key] = _size(rig, key)
        rig.ipc(OPEN[key][0], "close")
        _reveal(rig, key, "=== 0")
    rig.wait_for(lambda: all(set(rig.read_state("plates.json", {}).get(k, {})) == {"w", "h"} for k in EDGES), what="plates.json written")
    kept = rig.read_state("plates.json")
    rig.restart_shell()
    for key, spec in EDGES.items():
        rig.ipc(*OPEN[key])
        _reveal(rig, key, ">= 1")
        assert rig.probe("PlateSizes.sizes[%s]" % json.dumps(key)) == kept[key]
        assert _size(rig, key) == dragged[key], "%s after a restart %s, %s before" % (key, _size(rig, key), dragged[key])
        # a double click on each edge: that length its default again
        for i, axis in enumerate("wh"):
            x, y = _grip(rig, key, spec[axis][0])
            rig.move(x, y)
            rig.click(x, y)
            rig.click(x, y)
            rig.wait_for(lambda: _size(rig, key)[i] == defaults[key][i], what="%s's default %s back" % (key, "width" if axis == "w" else "height"))
        rig.wait_for(lambda: key not in rig.read_state("plates.json", {}), what="%s out of plates.json" % key)
        rig.ipc(OPEN[key][0], "close")
        _reveal(rig, key, "=== 0")


# ---- moving a plate along its edge of the frame ------------------------

# The plates that can be dragged along the edge they come out of: how each
# is brought out, the axis its place is kept under and the edge it comes
# out of (the calculator, the chronometer and the checklist are in the top
# frame while their `atTop` is set, which keeps a place of its own). Not read from the
# registry: a plate given `placing` fails here until it is written here.
MOVES = [
    ("launcher", "x", "bottom"),
    ("emoji", "x", "bottom"),
    ("dashboard", "x", "top"),
    ("assistant", "y", "right"),
    ("calc", "y", "right"),
    ("chrono", "y", "right"),
    ("checklist", "y", "right"),
    ("calc", "x", "top"),
    ("chrono", "x", "top"),
    ("checklist", "x", "top"),
]


def _plate(key):
    return "%s.plateItems[%s]" % (FRAME, json.dumps(key))


def _hit(rig, key):
    """Where the plate is on the screen, gussets and all: [x, y, w, h]."""
    return rig.probe("(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.hitbox)" % _plate(key))


def _body(rig, key):
    """Where the plate's body starts along its edge, on the screen: past
    its gusset there, which a plate in the corner has none of."""
    x, y, _, _ = _hit(rig, key)
    axis, gusset = rig.probe("(p => [p.placing.axis, p.placing.corner ? 0 : p.gusset])(%s)" % _plate(key))
    return (x if axis == "x" else y) + gusset


def _run(rig, key):
    """[at, from, to, home] of the plate's place along its edge."""
    return rig.probe("(p => [p.at, p.from, p.to, Math.max(p.from, Math.min(p.to, p.home))])(%s.placing)" % _plate(key))


def _hold(rig, key, edge, part="gusset"):
    """A point to take the plate by, 4 px in from the frame: in the gusset
    at its far end, or on the bare strip a third of the way along."""
    x, y, w, h = _hit(rig, key)
    g = rig.probe(_plate(key) + ".gusset")
    if edge in ("top", "bottom"):
        return (x + w - g + 2 if part == "gusset" else x + w * 0.3, y + 4 if edge == "top" else y + h - 4)
    return (x + w - 4 if edge == "right" else x + 4, y + h - g + 2 if part == "gusset" else y + h * 0.3)


def _slide(rig, key, edge, by, part="gusset", steps=12):
    """Take the plate there and drag it `by` px along its edge, as far as
    just short of the screen's corners: the pointer in one of those would
    bring the control panel or the rack out."""
    x, y = _hold(rig, key, edge, part)
    if edge in ("top", "bottom"):
        end = (max(24, min(rig.size[0] - 24, x + by)), y)
    else:
        end = (x, max(24, min(rig.size[1] - 24, y + by)))
    rig.drag((x, y), end, steps=steps)


def _stands(rig, key, want, what, off=1.5):
    rig.wait_for(lambda: abs(_run(rig, key)[0] - want) <= off, what="%s %s, at %s: %s" % (key, what, want, _run(rig, key)))


def _out(rig, key, edge):
    if key in ("calc", "chrono", "checklist"):
        rig.probe("(%s.atTop = %s, true)" % (_plate("calc"), "true" if edge == "top" else "false"))
    rig.ipc(*OPEN[key])
    _reveal(rig, key, ">= 1")
    # (the dashboard's pages settle their width)
    rig.settle(0.4)


def _in(rig, key):
    rig.ipc(OPEN[key][0], "close")
    _reveal(rig, key, "=== 0")


def _twice(rig, x, y):
    rig.move(x, y)
    rig.click(x, y)
    rig.click(x, y)


@on_rig(group="plate-places")
def check_plates_move_along_their_edge(rig):
    """The launcher, the emoji picker, the dashboard, the assistant, the
    calculator, the chronometer and the checklist (those three out of the
    side and out of the top) are dragged along the edge of the frame they come out of by a
    gusset or the bare strip by the frame: a click moves none, each goes
    with the pointer px for px, stops at both ends of its run and holds
    still there with the pointer gone further, and drops back into its own
    place near it. The place is kept in plates.json, the side's and the
    top's apart, and given back after a restart; a double click gives the
    plate its own place again."""
    placed = rig.probe("ShellPlates.all.filter(e => e.placing).map(e => e.key)")
    assert sorted(placed) == sorted({k for k, _, _ in MOVES}), "placing given by %s" % placed
    left = {}
    for key, axis, edge in MOVES:
        i = 0 if axis == "x" else 1
        _out(rig, key, edge)
        at, first, last, home = _run(rig, key)
        assert last - first > 60, "%s has no room to move: %s" % (key, [first, last])
        assert abs(at - home) <= 1, "%s does not start at its own place" % key
        # a click on it, with an unsteady hand
        x, y = _hold(rig, key, edge)
        rig.move(x, y)
        rig.click(x, y)
        rig.drag((x, y), (x + 3, y + 3), steps=3)
        assert _run(rig, key)[0] == at and not rig.probe("PlateSizes.placed('%s', '%s')" % (key, axis)), "a click moved %s" % key
        rig.settle(0.6)
        # with the pointer, px for px, the way there is more room
        way = 1 if last - at > at - first else -1
        room = (last - at) if way > 0 else (at - first)
        far = round(min(150, room - 8))
        x, y = _hold(rig, key, edge)
        was = _body(rig, key)
        rig.move(x, y)
        rig.pointer.press()
        rig.settle(0.1)
        assert rig.probe("PlateSizes.held") == key, "%s is not held by its gusset" % key
        for part in (0.5, 1):
            by = round(far * part) * way
            rig.pointer.glide(*((x + by, y) if i == 0 else (x, y + by)), steps=8)
            rig.wait_for(lambda: abs(_body(rig, key) - was - by) <= 1.5, what="%s under the pointer, %d px along: at %s from %s" % (key, by, _body(rig, key), was))
        rig.pointer.release()
        rig.wait_probe("PlateSizes.held", "")
        _stands(rig, key, at + far * way, "where it was left")
        # to both ends, by the bare strip, the pointer going on past them
        for end, by in ((first, -3000), (last, 3000)):
            _slide(rig, key, edge, by, "strip")
            _stands(rig, key, end, "at the end of its run")
            box = _hit(rig, key)
            assert box[i] >= 0 and box[i] + box[i + 2] <= rig.size[i], "%s is off the screen: %s" % (key, box)
        # near its own place it drops into it, and is not kept as moved
        _slide(rig, key, edge, _run(rig, key)[3] + 5 - last, "strip")
        _stands(rig, key, home, "back in its own place", 1)
        assert not rig.probe("PlateSizes.placed('%s', '%s')" % (key, axis)), "%s in its own place is kept as moved" % key
        _slide(rig, key, edge, far * way, "strip")
        _stands(rig, key, at + far * way, "moved again")
        left[key, axis] = _run(rig, key)[0]
        _in(rig, key)
    rig.wait_for(lambda: all(a in rig.read_state("plates.json", {}).get(k, {}) for k, a, _ in MOVES), what="plates.json written")
    assert all(0 <= rig.read_state("plates.json")[k][a] <= 1 for k, a, _ in MOVES), rig.read_state("plates.json")
    rig.restart_shell()
    for key, axis, edge in MOVES:
        _out(rig, key, edge)
        _stands(rig, key, left[key, axis], "after a restart")
        _twice(rig, *_hold(rig, key, edge))
        rig.wait_probe("PlateSizes.placed('%s', '%s')" % (key, axis), False)
        at, _, _, home = _run(rig, key)
        assert abs(at - home) <= 1, "%s is not in its own place after a double click: %s" % (key, [at, home])
        _in(rig, key)
    rig.wait_for(lambda: not rig.read_state("plates.json", {}), what="the places out of plates.json")
    rig.probe("(%s.atTop = false, true)" % _plate("calc"))


@on_rig(group="plate-places")
def check_a_moved_plate_is_still_sized(rig):
    """A plate dragged along the frame is sized by its edges as before,
    each edge under the pointer and the one across from it standing still
    (the launcher by both sides, the assistant by its top), up to the end
    of the frame."""
    try:
        _out(rig, "launcher", "bottom")
        _slide(rig, "launcher", "bottom", -200)
        x, y, w, h = _hit(rig, "launcher")
        rig.probe("(PlateSizes.set('launcher', 'w', 500), true)")
        for edge, by in (("right", 90), ("left", 70), ("left", -50), ("right", -40)):
            x, y, w, h = _hit(rig, "launcher")
            _pull(rig, "launcher", edge, by)
            rig.wait_for(lambda: abs(_hit(rig, "launcher")[2] - w - by) <= 3, what="the launcher sized by its %s edge" % edge)
            nx, _, nw, _ = _hit(rig, "launcher")
            still = (x, nx) if edge == "right" else (x + w, nx + nw)
            assert abs(still[0] - still[1]) <= 1.5, "the edge across from %s moved: %s" % (edge, still)
        first = _run(rig, "launcher")[1]
        _slide(rig, "launcher", "bottom", -3000)
        _slide(rig, "launcher", "bottom", 60)
        x, y, w, h = _hit(rig, "launcher")
        _pull(rig, "launcher", "left", 300)
        rig.wait_for(lambda: abs(_run(rig, "launcher")[0] - first) <= 1.5, what="its left edge at the end of the frame")
        nx, _, nw, _ = _hit(rig, "launcher")
        assert abs(nx + nw - x - w) <= 1.5, "its right edge moved from %s to %s" % (x + w, nx + nw)
        _in(rig, "launcher")
        rig.probe("(PlateSizes.set('assistant', 'h', 500), true)")
        _out(rig, "assistant", "right")
        _slide(rig, "assistant", "right", 90)
        x, y, w, h = _hit(rig, "assistant")
        _pull(rig, "assistant", "top", 60)
        rig.wait_for(lambda: abs(_hit(rig, "assistant")[3] - h - 60) <= 3, what="the assistant taller by its top edge")
        ny, nh = _hit(rig, "assistant")[1::2]
        assert abs(ny + nh - y - h) <= 1.5, "its foot moved from %s to %s" % (y + h, ny + nh)
    finally:
        for key in ("launcher", "assistant"):
            rig.ipc(key, "close")
            rig.probe("(['', 'x', 'y'].forEach(a => PlateSizes.reset('%s', a)), true)" % key)


@on_rig(group="plate-places")
def check_a_moved_plate_takes_its_parts_along(rig):
    """What hangs on a plate goes with it along the frame: the editor's
    bench beside the assistant's stays level with it and is not laid out
    anew on the way, the dashboard's fuel channels' tray has it make way
    where there is no room beside it, and its terminal's tray hangs under
    it. The launcher's slot goes with it, so one the pointer brings up is
    under that pointer; it stays up with the pointer on what moves it, and
    while it is held with the pointer off it, and goes once let go there."""
    try:
        rig.probe("(PlateSizes.set('assistant', 'h', 600), true)")
        rig.ipc("editor", "bench", "")
        rig.wait_probe("Procedures.seat !== null && root.panel('bench', '').shown === 1", True, 20)
        rig.settle(0.6)
        size = rig.probe("[Procedures.pane.width, Procedures.pane.height]")
        level = "(b => b.hitbox.y + b.hitbox.height / 2 - b.assistant.hitbox.y - b.assistant.hitbox.height / 2)(root.panel('bench', ''))"
        rig.probe("(w => { w.pane = Procedures.pane; return true; })(root.make(%s))" % json.dumps("""import QtQuick
QtObject {
    property var pane
    property int laid: 0
    property Connections way: Connections {
        target: pane
        function onWidthChanged() { laid++; }
        function onHeightChanged() { laid++; }
    }
}"""))
        for by in (3000, -3000):
            _slide(rig, "assistant", "right", by)
            _stands(rig, "assistant", _run(rig, "assistant")[2 if by > 0 else 1], "at the end of its run")
            assert rig.probe("root.panel('bench', '').shown") == 1, "the bench went in"
            assert abs(rig.probe(level)) <= 1, "the bench is not level with the plate"
            assert rig.probe("[Procedures.pane.width, Procedures.pane.height]") == size
        assert rig.probe("root.made[root.made.length - 1].laid") == 0, "the editor was laid out anew"
        _in(rig, "assistant")

        rig.ipc("dashboard", "open", "performance")
        _reveal(rig, "dashboard", ">= 1")
        rig.settle(0.6)
        _slide(rig, "dashboard", "top", 3000)
        end = _run(rig, "dashboard")
        _stands(rig, "dashboard", end[2], "at the right end")
        rig.probe("(%s.channelsOpen = true)" % _plate("dashboard"))
        rig.settle(1)
        x, y, w, h = rig.probe("(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.channelsHitbox)" % _plate("dashboard"))
        assert w >= 250 and x + w <= rig.size[0], "the fuel channels' tray is off the screen: %s" % [x, y, w, h]
        rig.shot("dashboard-right-channels")
        rig.probe("(%s.channelsOpen = false, true)" % _plate("dashboard"))
        _stands(rig, "dashboard", end[2], "back at the right end")
        if rig.probe(_plate("dashboard") + ".termAvailable"):
            rig.ipc("dashboard", "open", "dashboard")
            rig.probe("(%s.openTerm(), true)" % _plate("dashboard"))
            rig.wait_probe("%s.trayHitbox.height > 100" % _plate("dashboard"), True)
            rig.settle(0.8)
            off, over = rig.probe("(p => [p.trayHitbox.x + p.trayHitbox.width / 2 - p.hitbox.x - p.hitbox.width / 2,"
                                  " p.trayHitbox.x + p.trayHitbox.width - p.width])(%s)" % _plate("dashboard"))
            assert abs(off) <= 1 and over <= 0, "the terminal's tray is %s px off the plate's middle, %s over the edge" % (off, over)
        rig.ipc("dashboard", "close")
        _reveal(rig, "dashboard", "=== 0")

        _out(rig, "launcher", "bottom")
        _slide(rig, "launcher", "bottom", -3000)
        slot = rig.probe("(b => b.mapToItem(null, b.width / 2, 0).x)(%s.handle)" % _plate("launcher"))
        x, _, w, _ = _hit(rig, "launcher")
        assert abs(slot - x - w / 2) <= 2, "the slot is at %s, the plate's middle at %s" % (slot, x + w / 2)
        _in(rig, "launcher")
        # brought up by the pointer on that slot
        up = _plate("launcher") + ".isOpen"
        rig.write_config({"launcher": {"showOnHover": True}})
        rig.wait_probe("Config.launcher.showOnHover", True)
        rig.move(slot, rig.size[1] - 200)
        rig.pointer.glide(slot, rig.size[1] - 3, steps=6)
        _reveal(rig, "launcher", ">= 1")
        x, y = _hold(rig, "launcher", "bottom", "strip")
        rig.pointer.glide(x, y, steps=6)
        rig.settle(1)
        assert rig.probe(up) is True, "it went with the pointer on what moves it"
        rig.pointer.press()
        rig.pointer.glide(x + 200, 100, steps=10)
        rig.settle(1)
        assert rig.probe(up) is True, "it went while it was held"
        rig.pointer.release()
        rig.wait_probe(up, False)
    finally:
        rig.write_config({"launcher": {"showOnHover": False}})
        rig.probe("(root.made = [], true)")
        for key in ("launcher", "assistant", "dashboard"):
            rig.ipc(key, "close")
            rig.probe("(['', 'x', 'y'].forEach(a => PlateSizes.reset('%s', a)), true)" % key)


@on_rig(group="plate-places")
def check_plates_move_beside_other_bars(rig):
    """With the bar on the right the side's plates come out of the left
    frame, mirrored, and are moved as they are on the right; the launcher
    and the dashboard, out of the pocket of a bar along their edge, move
    along the bar and leave their slot and hover strip in the pocket."""
    rig.write_config({"bar": {"side": "right"}})
    rig.wait_probe(_plate("calc") + ".mirrored", True)
    try:
        for key in ("calc", "assistant"):
            rig.probe("(PlateSizes.set('assistant', 'h', 600), true)")
            _out(rig, key, "right")
            at, first, last, _ = _run(rig, key)
            x, y, w, h = _hit(rig, key)
            assert x < 40, "%s is not at the left frame: %s" % (key, x)
            by = 80 if last - at > at - first else -80
            _slide(rig, key, "left", by)
            _stands(rig, key, at + by, "moved, mirrored")
            nx, ny, _, _ = _hit(rig, key)
            assert abs(ny - y - by) <= 1.5 and abs(nx - x) <= 1, "%s went from %s to %s" % (key, (x, y), (nx, ny))
            _twice(rig, *_hold(rig, key, "left", "strip"))
            _stands(rig, key, at, "in its own place again")
            _in(rig, key)
        for side, key, part in (("bottom", "launcher", "trigger"), ("top", "dashboard", "trigger")):
            rig.write_config({"bar": {"side": side}})
            rig.wait_probe(FRAME + ".barSide", side)
            rig.settle(0.6)
            _out(rig, key, side)
            middle = "(b => b.x + b.width / 2)(%s.%s)" % (_plate(key), part)
            was = rig.probe(middle)
            at, first, last, _ = _run(rig, key)
            _slide(rig, key, side, -120)
            _stands(rig, key, max(first, at - 120), "moved along the bar")
            if rig.probe(_plate(key) + ".centreAt") >= 0:
                assert abs(rig.probe(middle) - was) <= 1, "%s took its strip out of the pocket" % key
            _in(rig, key)
    finally:
        for key in ("launcher", "assistant", "dashboard", "calc"):
            rig.probe("(['', 'x', 'y'].forEach(a => PlateSizes.reset('%s', a)), true)" % key)
        rig.write_config({"bar": {"side": "left"}})


# every step of the bench's way, by the clock: [ms, how far out it is drawn,
# how far out the plate is]
BENCH_WATCH = """import QtQuick
QtObject {
    property var bench
    property var seen: []
    property int wait: 0
    property Connections way: Connections {
        target: bench
        function onOutChanged() { seen = [[Date.now(), bench.shown, bench.assistant.reveal]]; wait = bench.soundWait; }
        function onShownChanged() { seen.push([Date.now(), bench.shown, bench.assistant.reveal]); }
    }
}"""


def check_bench_takes_its_time(rig):
    """The editor's bench comes out of the assistant plate, and goes back
    in, half as slow again to twice as slow as the shell's usual stroke
    (260 ms on the servo curve, home at three fifths of it), at the
    animation speed set; its sound waits so that its click (200 ms in) is
    at the bench's coming home, and is not begun if the bench is put away
    before it; and going in with the plate it is not left standing out of
    the frame with the plate gone."""
    usual = 260 * 0.61
    watch = "root.made[root.made.length - 1]"
    bench = "root.panel('bench', '')"

    def stroke(out, speed):
        rig.wait_probe(bench + ".shown === %d && !(%s.seen.length && Date.now() - %s.seen[%s.seen.length - 1][0] < 200)"
                       % (out, watch, watch, watch), True, 10)
        seen = rig.probe(watch + ".seen")
        assert len(seen) > 4, "no stroke seen: %s" % seen
        home = next(t for t, at, _ in seen if (at >= 1 if out else at <= 0)) - seen[0][0]
        low, high = usual * 1.5 * speed, usual * 2 * speed
        # (a frame late, or several on a busy machine; never early)
        assert low <= home <= high + 120, "%s in %d ms, not %d to %d" % ("out" if out else "in", home, low, high)
        return home

    try:
        rig.probe("(root.make(%s).bench = %s, true)" % (json.dumps(BENCH_WATCH), bench))
        assert rig.probe("Tokens.anim.speed") == 1
        rig.ipc("assistant", "open")
        rig.wait_plate("assistant")
        rig.settle(0.6)
        # (the editor is made as it first comes out, which holds the frames
        # up: the strokes timed are the ones after)
        rig.ipc("editor", "bench", "")
        rig.wait_probe("Procedures.seat !== null && %s.reveal === 1" % bench, True, 20)
        rig.settle(0.5)
        for speed in (1, 2):
            rig.write_config({"appearance": {"animationSpeed": speed}})
            rig.wait_probe("Tokens.anim.speed", speed)
            rig.ipc("editor", "bench", "")
            stroke(0, speed)
            rig.ipc("editor", "bench", "")
            home = stroke(1, speed)
            # (the sound plays at its own speed whatever the stroke's)
            click = rig.probe(watch + ".wait") + 200 / rig.probe("Sounds.speed")
            assert -120 <= click - home <= 40, "the click %d ms in, the bench home %d ms in" % (click, home)
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.wait_probe("Tokens.anim.speed", 1)
        # put away while the sound waits: it never begins (in one go, the
        # wait being under a tenth of a second)
        due = rig.probe("""(b => {
            const due = [];
            for (const out of [false, true, false, true]) {
                b.assistant.benchOut = out;
                due.push([b.out, b.soundDue]);
            }
            return due;
        })(%s)""" % bench)
        assert due == [[False, False], [True, True], [False, False], [True, True]], "[out, its sound waiting] is %s" % due
        rig.wait_probe("%s.shown === 1 && !%s.soundDue" % (bench, bench), True, 10)
        # the plate put away with the bench out
        rig.ipc("assistant", "close")
        rig.wait_probe("%s.shown === 0 && %s.assistant.reveal === 0" % (bench, bench), True, 10)
        left = [s for s in rig.probe(watch + ".seen") if s[2] < 1 and s[1] > s[2] + 0.001]
        assert not left, "the bench further out than the plate it is under: %s" % left
    finally:
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.ipc("assistant", "close")
        rig.probe("(root.made = [], true)")


def check_bench_keeps_the_text_under_a_notice(rig):
    """The editor's notice that a folder is not trusted keeps its words
    wide enough to read on the bench, its keys under them, and leaves most
    of the bench to the text."""
    path = os.path.join(rig.home, "held.py")
    with open(path, "w") as f:
        f.write("print('the rods go in')\n")
    line = "Procedures.pane.trustLine"
    title = "root.find(%s, 'objectName', 'editorTrustTitle')" % line
    key = "root.find(%s, 'objectName', 'editorTrustNotNow')" % line
    try:
        rig.ipc("editor", "bench", path)
        rig.wait_probe("Procedures.seat !== null && root.panel('bench', '').reveal === 1 && (Procedures.pane?.trustLine?.shown ?? false)", True, 20)
        rig.settle(0.8)
        rig.shot("bench-held")
        room, tall, all_, words, head, under = rig.probe(
            "[%s.width, %s.height, Procedures.pane.height, %s.parent.width, %s.parent.mapToItem(%s, 0, %s.parent.height).y, %s.mapToItem(%s, 0, 0).y]"
            % (line, line, title, title, line, title, key, line))
        assert words > room * 0.8, "the words have %s px of %s" % (words, room)
        assert under >= head, "the keys are over the words: %s, %s" % (under, head)
        assert tall < all_ * 0.4, "the notice takes %s px of %s" % (tall, all_)
    finally:
        rig.ipc("assistant", "close")
        rig.probe("Procedures.pane?.closeBuffer(Procedures.pane.buffers.indexOf(Procedures.pane.buffer), true)")


# where the bench and the editor on it are, a frame at a time: [how far out,
# the hitbox's x and width, the editor's x and width, the pane's width]
BENCH_FRAMES = """import QtQuick
Item {
    id: watch
    property var bench
    property var pane
    property var seen: []
    property bool on: false
    FrameAnimation {
        running: watch.on
        onTriggered: {
            const b = watch.bench;
            watch.seen.push([b.shown, b.hitbox.x, b.hitbox.width, b.seat.mapToItem(b, 0, 0).x, b.seat.width, watch.pane.width]);
        }
    }
}"""


def check_bench_slides_out_whole(rig):
    """The editor's bench is driven out from under the assistant plate with
    the editor on it, and back in, as one piece: what is on it moves with
    its outer edge, is not laid out anew, goes in whole px of the screen,
    and past home never by as much as the rim it has under the plate. Put
    away, the editor keeps its size, so its files are not laid out anew for
    the next time."""
    bench = "root.panel('bench', '')"
    watch = "root.made[root.made.length - 1]"
    try:
        rig.ipc("editor", "bench", "")
        rig.wait_probe("Procedures.seat !== null && %s.reveal === 1" % bench, True, 20)
        rig.settle(0.8)
        rest, width, rim, dpr = rig.probe("(b => [b.seat.mapToItem(b, 0, 0).x, b.seat.width, b.rim, b.dpr])(%s)" % bench)
        gap = rest - rig.probe(bench + ".hitbox.x")
        pane = rig.probe("Procedures.pane.width")
        assert pane > 0
        rig.probe("(w => { w.bench = %s; w.pane = Procedures.pane; return true; })(root.make(%s))" % (bench, json.dumps(BENCH_FRAMES)))
        for out in (0, 1):
            # (as many strokes as it takes to see one under way: a busy
            # machine may drop most of its frames)
            for _ in range(5):
                rig.probe("(w => { w.seen = []; w.on = true; return true; })(%s)" % watch)
                rig.ipc("editor", "bench", "")
                rig.wait_probe("%s.shown === %d && Procedures.seat %s null" % (bench, out, "!==" if out else "==="), True, 10)
                rig.settle(0.2)
                seen = rig.probe("(w => { w.on = false; return w.seen; })(%s)" % watch)
                under = [f for f in seen if 0.02 < f[0] < 0.98]
                if len(under) >= 3:
                    break
                rig.ipc("editor", "bench", "")
                rig.wait_probe("%s.shown === %d" % (bench, 1 - out), True, 10)
                rig.settle(0.2)
            assert len(under) >= 3, "no stroke seen: %s" % seen
            if out:
                assert rig.probe("Procedures.pane.width") == pane
            else:
                assert rig.probe("[Procedures.pane.width, Procedures.pane.visible]") == [pane, False], "put away, the editor lost its size"
            for shown, x, w, at, wide, laid in seen:
                if shown <= 0:
                    continue
                frame = "at %.3f of the way %s: %s" % (shown, "out" if out else "in", [x, w, at, wide, laid])
                assert abs(at - x - gap) < 0.01, "the editor is not carried by the bench " + frame
                assert wide == width and laid == pane, "the editor is laid out anew " + frame
                steps = (at - rest) * dpr
                assert abs(steps - round(steps)) < 0.01, "not in whole px " + frame
                assert at > rest - rim, "the joint opens " + frame
            far = max(f[3] for f in under) - rest
            assert far > width * 0.1, "the editor hardly moved: %s px" % far
    finally:
        rig.ipc("assistant", "close")
        rig.probe("(root.made = [], true)")


def check_bench_leaves_room(rig):
    """The editor's bench is a part of the room beside the assistant plate:
    about two thirds of its width and three quarters of the plate's height,
    against the plate and level with its middle; beside a plate dragged so
    wide and low that such a part is too small to work in, it takes more of
    the room, and never more than there is."""
    sums = """(b => ({
        w: b.benchW, h: b.benchH, roomW: b.roomW, roomH: b.roomH, unit: Tokens.s(100) / 100,
        box: [b.hitbox.x, b.hitbox.y, b.hitbox.width, b.hitbox.height],
        edge: b.freeEdge + b.rim, rim: b.rim, far: b.farEdge,
        middle: b.assistant.plateY + b.assistant.gusset + b.assistant.bodyHeight / 2,
        seat: [b.seat.width, b.seat.height], gap: b.gap
    }))(root.panel('bench', ''))"""

    def look(what):
        rig.wait_probe("Procedures.seat !== null && root.panel('bench', '').shown === 1", True, 20)
        rig.settle(0.5)
        rig.shot("bench-" + what)
        s = rig.probe(sums)
        x, y, w, h = s["box"]
        assert abs(x + w - s["edge"]) < 1 and abs(w - s["w"] - s["rim"]) < 1, "not against the plate: %s" % s
        assert x >= s["far"], "over the far edge: %s" % s
        assert abs(y + h / 2 - s["middle"]) <= 1, "not level with the plate's middle: %s" % s
        assert abs(s["seat"][0] - (s["w"] - 2 * s["gap"])) < 1 and abs(s["seat"][1] - (s["h"] - 2 * s["gap"])) < 1, "the editor does not fill it: %s" % s
        assert s["w"] <= s["roomW"] and s["h"] <= s["roomH"], s
        return s

    try:
        rig.ipc("editor", "bench", "")
        s = look("usual")
        assert 0.6 < s["w"] / s["roomW"] < 0.75 and 0.7 < s["h"] / s["roomH"] < 0.85, "%s" % s
        rig.probe("(PlateSizes.set('assistant', 'w', 5000), PlateSizes.set('assistant', 'h', Tokens.s(400)), true)")
        rig.wait_probe("root.panel('bench', '').roomW < %f && root.panel('bench', '').roomH < %f" % (s["roomW"] - 100, s["roomH"] - 100), True, 10)
        s = look("cramped")
        assert s["roomW"] * 0.69 < 760 * s["unit"] and s["roomH"] * 0.77 < 480 * s["unit"], "not cramped: %s" % s
        for part, room, least in ((s["w"], s["roomW"], 760), (s["h"], s["roomH"], 480)):
            assert part >= min(room, least * s["unit"]) - 1, "too small to work in: %s" % s
    finally:
        rig.probe("PlateSizes.reset('assistant', '')")
        rig.ipc("assistant", "close")
