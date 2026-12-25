# tools/rig/checks/check_statefile.py
"""The shell's state files ($XDG_STATE_HOME/criticality/*.json and the
shift log's notes page): every service reads the file as it is on disk and
leaves it alone until something changes, writes it in the same format, and
has its state back after a restart.

Some files can't be written through their service in a rig: rates.json
(the launcher's exchange rates come from the network, which a rig has
none of), launcher.json (written when an app is launched; the order
beside it, launcher-order.json, is changed as any other), safety.json
(written when the log says the machine went down) and inks.json (the
screenshot preview's ink keys, which no probe reaches). Those are checked
from their fixture only: read, left as they are, and read again after a
restart.

The refuse rule, through the services it matters most for (the shift log,
the calendar, the wake alarms, the rack): a file that can't be read at
the start, garbled mid-session, or of the wrong shape is left as it is, a
change through the service is refused with "NAME can't be read: fix it
first" and changes nothing, nothing is written or held; the file mended
is taken, and the next change is taken; the calendar's and the rack's
through IPC, whose replies carry the message. The notes page, and the
files read at the start only (the alarm board's three, the editor's
session, the timer), at the start and garbled mid-session, too. A change
made straight after an outside one is made on it (a work order hung, a
note taken off); a keystroke on the notes page, or a grapher line still
waiting, that meets one is dropped with a toast, never written over it.

Then the component they all go through (services/StateFile.qml), on files
of its own ("rig-statefile-*", which no service uses) made through the
probe (root.stateFile): a first start with no file, a file read and left
alone, an outside edit read again (and the shell's own write not taken
for one, nor the file put back with the text it had), a save that meets
an outside change (dropped, theirs kept; follow off, written over), a
garbled, unreadable, wrongly shaped or moved-away file refused and never
written over, then taken once it reads, writes that are whole, and a
waiting save written as the component goes. And, in the tree, that no
service reads or writes a state file of its own any more."""

import json
import os
import re
import shutil
import stat
import threading
import time

from rig import REPO, RigError, on_rig, static

RIG = {"group": "statefile", "timeout": 180}


def compact(data):
    """As JSON.stringify(data) writes it."""
    return json.dumps(data, separators=(",", ":"), ensure_ascii=False)


def indented(data, n):
    """As JSON.stringify(data, null, n) writes it."""
    return json.dumps(data, indent=n, ensure_ascii=False)


def written(data, indent=None, newline=False):
    return (compact(data) if indent is None else indented(data, indent)) + ("\n" if newline else "")


# Each service's file as the service itself would write it: (file, data,
# indent (None: compact), a trailing newline). The values are odd enough
# that a service's own defaults can't pass for them.
FORMATS = {
    "apps.json": (None, False),
    "shiftlog.json": (1, True),
    "windows.json": (None, False),
    "safety.json": (None, False),
    "emoji.json": (None, False),
    "calendar.json": (1, True),
    "wake-alarms.json": (None, False),
    "alarm-history.json": (None, False),
    "scripts.json": (None, False),
    "chrono.json": (None, False),
    "procedures.json": (1, True),
    "displays.json": (2, True),
    "netmon.json": (None, False),
    "lamps.json": (None, False),
    "osk.json": (None, True),
    "wallpaper.json": (None, False),
    "scheme.json": (None, False),
    "media.json": (None, False),
    "simulator.json": (None, False),
    "vpn.json": (None, False),
    "notifications.json": (None, False),
    "tablet.json": (None, True),
    "files.json": (None, False),
    "rates.json": (None, False),
    "launcher.json": (None, False),
    "launcher-order.json": (None, False),
    "nightlight.json": (None, False),
    "inks.json": (None, False),
    "grapher.json": (None, True),
    "keep-awake.json": (None, False),
    "widgets.json": (None, False),
}

DATA = {
    "apps.json": {"view": "grid", "sort": "az", "counts": {"rig-app": 3}, "last": {"rig-app": 1797600000000}},
    "shiftlog.json": {
        "log": {"2026-12-18": [{"id": "rign1", "at": "14:30", "text": "a note from the fixture"}]},
        "orders": [{"id": "rigo1", "title": "Order from the fixture", "description": "kept as it is", "priority": "high",
                    "estimate": "2 h", "open": True, "created": 1797600000000, "closed": 0, "shots": []}],
    },
    "windows.json": {"storage": [1210, 810]},
    "safety.json": {"since": 1797000000000, "lastTrip": 1797300000000, "lastKey": "2026-12-14 10:00:00", "trips": 3, "best": 41},
    "emoji.json": {"recent": ["rig-a", "rig-b"], "symbols": ["rig-s"], "nerd": [], "tone": 2, "mode": "symbols"},
    "calendar.json": {"entries": [{"id": "rigcal1", "title": "Event from the fixture", "date": "2027-03-05", "time": "09:00",
                                   "repeat": "none", "remind": -1, "after": 1797600000000, "fired": 0}]},
    "wake-alarms.json": {"alarms": [{"id": 7, "time": "05:45", "days": [1, 3], "label": "Fixture wake", "enabled": False}], "snoozed": {}},
    "alarm-history.json": [{"at": 1797600000000, "key": "rigfix", "legend": "RIG FIXTURE", "what": "", "ev": "clear", "warn": True,
                            "first": False, "level": 0, "detail": "", "report": []}],
    "scripts.json": {},
    "chrono.json": {"setMs": 91000, "endsAt": 0, "leftMs": 91000, "swStart": 0, "swBanked": 4200, "laps": []},
    "procedures.json": {"root": "/rig/fixture", "rootChosen": True, "files": [], "active": "", "tree": True, "vty": False,
                        "treeWidth": 210, "vtyHeight": 160, "expanded": []},
    "displays.json": {"Rig Fixture Screen 0001": {"mode": "1920x1080@60", "scale": 1}},
    "netmon.json": {"known": {"baseline": 1797600000000, "t:rig-fixture": 1797600000001}},
    "lamps.json": [{"key": "rigfix", "icon": "lightbulb", "level": "ok", "text": "lamp from the fixture", "at": 1797600000000}],
    "osk.json": {"centreX": 0.375, "gapY": 0.125},
    "wallpaper.json": {"path": "", "colour": "#204060", "over": ""},
    "scheme.json": {"scheme": "tokyo-night"},
    "media.json": {"source": "rig-player"},
    "simulator.json": {"best": 4321},
    "vpn.json": {"picked": "rig-vpn-uuid"},
    "notifications.json": {"silenced": False},
    "tablet.json": {"locked": True},
    "files.json": {"panes": [{"path": "/rig/fixture"}, {}], "recent": ["/rig/fixture"]},
    "rates.json": {"at": 1797600000000, "date": "2026-12-18", "rates": {"USD": 1.25, "GBP": 0.5}},
    "launcher.json": {"rig-fixture.desktop": 5},
    "launcher-order.json": {"sort": "za", "last": {"rig-fixture.desktop": 1797600000000}},
    "nightlight.json": {"mode": "auto", "holdUntil": 0, "night": 3150, "setting": 3400, "lat": None, "lon": None},
    "inks.json": {"inks": ["#112233", "", "", "", "", ""]},
    "grapher.json": {"name": "", "rows": [{"expr": "x^2 + 7", "tone": 1}], "view": {"x": 0, "y": 0, "scale": 40}},
    # (a restart in the same login: the rig's session file names its
    # Hyprland. The `until` is three hours from when the checks were
    # loaded, within what 240 minutes give, so it is taken as it is; one
    # past that is cut and written, see check_keep_awake.py)
    "keep-awake.json": {"minutes": 240, "until": int(time.time() * 1000) + 3 * 3600000},
    # (none out: a widget on the desk has its place read from Hyprland and
    # written. A place and a state of two that are away are kept as they are)
    "widgets.json": {"out": [], "places": {"tank": {"x": 311, "y": 207, "w": 220, "h": 380, "ws": "2", "wsId": 2, "pinned": False}},
                     "state": {"pendant": {"bank": 2}}},
}

NOTES = "notes from the fixture\nsecond line\n"

FIXTURES = {name: written(DATA[name], *FORMATS[name]) for name in DATA}
FIXTURES["shiftlog-notes.txt"] = NOTES

# What each service took from its fixture: (probe, want).
TAKEN = [
    ("[RackState.view, RackState.sort, RackState.counts['rig-app'], RackState.last['rig-app']]", ["grid", "az", 3, 1797600000000]),
    ("ShiftLog.loaded && ShiftLog.orders.map(o => [o.title, o.estimate])", [["Order from the fixture", "2 h"]]),
    ("ShiftLog.notesLoaded && ShiftLog.notes", NOTES),
    ("[Windows.keeper('storage').openW, Windows.keeper('storage').openH]", [1210, 810]),
    ("[Safety.loaded, Safety.trips, Safety.best]", [True, 3, 41]),
    ("[Emoji.tone, Emoji.mode, Emoji.emoji.recent, Emoji.symbols.recent]", [2, "symbols", ["rig-a", "rig-b"], ["rig-s"]]),
    ("Agenda.loaded && Agenda.entries.map(e => e.title)", ["Event from the fixture"]),
    ("WakeAlarms.loaded && WakeAlarms.alarms.map(a => a.label)", ["Fixture wake"]),
    ("Alarms.history.filter(h => h.key === 'rigfix').length", 1),
    ("[Chrono.loaded, Chrono.setMs, Chrono.swBanked]", [True, 91000, 4200]),
    ("Procedures.session()?.root ?? null", "/rig/fixture"),
    ("Object.keys(Displays.saved)", ["Rig Fixture Screen 0001"]),
    ("NetMon.knownLoaded && NetMon.known['t:rig-fixture']", 1797600000001),
    ("Lamps.lamps.filter(l => l.key === 'rigfix').map(l => l.text)", ["lamp from the fixture"]),
    ("[Osk.centreX, Osk.gapY]", [0.375, 0.125]),
    ("Wallpapers.pickedColour", "#204060"),
    ("Colours.picked", "tokyo-night"),
    ("Players.pickedApp", "rig-player"),
    ("Simulator.best", 4321),
    ("Network.vpnPicked", "rig-vpn-uuid"),
    ("Notifs.silenced", False),
    ("Tablet.locked", True),
    ("Files.view.panes[0].path ?? null", "/rig/fixture"),
    ("Finder.rates?.USD ?? null", 1.25),
    ("Apps.counts['rig-fixture.desktop'] ?? null", 5),
    ("[Apps.sort, Apps.last['rig-fixture.desktop'] ?? null]", ["za", 1797600000000]),
    ("[NightLight.loaded, NightLight.night]", [True, 3150]),
    ("[KeepAwake.ready, KeepAwake.minutes, KeepAwake.until]", [True, 240, DATA["keep-awake.json"]["until"]]),
    ("[Widgets.ready, Widgets.out, Widgets.places.tank?.x ?? null, Widgets.state('pendant').bank ?? null]", [True, [], 311, 2]),
]

