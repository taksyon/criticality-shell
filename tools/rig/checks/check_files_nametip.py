# tools/rig/checks/check_files_nametip.py
"""Fuel handling's tip of a name cut short (modules/files/FilePane.qml): the
pointer resting on a file's or a folder's name too long for its row (the
list) or its cell (the grid) brings up a tip with the whole name after the
usual wait; a name shown whole brings none. The tip goes as the pointer
leaves, while a button is held on it or a drag is out (and the click
still picks the row), with the menu up, over the rename field and as the
list scrolls. Escape with the tip up is still the pane's."""

import json
import os
import time

RIG = {"group": "files-nametip", "timeout": 120}

PANE = "Files.pane"
HERE = PANE + ".here"
TIP = HERE + ".nameTip"
TITLE = "Fuel handling"
LONG_FILE = "a-file-" + "with-a-name-much-too-long-for-its-row-" * 5 + "end.txt"
LONG_DIR = "a-folder-" + "named-at-far-greater-length-than-a-cell-" * 4 + "end"
SHORT = "short.txt"


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _name_at(rig, name):
    """The screen point of the middle of `name` in the pane the keys are in."""
    at = rig.wait_for(lambda: rig.spot("text", name, top=HERE), 5, what=name)
    rect = _rect(rig)
    return (rect[0] + round(at[0]), rect[1] + round(at[1]))


def _tip(rig):
    return rig.probe("%s.visible ? %s.text : null" % (TIP, TIP))


def _shows_none(rig, what, seconds=1.2):
    """No tip for `seconds`: more than its wait."""
    end = time.time() + seconds
    while time.time() < end:
        assert _tip(rig) is None, "a tip (%r) %s" % (_tip(rig), what)
        time.sleep(0.1)


