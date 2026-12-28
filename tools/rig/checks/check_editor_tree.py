# tools/rig/checks/check_editor_tree.py
"""The editor's file tree (modules/editor/FileTree.qml): the key at its head
that collapses every open folder at once, and its menu."""

import json
import os

RIG = {"group": "editor-tree", "timeout": 120, "config": {"editor": {"restore": False}, "files": {"folders": "shell"}}}

PANE = "Procedures.pane"
TREE = "root.find(%s, 'objectName', 'editorTree')" % PANE
KEY = "root.find(%s, 'objectName', 'treeFoldAll')" % TREE


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None
    return rig.wait_for(read, 10, what="the editor's window")


def _press(rig):
    rect, at = _rect(rig), rig.spot("objectName", "treeFoldAll", top=PANE)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def _names(rig):
    return rig.probe(TREE + ".rows.map(r => r.name)")


def check_one_key_collapses_every_folder(rig):
    """With folders open inside folders, the key beside UP shuts them all:
    only what is in the project folder itself is left, the keys go to the
    folder their file was in, scrolled into view, and a folder opened again
    has the ones in it shut. It can't be pressed with nothing open, and
    Vim's zM does the same."""
    mark = rig.mark()
    proj = os.path.join(rig.home, "tree")
    deep = os.path.join(proj, "alpha", "inner", "deep")
    for d in (deep, os.path.join(proj, "beta", "more")):
        os.makedirs(d, exist_ok=True)
    for f in [os.path.join(deep, "f%02d.txt" % i) for i in range(60)] + [os.path.join(proj, "beta", "more", "b.txt"), os.path.join(proj, "zeta.txt")]:
        with open(f, "w") as out:
            out.write("x\n")
    top = ["alpha", "beta", "zeta.txt"]
    opened = [os.path.join(proj, "beta"), os.path.join(proj, "beta", "more"), os.path.join(proj, "alpha"), os.path.join(proj, "alpha", "inner"), deep]
    last = os.path.join(deep, "f59.txt")

    def spread():
        rig.probe("(t => { t.expanded = %s.reduce((all, d) => { all[d] = true; return all; }, {}); return true; })(%s)" % (opened, TREE))
        rig.wait_probe(TREE + ".rows.length", 3 + 2 + 1 + 60 + 1, 10)
        rig.probe("(%s.reveal('%s'), true)" % (TREE, last))
        rig.wait_probe(TREE + ".currentPath", last, 5)

    def shut(how):
        rig.wait_for(lambda: _names(rig) == top, 5, what="every folder shut by " + how)
        rig.wait_probe(TREE + ".currentPath", os.path.join(proj, "alpha"), 5)
        assert rig.probe(TREE + ".expanded") == {}
        rig.wait_probe(KEY + ".enabled", False, 5)

    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        rig.wait_for(lambda: _names(rig) == top, 10, what="the project's rows")
        rig.settle(1)
        rect = _rect(rig)
        # (sway gives the window the clicks after the first)
        rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
        assert rig.probe(KEY + ".enabled") is False, "the key is live with nothing open"
        spread()
        rig.wait_probe(KEY + ".enabled", True, 5)
        rig.settle(0.3)
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("tree-open")
        _press(rig)
        shut("the key")
        assert rig.probe(TREE + ".listFocus") is True, "the tree has not got the keys"
        row = rig.wait_for(lambda: rig.spot("text", "alpha", top=TREE), 5, what="the folder's row in view")
        assert row[1] < rect[3] / 2, row
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.move(5, 5)
            rig.settle(0.3)
            rig.shot("tree-shut")
        # opened again, what is in it is shut
        rig.key("Right")
        rig.wait_for(lambda: _names(rig) == ["alpha", "inner", "beta", "zeta.txt"], 5, what="alpha open, inner shut")
        spread()
        rig.probe("(%s.vimRun('foldAll', 1, false), true)" % TREE)
        shut("zM")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


MENU = TREE + ".menu"


def _click(rig, at, **kw):
    rect = _rect(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]), **kw)


def _row(rig, name):
    return rig.wait_for(lambda: rig.spot("text", name, top=TREE), 5, what="the row " + name)


def _up(rig):
    return rig.probe(MENU + ".visible")


def _menu_on(rig, name):
    """A right click on that row (None: under the rows): the menu is up."""
    if name:
        _click(rig, _row(rig, name), button="right")
    else:
        at = rig.probe("(t => { const p = t.mapToItem(null, t.width / 2, t.height * 0.7); return [p.x, p.y]; })(%s)" % TREE)
        _click(rig, at, button="right")
    rig.wait_for(lambda: _up(rig), 3, what="the menu on " + str(name))
    # (popup() sets it down, then sizes it: read it once it rests)
    rig.settle(0.2)


def _acts(rig):
    """The menu's rows that can be taken, by their words."""
    return rig.probe("(m => { const out = []; for (let i = 0; i < m.count; i++) { const it = m.itemAt(i); if (it?.action && it.enabled) out.push(it.text); } return out; })(%s)" % MENU)


def _take(rig, text):
    at = rig.probe(
        "(m => { for (let i = 0; i < m.count; i++) { const it = m.itemAt(i); if (it && it.text === %s) return root.spot(it); } return null; })(%s)" % (json.dumps(text), MENU)
    )
    assert at, "no row %r in the menu" % text
    _click(rig, at)
    rig.wait_for(lambda: not _up(rig), 3, what="the menu gone after " + text)


def _clipboard(rig):
    return rig.probe("Quickshell.clipboardText")


