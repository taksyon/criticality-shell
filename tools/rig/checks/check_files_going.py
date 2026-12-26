# tools/rig/checks/check_files_going.py
"""Going back and forward in the file manager: the two arrow keys at the
head of a directory (none for up: the crumbs and Backspace do that)."""

import json
import os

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