def _away(rig):
    """The pointer off every row: on the header."""
    rect = _rect(rig)
    rig.move(rect[0] + rect[2] // 2, rect[1] + 8)


def _hover_for_tip(rig, name):
    """Rest the pointer on `name`; the tip comes up after its wait, whole."""
    rig.move(*_name_at(rig, name))
    t0 = time.time()
    assert _tip(rig) is None, "the tip came up at once, with no wait"
    rig.wait_for(lambda: _tip(rig) == name, 4, what="the tip with the whole of " + name)
    assert time.time() - t0 > 0.3, "the tip came up with no wait"


def _open(rig):
    home = rig.probe('Quickshell.env("HOME")')
    d = os.path.join(home, "Documents", "nametip")
    os.makedirs(os.path.join(d, LONG_DIR), exist_ok=True)
    for name in [LONG_FILE, SHORT] + ["z-filler-%02d.txt" % i for i in range(80)]:
        with open(os.path.join(d, name), "w") as f:
            f.write("x\n")
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rig.wait_probe(HERE + ".path", d, 8)
    rig.wait_probe(HERE + ".count", 83, 8)
    rect = _rect(rig)
    # (sway gives the window the clicks after the first: one on its header)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] // 2, rect[1] + 8)
    rig.settle(0.3)
    return d


def check_list_tip_shows_a_cut_name_whole(rig):
    """The list: the long name's tip, none on the short one, gone on
    leaving, while a button is held and while a drag is out, at a press
    (the click still picks the row), Escape with it up still the pane's,
    with the menu up, over the rename field and while the list scrolls."""
    mark = rig.mark()
    d = _open(rig)
    try:
        rig.probe(HERE + ".grid = false")
        rig.wait_probe(HERE + ".grid", False, 3)
        rig.settle(0.3)
        assert rig.probe("root.find(%s, 'text', %r).truncated" % (HERE, LONG_FILE)) is True, "the long name is not cut short in the list"

        _hover_for_tip(rig, LONG_FILE)
        _away(rig)
        rig.wait_for(lambda: _tip(rig) is None, 2, what="the tip gone as the pointer left")

        rig.move(*_name_at(rig, SHORT))
        _shows_none(rig, "on a name shown whole")

        # a button held on the name: gone, and not back while it is down
        # (longer than the wait); pulled on into a drag, still none
        _hover_for_tip(rig, LONG_FILE)
        at = rig.pointer.pos
        rig.pointer.press()
        try:
            rig.wait_for(lambda: _tip(rig) is None, 1, what="the tip gone at the press")
            _shows_none(rig, "with the button held on the name")
            # (along the name: the pointer stays on it, past the threshold)
            rig.pointer.glide(at[0] + 30, at[1], steps=10)
            rig.wait_probe(HERE + ".dragOn", True, 2)
            _shows_none(rig, "with a drag out")
        finally:
            # (let go on its own pane: no drop)
            rig.pointer.release()
        rig.wait_probe(HERE + ".dragOn", False, 2)
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip back after the drag")
        rig.move(*at)

        # a press takes it down, and the click is the row's
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip before the click")
        rig.click()
        rig.wait_probe(HERE + ".currentPath", os.path.join(d, LONG_FILE), 3)
        # (it may come back while the pointer rests there, after its wait)
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip back after the click")

        # Escape with the tip up is the pane's: it ends the pick, and the
        # tip, which it is not for, stays
        rig.probe("%s.setChosen({%s: true, %s: true})" % (HERE, json.dumps(os.path.join(d, LONG_FILE)), json.dumps(os.path.join(d, SHORT))))
        rig.wait_probe(HERE + ".nChosen", 2, 2)
        assert _tip(rig) == LONG_FILE, "the tip went with the pick"
        rig.key_until("Escape", lambda: rig.probe(HERE + ".nChosen") == 0, what="Escape ending the pick with the tip up")
        assert _tip(rig) == LONG_FILE, "Escape took the tip down"

        # over the rename field: none
        # (the field taken out and put away through the pane: this is about
        # the tip, not the key)
        rig.probe(HERE + ".startEdit('rename')")
        rig.wait_probe(HERE + ".editing", "rename", 3)
        rig.wait_for(lambda: _tip(rig) is None, 2, what="the tip gone for the rename field")
        _shows_none(rig, "over the rename field")
        rig.probe(HERE + ".endEdit()")
        rig.wait_probe(HERE + ".editing", "", 3)

        # the menu up: none, by a right click (over the pointer) or from
        # the keys (under the row, the pointer still on the name)
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip back after the rename")
        rig.click(button="right")
        rig.wait_probe("Files.pane.menu.visible", True, 3)
        _shows_none(rig, "with the menu up")
        rig.probe("Files.pane.menu.close()")
        rig.wait_probe("Files.pane.menu.visible", False, 3)
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip back after the menu")
        rig.probe(HERE + ".menuAtCursor()")
        rig.wait_probe("Files.pane.menu.visible", True, 3)
        rig.wait_for(lambda: _tip(rig) is None, 1, what="the tip gone for the menu from the keys")
        _shows_none(rig, "with the menu up from the keys")
        rig.probe("Files.pane.menu.close()")
        rig.wait_probe("Files.pane.menu.visible", False, 3)

        # a scroll: gone at once, even one too short to move the row out
        # from under the pointer (as a coast ends), and on a wheel
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip back after the second menu")
        rig.probe(HERE + ".view.contentY += 4")
        rig.wait_for(lambda: _tip(rig) is None, 1, what="the tip gone as the list moved a little")
        rig.wait_for(lambda: _tip(rig) == LONG_FILE, 4, what="the tip back once the list rested")
        rig.wheel(3)
        rig.wait_for(lambda: _tip(rig) is None, 1, what="the tip gone as the list scrolled")
        assert rig.probe(HERE + ".view.contentY") > 4, "the list did not scroll"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _away(rig)
        rig.ipc("files", "close")


def check_grid_tip_shows_a_cut_name_whole(rig):
    """The grid: a folder's long name, cut at the end of its second line,
    gets the tip with the whole of it; the short name none."""
    mark = rig.mark()
    _open(rig)
    try:
        rig.probe(HERE + ".grid = true")
        rig.wait_probe(HERE + ".grid", True, 3)
        rig.settle(0.3)
        assert rig.probe("root.find(%s, 'text', %r).truncated" % (HERE, LONG_DIR)) is True, "the long name is not cut short in the grid"
        _hover_for_tip(rig, LONG_DIR)
        rig.move(*_name_at(rig, SHORT))
        rig.wait_for(lambda: _tip(rig) is None, 2, what="the tip gone off the long name")
        _shows_none(rig, "on a name shown whole in the grid")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _away(rig)
        rig.probe(HERE + ".grid = false")
        rig.ipc("files", "close")
