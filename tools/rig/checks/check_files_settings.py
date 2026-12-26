# tools/rig/checks/check_files_settings.py
"""The file manager's own settings: Settings… in its EDIT menu lays a sheet
over the directories (no window) with every `files.` key of shell.json in
it, set by the settings window's controls and kept in the file; and what
the settings do in the panes."""

import json
import os

RIG = {"group": "files-settings", "timeout": 150, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
HERE = PANE + ".here"
SHEET = "root.find(%s, 'objectName', 'filesSettings')" % PANE


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _at(rig, key, value, top=PANE):
    at = rig.wait_for(lambda: rig.spot(key, value, top=top), 5, what=value)
    rect = _rect(rig)
    return (round(rect[0] + at[0]), round(rect[1] + at[1]))


def _open(rig, d=""):
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.settle(1.0)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] // 3, rect[1] + rect[3] * 3 // 4)
    rig.settle(0.3)


def _shut(rig):
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _kept(rig, key):
    """What shell.json has for files.<key>."""
    with open(rig.config_path) as f:
        return json.load(f).get("files", {}).get(key)


def check_settings_sheet_from_the_edit_menu(rig):
    """EDIT > Settings… lays the sheet over the panes, no second window; it
    has a row for every key of `files`; a click sets one, live and in
    shell.json; Ctrl+Z takes it back; Escape puts the sheet away, the
    window stays, and the keys are the directory's again."""
    mark = rig.mark()
    windows = len(rig.windows())
    _open(rig, rig.home)
    try:
        rig.click(*_at(rig, "objectName", "filesMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        bar = "root.find(%s, 'objectName', 'filesMenuBar')" % PANE
        rig.click(*_at(rig, "text", "Edit", top=bar))
        rig.wait_probe("!!%s?.menuAt(1)?.visible" % bar, True, 3)
        rig.settle(0.3)
        rig.click(*_at(rig, "text", "Settings…", top=bar + ".menuAt(1).contentItem"))
        rig.wait_probe(SHEET + " !== null", True, 5)
        assert len(rig.windows()) == windows + 1, "the settings came in a window of their own"
        for key in rig.probe("Object.keys(JSON.parse(JSON.stringify(Config.files))).filter(k => k !== 'objectName')"):
            assert rig.probe("root.find(%s, 'objectName', 'setting files.%s') !== null" % (SHEET, key)), "no row for files." + key
        rig.settle(0.4)
        was = rig.probe("Config.files.fullDates")
        assert was is False
        rig.click(*_at(rig, "text", "Whole dates", top=SHEET))
        rig.wait_probe("Config.files.fullDates", True, 5)
        rig.wait_for(lambda: _kept(rig, "fullDates") is True, 5, what="the change in shell.json")
        rig.key("ctrl+z")
        rig.wait_probe("Config.files.fullDates", False, 5)
        rig.key_until("Escape", lambda: rig.probe(SHEET + " === null"), what="the sheet away")
        assert rig.probe("Files.windowOpen") is True, "Escape closed the window"
        # the keys are the pane's: Ctrl+G turns it to a grid and back
        rig.settle(0.3)
        grid = rig.probe(HERE + ".grid")
        rig.key("ctrl+g")
        rig.wait_probe(HERE + ".grid", not grid, 3)
        rig.key("ctrl+g")
        # and by its key
        rig.wait_probe(HERE + ".grid", grid, 3)
        rig.key("ctrl+comma")
        rig.wait_probe(SHEET + " !== null", True, 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_change_is_kept_though_the_sheet_shuts_at_once(rig):
    """A row set and the sheet shut in the same breath: the change is in
    shell.json and in force all the same (what it is written by, a moment
    later, goes with the sheet)."""
    mark = rig.mark()
    _open(rig, rig.home)
    try:
        rig.key_until("ctrl+comma", lambda: rig.probe(SHEET + " !== null"), what="the sheet")
        row = "root.find(%s, 'objectName', 'setting files.fullDates')" % SHEET
        rig.wait_probe(row + " !== null", True, 5)
        assert rig.probe("Config.files.fullDates") is False
        rig.probe("((sheet, row) => { row.store.set('files.fullDates', true); sheet.closed(); return true; })(%s, %s)" % (SHEET, row))
        rig.wait_probe(SHEET + " === null", True, 5)
        rig.wait_probe("Config.files.fullDates", True, 5)
        assert _kept(rig, "fullDates") is True
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Files.option('fullDates', false)")
        _shut(rig)


def check_settings_do_what_they_say(rig):
    """The rows' height, the whole date, folders among the files, how many
    recent folders are listed, and the folder it opens in."""
    mark = rig.mark()
    d = os.path.join(rig.home, "settings-check")
    os.makedirs(os.path.join(d, "zz"), exist_ok=True)
    with open(os.path.join(d, "aa.txt"), "w") as f:
        f.write("a")
    _open(rig, d)
    try:
        rig.wait_probe(HERE + ".model.count", 2, 5)
        names = "[0, 1].map(i => %s.model.get(i).name)" % HERE
        assert rig.probe(names) == ["zz", "aa.txt"]
        rig.probe("Files.option('foldersFirst', false)")
        rig.wait_probe(names, ["aa.txt", "zz"], 5)
        h = rig.probe(HERE + ".rowH")
        rig.probe("Files.option('rows', 'roomy')")
        rig.wait_probe(HERE + ".rowH > %s" % h, True, 3)
        rig.probe("Files.option('fullDates', true)")
        assert rig.probe("%s.when(new Date(2026, 2, 14, 15, 9))" % HERE) == "2026-03-14 15:09"
        for name in ("one", "two", "three"):
            os.makedirs(os.path.join(d, name), exist_ok=True)
            rig.probe("%s.go(%s, false, '')" % (HERE, json.dumps(os.path.join(d, name))))
            rig.wait_probe(HERE + ".model.status", "ready", 5)
        recent = "%s.placesView.places.filter(p => p.icon === 'history').length" % PANE
        rig.wait_probe(recent + " >= 3", True, 5)
        rig.probe("Files.option('recent', 1)")
        rig.wait_probe(recent, 1, 3)
        rig.probe("Files.option('recent', 0)")
        rig.wait_probe(recent, 0, 3)
        rig.wait_for(lambda: _kept(rig, "recent") == 0, 5, what="the last in shell.json")
        # where it opens
        rig.probe("Files.option('startIn', '~/settings-check')")
        _shut(rig)
        _open(rig)
        rig.wait_probe(HERE + ".path", d, 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        for key, value in (("foldersFirst", True), ("rows", "normal"), ("fullDates", False), ("recent", 8), ("startIn", "")):
            rig.probe("Files.option(%s, %s)" % (json.dumps(key), json.dumps(value)))
        _shut(rig)
