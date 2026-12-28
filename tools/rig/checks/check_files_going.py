# tools/rig/checks/check_files_going.py
"""Going back and forward in the file manager: the two arrow keys at the
head of a directory (none for up: the crumbs and Backspace do that), and
two fingers across the touchpad, one step a swipe; and Tab in the path typed
there."""

import json
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

RIG = {"group": "files-going", "timeout": 120, "size": (1800, 1000)}

TITLE = "Fuel handling"
PANE = "Files.pane"
HERE = PANE + ".here"


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _at(rig, key, value, top=HERE):
    at = rig.wait_for(lambda: rig.spot(key, value, top=top), 5, what=value)
    rect = _rect(rig)
    return (round(rect[0] + at[0]), round(rect[1] + at[1]))


def _open(rig):
    """~/going/deep/er in the left pane, come to from ~/going."""
    d = os.path.join(rig.home, "going")
    os.makedirs(os.path.join(d, "deep", "er"), exist_ok=True)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.settle(1.0)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] // 3, rect[1] + rect[3] * 3 // 4)
    rig.wait_probe(HERE + ".path", d, 5)
    for p in (os.path.join(d, "deep"), os.path.join(d, "deep", "er")):
        rig.probe("%s.go(%s, false, '')" % (HERE, json.dumps(p)))
        rig.wait_probe(HERE + ".model.status", "ready", 5)
    return d