# Files a service writes as the shell starts, whatever they held, and why.
REWRITTEN = {
}


def _stat(rig, name):
    st = os.stat(rig.state_path(name))
    return (st.st_ino, st.st_mtime_ns)


def _text(rig, name):
    try:
        with open(rig.state_path(name)) as f:
            return f.read()
    except OSError:
        return None


def _lay_fixtures(rig, other=None):
    """The shell stopped, every fixture written (`other`: {file: text} in
    place of some), the shell started on them."""
    rig.stop_shell("TERM")
    os.makedirs(rig.state_dir, exist_ok=True)
    for name, text in dict(FIXTURES, **(other or {})).items():
        with open(rig.state_path(name), "w") as f:
            f.write(text)
    before = {name: _stat(rig, name) for name in FIXTURES}
    rig.start_shell()
    return before


def _on_files(rig, names):
    """The shell started on files of these names. Every state service is
    made as the shell starts and reads its file then; a file put later
    where there was none isn't watched, so on a fresh rig (no check before
    this one) the shell starts again on the fixtures."""
    if any(_text(rig, name) is None for name in names):
        _lay_fixtures(rig)


def _all_taken(rig, but=()):
    """Every service has its fixture (but those whose probe starts with one
    of `but`)."""
    for expr, want in TAKEN:
        if not expr.startswith(tuple(but)):
            rig.wait_probe(expr, want, 15)


def _wait_text(rig, name, test, what, timeout=10):
    """The file's text once test(parsed) holds."""
    def ok():
        text = _text(rig, name)
        if text is None:
            return None
        try:
            data = json.loads(text) if name.endswith(".json") else text
        except ValueError:
            return None
        return text if test(data) else None

    return rig.wait_for(ok, timeout, what=what)


def _same_format(name, text):
    indent, newline = FORMATS[name]
    data = json.loads(text)
    assert text == written(data, indent, newline), "%s is not written as it was (indent %s, newline %s): %r" % (name, indent, newline, text[:300])


def check_state_files_load_unchanged(rig):
    """Every service takes the data of its fixture, and the files are left
    as they were: the same bytes, the same file (inode), not touched."""
    before = _lay_fixtures(rig)
    _all_taken(rig)
    # (the slowest save a service holds back is 1.5 s: the alarm history's)
    rig.settle(2.5)
    changed = []
    for name, text in FIXTURES.items():
        if name in REWRITTEN:
            continue
        now = _text(rig, name)
        if now != text or _stat(rig, name) != before[name]:
            changed.append("%s: %r" % (name, (now or "")[:200]))
    assert not changed, "state files changed by the start alone:\n" + "\n".join(changed)


# One change each, through the service: (probe or IPC, file, test of the
# file's data once the change is in).
CHANGES = [
    ("RackState.setSort('za')", "apps.json", lambda d: d["sort"] == "za"),
    ("Apps.setSort('recent')", "launcher-order.json", lambda d: d["sort"] == "recent"),
    (("shiftlog", "wo", "Rig format order"), "shiftlog.json", lambda d: any(o["title"] == "Rig format order" for o in d["orders"])),
    ("Windows.forget('storage')", "windows.json", lambda d: "storage" not in d),
    ("Emoji.setTone(4)", "emoji.json", lambda d: d["tone"] == 4),
    ("Agenda.add({title: 'Rig format event', date: '2027-03-06', time: '', repeat: 'none', remind: -1})", "calendar.json",
     lambda d: len(d["entries"]) == 2),
    ("WakeAlarms.update(7, {label: 'Rig format wake'})", "wake-alarms.json", lambda d: d["alarms"][0]["label"] == "Rig format wake"),
    ("Chrono.set(92000)", "chrono.json", lambda d: d["setMs"] == 92000),
    ("Procedures.remember({root: '/rig/format', rootChosen: false, files: []})", "procedures.json", lambda d: d["root"] == "/rig/format"),
    ("Displays.reset()", "displays.json", lambda d: d == {}),
    ("NetMon.trust('t:rig-format')", "netmon.json", lambda d: "t:rig-format" in d["known"]),
    (("lamps", "set", "rigformat", "lightbulb", "warn", "lamp of the format check"), "lamps.json", lambda d: any(l["key"] == "rigformat" for l in d)),
    ("Osk.place(0.625, 0.25)", "osk.json", lambda d: d["centreX"] == 0.625),
    ("Wallpapers.setColour('#304050')", "wallpaper.json", lambda d: d["colour"] == "#304050"),
    ("Colours.setScheme('gruvbox-dark')", "scheme.json", lambda d: d["scheme"] == "gruvbox-dark"),
    ("(Players.pickedApp = 'rig-format', Players.save())", "media.json", lambda d: d["source"] == "rig-format"),
    ("(Simulator.best = 4400, Simulator.save())", "simulator.json", lambda d: d["best"] == 4400),
    ("Network.vpnPick('rig-format-uuid')", "vpn.json", lambda d: d["picked"] == "rig-format-uuid"),
    ("Notifs.setSilenced(true)", "notifications.json", lambda d: d["silenced"] is True),
    ("Tablet.setLocked(false)", "tablet.json", lambda d: d["locked"] is False),
    ("Files.remember(1, {hidden: true})", "files.json", lambda d: d["panes"][1].get("hidden") is True),
    ("NightLight.setNight(3200)", "nightlight.json", lambda d: d["night"] == 3200),
    ("Alarms.clearHistory()", "alarm-history.json", lambda d: d == []),
    ("KeepAwake.set(30)", "keep-awake.json", lambda d: d["minutes"] == 30),
    ("Widgets.setState('pendant', 'bank', 1)", "widgets.json", lambda d: d["state"]["pendant"]["bank"] == 1),
]


def _change(rig, how, name=None, test=None):
    """A change through a service; with `name` and `test`, one whose file
    doesn't pass the test before it (so the write is the change's)."""
    if test is not None:
        text = _text(rig, name)
        before = None if text is None else json.loads(text)
        assert before is None or not test(before), "%s holds the change before %r is made: %r" % (name, how, text[:300])
    if isinstance(how, tuple):
        rig.ipc(*how)
    else:
        rig.probe(how)


def check_state_formats(rig):
    """A change through each service writes its file in the format it had:
    compact or indented as before, with or without the newline at the end.
    The shell starts on the fixtures (the check needs no other before it)."""
    _lay_fixtures(rig)
    _all_taken(rig)
    try:
        for how, name, test in CHANGES:
            _change(rig, how, name, test)
            text = _wait_text(rig, name, test, "the change in " + name)
            _same_format(name, text)
        # the notes page: the text as typed, nothing added
        rig.probe("(ShiftLog.setNotes('format check\\nline two'), ShiftLog.flushNotes())")
        rig.wait_for(lambda: _text(rig, "shiftlog-notes.txt") == "format check\nline two", what="the notes written as typed")
    finally:
        rig.probe("Notifs.setSilenced(false)")
        rig.ipc("lamps", "clear", "rigformat")


