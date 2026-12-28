# tools/rig/checks/check_files_station.py
"""The station, the places at the head of the file manager's side bar: the
plus level with its name lays a sheet over the panes to add, take out, name
and order them; a right click on a place has what can be done with it, by
its kind; and what is changed is kept."""

import json
import os

RIG = {"group": "files-station", "timeout": 180, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
HERE = PANE + ".here"
PLACES = PANE + ".placesView"
SHEET = "root.find(%s, 'objectName', 'stationEditor')" % PANE
STATION = "Files.station.map(p => p.name)"
MENU = PANE + ".menu"
ROWS = "Array.from({length: %s.count}, (x, i) => %s.itemAt(i)).filter(it => it && it.text).map(it => it.text)" % (MENU, MENU)


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _screen(rig, at):
    rect = _rect(rig)
    return (round(rect[0] + at[0]), round(rect[1] + at[1]))


def _at(rig, key, value, top=PANE):
    return _screen(rig, rig.wait_for(lambda: rig.spot(key, value, top=top), 5, what=value))


def _place(rig, path):
    """Where the row of the first place with this path is."""
    js = "(v => { const it = v.itemAtIndex(v.places.findIndex(p => p.path === %s)); return it ? root.spot(it) : null; })(%s)" % (json.dumps(path), PLACES)
    return _screen(rig, rig.wait_for(lambda: rig.probe(js), 5, what="the place " + path))


def _open(rig, d=""):
    rig.ipc("files", "open", d or rig.home)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.settle(1.0)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
    rig.settle(0.3)


def _shut(rig):
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _saved(rig):
    with open(os.path.join(rig.state_dir, "files.json")) as f:
        return json.load(f).get("station")


def _menu(rig, path):
    """The rows of the menu a right click on a place brings up."""
    rig.click(*_place(rig, path), button="right")
    rig.wait_probe(MENU + ".visible", True, 3)
    return rig.probe(ROWS)


def _take(rig, text):
    rig.settle(0.2)
    rig.click(*_at(rig, "text", text, top=MENU + ".contentItem"))
    rig.wait_probe(MENU + ".visible", False, 3)


def check_plus_opens_the_stations_sheet(rig):
    """The plus stands at the right end of the STATION line, level with the
    word, and lays a sheet over the panes, no window. A folder typed is
    added (one that is not there is refused, in words), the cross takes one
    out, the grip carries one up, a name is its own; all of it is there when
    the window comes back, and THE USUAL PLACES puts it as it was."""
    mark = rig.mark()
    d = os.path.join(rig.home, "station-check")
    os.makedirs(d, exist_ok=True)
    windows = len(rig.windows())
    _open(rig)
    try:
        usual = rig.probe(STATION)
        assert usual[:3] == ["Home", "Root", "Spent fuel"], usual
        level = rig.probe("""(p => { const k = root.find(p, 'objectName', 'stationPlus'), w = root.find(p, 'text', 'Station');
            const a = k.mapToItem(p, 0, k.height / 2), b = w.mapToItem(p, 0, w.height / 2);
            return [Math.abs(a.y - b.y), p.width - k.mapToItem(p, k.width, 0).x]; })(%s)""" % PLACES)
        assert level[0] <= 2 and level[1] < 12, "the plus is not level with STATION at the right: %r" % level
        rig.click(*_at(rig, "objectName", "stationPlus"))
        rig.wait_probe(SHEET + " !== null", True, 5)
        assert len(rig.windows()) == windows + 1, "the station came in a window of its own"
        rig.settle(0.4)

        # add
        field = _at(rig, "objectName", "stationNew", top=SHEET)
        rig.click(*field)
        rig.type("~/no-such-place")
        rig.click(*_at(rig, "objectName", "stationAdd", top=SHEET))
        rig.wait_probe("root.find(%s, 'objectName', 'stationSaid')?.text ?? ''" % SHEET, "No such folder: ~/no-such-place", 5)
        assert rig.probe(STATION) == usual
        rig.probe("root.find(%s, 'objectName', 'stationNew').text = ''" % SHEET)
        rig.click(*field)
        rig.type("~/station-check")
        rig.click(*_at(rig, "objectName", "stationAdd", top=SHEET))
        rig.wait_probe(STATION, usual + ["station-check"], 5)
        rig.settle(0.3)

        # carried to the top by its grip, over the rows between
        def grip(i):
            return _screen(rig, rig.probe("""(s => { const out = []; (function walk(it) { if (it.objectName === 'stationGrip') out.push(it);
                for (const k of it.children) walk(k); })(s); out.sort((a, b) => a.mapToItem(s, 0, 0).y - b.mapToItem(s, 0, 0).y); return root.spot(out[%d]); })(%s)""" % (i, SHEET)))

        rig.drag(grip(len(usual)), grip(0), steps=30)
        rig.wait_probe(STATION, ["station-check"] + usual, 5)
        rig.wait_for(lambda: [p["path"] for p in _saved(rig)][:2] == [d, rig.probe("Files.home")], 5, what="the order in files.json")

        # out with the second (Home), by its cross
        rig.settle(0.3)
        rig.click(*_screen(rig, rig.probe("""(s => { const out = []; (function walk(it) { if (it.objectName === 'stationRemove') out.push(it);
            for (const k of it.children) walk(k); })(s); return root.spot(out.find(b => b.parent.parent.index === 1)); })(%s)""" % SHEET)))
        rig.wait_probe(STATION, ["station-check"] + usual[1:], 5)
        # and it is offered to be put back
        assert rig.probe("root.find(%s, 'text', 'Home') !== null" % SHEET), "Home is not offered again"
        rig.key_until("Escape", lambda: rig.probe(SHEET + " === null"), what="the sheet away")
        assert rig.probe("Files.windowOpen") is True, "Escape closed the window"
        _shut(rig)
        _open(rig)
        assert rig.probe(PLACES + ".places.filter(p => p.from === 'station').map(p => p.name)") == ["station-check"] + usual[1:]
        rig.click(*_at(rig, "objectName", "stationPlus"))
        rig.wait_probe(SHEET + " !== null", True, 5)
        rig.settle(0.3)
        rig.click(*_at(rig, "objectName", "stationReset", top=SHEET))
        rig.wait_probe(STATION, usual, 5)
        rig.wait_for(lambda: _saved(rig) is None, 5, what="files.json without a station")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Files.setStation(null)")
        _shut(rig)


def check_menu_on_a_place(rig):
    """A right click on a place: what fits its kind, no more. A folder's
    label is renamed (the folder is not) and it is taken out; the trash is
    emptied only when there is something in it, and only once held; a recent
    folder is added to the station, or forgotten."""
    mark = rig.mark()
    d = os.path.join(rig.home, "station-menu")
    os.makedirs(os.path.join(d, "in"), exist_ok=True)
    _open(rig)
    try:
        home = rig.probe("Files.home")
        rows = _menu(rig, home)
        assert rows == ["Open", "Open in the other pane", "Open VTY here", "Terminal here", "Copy path", "Rename its label…", "Remove from the station", "The station's places…", "Properties"], rows
        rig.key("Escape")
        rig.wait_probe(MENU + ".visible", False, 3)
        rows = _menu(rig, "trash:")
        assert rows == ["Open", "Open in the other pane", "Empty the trash", "Rename its label…", "Remove from the station", "The station's places…"], rows
        full = PLACES + ".trashFull"
        assert rig.probe(full) is False
        empty = "%s.itemAt(Array.from({length: %s.count}, (x, i) => i).find(i => %s.itemAt(i)?.text === 'Empty the trash')).enabled" % (MENU, MENU, MENU)
        assert rig.probe(empty) is False, "an empty trash can be emptied"
        rig.key("Escape")
        rig.wait_probe(MENU + ".visible", False, 3)

        # with something in it: asked, not done
        doomed = os.path.join(d, "doomed.txt")
        open(doomed, "w").close()
        rig.probe("Files.trash([%s]) && 0" % json.dumps(doomed))
        rig.wait_probe(full, True, 5)
        _menu(rig, "trash:")
        _take(rig, "Empty the trash")
        rig.wait_probe(PANE + ".asking", "empty", 3)
        rig.settle(0.3)
        assert rig.probe(full) is True, "emptied without being asked"
        rig.key("Escape")
        rig.wait_probe(PANE + ".asking", "", 3)

        # a recent folder: into the station
        rig.probe("%s.go(%s, false, '')" % (HERE, json.dumps(d)))
        rig.wait_probe(PLACES + ".places.some(p => p.from === 'recent' && p.path === %s)" % json.dumps(d), True, 5)
        rows = _menu(rig, d)
        assert "Add to the station" in rows and "Forget this folder" in rows and "Remove from the station" not in rows, rows
        _take(rig, "Add to the station")
        rig.wait_probe("Files.inStation(%s)" % json.dumps(d), True, 3)
        # its label, not the folder
        _menu(rig, d)
        _take(rig, "Rename its label…")
        rig.wait_probe(SHEET + " !== null", True, 5)
        rig.settle(0.5)
        rig.type("Bench")
        rig.key("Return")
        rig.wait_probe("Files.station.find(p => p.path === %s).name" % json.dumps(d), "Bench", 5)
        assert os.path.isdir(d), "the folder itself was renamed"
        rig.key_until("Escape", lambda: rig.probe(SHEET + " === null"), what="the sheet away")
        rig.settle(0.3)
        _menu(rig, d)
        _take(rig, "Properties")
        rig.wait_probe("root.find(%s, 'text', 'station-menu') !== null || root.find(%s, 'text', 'Bench') !== null" % (PANE, PANE), True, 3)
        rig.key("Escape")
        rig.settle(0.3)
        _menu(rig, d)
        _take(rig, "Remove from the station")
        rig.wait_probe("Files.inStation(%s)" % json.dumps(d), False, 3)
        assert os.path.isdir(d)
        # and out of the recent ones
        _menu(rig, d)
        _take(rig, "Forget this folder")
        rig.wait_probe(PLACES + ".places.some(p => p.path === %s)" % json.dumps(d), False, 3)
        # a drive (made up: a rig has none): mounted, and not
        rows = lambda place: rig.probe("%s.actions.menuFor(%s.actions.placeContext(%s, %s)).filter(e => e.id).map(e => e.id)" % (PANE, PANE, HERE, json.dumps(place)))
        stick = {"name": "STICK", "from": "casks", "icon": "usb", "volume": {"device": "/dev/rig1"}, "drive": {"ejectable": True}}
        assert rows(dict(stick, path="/run/media/stick")) == ["open", "otherPane", "vty", "terminal", "copyPath", "unmount", "eject", "toStation", "props"], rows(dict(stick, path="/run/media/stick"))
        got = rows(dict(stick, path=""))
        assert "mount" in got and not {"unmount", "vty", "terminal", "toStation", "props"} & set(got), got
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Files.setStation(null)")
        _shut(rig)