def check_arrows_go_back_and_forward(rig):
    """The two keys at the head: back and forward, each grey with nowhere
    to go, no key for up; a right click on either lists the way there.
    Backspace still goes up."""
    mark = rig.mark()
    d = _open(rig)
    try:
        assert rig.probe("root.find(%s, 'glyph', 'arrow_upward') === null" % HERE), "a key goes up still"
        ahead = "root.find(%s, 'objectName', 'filesForward')" % HERE
        assert rig.probe(ahead + ".glyph") == "arrow_forward"
        assert rig.probe(ahead + ".enabled") is False, "forward can be pressed with nowhere to go"
        rig.click(*_at(rig, "objectName", "filesBack"))
        rig.wait_probe(HERE + ".path", d + "/deep", 5)
        rig.click(*_at(rig, "objectName", "filesBack"))
        rig.wait_probe(HERE + ".path", d, 5)
        rig.click(*_at(rig, "objectName", "filesForward"))
        rig.wait_probe(HERE + ".path", d + "/deep", 5)
        rig.click(*_at(rig, "objectName", "filesBack"))
        rig.wait_probe(HERE + ".path", d, 5)
        # the way ahead as a menu, both folders in it: the second is two on
        x, y = _at(rig, "objectName", "filesForward")
        rig.click(x, y, button="right")
        rig.wait_probe(PANE + ".menu.visible", True, 3)
        rows = "[0, 1].map(i => %s.menu.itemAt(i)?.text ?? '')" % PANE
        assert rig.probe(rows) == ["~/going/deep", "~/going/deep/er"], rig.probe(rows)
        rig.key("Down", "Down", "Return")
        rig.wait_probe(HERE + ".path", d + "/deep/er", 5)
        # from the keys up is as it was
        rig.settle(0.3)
        rig.key("BackSpace")
        rig.wait_probe(HERE + ".path", d + "/deep", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")


def check_tab_completes_the_path_typed(rig):
    """Ctrl+L and a path: Tab puts in the folders that begin with what is
    typed, one after another, and Enter goes to the one that is there."""
    mark = rig.mark()
    d = _open(rig)
    try:
        for name in ("tab-one", "tab-two"):
            os.makedirs(os.path.join(d, name), exist_ok=True)
        # (in one run: between two the window has no keyboard, and the field
        # goes as it loses the focus)
        rig._wtype(["-M", "ctrl", "-s", "25", "-k", "l", "-s", "25", "-m", "ctrl", "-s", "300", "-d", "30", "~/going/ta", "-k", "Tab", "-s", "800", "-k", "Tab", "-s", "300", "-k", "Return"])
        rig.wait_probe(HERE + ".path", d + "/tab-two", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")


def _fingers(rig, *moves, lift=True):
    """Two fingers on the touchpad, by (right, down) pixels in turn, and
    lifted: what the compositor sends for them. (With the scrolling not
    turned round, as in a rig, the fingers' way is the axis's.)"""
    p = rig.pointer
    for right, down in moves:
        p._send(p.dev, 5, struct.pack("<I", 1))
        for axis, by in ((1, right), (0, down)):
            if by:
                p._send(p.dev, 3, struct.pack("<IIi", p._ms(), axis, int(by * 256)))
        p._frame()
        time.sleep(0.02)
    if lift:
        p._send(p.dev, 5, struct.pack("<I", 1))
        for axis in (0, 1):
            p._send(p.dev, 6, struct.pack("<II", p._ms(), axis))
        p._frame()
    time.sleep(0.25)


def check_two_fingers_go_back_and_forward(rig):
    """Right goes back, left forward, one step however long the swipe; it
    goes as the fingers lift, with a sign out until then; too short, taken
    back, up and down with a wander, or a mouse's own sideways wheel, it is
    none; a view that scrolls sideways keeps it; and files.swipe is its
    switch."""
    mark = rig.mark()
    d = _open(rig)
    sign = "root.find(%s, 'objectName', 'filesSwipe') !== null" % HERE
    path = HERE + ".path"
    deep, deeper = d + "/deep", d + "/deep/er"
    try:
        # (rows enough to scroll, where the fingers are)
        for i in range(80):
            open(os.path.join(deeper, "f%02d" % i), "w").close()
        rig.wait_probe(HERE + ".model.count", 80, 8)
        rect = _rect(rig)
        rig.move(rect[0] + rect[2] * 2 // 5, rect[1] + rect[3] // 2)

        def stays(what):
            rig.settle(0.3)
            assert rig.probe(path) == deeper, "%s went to %s" % (what, rig.probe(path))
            assert rig.probe(sign) is False, "%s left the sign out" % what

        _fingers(rig, *[(10, 0)] * 5)
        stays("a short swipe")
        _fingers(rig, *([(12, 0)] * 12 + [(-12, 0)] * 10))
        stays("a swipe taken back")
        top = rig.probe(HERE + ".view.contentY")
        _fingers(rig, *[(6, 14)] * 25)
        stays("a scroll down that wanders right")
        assert rig.probe(HERE + ".view.contentY") > top + 100, "the wandering scroll did not move the list"
        _fingers(rig, *([(0, 12)] * 3 + [(20, 0)] * 12))
        stays("a scroll down that turns right")
        rig.wheel(-6, horizontal=True)
        stays("a mouse's sideways wheel")
        wide = HERE + ".view.contentWidth"
        rig.probe("%s = %s.view.width * 3" % (wide, HERE))
        _fingers(rig, *[(-12, 0)] * 12)
        _fingers(rig, *[(12, 0)] * 12)
        stays("a swipe over a view that scrolls sideways")
        rig.probe("%s = %s.view.width" % (wide, HERE))
        rig.probe("%s.view.contentX = 0" % HERE)

        # the real one: the sign while the fingers are down, then one step
        _fingers(rig, *[(12, 1)] * 12, lift=False)
        assert rig.probe(sign) is True, "no sign that it is about to go"
        assert rig.probe(path) == deeper, "it went before the fingers lifted"
        _fingers(rig)
        rig.wait_probe(path, deep, 5)
        assert rig.probe(sign) is False
        _fingers(rig, *[(-12, 0)] * 12)
        rig.wait_probe(path, deeper, 5)
        # a long one is one step
        _fingers(rig, *[(20, 0)] * 40)
        rig.wait_probe(path, deep, 5)
        rig.settle(0.4)
        assert rig.probe(path) == deep, "a long swipe went %s" % rig.probe(path)
        # nowhere on: nothing, and no fault
        _fingers(rig, *[(-20, 0)] * 10)
        rig.wait_probe(path, deeper, 5)
        _fingers(rig, *[(-20, 0)] * 10)
        stays("a swipe with nowhere on")
        rig.probe("Config.files.swipe = false")
        _fingers(rig, *[(20, 0)] * 10)
        stays("a swipe switched off")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.files.swipe = true")
        rig.ipc("files", "close")


def check_swipe_sign_is_seen_in_a_magnified_window(rig):
    """The window magnified by a pinch, wherever its picture is moved to:
    the sign of a swipe, back or forward, stands wholly in what is seen."""
    mark = rig.mark()
    d = _open(rig)
    win = "Zoom.open['files']"
    sign = "root.find(%s, 'objectName', 'filesSwipe')" % HERE
    try:
        rect = _rect(rig)
        rig.probe("%s.goBack()" % HERE)
        rig.wait_probe(HERE + ".path", d + "/deep", 5)
        rig.probe("(w => { w.lens.by(2, Qt.point(0, 0)); return true; })(%s)" % win)
        size = rig.probe("[%s.lens.width, %s.lens.height]" % (win, win))
        for right in (12, -12):
            for down in (0, 0.5, 1):
                # (at the edge the fingers pull from, or it is the picture
                # they move; at the right one only the end of the left
                # directory is seen, and the pointer has to be on that)
                rig.move(rect[0] + (80 if right > 0 else rect[2] // 2), rect[1] + rect[3] // 2)
                rig.probe("(l => { l.move(%s, l.height * %s); return true; })(%s.lens)" % ("1e6" if right > 0 else "0", down, win))
                rig.settle(0.2)
                _fingers(rig, *[(right, 0)] * 12, lift=False)
                at = rig.probe("(s => { if (!s) return null; const r = s.mapToItem(null, 0, 0, s.width, s.height); return [r.x, r.y, r.x + r.width, r.y + r.height]; })(%s)" % sign)
                _fingers(rig, *[(-right, 0)] * 11)
                assert at, "no sign of the swipe (%d) at %s" % (right, down)
                assert at[0] >= 0 and at[1] >= 0 and at[2] <= size[0] and at[3] <= size[1], "the sign is out of view (%d, %s): %r in %r" % (right, down, at, size)
        assert rig.probe(HERE + ".path") == d + "/deep"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("%s?.lens.reset()" % win)
        rig.ipc("files", "close")


def check_picker_goes_back_by_two_fingers(rig):
    """The file picker's directory has the same two swipes, and the arrows."""
    mark = rig.mark()
    d = picker.folder(rig)
    asker = picker.Asker(rig)
    asker.ask(caller="rig-swipe", folder=d)
    path = picker.PANE + ".path"
    rig.click(*picker.row(rig, os.path.join(d, "sub")))
    rig.key("Return")
    rig.wait_probe(path, os.path.join(d, "sub"), 5)
    rect = picker.rects(rig)[0]
    rig.move(rect[0] + rect[2] * 3 // 5, rect[1] + rect[3] // 2)
    _fingers(rig, *[(12, 1)] * 12)
    rig.wait_probe(path, d, 5)
    _fingers(rig, *[(-12, 0)] * 12)
    rig.wait_probe(path, os.path.join(d, "sub"), 5)
    picker.press(rig, "pickerCancel")
    asker.answer(1)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