# A value set through each service, the file that must hold it, and how
# the service says it has it back after a restart: (set, file, test, probe,
# want).
KEPT = [
    ("RackState.setView('list')", "apps.json", lambda d: d["view"] == "list", "RackState.view", "list"),
    ("Apps.setSort('az')", "launcher-order.json", lambda d: d["sort"] == "az", "Apps.sort", "az"),
    (("shiftlog", "wo", "Rig restart order"), "shiftlog.json", lambda d: any(o["title"] == "Rig restart order" for o in d["orders"]),
     "ShiftLog.loaded && ShiftLog.orders.some(o => o.title === 'Rig restart order')", True),
    ("Windows.seed('storage', 1010, 710)", "windows.json", lambda d: d.get("storage") == [1010, 710],
     "[Windows.keeper('storage').openW, Windows.keeper('storage').openH]", [1010, 710]),
    ("Emoji.setMode('nerd')", "emoji.json", lambda d: d["mode"] == "nerd", "Emoji.mode", "nerd"),
    ("Agenda.add({title: 'Rig restart event', date: '2027-03-07', time: '10:30', repeat: 'none', remind: -1})", "calendar.json",
     lambda d: any(e["title"] == "Rig restart event" for e in d["entries"]),
     "Agenda.loaded && Agenda.entries.some(e => e.title === 'Rig restart event')", True),
    ("WakeAlarms.update(7, {label: 'Rig restart wake'})", "wake-alarms.json", lambda d: d["alarms"][0]["label"] == "Rig restart wake",
     "WakeAlarms.loaded && WakeAlarms.alarms.map(a => a.label)", ["Rig restart wake"]),
    ("Chrono.set(93000)", "chrono.json", lambda d: d["setMs"] == 93000, "[Chrono.loaded, Chrono.setMs]", [True, 93000]),
    ("Procedures.remember({root: '/rig/restart', rootChosen: true, files: []})", "procedures.json", lambda d: d["root"] == "/rig/restart",
     "Procedures.session()?.root ?? null", "/rig/restart"),
    ("NetMon.trust('t:rig-restart')", "netmon.json", lambda d: "t:rig-restart" in d["known"],
     "NetMon.knownLoaded && !!NetMon.known['t:rig-restart']", True),
    (("lamps", "set", "rigrestart", "lightbulb", "ok", "lamp kept over a restart"), "lamps.json", lambda d: any(l["key"] == "rigrestart" for l in d),
     "Lamps.lamps.filter(l => l.key === 'rigrestart').map(l => l.text)", ["lamp kept over a restart"]),
    ("Osk.place(0.125, 0.5)", "osk.json", lambda d: d["centreX"] == 0.125, "[Osk.centreX, Osk.gapY]", [0.125, 0.5]),
    ("Wallpapers.setColour('#405060')", "wallpaper.json", lambda d: d["colour"] == "#405060", "Wallpapers.pickedColour", "#405060"),
    ("Colours.setScheme('one-dark')", "scheme.json", lambda d: d["scheme"] == "one-dark", "Colours.picked", "one-dark"),
    ("(Players.pickedApp = 'rig-restart', Players.save())", "media.json", lambda d: d["source"] == "rig-restart", "Players.pickedApp", "rig-restart"),
    ("(Simulator.best = 4500, Simulator.save())", "simulator.json", lambda d: d["best"] == 4500, "Simulator.best", 4500),
    ("Network.vpnPick('rig-restart-uuid')", "vpn.json", lambda d: d["picked"] == "rig-restart-uuid", "Network.vpnPicked", "rig-restart-uuid"),
    ("Notifs.setSilenced(true)", "notifications.json", lambda d: d["silenced"] is True, "Notifs.silenced", True),
    ("Tablet.setLocked(true)", "tablet.json", lambda d: d["locked"] is True, "Tablet.locked", True),
    ("Files.remember(0, {sort: 'size'})", "files.json", lambda d: d["panes"][0].get("sort") == "size", "Files.view.panes[0].sort ?? null", "size"),
    ("NightLight.setNight(3250)", "nightlight.json", lambda d: d["night"] == 3250, "[NightLight.loaded, NightLight.night]", [True, 3250]),
    (("alarms", "warn", "rigrestart", "RIG RESTART", "a window kept over a restart"), "scripts.json", lambda d: "rigrestart" in d,
     "Alarms.ready && !!Alarms.scripted['rigrestart']", True),
    ("KeepAwake.set(-1)", "keep-awake.json", lambda d: d["minutes"] == -1, "[KeepAwake.ready, KeepAwake.minutes]", [True, -1]),
    ("Widgets.setState('tank', 'rig', 7)", "widgets.json", lambda d: d["state"].get("tank", {}).get("rig") == 7,
     "Widgets.ready && Widgets.state('tank').rig", 7),
]


def check_services_keep_their_state_across_a_restart(rig):
    """What is set through each service is in its file, and back in the
    service after the shell starts again. The files read from their
    fixture alone are read again too. The shell starts on the fixtures
    (the check needs no other before it), but with the tablet unlocked and
    no size kept for the storage window (a size is seeded only where there
    is none), so that each value set below is a change: none is in its
    file already."""
    _lay_fixtures(rig, {"tablet.json": written({"locked": False}, *FORMATS["tablet.json"]),
                        "windows.json": written({}, *FORMATS["windows.json"])})
    _all_taken(rig, but=["Tablet.", "[Windows."])
    rig.wait_probe("[Tablet.locked, Windows.keeper('storage').openW]", [False, 0], 15)
    rig.wait_probe("[ShiftLog.loaded, Agenda.loaded, WakeAlarms.loaded, Chrono.loaded, NetMon.knownLoaded, NightLight.loaded, Alarms.ready]",
                   [True] * 7, 15)
    try:
        for how, name, test, _probe, _want in KEPT:
            _change(rig, how, name, test)
            _wait_text(rig, name, test, "the change in " + name)
        rig.probe("(ShiftLog.setNotes('kept over a restart\\n'), ShiftLog.flushNotes())")
        rig.wait_for(lambda: _text(rig, "shiftlog-notes.txt") == "kept over a restart\n", what="the notes written")
        rig.restart_shell("TERM")
        for _how, name, _test, probe, want in KEPT:
            rig.wait_probe(probe, want, 15)
        rig.wait_probe("ShiftLog.notes", "kept over a restart\n", 15)
        for expr, want in TAKEN:
            if any(n in expr for n in ("Safety", "Finder", "Apps.counts")):
                rig.wait_probe(expr, want, 15)
    finally:
        try:
            rig.probe("Notifs.setSilenced(false)")
            rig.ipc("lamps", "clear", "rigrestart")
            rig.ipc("alarms", "clear", "rigrestart")
            rig.probe("Colours.setScheme(Colours.configured)")
        except RigError:
            pass


REFUSED = "%s can't be read: fix it first"


def _put(rig, name, text):
    """A file put in place whole, as an editor or `mv` would."""
    path = rig.state_path(name)
    with open(path + ".rig-put", "w") as fh:
        fh.write(text)
    os.replace(path + ".rig-put", path)


def _toast(rig, title):
    rig.wait_probe("Toasts.toasts.some(t => t.title === %s)" % json.dumps(title), True, 5)


def _beside(rig, name):
    """Files left beside `name` (a copy, a held change): none should be."""
    return [n for n in os.listdir(rig.state_dir) if n.startswith(name) and n != name]


# The services the refuse rule matters most for, each through its own way
# in (IPC where it has one): the file, a change with a number in it, what
# the change gives when refused and when taken, a probe that is true once
# the change is in the service, a test of the file's data for it, and a
# probe that is true once the fixture's file is taken.
_SORTS = ["za", "used", "recent", "rack"]
SERVICES = [
    {
        "file": "shiftlog.json",
        "change": lambda rig, n: rig.ipc("shiftlog", "wo", "Rig refuse order %d" % n),
        "taken": lambda said: said == "work order hung",
        "has": "ShiftLog.orders.some(o => o.title === 'Rig refuse order %d')",
        "in_file": lambda d, n: any(o["title"] == "Rig refuse order %d" % n for o in d["orders"]),
        "fixture": "ShiftLog.loaded && ShiftLog.orders.some(o => o.title === 'Order from the fixture')",
    },
    {
        "file": "calendar.json",
        "change": lambda rig, n: rig.ipc("calendar", "add", "2027-05-0%d" % (n % 9 + 1), "", "Rig refuse event %d" % n),
        "taken": lambda said: said.startswith("logged for 2027-05-0"),
        "has": "Agenda.entries.some(e => e.title === 'Rig refuse event %d')",
        "in_file": lambda d, n: any(e["title"] == "Rig refuse event %d" % n for e in d["entries"]),
        "fixture": "Agenda.loaded && Agenda.entries.some(e => e.title === 'Event from the fixture')",
    },
    {
        "file": "wake-alarms.json",
        "change": lambda rig, n: rig.ipc("alarm", "add", "04:%02d" % n, "sun", "Rig refuse wake %d" % n),
        "taken": lambda said: "Rig refuse wake" in said,
        "has": "WakeAlarms.alarms.some(a => a.label === 'Rig refuse wake %d')",
        "in_file": lambda d, n: any(a["label"] == "Rig refuse wake %d" % n for a in d["alarms"]),
        "fixture": "WakeAlarms.loaded && WakeAlarms.alarms.some(a => a.label === 'Fixture wake')",
    },
    {
        "file": "apps.json",
        # (the view, refused, then the order: both answer over IPC)
        "change": lambda rig, n: _rack_change(rig, n),
        "taken": lambda said: said == "ok",
        "has": "RackState.sort === '%s'",
        "in_file": lambda d, n: d["sort"] == _SORTS[n % 4],
        "fixture": "RackState.view === 'grid' && RackState.counts['rig-app'] === 3",
    },
]


def _rack_change(rig, n):
    view = rig.ipc("apps", "view", "list")
    said = rig.ipc("apps", "sort", _SORTS[n % 4])
    assert view == said, "apps view gave %r, apps sort %r" % (view, said)
    return said


def _has(case, n):
    return case["has"] % (_SORTS[n % 4] if case["file"] == "apps.json" else n)


def _refused_then_taken(rig, bad, n):
    """Every service in SERVICES on a file that can't be read (`bad`, by
    file): its change is refused, with the message, and changes nothing;
    nothing is written to the file or beside it; a toast says so. Then the
    fixture put back: taken (not written), and the same change taken."""
    for case in SERVICES:
        name = case["file"]
        # (one at a time: four toasts at most are up)
        rig.probe("Toasts.toasts = []")
        said = case["change"](rig, n)
        assert said == REFUSED % name, "%s: a change while it can't be read gave %r" % (name, said)
        _toast(rig, REFUSED % name)
        assert rig.probe(_has(case, n)) is False, "%s: the refused change was made" % name
    rig.settle(1.0)
    for case in SERVICES:
        name = case["file"]
        assert _text(rig, name) == bad[name], "%s written while it couldn't be read: %r" % (name, _text(rig, name))
        assert not _beside(rig, name), "left beside %s: %s" % (name, _beside(rig, name))
        assert "a change to %s refused" % rig.state_path(name) in rig.log_file(), "no refusal for %s in the log" % name
        assert rig.probe(_has(case, n)) is False, "%s: the refused change was held and made" % name
    # mended: the fixture back, taken as it is
    for case in SERVICES:
        _put(rig, case["file"], FIXTURES[case["file"]])
    for case in SERVICES:
        rig.wait_probe(case["fixture"], True, 5)
        assert rig.probe(_has(case, n)) is False, "%s: the refused change came back with the mend" % case["file"]
    rig.settle(1.0)
    for case in SERVICES:
        assert _text(rig, case["file"]) == FIXTURES[case["file"]], "%s written as it was taken: %r" % (case["file"], _text(rig, case["file"]))
    # and changes are taken again
    for case in SERVICES:
        said = case["change"](rig, n)
        assert case["taken"](said), "%s: a change after the mend gave %r" % (case["file"], said)
        rig.wait_probe(_has(case, n), True, 3)
        _wait_text(rig, case["file"], lambda d, c=case: c["in_file"](d, n), "the change after the mend in " + case["file"])
        _same_format(case["file"], _text(rig, case["file"]))


