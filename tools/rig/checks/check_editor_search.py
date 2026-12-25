# tools/rig/checks/check_editor_search.py
"""The editor's search across the project folder's files (Ctrl+Shift+F):
the left column turns to the search panel, a typed query finds the lines
under the files they are in, Aa and \\b narrow them, and a click on a line
opens its file with the cursor on that line."""

import os

RIG = {"group": "editor-search", "timeout": 120}

PANE = "Procedures.pane"
SEARCH = PANE + ".searchPanel"
BUF = PANE + ".buffer"
FILES = {
    "a.txt": "first line\nthe needle here\n",
    "sub/b.txt": "one\ntwo\nNeedle again\n",
    "c.txt": "needles plural\n",
    "d.txt": "nothing to see\n",
}


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _files(rig):
    return rig.probe("%s.results.map(f => f.rel).sort().join(',')" % SEARCH)


def check_search_the_folder(rig):
    proj = os.path.join(rig.home, "proj")
    for rel, text in FILES.items():
        path = os.path.join(proj, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", proj)
        rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
        rig.probe("Procedures.root = %r" % proj)
        rect = _rect(rig)
        rig.settle(1.0)
        # (sway gives the window the clicks after the first)
        rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
        rig.settle(0.3)
        rig.key("ctrl+shift+f")
        rig.wait_probe(PANE + ".side", "search", 3)
        rig.wait_probe(SEARCH + ".visible", True, 3)
        rig.settle(0.3)
        rig.type("needle")
        rig.wait_for(lambda: _files(rig) == "a.txt,c.txt,sub/b.txt", 8, what="three files found")
        assert rig.probe(SEARCH + ".hitCount") == 3
        rig.probe(SEARCH + ".word = true")
        rig.wait_for(lambda: _files(rig) == "a.txt,sub/b.txt", 8, what="whole words: two files")
        rig.probe(SEARCH + ".caseSensitive = true")
        rig.wait_for(lambda: _files(rig) == "a.txt", 8, what="case: one file")
        rig.probe(SEARCH + ".caseSensitive = false")
        rig.wait_for(lambda: _files(rig) == "a.txt,sub/b.txt", 8, what="two files again")

        # a click on b.txt's line opens it there
        i = rig.probe("%s.rows.findIndex(r => !r.file && r.path.endsWith('sub/b.txt'))" % SEARCH)
        assert i >= 0
        at = rig.wait_for(
            lambda: rig.probe(
                "(function() { const l = root.find(%s, 'objectName', 'editorSearchList'); l.positionViewAtIndex(%d, 0); const it = l.itemAtIndex(%d); return it ? root.spot(it) : null; })()"
                % (SEARCH, i, i)
            ),
            3,
            what="the line's row",
        )
        rig.click(rect[0] + round(at[0]), rect[1] + round(at[1]))
        rig.wait_probe("(%s?.path ?? '').endsWith('sub/b.txt')" % BUF, True, 5)
        rig.wait_probe("%s.doc.lineColumn(%s.edit.cursorPosition).line" % (BUF, BUF), 2, 5)

        # Ctrl+Shift+E: the tree back
        rig.key("ctrl+shift+e")
        rig.wait_probe(PANE + ".side", "tree", 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
