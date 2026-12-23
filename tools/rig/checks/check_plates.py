# tools/rig/checks/check_plates.py
"""The frame's plates, each brought out and put away the ways the frame
puts all of them away: what takes the keyboard (and gives it back after
`panels dismiss`), a click elsewhere (the focus grab cleared) and a
window going fullscreen.

These pin what the frame does, plate by plate. Each has its own table
of what is meant to happen, written out here and not read from anywhere
in the shell, so a change to how the frame goes through its plates that
changes what one of them does fails here."""

import contextlib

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
    "bench": None,
    "assistant": "away",
    "bay": "away",
    "levels": "stays",
}

TABLES = {"OPEN": OPEN, "KEYS": KEYS, "CLICK": CLICK, "FULLSCREEN": FULLSCREEN}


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
    for call in (("bar", "close"), ("dashboard", "close"), ("launcher", "close"), ("calc", "close"), ("timer", "close"),
                 ("assistant", "close"), ("bay", "close")):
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
        rig.wait_probe(FRAME + ".wantsKeyboard", want, 5)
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


def check_click_elsewhere_puts_plates_away(rig):
    """A click elsewhere (the focus grab cleared) puts each plate away that
    the table says, leaves the gauges and lets the bench go of the keys;
    a locked calculator only gives up the keyboard."""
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

    try:
        _each(rig, CLICK, one)
        # locked, the calculator stays out and lets go of the keys
        _away(rig)
        _bring(rig, "calc")
        rig.probe(item("calc") + ".locked = true")
        rig.probe(GRAB + ".cleared()")
        rig.wait_probe(item("calc") + ".engaged", False, 5)
        assert rig.probe(out("calc")) is True, "a click elsewhere put the locked calculator away"
    finally:
        _away(rig)
    _errors(rig, mark)


def _go(rig, ws):
    rig.ctl("special", "off")
    rig.ctl("workspace", ws)
    rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", ws)


def check_fullscreen_puts_plates_away(rig):
    """A window going fullscreen on the screen puts each plate away that
    the table says (a locked calculator too) and leaves the gauges."""
    mark = rig.mark()

    def one(rig, key, want):
        _away(rig)
        _bring(rig, key)
        if key == "calc":
            rig.probe(item(key) + ".locked = true")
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