def _clean_services(rig):
    try:
        for a in rig.probe("WakeAlarms.alarms.filter(a => a.label.startsWith('Rig refuse')).map(a => a.id)") or []:
            rig.probe("WakeAlarms.remove(%d)" % a)
        rig.probe("Toasts.toasts = []")
    except RigError:
        pass


def _allow(names):
    return tuple(re.escape(n) for n in names)


def check_garbled_at_start_refuses_changes(rig):
    """The shift log, the calendar, the wake alarms and the rack started on
    files that can't be read: each is left as it is (a warning and a toast),
    the shift log isn't loaded (reading it over IPC says why), and a change
    through each is refused with "NAME can't be read: fix it first" and
    changes nothing; nothing is written or held. The files mended: each is
    taken as it is, and the next change is taken and written."""
    bad = {
        "shiftlog.json": '{"log": {}, "orders": [{"id": "rigbad", "title": "half',
        "calendar.json": '{"entries": [{"id": "rigcal',
        "wake-alarms.json": '{"alarms": [{"id": 1, "time": "05:',
        "apps.json": '{"view": "grid", "sort": ',
    }
    rig.stop_shell("TERM")
    for name, text in bad.items():
        with open(rig.state_path(name), "w") as fh:
            fh.write(text)
    mark = rig.mark()
    rig.start_shell()
    try:
        rig.wait_probe("ShiftLog.notesLoaded && WakeAlarms.loaded", True, 15)
        rig.settle(0.5)
        assert rig.probe("[ShiftLog.loaded, Agenda.loaded]") == [False, False]
        assert rig.ipc("shiftlog", "orders") == REFUSED % "shiftlog.json"
        # (the toasts: four at most are up, and the refusals' are looked for below)
        for name in bad:
            assert "can't read %s" % rig.state_path(name) in rig.log_file(), "no warning for %s" % name
        titles = rig.probe("Toasts.toasts.map(t => t.title)")
        assert any(t.endswith(" can't be read") for t in titles), titles
        _refused_then_taken(rig, bad, 1)
        assert not rig.log_errors(since=mark, allow=_allow(bad)), rig.log_errors(since=mark, allow=_allow(bad))
    finally:
        _clean_services(rig)


def _garbled_mid_session(rig, bad, n):
    _on_files(rig, [case["file"] for case in SERVICES])
    for case in SERVICES:
        _put(rig, case["file"], FIXTURES[case["file"]])
    for case in SERVICES:
        rig.wait_probe(case["fixture"], True, 5)
    rig.probe("Toasts.toasts = []")
    for name, text in bad.items():
        _put(rig, name, text)
    # (no wait for the reread: each change looks at the file itself first)
    _refused_then_taken(rig, bad, n)


def check_garbled_mid_session_refuses_changes(rig):
    """The same four files garbled under a running shell: what each service
    holds stays, a change through each is refused with the message (none
    held for later), nothing is written; the good file put back is taken,
    and the next change is taken and written."""
    rig.wait_probe("ShiftLog.loaded && Agenda.loaded && WakeAlarms.loaded", True, 15)
    bad = {
        "shiftlog.json": '{"log": {}, "orders": [',
        "calendar.json": '{"entries": [',
        "wake-alarms.json": '{"alarms": [{"id": 7, ',
        "apps.json": '{"view": ',
    }
    mark = rig.mark()
    try:
        _garbled_mid_session(rig, bad, 2)
        # (what each held stayed meanwhile: the fixture's)
        assert not rig.log_errors(since=mark, allow=_allow(bad)), rig.log_errors(since=mark, allow=_allow(bad))
    finally:
        _clean_services(rig)


def check_wrong_shape_refuses_changes(rig):
    """JSON of the wrong kind (null, a list where an object belongs, a
    string) counts as a file that can't be read: not taken for an empty
    one, and changes are refused until the good file is back."""
    rig.wait_probe("ShiftLog.loaded && Agenda.loaded && WakeAlarms.loaded", True, 15)
    bad = {
        "shiftlog.json": "null",
        "calendar.json": "[]",
        "wake-alarms.json": "[1, 2]",
        "apps.json": '"grid"',
    }
    mark = rig.mark()
    try:
        _garbled_mid_session(rig, bad, 3)
        assert rig.probe("ShiftLog.orders.some(o => o.title === 'Order from the fixture')") is True
        assert not rig.log_errors(since=mark, allow=_allow(bad)), rig.log_errors(since=mark, allow=_allow(bad))
    finally:
        _clean_services(rig)


def check_notes_page_refused_while_unreadable(rig):
    """shiftlog-notes.txt that can't be read (no permission): the page
    takes no typing (setNotes is refused, the text stays), nothing is
    written, and once it reads it is taken and typing is kept again."""
    name = "shiftlog-notes.txt"
    _on_files(rig, [name])
    rig.wait_probe("ShiftLog.notesLoaded", True, 15)
    path = rig.state_path(name)
    _put(rig, name, "notes before\n")
    rig.wait_probe("ShiftLog.notes", "notes before\n", 5)
    try:
        os.chmod(path, 0)
        rig.probe("ShiftLog.setNotes('typed while unreadable')")
        assert rig.probe("[ShiftLog.notes, ShiftLog.notesRefused]") == ["notes before\n", True]
        rig.settle(1.0)
        os.chmod(path, 0o644)
        assert _text(rig, name) == "notes before\n"
        _put(rig, name, "notes mended\n")
        rig.wait_probe("[ShiftLog.notes, ShiftLog.notesRefused]", ["notes mended\n", False], 5)
        rig.probe("(ShiftLog.setNotes('notes mended\\nand typed'), ShiftLog.flushNotes())")
        rig.wait_for(lambda: _text(rig, name) == "notes mended\nand typed", what="the typing after the mend written")
    finally:
        if os.path.lexists(path):
            os.chmod(path, 0o644)
        rig.probe("Toasts.toasts = []")


def check_change_is_made_on_an_unseen_outside_change(rig):
    """A work order written into shiftlog.json from outside, and one hung
    through the shell straight after (before the shell's 200 ms reread):
    the change looks at the file first, takes the outside one, and is made
    on it. Both are in the log and in the file."""
    _on_files(rig, ["shiftlog.json"])
    rig.wait_probe("ShiftLog.loaded", True, 15)
    data = rig.read_state("shiftlog.json")
    data["orders"].insert(0, {"id": "rigoutside", "title": "Rig outside order", "description": "", "priority": "normal",
                              "estimate": "", "open": True, "created": 1797600000000, "closed": 0, "shots": []})
    outside = "import Quickshell.Io\nFileView { path: %s; blockWrites: true; atomicWrites: true; printErrors: false }" % \
        json.dumps(rig.state_path("shiftlog.json"))
    mark = rig.mark()
    rig.probe("(() => { const w = root.make(%s); w.setText(%s); return ShiftLog.addOrder('Rig inside order', ''); })()"
              % (json.dumps(outside), json.dumps(written(data, 1, True))))
    both = ["Rig inside order", "Rig outside order"]
    rig.wait_probe("ShiftLog.orders.map(o => o.title).filter(t => %s.includes(t)).sort()" % json.dumps(both), both, 3)
    _wait_text(rig, "shiftlog.json", lambda d: sorted(o["title"] for o in d["orders"] if o["title"] in both) == both, "both orders in the file")
    rig.settle(0.5)
    assert sorted(o["title"] for o in rig.read_state("shiftlog.json")["orders"] if o["title"] in both) == both
    assert "was changed elsewhere before a change made here was written" not in rig.log(since=mark), "the change was dropped"


def _outside_writer(rig, name):
    """QML for a FileView that writes `name` as another program would,
    for a probe that writes it and changes the service in the same turn
    (before the shell's 200 ms reread)."""
    return "import Quickshell.Io\nFileView { path: %s; blockWrites: true; atomicWrites: true; printErrors: false }" % \
        json.dumps(rig.state_path(name))


def check_removal_is_made_on_an_unseen_outside_change(rig):
    """A note taken off the log (the pane's delete) straight after another
    program wrote a second note on the same day: the removal looks at the
    file before it makes the day's list, so the outside note stays, in the
    log and in the file."""
    rig.wait_probe("ShiftLog.loaded", True, 15)
    day = rig.probe("ShiftLog.todayKey()")
    assert rig.probe("ShiftLog.add('Rig first note', '', '')") is True
    first = rig.wait_probe("ShiftLog.entries(ShiftLog.todayKey()).find(e => e.text === 'Rig first note')?.id ?? ''",
                           lambda v: v != "", 3)
    data = _wait_text(rig, "shiftlog.json", lambda d: any(e["text"] == "Rig first note" for e in d["log"].get(day, [])),
                      "the first note in the file")
    data = json.loads(data)
    data["log"][day].append({"id": "rigoutnote", "at": "23:59", "text": "Rig outside note"})
    mark = rig.mark()
    rig.probe("(() => { root.make(%s).setText(%s); ShiftLog.remove(%s, %s); })()"
              % (json.dumps(_outside_writer(rig, "shiftlog.json")), json.dumps(written(data, 1, True)), json.dumps(day), json.dumps(first)))
    try:
        texts = "ShiftLog.entries(%s).map(e => e.text).filter(t => t.startsWith('Rig '))" % json.dumps(day)
        rig.wait_probe(texts, ["Rig outside note"], 3)
        _wait_text(rig, "shiftlog.json", lambda d: [e["text"] for e in d["log"].get(day, []) if e["text"].startswith("Rig ")]
                   == ["Rig outside note"], "the outside note kept and the first gone")
        rig.settle(0.5)
        kept = [e["text"] for e in rig.read_state("shiftlog.json")["log"].get(day, []) if e["text"].startswith("Rig ")]
        assert kept == ["Rig outside note"], kept
        assert "was changed elsewhere before a change made here was written" not in rig.log(since=mark), "the removal was dropped"
    finally:
        rig.probe("ShiftLog.remove(%s, 'rigoutnote')" % json.dumps(day))


