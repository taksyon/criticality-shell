# tools/rig/checks/check_files_station.py
"""The station, the places at the head of the file manager's side bar: the
plus level with its name lays a sheet over the panes to add, take out, name
and order them; a right click on a place has what can be done with it, by
its kind; a place is carried to another row of the station by the pointer,
in the file manager and in the file picker; and what is changed is kept."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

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


def check_a_place_is_carried_to_another_row(rig):
    """A place of the station pressed and taken up or down goes with the
    pointer, the rows it passes stepping aside, and stays where it is let
    go: the order is kept, in files.json, and the file picker has it too,
    where one is carried past the trash it does not show. Nothing is opened
    by it, it is heard up and down, and a plain click still opens a place."""
    mark = rig.mark()
    home = rig.probe("Files.home")
    more = [os.path.join(rig.home, "station-order", n) for n in ("ash", "birch")]
    for d in more:
        os.makedirs(d, exist_ok=True)
    rig.probe("Files.setStation(%s) && 0" % json.dumps([{"path": p, "name": ""} for p in [home, "/", "trash:"] + more]))
    _open(rig)
    try:
        paths = "Files.station.map(p => p.path)"
        usual = rig.probe(paths)
        assert usual == [home, "/", "trash:"] + more, usual
        rig.probe("root.make(%s) && 0" % json.dumps(
            "import QtQml\nimport qs.services\nConnections { objectName: 'stationSounds'; target: Sounds; property var said: []\n"
            "function onAsked(what, name) { said.push(what + ' ' + name) } }"))
        said = "root.made.find(o => o.objectName === 'stationSounds').said"
        row = "(v => v.itemAtIndex(v.places.findIndex(p => p.path === %s)))(" + PLACES + ")"
        root_row = row % json.dumps("/")

        # in hand: it goes with the pointer, and the two it passes step up
        a, b = _place(rig, "/"), _place(rig, usual[3])
        rig.pointer.move(*a)
        rig.pointer.press()
        rig.pointer.glide(b[0], b[1] + 3, steps=20)
        rig.wait_probe("[%s.carried, %s.carryFrom, %s.carryTo]" % (PLACES, PLACES, PLACES), ["/", 1, 3], 3)
        h = rig.probe(PLACES + ".rowHeight")
        rig.wait_for(lambda: rig.probe("[%s, %s].map(p => (v => v.itemAtIndex(v.places.findIndex(q => q.path === p)).shift)(%s))"
                                       % (json.dumps(usual[2]), json.dumps(usual[3]), PLACES)) == [-h, -h], 3, what="the rows passed, a row up")
        assert abs(rig.probe(root_row + ".shift") - (b[1] + 3 - a[1])) <= 2, "the place in hand is not under the pointer"
        assert rig.probe(paths) == usual, "the order changed before it was let go"
        rig.pointer.release()
        want = [usual[0], usual[2], usual[3], "/"] + usual[4:]
        rig.wait_probe(paths, want, 5)
        rig.wait_for(lambda: [p["path"] for p in _saved(rig) or []] == want, 5, what="the order in files.json")
        assert rig.probe(PLACES + ".carried") == ""
        assert rig.probe(PANE + ".panes.map(p => p.path)") == [home, home], "a place carried was opened"
        heard = [x for x in rig.probe(said) if x in ("play lift", "play drop")]
        assert heard == ["play lift", "play drop"], rig.probe(said)

        # let go where it came from: nothing changes, and nothing opens
        rig.settle(0.3)
        a = _place(rig, "/")
        rig.pointer.move(*a)
        rig.pointer.press()
        rig.pointer.glide(a[0], a[1] - 2 * h, steps=12)
        rig.wait_probe(PLACES + ".carryTo", 1, 3)
        rig.pointer.glide(a[0], a[1] + 2, steps=12)
        rig.pointer.release()
        rig.settle(0.5)
        assert rig.probe(paths) == want and rig.probe(PANE + ".panes.map(p => p.path)") == [home, home]
        # a click is still a click
        rig.click(*_place(rig, "/"))
        rig.wait_probe(HERE + ".path", "/", 5)
        # and kept over the window
        _shut(rig)
        _open(rig)
        assert rig.probe(PLACES + ".places.filter(p => p.from === 'station').map(p => p.path)") == want
        _shut(rig)

        # the file picker: the same order, less the trash; Home carried down
        # two of its rows goes past the trash too
        asker = picker.Asker(rig)
        asker.ask(caller="rig-station-order")
        try:
            there = "root.find(%s, 'objectName', 'pickerPlaces')" % picker.TOP
            shown = [p for p in want if p != "trash:"]
            assert rig.probe(there + ".stationRows") == shown

            def at(path):
                spot = rig.probe("(v => root.spot(v.itemAtIndex(v.places.findIndex(p => p.path === %s))))(%s)" % (json.dumps(path), there))
                x, y = picker.rects(rig)[0][:2]
                return round(x + spot[0]), round(y + spot[1])

            rig.drag(at(home), at(shown[2]), steps=20)
            rig.wait_probe(paths, [want[2], "trash:", "/", home] + want[4:], 5)
        finally:
            picker.press(rig, "pickerCancel")
            picker.gone(rig)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Files.setStation(null)")
        if rig.probe(PANE + " !== null"):
            _shut(rig)
