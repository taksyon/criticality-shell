# tools/rig/checks/check_editor_tree.py
"""The editor's file tree (modules/editor/FileTree.qml): the key at its head
that collapses every open folder at once."""

import os

RIG = {"group": "editor-tree", "timeout": 120, "config": {"editor": {"restore": False}}}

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