def check_typing_meets_an_unseen_outside_edit_of_the_notes(rig):
    """A key typed on the notes page straight after another program wrote
    shiftlog-notes.txt: the page's whole text was made on the old notes,
    so it can't be made again on the edit. The edit is kept (the page shows
    it, the file holds it), the keystroke is dropped, and the log and a
    toast say so."""
    rig.wait_probe("ShiftLog.notesLoaded", True, 15)
    name = "shiftlog-notes.txt"
    # (through the shell: a file put where there was none isn't watched)
    rig.probe("(ShiftLog.setNotes('base\\n'), ShiftLog.flushNotes())")
    rig.wait_for(lambda: _text(rig, name) == "base\n", 3, what="the base notes written")
    rig.wait_probe("ShiftLog.notes", "base\n", 5)
    rig.settle(0.3)
    rig.probe("Toasts.toasts = []")
    try:
        rig.probe("(() => { root.make(%s).setText('outside edit\\n'); ShiftLog.setNotes('base\\ntyped'); })()"
                  % json.dumps(_outside_writer(rig, name)))
        assert rig.probe("ShiftLog.notes") == "outside edit\n"
        rig.settle(1.5)
        assert _text(rig, name) == "outside edit\n", _text(rig, name)
        assert rig.probe("ShiftLog.notes") == "outside edit\n"
        rig.wait_for(lambda: "shiftlog-notes.txt was changed elsewhere before what was typed here was written" in rig.log_file(), 3,
                     what="the dropped keystroke in the log")
        _toast(rig, "shiftlog-notes.txt changed elsewhere")
        # and the next key is kept
        rig.probe("(ShiftLog.setNotes('outside edit\\nnext'), ShiftLog.flushNotes())")
        rig.wait_for(lambda: _text(rig, name) == "outside edit\nnext", what="the next key written")
    finally:
        rig.probe("Toasts.toasts = []")


def check_follow_off_file_garbled_mid_session_is_refused(rig):
    """Files read at the start only (follow off) garbled under a running
    shell: the first change after it is refused (each change looks at the
    file), not made in memory and lost at the write. A script's window
    and the timer: refused with the message, nothing made, nothing
    written; mended, the file is taken, and the next change is made."""
    rig.wait_probe("Alarms.ready && Chrono.loaded", True, 15)
    bad = {"scripts.json": '{"x": ', "chrono.json": '{"setMs": '}
    chrono = {"setMs": 94000, "endsAt": 0, "leftMs": 94000, "swStart": 0, "swBanked": 0, "laps": []}
    mark = rig.mark()
    try:
        rig.probe("Toasts.toasts = []")
        for name, text in bad.items():
            _put(rig, name, text)
        # (at once: no wait for anything to notice)
        assert rig.ipc("alarms", "trip", "rigmid", "RIG|MID", "tripped while garbled") == REFUSED % "scripts.json"
        assert rig.probe("[!!Alarms.scripted['rigmid'], Alarms.aux.some(t => t.key === 'rigmid')]") == [False, False]
        assert rig.ipc("timer", "start", "5m") == REFUSED % "chrono.json"
        assert rig.probe("Chrono.running") is False
        _toast(rig, REFUSED % "scripts.json")
        rig.settle(1.0)
        for name, text in bad.items():
            assert _text(rig, name) == text, "%s written over: %r" % (name, _text(rig, name))
            assert not _beside(rig, name), _beside(rig, name)
        # mended: taken
        _put(rig, "scripts.json", compact({"rigmidmended": {"legend": "RIG\nMIDMEND", "text": "from the mended file", "warn": True,
                                                            "at": 1797600000000}}))
        _put(rig, "chrono.json", compact(chrono))
        rig.wait_probe("!!Alarms.scripted['rigmidmended'] && Alarms.aux.some(t => t.key === 'rigmidmended')", True, 5)
        rig.wait_probe("Chrono.setMs", 94000, 5)
        # and changes are made again
        assert rig.ipc("alarms", "trip", "rigmid", "RIG|MID", "after the mend") == "tripped rigmid"
        _wait_text(rig, "scripts.json", lambda d: {"rigmidmended", "rigmid"} <= set(d), "both windows in scripts.json")
        assert rig.ipc("timer", "start", "5m").startswith("running: ")
        _wait_text(rig, "chrono.json", lambda d: d["endsAt"] > 0 and d["setMs"] == 300000, "the started timer in chrono.json")
        allow = _allow(bad) + (r"rigmid",)
        assert not rig.log_errors(since=mark, allow=allow), rig.log_errors(since=mark, allow=allow)
    finally:
        for key in ("rigmid", "rigmidmended"):
            rig.ipc("alarms", "clear", key)
        rig.ipc("alarms", "ack")
        rig.ipc("alarms", "reset")
        rig.ipc("timer", "stop")
        rig.ipc("timer", "reset")
        rig.probe("Toasts.toasts = []")


def check_follow_off_files_take_a_mended_file(rig):
    """Files read at the start only (follow off) that couldn't be read then:
    a script's window is refused (the IPC reply says why), the board and
    the editor go on but nothing is written. Mended while the shell runs,
    each is taken: scripts.json's windows come up, alarms.json's
    acknowledged windows are known, the alarm history is the file's, the
    editor's session is the mended one; and changes are taken again."""
    rig.stop_shell("TERM")
    bad = {
        "scripts.json": '{"rigmended": {"legend": "RIG',
        "alarms.json": '{"rigmendack": ',
        "alarm-history.json": '[{"at": 17976',
        "procedures.json": '{"root": "/rig/half',
    }
    for name, text in bad.items():
        with open(rig.state_path(name), "w") as fh:
            fh.write(text)
    mark = rig.mark()
    rig.start_shell()
    try:
        rig.wait_probe("Alarms.ready", True, 15)
        assert rig.probe("Object.keys(Alarms.scripted)") == []
        assert rig.ipc("alarms", "trip", "rigrefused", "RIG|REFUSED", "tripped while unreadable") == REFUSED % "scripts.json"
        assert rig.ipc("alarms", "clear", "rigrefused") == REFUSED % "scripts.json"
        assert rig.probe("Alarms.aux.some(t => t.key === 'rigrefused')") is False
        assert rig.probe("Procedures.session()") is None
        rig.probe("Procedures.remember({root: '/rig/refused', rootChosen: false, files: []})")
        rig.settle(2.0)
        for name, text in bad.items():
            assert _text(rig, name) == text, "%s written over: %r" % (name, _text(rig, name))
            assert not _beside(rig, name), _beside(rig, name)
        # mended
        _put(rig, "scripts.json", compact({"rigmended": {"legend": "RIG\nMENDED", "text": "from the mended file", "warn": True,
                                                         "at": 1797600000000}}))
        _put(rig, "alarms.json", compact({"rigmendack": {"level": 5, "since": 1797600000000}}))
        _put(rig, "alarm-history.json", FIXTURES["alarm-history.json"])
        _put(rig, "procedures.json", FIXTURES["procedures.json"])
        rig.wait_probe("!!Alarms.scripted['rigmended'] && Alarms.aux.some(t => t.key === 'rigmended')", True, 5)
        rig.wait_probe("!!Alarms.known['rigmendack']", True, 5)
        rig.wait_probe("Alarms.history.some(h => h.key === 'rigfix')", True, 5)
        rig.wait_probe("Procedures.session()?.root ?? null", "/rig/fixture", 5)
        # changes taken again
        assert rig.ipc("alarms", "warn", "rignew", "RIG NEW", "after the mend") == "tripped rignew (warning)"
        _wait_text(rig, "scripts.json", lambda d: {"rigmended", "rignew"} <= set(d), "both windows in scripts.json")
        rig.probe("Procedures.remember({root: '/rig/after-mend', rootChosen: true, files: []})")
        _wait_text(rig, "procedures.json", lambda d: d["root"] == "/rig/after-mend", "the session written after the mend")
        allow = _allow(bad) + (r"rigmended", r"rignew", r"rigrefused")
        assert not rig.log_errors(since=mark, allow=allow), rig.log_errors(since=mark, allow=allow)
    finally:
        for key in ("rigmended", "rignew"):
            rig.ipc("alarms", "clear", key)
        rig.ipc("alarms", "ack")
        rig.ipc("alarms", "reset")
        rig.probe("Toasts.toasts = []")


def check_window_sizes_follow_the_file(rig):
    """windows.json is followed: a size written into it from outside is the
    size a shut window opens at; one taken out of it goes back to its own."""
    rig.probe("Windows.forget('storage')")
    try:
        rig.wait_probe("Windows.keeper('storage').up", False)
        sizes = rig.read_state("windows.json", {})
        sizes["storage"] = [1111, 777]
        rig.write_state("windows.json", sizes)
        rig.wait_probe("[Windows.keeper('storage').openW, Windows.keeper('storage').openH]", [1111, 777], 3)
        del sizes["storage"]
        rig.write_state("windows.json", sizes)
        rig.wait_probe("Windows.keeper('storage').openW", 0, 3)
    finally:
        rig.probe("Windows.forget('storage')")


GRAPHER = "Graphing calculator"