def check_a_right_click_brings_the_menu(rig):
    """A right click on a file, a folder and the empty part under them: what
    can't be done there is dimmed, and each row does what its key does. The
    keys are in the name asked for after Rename, in the tree after a copy.
    The Menu key brings it at the keys' row."""
    mark = rig.mark()
    proj = os.path.join(rig.home, "menu")
    os.makedirs(os.path.join(proj, "sub", "in"), exist_ok=True)
    for f in ("one.txt", "two.txt", "sub/three.txt", "sub/four.txt"):
        with open(os.path.join(proj, f), "w") as out:
            out.write(f + "\n")
    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
        rig.wait_for(lambda: _names(rig) == ["sub", "one.txt", "two.txt"], 10, what="the project's rows")
        rig.settle(1)
        rect = _rect(rig)
        rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)

        # a file: opened, then another to its side
        _menu_on(rig, "one.txt")
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.shot("tree-menu")
        acts = _acts(rig)
        assert "Rename" in acts and "Open to the side" in acts and "Make it the project folder" not in acts and "Paste" not in acts, acts
        assert rig.probe(TREE + ".currentPath") == proj + "/one.txt", "the keys' row did not go to the click"
        _take(rig, "Open")
        rig.wait_probe(PANE + ".buffer?.path ?? ''", proj + "/one.txt", 5)
        _menu_on(rig, "two.txt")
        _take(rig, "Open to the side")
        rig.wait_probe(PANE + ".splitShown", True, 5)
        assert rig.probe("[%s.buffer.path, %s.twin.path]" % (PANE, PANE)) == [proj + "/two.txt", proj + "/one.txt"]
        rig.probe("(%s.unsplit(), true)" % PANE)

        # a folder: opened, copied into, a new file in it
        _menu_on(rig, "sub")
        assert "Open to the side" not in _acts(rig), _acts(rig)
        _take(rig, "Open the folder")
        rig.wait_for(lambda: _names(rig) == ["sub", "in", "four.txt", "three.txt", "one.txt", "two.txt"], 5, what="the folder open")
        rig.wait_probe(TREE + ".listFocus", True, 3)
        _menu_on(rig, "three.txt")
        _take(rig, "Copy the relative path")
        rig.wait_for(lambda: _clipboard(rig) == "sub/three.txt", 3, what="the relative path copied")
        _menu_on(rig, "three.txt")
        _take(rig, "Copy the path")
        rig.wait_for(lambda: _clipboard(rig) == proj + "/sub/three.txt", 3, what="the path copied")
        _menu_on(rig, "one.txt")
        _take(rig, "Copy")
        rig.wait_probe("Files.clip.paths", [proj + "/one.txt"], 3)
        _menu_on(rig, "in")
        _take(rig, "Paste")
        rig.wait_for(lambda: os.path.exists(proj + "/sub/in/one.txt"), 5, what="the copy in the folder")

        # the name asked for has the keys
        _menu_on(rig, "four.txt")
        _take(rig, "Rename")
        rig.wait_probe(PANE + ".asking", "rename", 3)
        rig.settle(0.3)
        rig.type("five", enter=True)
        rig.wait_for(lambda: os.path.exists(proj + "/sub/five.txt"), 5, what="four.txt renamed")
        _menu_on(rig, "sub")
        _take(rig, "New file")
        rig.wait_probe(PANE + ".askPaths", [proj + "/sub"], 3)
        rig.key_until("Escape", lambda: rig.probe(PANE + ".asking") == "", 3, what="the question put away")

        # two picked: a right click on one of them is for both, on another for that
        rig.wait_for(lambda: "five.txt" in _names(rig), 5, what="the new name's row")
        rig.probe("(t => { t.chosen = {[%s]: true, [%s]: true}; return true; })(%s)" % (json.dumps(proj + "/one.txt"), json.dumps(proj + "/two.txt"), TREE))
        _menu_on(rig, "two.txt")
        acts = _acts(rig)
        assert "Open the files" in acts and "Rename" not in acts, acts
        _take(rig, "Copy the relative paths")
        rig.wait_for(lambda: _clipboard(rig) == "one.txt\ntwo.txt", 3, what="both paths copied")
        _menu_on(rig, "five.txt")
        assert rig.probe(MENU + ".paths") == [proj + "/sub/five.txt"]
        _take(rig, "Move to the trash")
        rig.wait_for(lambda: not os.path.exists(proj + "/sub/five.txt"), 5, what="five.txt in the trash")

        # under the rows: the project folder
        _menu_on(rig, None)
        acts = _acts(rig)
        assert "New folder" in acts and "Rename" not in acts and "Cut" not in acts and "Open" not in acts, acts
        rig.key_until("Escape", lambda: not _up(rig), 3, what="the menu gone at Escape")
        assert rig.probe("Procedures.windowOpen"), "Escape closed the editor"

        # by the keys, which the menu gave back to the tree
        rig.key_until("Menu", lambda: _up(rig), 3, what="the menu at the Menu key")
        rig.key_until("Escape", lambda: not _up(rig), 3, what="the menu gone")
        _menu_on(rig, "one.txt")
        _take(rig, "Show in the file manager")
        rig.wait_probe("Files.windowOpen", True, 5)
        rig.wait_probe("Files.pane?.here.path", proj, 5)
        rig.ipc("files", "close")
        rig.wait_for(lambda: len([w for w in rig.windows() if w["title"] != "Procedures"]) == 0, 5, what="Fuel handling gone")
        rig.settle(0.5)
        _menu_on(rig, "sub")
        _take(rig, "Make it the project folder")
        rig.wait_probe("Procedures.root", proj + "/sub", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Files.clip = {paths: [], cut: false}, %s.asking = '', true)" % PANE)
        rig.ipc("files", "close")
        rig.ipc("editor", "close")
