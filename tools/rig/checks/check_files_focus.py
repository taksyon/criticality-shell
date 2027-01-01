# tools/rig/checks/check_files_focus.py
"""Which part of fuel handling has the keys: a press anywhere in a directory
makes it the one they go to, and does what it does besides; and they go with
the pointer, from pane to pane, to the docked terminal and to the places,
but not while a name is being typed or a menu is up, and a pane only crossed
on the way to the places gives them back."""

import json
import os
import threading

RIG = {"group": "files-focus", "timeout": 240, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
NAMES = ("ant.txt", "bee.txt", "cat.txt")


def _folder(rig):
    d = os.path.join(rig.home, "Documents", "focus")
    os.makedirs(os.path.join(d, "sub"), exist_ok=True)
    # (what a check before this one wrote there)
    for n in os.listdir(d):
        if n != "sub" and n not in NAMES:
            os.remove(os.path.join(d, n))
    for n in NAMES:
        open(os.path.join(d, n), "w").close()
    return d


def _open(rig):
    """The window up, both panes on a folder of four."""
    d = _folder(rig)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.probe("%s.panes.forEach(p => { p.go(%s, false, ''); p.setCurrent(0); })" % (PANE, json.dumps(d)))
    rig.wait_probe(PANE + ".panes.map(p => p.count)", [4, 4], 5)
    # (read once it is still: sway lists it at first without its title bar)
    rig.settle(1.0)
    rig.click(*_in(rig, 0, 0.5, 0.7))
    rig.wait_probe(PANE + ".activeSide", 0, 5)
    return d


def _shut(rig):
    rig.ipc("files", "close")
    rig.wait_probe(PANE + " === null", True, 5)


def _win(rig):
    return [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]


def _spot(rig, item, along=0.5, down=0.5):
    """A point of an item (a probe's expression) on the screen."""
    x, y = rig.probe("(i => { const p = i.mapToItem(null, i.width * %s, i.height * %s); return [p.x, p.y]; })(%s)" % (along, down, item))
    rect = _win(rig)
    return round(rect[0] + x), round(rect[1] + y)


def _in(rig, side, along, down):
    return _spot(rig, "%s.panes[%d]" % (PANE, side), along, down)


def _keys_go(rig, side):
    """What is typed goes to that directory: End, and its cursor is on the
    last row (and the other's stays)."""
    rig.probe("%s.panes.forEach(p => p.setCurrent(0))" % PANE)
    rig.key("End")
    rig.wait_probe(PANE + ".panes.map(p => p.current)", [0, 3] if side else [3, 0], 3)
    assert rig.probe(PANE + ".activeSide") == side


def check_a_press_anywhere_gives_a_directory_the_keys(rig):
    """With the pointer resting in it and the keys moved on by Tab, a press
    on the edge over the path, on a column's head, at the foot and on the
    bare part under the rows gives them back; the head still sorts."""
    mark = rig.mark()
    _open(rig)
    try:
        right = PANE + ".panes[1]"
        size = "root.find(%s, 'key', 'size')" % right
        for what, at in (("the edge over the path", _in(rig, 1, 0.5, 0.004)), ("the foot", _in(rig, 1, 0.5, 0.99)),
                         ("the head of the sizes", _spot(rig, size)), ("under the rows", _in(rig, 1, 0.5, 0.8))):
            rig.move(*at)
            rig.settle(0.2)
            if rig.probe(PANE + ".activeSide") == 1:
                rig.key("Tab")
            rig.wait_probe(PANE + ".activeSide", 0, 3)
            _keys_go(rig, 0)
            rig.click(*at)
            rig.wait_for(lambda: rig.probe(PANE + ".activeSide") == 1, 3, what="the keys, after a press on " + what)
            _keys_go(rig, 1)
        assert rig.probe(right + ".sortBy") == "size", "the head no longer sorts"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def _point(rig, at):
    """The pointer to a place, and a movement there."""
    rig.move(*at)
    rig.settle(0.05)
    rig.move(at[0] + 3, at[1] + 2)


def _while_typing(rig, args, what):
    """what() while the keyboard of a wtype run is still there: a field goes
    when the window loses the keyboard, as a rig's does after each run."""
    failed = []

    def keys():
        try:
            rig._wtype(args + ["-s", "4000"])
        except Exception as e:
            failed.append(e)

    t = threading.Thread(target=keys)
    t.start()
    try:
        what()
    finally:
        t.join()
    assert not failed, failed


def check_the_keys_go_with_the_pointer(rig):
    """Into the other pane, wherever in it; Tab moves them on under a resting
    pointer; a name half typed and a menu keep them; a row dragged over takes
    them along."""
    mark = rig.mark()
    _open(rig)
    try:
        left, right = PANE + ".panes[0]", PANE + ".panes[1]"
        side = lambda n, what: rig.wait_for(lambda: rig.probe("[%s.activeSide, %s.lit, %s.lit]" % (PANE, left, right)) == [n, n == 0, n == 1], 3, what=what)  # noqa: E731
        _point(rig, _in(rig, 1, 0.5, 0.7))
        side(1, "the right pane lit under the pointer")
        _keys_go(rig, 1)
        # (onto a head, which has the hover for itself)
        _point(rig, _spot(rig, "root.find(%s, 'key', 'size')" % left))
        side(0, "the left pane, by a head of it")
        rig.key("Tab")
        side(1, "the right pane, by Tab")
        rig.settle(1.0)
        assert rig.probe(PANE + ".activeSide") == 1, "the resting pointer took the keys back"
        _keys_go(rig, 1)

        # a name half typed in the other pane
        rig.click(*_in(rig, 0, 0.5, 0.7))
        rig.probe("%s.setCurrent(1)" % left)

        def renaming():
            rig.wait_probe(left + ".editing", "rename", 3)
            _point(rig, _in(rig, 1, 0.5, 0.7))
            rig.settle(0.5)
            assert rig.probe("[%s.editing, %s.activeSide]" % (left, PANE)) == ["rename", 0], "the pointer took the keys from a name being typed"

        _while_typing(rig, ["-k", "F2"], renaming)

        # a menu
        rig.click(*_in(rig, 0, 0.5, 0.7), button="right")
        rig.wait_probe(PANE + ".menu.visible", True, 3)
        _point(rig, _in(rig, 1, 0.8, 0.8))
        rig.settle(0.5)
        assert rig.probe("[%s.menu.visible, %s.activeSide]" % (PANE, PANE)) == [True, 0], "the pointer took the keys from a menu"
        rig.probe(PANE + ".menu.dismiss()")
        rig.wait_probe(PANE + ".menu.visible", False, 3)

        # carried over: the keys come along once it is let go
        rig.probe("%s.go(%s, false, '')" % (right, json.dumps(os.path.join(rig.home, "Documents", "focus", "sub"))))
        rig.wait_probe(right + ".count", 0, 5)
        rig.settle(0.3)
        row = "%s.view.itemAtIndex(1)" % left
        rig.drag(_spot(rig, row), _in(rig, 1, 0.5, 0.6))
        rig.wait_probe(right + ".count", 1, 5)
        _point(rig, _in(rig, 1, 0.5, 0.65))
        side(1, "the pane it was dropped in")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_pane_only_crossed_gives_them_back(rig):
    """From the right pane over the left one to the places: the right one is
    lit again, and a place opens there. The docked terminal has the keys while
    the pointer is on it, and what is half typed in it is still there after
    the pointer was in a pane of another folder."""
    mark = rig.mark()
    d = _open(rig)
    try:
        term = "root.find(%s, 'objectName', 'trayTerm')" % PANE
        rig.click(*_in(rig, 1, 0.5, 0.7))
        rig.wait_probe(PANE + ".workSide", 1, 3)
        place = _spot(rig, "(v => v.itemAtIndex(v.places.findIndex(p => p.path === '/')))(%s.placesView)" % PANE)
        over = _in(rig, 0, 0.5, 0.7)
        # (some ten hundredths of a second over the left pane)
        rig.move(*over)
        rig.move(over[0] - 5, over[1])
        rig.move(*place)
        rig.wait_probe(PANE + ".activeSide", 1, 3)
        rig.click(*place)
        rig.wait_probe(PANE + ".panes.map(p => p.path)", [d, "/"], 5)
        rig.wait_probe("[%s.inPlaces, %s.panes[1].lit]" % (PANE, PANE), [False, True], 3)
        # but one it stayed in is the one from then on
        _point(rig, over)
        rig.wait_probe(PANE + ".workSide", 0, 3)
        _point(rig, place)
        rig.settle(0.3)
        assert rig.probe(PANE + ".activeSide") == 0

        rig.probe("%s.toggleTerminal()" % PANE)
        rig.wait_probe(term + " !== null", True, 5)
        rig.settle(1.5)
        _point(rig, _in(rig, 0, 0.5, 0.5))
        rig.wait_probe(PANE + ".panes[0].lit", True, 3)
        _point(rig, _spot(rig, term))
        rig.wait_probe("[%s.inDock, %s.panes[0].lit]" % (PANE, PANE), [True, False], 3)
        out = os.path.join(d, "out")
        rig.type("echo ha")
        a, b = _in(rig, 1, 0.5, 0.5), _spot(rig, term)
        rig.move(*a)
        rig.move(a[0] + 5, a[1])
        rig.wait_probe(PANE + ".workSide", 1, 3)
        rig.move(*b)
        rig.move(b[0] + 5, b[1])
        rig.wait_probe(PANE + ".inDock", True, 3)
        rig.type("lf > out", enter=True)
        rig.wait_for(lambda: os.path.exists(out) and open(out).read() == "half\n", 5, what="the line begun before the pointer went over the other pane")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_the_places_take_the_keys_under_the_pointer(rig):
    """The pointer coming into the column of places lights its edge and no
    pane's; the arrows walk the places over their headings, Enter opens the
    one they are on in the pane the keys came from, which is lit again; Right
    gives them back with nothing opened; a menu up keeps them where they
    are."""
    mark = rig.mark()
    d = _open(rig)
    try:
        places = PANE + ".placesView"
        # (the edge is found only while it shows)
        edge = "(root.find(%s, 'objectName', 'placesEdge')?.on ?? false)" % PANE
        lit = "[%s.inPlaces, %s, %s.panes[0].lit, %s.panes[1].lit]" % (PANE, edge, PANE, PANE)
        at = "%s.places[%s.cursor].path" % (places, places)
        row = lambda path: _spot(rig, "(v => v.itemAtIndex(v.places.findIndex(p => p.path === %s)))(%s)" % (json.dumps(path), places))  # noqa: E731
        station = rig.probe("Files.station.map(p => p.path)")
        assert station[:2] == [rig.home, "/"], station

        rig.click(*_in(rig, 1, 0.5, 0.7))
        rig.wait_probe(PANE + ".workSide", 1, 3)
        assert rig.probe(lit) == [False, False, False, True]
        # over the left pane to the places: the right one is the one a place
        # opens in, and the places have the keys
        over = _in(rig, 0, 0.5, 0.7)
        rig.move(*over)
        rig.move(over[0] - 5, over[1])
        _point(rig, row(station[2]))
        rig.wait_probe(lit, [True, True, False, False], 3)
        assert rig.probe(PANE + ".activeSide") == 1
        # the arrows: from the first place down, and never onto a heading
        assert rig.probe(at) == station[0], rig.probe(at)
        assert rig.probe("root.find(%s, 'objectName', 'placeCursor') !== null" % places), "no mark on the place the arrows are on"
        rig.key("Down")
        rig.wait_probe(at, station[1], 3)
        rig.key("Up")
        rig.key("Up")
        rig.wait_probe(at, station[0], 3)
        rig.key("End")
        rig.wait_probe("%s.cursor" % places, rig.probe("%s.places.length - 1" % places), 3)
        assert rig.probe("%s.places[%s.cursor].head === undefined" % (places, places))
        rig.key("Home")
        rig.wait_probe(at, station[0], 3)
        # (the panes heard none of that)
        assert rig.probe(PANE + ".panes.map(p => [p.path, p.current])") == [[d, 0], [d, 0]]
        rig.key("Down")
        rig.wait_probe(at, "/", 3)
        rig.key("Return")
        rig.wait_probe(PANE + ".panes.map(p => p.path)", [d, "/"], 5)
        rig.wait_probe(lit, [False, False, False, True], 3)

        # Right: back to the pane, nothing opened
        _point(rig, _in(rig, 1, 0.5, 0.7))
        rig.wait_probe(PANE + ".panes[1].lit", True, 3)
        _point(rig, row(station[2]))
        rig.wait_probe(lit, [True, True, False, False], 3)
        rig.key("Right")
        rig.wait_probe(lit, [False, False, False, True], 3)
        assert rig.probe(PANE + ".panes.map(p => p.path)") == [d, "/"]

        # a menu in a pane keeps them
        rig.click(*_in(rig, 1, 0.5, 0.7), button="right")
        rig.wait_probe(PANE + ".menu.visible", True, 3)
        _point(rig, row(station[2]))
        rig.settle(0.5)
        assert rig.probe("[%s.menu.visible, %s.inPlaces]" % (PANE, PANE)) == [True, False], "the pointer took the keys from a menu"
        rig.probe(PANE + ".menu.dismiss()")
        rig.wait_probe(PANE + ".menu.visible", False, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_the_preview_under_the_places_takes_no_keys(rig):
    """A picture under the cursor shows its preview at the foot of the
    places: the pointer over it leaves the keys in the pane, and over the
    places above it takes them. Escape in the places shuts the jobs when
    they are open, and gives the keys back to the pane."""
    mark = rig.mark()
    d = _open(rig)
    try:
        places, preview = PANE + ".placesView", PANE + ".preview"
        right = PANE + ".panes[1]"
        pic = os.path.join(d, "dog.png")
        open(pic, "w").close()
        rig.wait_probe(PANE + ".panes.map(p => p.count)", [5, 5], 5)
        rig.click(*_in(rig, 1, 0.5, 0.7))
        rig.wait_probe(PANE + ".workSide", 1, 3)
        rig.probe("%s.go(%s, false, %s)" % (right, json.dumps(d), json.dumps(pic)))
        rig.wait_probe("%s.currentPath" % right, pic, 5)
        rig.wait_probe("%s.visible && %s.height > 40" % (preview, preview), True, 5)
        rig.settle(0.3)
        at = rig.probe(right + ".current")
        # (not over the left pane, which would be the one stayed in)
        _point(rig, _spot(rig, preview, 0.5, 0.6))
        rig.settle(0.5)
        assert rig.probe("[%s.inPlaces, %s.lit]" % (PANE, right)) == [False, True], "the pointer on the preview took the keys from the pane"
        rig.key("Up")
        rig.wait_probe(right + ".current", at - 1, 3)
        assert rig.probe("%s.cursor" % places) == -1
        # the places over it do take them
        _point(rig, _spot(rig, "(v => v.itemAtIndex(v.places.findIndex(p => p.path === '/')))(%s)" % places))
        rig.wait_probe(PANE + ".inPlaces", True, 3)

        # Escape is the window's: it shuts the jobs, and the pane has the
        # keys as after any panel shut; with nothing open it gives them back
        rig.probe("%s.jobsOpen = true" % PANE)
        rig.probe("%s.takeKeys()" % places)
        rig.wait_probe("[%s.jobsOpen, %s.inPlaces]" % (PANE, PANE), [True, True], 3)
        rig.key("Escape")
        rig.wait_probe("[%s.jobsOpen, %s.inPlaces, %s.lit]" % (PANE, PANE, right), [False, False, True], 3)
        rig.probe("%s.takeKeys()" % places)
        rig.wait_probe(PANE + ".inPlaces", True, 3)
        rig.key("Escape")
        rig.wait_probe("[%s.inPlaces, %s.lit]" % (PANE, right), [False, True], 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)