def check_grapher_keeps_its_sheet_across_a_restart(rig):
    """The grapher's sheet (grapher.json) is read as it is when its window
    opens, a line typed into it is kept with the lines it had, both are
    there again after a restart, and a line typed just before the window
    shuts is kept too."""
    rig.ipc("grapher", "close")
    rig.wait_probe("ShellState.grapherOpen", False)
    path = rig.state_path("grapher.json")
    with open(path, "w") as f:
        f.write(FIXTURES["grapher.json"])
    before = _stat(rig, "grapher.json")
    try:
        rig.ipc("grapher", "open")
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == GRAPHER], 15, what="the grapher's window")
        rig.wait_probe("ShellState.grapherOpen", True)
        rig.settle(1.5)
        # opened, it is read and not written
        assert _text(rig, "grapher.json") == FIXTURES["grapher.json"] and _stat(rig, "grapher.json") == before, _text(rig, "grapher.json")
        # the last line has the keyboard: Enter adds one under it
        rig.key("Return")
        rig.type("y=3")
        text = _wait_text(rig, "grapher.json", lambda d: len(d["rows"]) == 2 and "3" in d["rows"][1]["expr"], "the typed line in grapher.json")
        _same_format("grapher.json", text)
        rows = json.loads(text)["rows"]
        assert rows[0]["tone"] == 1 and "7" in rows[0]["expr"], rows
        rig.ipc("grapher", "close")
        rig.wait_probe("ShellState.grapherOpen", False)
        rig.restart_shell("TERM")
        rig.ipc("grapher", "open")
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == GRAPHER], 15, what="the grapher's window")
        rig.settle(1.5)
        rig.key("Return")
        rig.type("y=5")
        text = _wait_text(rig, "grapher.json", lambda d: len(d["rows"]) == 3, "a third line in grapher.json")
        rows = json.loads(text)["rows"]
        assert "7" in rows[0]["expr"] and "3" in rows[1]["expr"] and "5" in rows[2]["expr"], rows
        # a line typed and the window shut at once, before the sheet's own
        # wait is up: written as it goes
        rig.key("Return")
        rig.type("y=9")
        rig.ipc("grapher", "close")
        _wait_text(rig, "grapher.json", lambda d: len(d["rows"]) == 4 and "9" in d["rows"][3]["expr"], "the line typed as the window shut")
    finally:
        rig.ipc("grapher", "close")
        rig.wait_probe("ShellState.grapherOpen", False)


def check_grapher_typing_meets_an_outside_change(rig):
    """A line typed into the grapher, and grapher.json changed by another
    program before the sheet's 0.7 s wait is up: the file's sheet is taken
    and kept, the typed line is dropped, and a toast says so (the wait is
    StateFile's own, so the dropped change is known)."""
    rig.ipc("grapher", "close")
    rig.wait_probe("ShellState.grapherOpen", False)
    with open(rig.state_path("grapher.json"), "w") as f:
        f.write(FIXTURES["grapher.json"])
    theirs = {"name": "", "rows": [{"expr": "x^3 - 4", "tone": 2}], "view": {"x": 0, "y": 0, "scale": 40}}
    try:
        rig.ipc("grapher", "open")
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == GRAPHER], 15, what="the grapher's window")
        rig.wait_probe("ShellState.grapherOpen", True)
        rig.settle(1.5)
        rig.probe("Toasts.toasts = []")
        rig.key("Return")
        rig.type("y=3")
        _put(rig, "grapher.json", written(theirs, None, True))
        _toast(rig, "grapher.json changed elsewhere")
        rig.settle(1.5)
        assert json.loads(_text(rig, "grapher.json")) == theirs, _text(rig, "grapher.json")
        rig.wait_for(lambda: "grapher.json was changed elsewhere before a change made here was written" in rig.log_file(), 3,
                     what="the dropped line in the log")
    finally:
        rig.ipc("grapher", "close")
        rig.wait_probe("ShellState.grapherOpen", False)
        rig.probe("Toasts.toasts = []")


# ---- the component (services/StateFile.qml) ----------------------------------

# its own warnings, in the checks that make unreadable files on purpose
OWN_WARNINGS = (r"rig-statefile",)


def _sf(rig, name, **options):
    """The probe expression of the check's StateFile on `name`."""
    return "root.stateFile(%s, %s)" % (json.dumps(name), json.dumps(options))


def _seen(rig, f):
    return rig.probe(f + ".seen.map(s => [s.value, s.outside])")


def _drop(rig, name):
    rig.probe("root.dropStateFile(%s)" % json.dumps(name))


def _gone(rig, name):
    path = rig.state_path(name)
    if os.path.isdir(path):
        os.chmod(path, 0o755)
        shutil.rmtree(path)
    elif os.path.lexists(path):
        os.chmod(path, 0o644)
        os.remove(path)


def _bytes(rig, name):
    try:
        with open(rig.state_path(name), "rb") as f:
            return f.read()
    except OSError:
        return None


def check_first_start_with_no_file(rig):
    """No file is an empty start: ready, nothing in it, handed over once,
    and no file made until a save, which writes exactly what it was given.
    In a folder that isn't there either the first save makes both, and an
    outside edit after it is seen (the file is watched from then on)."""
    name = "rig-statefile-first.json"
    _gone(rig, name)
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        assert rig.probe("[%s.missing, %s.value, %s.broken, %s.pending]" % (f, f, f, f)) == [True, None, "", False]
        assert _seen(rig, f) == [[None, False]], _seen(rig, f)
        assert rig.probe(f + ".dir") == rig.state_dir
        rig.settle(0.5)
        assert not os.path.lexists(rig.state_path(name)), "a file made with nothing saved"
        assert rig.probe(f + ".save({a: 1, b: [1, 2], c: 'three'})") is True
        rig.wait_for(lambda: _text(rig, name) == '{"a":1,"b":[1,2],"c":"three"}', what="the first save")
        assert rig.probe(f + ".missing") is False
    finally:
        _drop(rig, name)
    # a folder that isn't there
    folder = "rig-statefile-new"
    name = folder + "/one.json"
    _gone(rig, folder)
    f = _sf(rig, name, indent=2, newline=True)
    try:
        rig.wait_probe(f + ".ready", True)
        assert rig.probe(f + ".missing") is True
        assert rig.probe(f + ".save({made: true})") is True
        rig.wait_for(lambda: _text(rig, name) == json.dumps({"made": True}, indent=2) + "\n", what="the folder and the file made")
        rig.settle(0.3)
        rig.write_state(name, {"edited": "outside"})
        rig.wait_for(lambda: [s for s in _seen(rig, f) if s[1]], 3, what="the outside edit taken")
        assert _seen(rig, f) == [[None, False], [{"edited": "outside"}, True]], _seen(rig, f)
        assert rig.probe(f + ".value") == {"edited": "outside"}
    finally:
        _drop(rig, name)
        _gone(rig, folder)


def check_existing_file_is_read_and_left_alone(rig):
    """A file in a format of its own (odd indents, trailing spaces) is read,
    and with no save it is left exactly as it was: its bytes, the same file,
    not touched."""
    name = "rig-statefile-odd.json"
    _gone(rig, name)
    odd = '{\n   "kept":   [1,   2],\n      "odd": "spacing"   \n}   \n'
    with open(rig.state_path(name), "w") as fh:
        fh.write(odd)
    st = os.stat(rig.state_path(name))
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        assert _seen(rig, f) == [[{"kept": [1, 2], "odd": "spacing"}, False]], _seen(rig, f)
        assert rig.probe("[%s.missing, %s.broken]" % (f, f)) == [False, ""]
        rig.settle(1.0)
        now = os.stat(rig.state_path(name))
        assert _text(rig, name) == odd
        assert (now.st_ino, now.st_mtime_ns) == (st.st_ino, st.st_mtime_ns), "the file was written"
    finally:
        _drop(rig, name)
        _gone(rig, name)


def check_outside_edit_is_reread(rig):
    """An outside change is taken once, within a moment; the shell's own
    write is never taken for one; and an outside write that comes straight
    after one of the shell's is seen every time."""
    name = "rig-statefile-outside.json"
    _gone(rig, name)
    rig.write_state(name, {"n": 0})
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        rig.write_state(name, {"n": 1})
        rig.wait_for(lambda: len(_seen(rig, f)) > 1, 2, what="the outside edit taken")
        rig.settle(0.5)
        assert _seen(rig, f) == [[{"n": 0}, False], [{"n": 1}, True]], _seen(rig, f)
        # the shell's own write
        rig.probe("(%s.save({n: 2}), %s.flush())" % (f, f))
        assert rig.read_state(name) == {"n": 2}
        rig.settle(1.0)
        assert len(_seen(rig, f)) == 2, "the shell's own write was taken as an outside one: %s" % _seen(rig, f)
        # an outside write straight after each of the shell's
        for i in range(20):
            rig.probe("(%s.save({mine: %d}), %s.flush())" % (f, i, f))
            rig.write_state(name, {"theirs": i})
            rig.wait_for(lambda: _seen(rig, f)[-1] == [{"theirs": i}, True], 3, interval=0.05, what="outside write %d taken" % i)
        assert len(_seen(rig, f)) == 22, _seen(rig, f)
    finally:
        _drop(rig, name)
        _gone(rig, name)


def check_save_meeting_an_outside_change(rig):
    """A save still waiting when another program changes the file: nothing
    is merged and theirs is not written over. The outside version is taken
    and kept, the save is dropped, and the log and a toast say so. With
    follow off the shell's state is the truth: its save is written over
    theirs, and nothing is taken."""
    name = "rig-statefile-race.json"
    _gone(rig, name)
    rig.write_state(name, {"start": True, "both": 0})
    f = _sf(rig, name, delay=800)
    try:
        rig.wait_probe(f + ".ready", True)
        assert rig.probe(f + ".save({start: true, both: 0, mine: 1})") is True
        rig.write_state(name, {"both": 0, "theirs": 1})
        rig.settle(1.5)
        theirs = {"both": 0, "theirs": 1}
        assert rig.read_state(name) == theirs, rig.read_state(name)
        assert rig.probe("[%s.value, %s.pending]" % (f, f)) == [theirs, False]
        assert [s for s in _seen(rig, f) if s[1]] == [[theirs, True]], _seen(rig, f)
        assert re.search(r"rig-statefile-race\.json was changed elsewhere before a change made here was written", rig.log_file()), \
            "the dropped save not in the log"
        _toast(rig, "%s changed elsewhere" % name)
    finally:
        _drop(rig, name)
        _gone(rig, name)
        rig.probe("Toasts.toasts = []")
    name = "rig-statefile-race-own.json"
    _gone(rig, name)
    rig.write_state(name, {"start": True})
    f = _sf(rig, name, delay=800, follow=False)
    try:
        rig.wait_probe(f + ".ready", True)
        assert rig.probe(f + ".save({mine: 1})") is True
        rig.write_state(name, {"theirs": 1})
        rig.settle(1.5)
        assert rig.read_state(name) == {"mine": 1}
        assert _seen(rig, f) == [[{"start": True}, False]], _seen(rig, f)
    finally:
        _drop(rig, name)
        _gone(rig, name)


GARBLED = [
    ("half written", '{"orders": ['),
    ("null", "null"),
    ("a list", "[1, 2]"),
    ("empty", ""),
    ("a directory", None),
    ("unreadable", '{"locked": "away"}'),
]


def _make_bad(rig, name, how, text):
    path = rig.state_path(name)
    if how == "a directory":
        os.makedirs(path)
        with open(os.path.join(path, "inside"), "w") as fh:
            fh.write("x")
        return
    with open(path, "w") as fh:
        fh.write(text)
    if how == "unreadable":
        os.chmod(path, 0)


def _mend(rig, name, how):
    path = rig.state_path(name)
    if how == "a directory":
        shutil.rmtree(path)
        rig.write_state(name, {"mended": how})
    elif how == "unreadable":
        os.chmod(path, 0o644)
        rig.write_state(name, {"mended": how})
    else:
        rig.write_state(name, {"mended": how})


def _refuses(rig, f, name):
    """`f` refuses changes, and says why."""
    assert rig.probe(f + ".broken") != ""
    assert rig.probe(f + ".canChange()") is False
    assert rig.probe(f + ".refusal") == REFUSED % name
    assert rig.probe(f + ".save({over: 'written'})") is False
    assert rig.probe(f + ".pending") is False


def check_garbled_file_is_refused(rig):
    """A file that can't be read (half written, null, a list, empty, a
    directory, no permission) is left exactly as it is: the start is empty,
    `broken` says why, changes are refused (canChange and save false, and
    `refusal` says "NAME can't be read: fix it first"), nothing is written
    to it or beside it, the log has a warning and toasts name the file.
    Mended from outside it is taken as it is (not written), and changes are
    taken again. One that goes bad mid-session keeps what was read; gone
    then, it is still refused; a file that reads put in its place is taken."""
    mark = rig.mark()
    for i, (how, text) in enumerate(GARBLED):
        name = "rig-statefile-bad%d.json" % i
        _gone(rig, name)
        _make_bad(rig, name, how, text)
        before = _bytes(rig, name) if how not in ("a directory", "unreadable") else None
        f = _sf(rig, name)
        try:
            rig.wait_probe(f + ".ready", True)
            assert _seen(rig, f) == [[None, False]], (how, _seen(rig, f))
            rig.probe("Toasts.toasts = []")
            _refuses(rig, f, name)
            _toast(rig, REFUSED % name)
            rig.settle(1.0)
            if how == "a directory":
                assert os.path.isdir(rig.state_path(name)) and os.listdir(rig.state_path(name)) == ["inside"]
            elif how == "unreadable":
                assert stat.S_IMODE(os.stat(rig.state_path(name)).st_mode) == 0
                os.chmod(rig.state_path(name), 0o644)
                assert _text(rig, name) == text
                os.chmod(rig.state_path(name), 0)
            else:
                assert _bytes(rig, name) == before, (how, _bytes(rig, name))
            assert not _beside(rig, name), (how, _beside(rig, name))
            assert "can't read %s" % rig.state_path(name) in rig.log_file(), "no warning for %s in the log" % how
            # mended outside: taken as it is, not written, and changes taken
            _mend(rig, name, how)
            mended = {"mended": how}
            rig.wait_for(lambda: _seen(rig, f)[-1] == [mended, True], 3, what="the mended file taken (%s)" % how)
            assert rig.probe("[%s.broken, %s.refusal, %s.canChange()]" % (f, f, f)) == ["", "", True]
            text_now = _text(rig, name)
            rig.settle(0.5)
            assert _text(rig, name) == text_now and rig.read_state(name) == mended, "written as it was taken (%s)" % how
            assert rig.probe("(%s.save({after: %s}), %s.flush(), true)" % (f, json.dumps(how), f)) is True
            assert rig.read_state(name) == {"after": how}
        finally:
            _drop(rig, name)
            _gone(rig, name)
    rig.probe("Toasts.toasts = []")
    # good at the start, garbled mid-session
    name = "rig-statefile-badlater.json"
    _gone(rig, name)
    rig.write_state(name, {"good": 1})
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        with open(rig.state_path(name), "w") as fh:
            fh.write('{"good": ')
        rig.wait_probe(f + ".broken !== ''", True, 3)
        assert rig.probe(f + ".value") == {"good": 1}
        _refuses(rig, f, name)
        rig.settle(0.5)
        assert _text(rig, name) == '{"good": '
        # deleted: still refused, nothing written
        os.remove(rig.state_path(name))
        rig.settle(1.0)
        assert not os.path.lexists(rig.state_path(name)), "written while it was gone"
        _refuses(rig, f, name)
        rig.settle(0.5)
        assert not os.path.lexists(rig.state_path(name)), "written while it was gone"
        # {} put there: taken, and changes are taken again
        rig.write_state(name, {})
        rig.wait_for(lambda: _seen(rig, f)[-1] == [{}, True], 3, what="the fresh start taken")
        rig.settle(0.3)
        assert rig.read_state(name) == {}
        assert rig.probe("(%s.save({good: 3}), %s.flush(), true)" % (f, f)) is True
        assert rig.read_state(name) == {"good": 3}
        # garbled once more and the component goes: nothing written as it
        # goes, nothing left beside it
        with open(rig.state_path(name), "w") as fh:
            fh.write('{"good": 3, ')
        rig.wait_probe(f + ".broken !== ''", True, 3)
        assert rig.probe(f + ".save({good: 4})") is False
    finally:
        _drop(rig, name)
    try:
        rig.settle(0.5)
        assert _text(rig, name) == '{"good": 3, ', _text(rig, name)
        assert not _beside(rig, name), _beside(rig, name)
    finally:
        _gone(rig, name)
    rig.probe("Toasts.toasts = []")
    assert not rig.log_errors(since=mark, allow=OWN_WARNINGS), rig.log_errors(since=mark, allow=OWN_WARNINGS)


def check_file_moved_away_to_be_mended(rig):
    """An unreadable file moved away to be mended: nothing is written in its
    place meanwhile, and changes stay refused. Put back mended, it is taken
    as it is. A file the shell alone keeps (follow off) found unreadable as
    it is written: the write is refused, the file left as it is and watched
    until it reads, then taken, and written again after."""
    name = "rig-statefile-away.json"
    _gone(rig, name)
    rig.write_state(name, {"items": [1]})
    path = rig.state_path(name)
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        _put(rig, name, '{"items": [')
        rig.wait_probe(f + ".broken !== ''", True, 3)
        os.rename(path, path + ".fixing")
        rig.settle(1.0)
        _refuses(rig, f, name)
        rig.settle(1.0)
        assert not os.path.lexists(path), "written while it was away: %r" % _text(rig, name)
        with open(path + ".fixing", "w") as fh:
            fh.write(written({"items": [1, 2]}))
        os.rename(path + ".fixing", path)
        rig.wait_for(lambda: _seen(rig, f)[-1] == [{"items": [1, 2]}, True], 3, what="the file put back taken")
        rig.settle(0.5)
        assert _text(rig, name) == written({"items": [1, 2]})
        assert rig.probe(f + ".canChange()") is True
    finally:
        _drop(rig, name)
        _gone(rig, name)
        if os.path.lexists(path + ".fixing"):
            os.remove(path + ".fixing")
        rig.probe("Toasts.toasts = []")
    name = "rig-statefile-away-own.json"
    _gone(rig, name)
    rig.write_state(name, {"own": 1})
    f = _sf(rig, name, follow=False)
    try:
        rig.wait_probe(f + ".ready", True)
        _put(rig, name, '{"own": ')
        # (not watched: found as it is written)
        assert rig.probe(f + ".save({own: 2})") is True
        rig.wait_probe(f + ".broken !== ''", True, 3)
        assert rig.probe(f + ".pending") is False
        assert _text(rig, name) == '{"own": '
        _refuses(rig, f, name)
        rig.write_state(name, {"own": 1, "by hand": True})
        rig.wait_for(lambda: _seen(rig, f)[-1] == [{"own": 1, "by hand": True}, True], 3, what="the mended file taken")
        rig.settle(0.5)
        assert rig.read_state(name) == {"own": 1, "by hand": True}
        assert rig.probe("(%s.save({own: 3}), %s.flush(), true)" % (f, f)) is True
        assert rig.read_state(name) == {"own": 3}
    finally:
        _drop(rig, name)
        _gone(rig, name)
        rig.probe("Toasts.toasts = []")


def check_wrong_shape_is_refused(rig):
    """JSON of the wrong kind (null, a list where an object belongs, an
    object where a list does) can't be read: it is left as it is, the value
    read before is kept, changes are refused until it is mended, and the
    mended file is taken as it is."""
    name = "rig-statefile-shape.json"
    _gone(rig, name)
    rig.write_state(name, {"a": 1})
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        _put(rig, name, "null")
        rig.wait_probe(f + ".broken.includes('null')", True, 3)
        assert rig.probe(f + ".value") == {"a": 1}
        _refuses(rig, f, name)
        _put(rig, name, "[1]")
        rig.wait_probe(f + ".broken.includes('a list')", True, 3)
        rig.settle(0.5)
        assert _text(rig, name) == "[1]"
        assert len(_seen(rig, f)) == 1, _seen(rig, f)
        rig.write_state(name, {"a": 1, "b": 1})
        rig.wait_for(lambda: _seen(rig, f)[-1] == [{"a": 1, "b": 1}, True], 3, what="the mended file taken")
        rig.settle(0.5)
        assert rig.read_state(name) == {"a": 1, "b": 1}
    finally:
        _drop(rig, name)
        _gone(rig, name)
    name = "rig-statefile-shape-list.json"
    _gone(rig, name)
    rig.write_state(name, {"not": "a list"})
    f = _sf(rig, name, shape="array")
    try:
        rig.wait_probe(f + ".ready", True)
        assert rig.probe(f + ".broken.includes('not a list')") is True
        assert _seen(rig, f) == [[None, False]], _seen(rig, f)
        _refuses(rig, f, name)
    finally:
        _drop(rig, name)
        _gone(rig, name)
        rig.probe("Toasts.toasts = []")


def check_own_write_and_unseen_change(rig):
    """The guards around a write: the file put back from outside with the
    very text it has is nothing new (not taken); a save flushed straight
    after an outside write, before the 200 ms reread, looks first, takes
    theirs and drops itself rather than writing over it; and canChange()
    straight after an outside write takes it there and then."""
    name = "rig-statefile-guards.json"
    _gone(rig, name)
    rig.write_state(name, {"start": True})
    f = _sf(rig, name)
    try:
        rig.wait_probe(f + ".ready", True)
        _put(rig, name, _text(rig, name))
        rig.settle(1.0)
        assert _seen(rig, f) == [[{"start": True}, False]], _seen(rig, f)
        outside = "import Quickshell.Io\nFileView { path: %s; blockWrites: true; atomicWrites: true; printErrors: false }" % \
            json.dumps(rig.state_path(name))
        w = "root.make(%s)" % json.dumps(outside)
        rig.probe("(() => { const w = %s; w.setText(%s); %s.save({start: true, mine: 1}); %s.flush(); return true; })()"
                  % (w, json.dumps(compact({"start": True, "theirs": 1})), f, f))
        assert rig.read_state(name) == {"start": True, "theirs": 1}, rig.read_state(name)
        assert _seen(rig, f)[-1] == [{"start": True, "theirs": 1}, True], _seen(rig, f)
        assert rig.probe(f + ".pending") is False
        rig.settle(0.5)
        assert rig.read_state(name) == {"start": True, "theirs": 1}, rig.read_state(name)
        assert len(_seen(rig, f)) == 2, _seen(rig, f)
        # canChange(): the outside write taken inside the call
        seen = rig.probe("(() => { const w = %s; w.setText(%s); const f = %s; return [f.canChange(), f.seen.length, f.value]; })()"
                         % (w, json.dumps(compact({"again": 2})), f))
        assert seen == [True, 3, {"again": 2}], seen
        rig.settle(0.5)
        assert len(_seen(rig, f)) == 3, "taken twice: %s" % _seen(rig, f)
    finally:
        _drop(rig, name)
        _gone(rig, name)
        rig.probe("Toasts.toasts = []")


def check_save_is_atomic(rig):
    """A write is whole: a reader that opens the file over and over while
    fifty large saves go in always finds it there and always reads JSON.
    The file is a new one after (renamed into place), keeps its mode, and
    no temporary file is left beside it."""
    name = "rig-statefile-atomic.json"
    _gone(rig, name)
    rig.write_state(name, {"i": -1})
    path = rig.state_path(name)
    os.chmod(path, 0o600)
    # (held open: the old file stays as it was if the writes are renames,
    # and its inode can't be taken by a new file meanwhile)
    held = open(path)
    ino = os.fstat(held.fileno()).st_ino
    f = _sf(rig, name)
    problems, reads, stop = [], [0], threading.Event()

    def reader():
        while not stop.is_set():
            try:
                with open(path) as fh:
                    json.load(fh)
                reads[0] += 1
            except (OSError, ValueError) as e:
                problems.append(repr(e)[:120])

    t = threading.Thread(target=reader, daemon=True)
    try:
        rig.wait_probe(f + ".ready", True)
        t.start()
        rig.probe("(() => { const f = %s; const pad = 'x'.repeat(1000000); for (let i = 0; i < 50; i++) { f.save({i: i, pad: pad + i}); f.flush(); } return true; })()" % f)
        stop.set()
        t.join(10)
        assert not problems, "the reader met %d bad reads: %s" % (len(problems), problems[:5])
        assert reads[0] > 10, "only %d reads" % reads[0]
        data = rig.read_state(name)
        assert data["i"] == 49, data["i"]
        st = os.stat(path)
        assert st.st_ino != ino, "written in place"
        held.seek(0)
        assert json.load(held) == {"i": -1}, "the old file was written to"
        assert stat.S_IMODE(st.st_mode) == 0o600, oct(st.st_mode)
        left = [n for n in os.listdir(rig.state_dir) if n.startswith(name) and n != name]
        assert not left, "left beside it: %s" % left
    finally:
        stop.set()
        held.close()
        _drop(rig, name)
        _gone(rig, name)


def check_flush_on_teardown(rig):
    """A save still waiting is written when the component goes (a window
    closing, a reload)."""
    name = "rig-statefile-teardown.json"
    _gone(rig, name)
    f = _sf(rig, name, delay=5000)
    rig.wait_probe(f + ".ready", True)
    assert rig.probe(f + ".save({kept: 'at the end'})") is True
    assert rig.probe(f + ".pending") is True
    _drop(rig, name)
    rig.wait_for(lambda: rig.read_state(name) == {"kept": "at the end"}, 1, what="the waiting save written")
    _gone(rig, name)


@on_rig(group="statefile-kill")
def check_killed_mid_save_leaves_a_whole_file(rig):
    """The shell killed while it saves every few ms leaves a whole file:
    one of the values it wrote, never half of one."""
    name = "rig-statefile-kill.json"
    _gone(rig, name)
    rig.probe("(root.stateFile(%s, {}), true)" % json.dumps(name))
    rig.wait_probe(_sf(rig, name) + ".ready", True)
    saver = "import QtQuick\nTimer { property var f: null; property int n: 0; interval: 5; repeat: true; " \
            "onTriggered: { n++; f.save({n: n, pad: 'y'.repeat(200000)}); } }"
    rig.probe("(() => { const t = root.make(%s); t.f = %s; t.start(); return true; })()" % (json.dumps(saver), _sf(rig, name)))
    rig.wait_for(lambda: (rig.read_state(name) or {}).get("n", 0) > 20, 10, what="the saves going in")
    rig.settle(1.0)
    rig.stop_shell("KILL")
    try:
        data = json.loads(_text(rig, name))
        assert isinstance(data["n"], int) and data["pad"] == "y" * 200000, data.get("n")
        left = [n for n in os.listdir(rig.state_dir) if n.startswith(name) and n != name]
        # (a killed QSaveFile may leave its temporary file: never the file itself half written)
        for n in left:
            os.remove(os.path.join(rig.state_dir, n))
    finally:
        _gone(rig, name)
        rig.start_shell()


# ---- the tree ---------------------------------------------------------------

# FileViews in services/ and modules/ that may still name a file in the
# state dir themselves, and why. Every other state file goes through
# services/StateFile.qml. (Not here as their paths don't name the state
# dir: StateFile's own, and Colours' wallpaperSchemeCheck, which only reads
# the wallpaper-scheme.txt that tools/gen-schemes.py writes.)
OWN_FILEVIEWS = {
    ("services/Assistant.qml", None): "the assistant's two files move over later (another branch owns the file now)",
    ("services/Wallpapers.qml", "caelestia"): "Caelestia's wallpaper file: another shell's, read once",
}


def _fileviews(text):
    """(id, path line) of each FileView block of a QML file."""
    out = []
    for m in re.finditer(r"\bFileView\s*\{", text):
        depth, i = 0, m.end() - 1
        while i < len(text):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        block = text[m.end():i]
        # (its own lines, not those of objects inside it)
        own = re.sub(r"\{[^{}]*\}", "", block)
        ident = re.search(r"^\s*id:\s*(\w+)", own, re.M)
        path = re.search(r"^\s*path:\s*(.+)$", own, re.M)
        out.append((ident.group(1) if ident else None, path.group(1) if path else ""))
    return out


@static
def check_state_files_go_through_statefile():
    """No service or module reads or writes a state file with a FileView of
    its own: they go through services/StateFile.qml, but for the few in
    OWN_FILEVIEWS, each with its reason."""
    found, seen = [], set()
    for top in ("services", "modules"):
        for d, _, fs in os.walk(os.path.join(REPO, top)):
            for fn in sorted(fs):
                if not fn.endswith(".qml"):
                    continue
                rel = os.path.relpath(os.path.join(d, fn), REPO)
                with open(os.path.join(d, fn), errors="replace") as fh:
                    text = fh.read()
                for ident, path in _fileviews(text):
                    if not re.search(r"STATE_HOME|stateDir|historyPath", path):
                        continue
                    key = (rel, ident) if (rel, ident) in OWN_FILEVIEWS else (rel, None)
                    if key in OWN_FILEVIEWS:
                        seen.add(key)
                        continue
                    found.append("%s: FileView %s on %s" % (rel, ident or "(no id)", path.strip()))
    assert not found, "state files not read through services/StateFile.qml:\n" + "\n".join(found)
    stale = sorted(set(OWN_FILEVIEWS) - seen)
    assert not stale, "OWN_FILEVIEWS names FileViews that are gone: %s" % stale
