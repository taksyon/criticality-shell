# tools/rig/checks/check_files_search.py
"""Fuel handling's search inside files (Ctrl+Alt+F, modules/files/
FileHits.qml over components/TextSearch.qml): the pane's field searches
the text of the files here and under, the lines are listed under their
files, a click on a line opens the file in the editor on that line, a
search is capped at 500 lines, and Escape ends the search (and its
ripgrep) without closing the window."""

import json
import os

RIG = {"group": "files-search", "timeout": 120}

PANE = "Files.pane"
HERE = PANE + ".here"
HITS = HERE + ".hits"
ENGINE = HITS + ".engine"
BUF = "Procedures.pane.buffer"
TITLE = "Fuel handling"
FILES = {
    "a.txt": "first line\nsecond\nthe needle here\n",
    "sub/b.md": "one\nNeedle again\n",
    "c.txt": "nothing to see\n",
    "many.txt": "".join("hay %d\n" % i for i in range(600)),
}


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _row(rig, test):
    rect = _rect(rig)

    def read():
        at = rig.probe(
            "(function() { const l = %s.list; const i = %s.rows.findIndex(r => %s); if (i < 0) return null; l.positionViewAtIndex(i, 0); const it = l.itemAtIndex(i); return it ? root.spot(it) : null; })()"
            % (HITS, HITS, test)
        )
        return (rect[0] + round(at[0]), rect[1] + round(at[1])) if at else None

    return rig.wait_for(read, 3, what="the row where " + test)


def check_search_inside_files(rig):
    mark = rig.mark()
    home = rig.probe('Quickshell.env("HOME")')
    d = os.path.join(home, "Documents", "inside")
    for rel, text in FILES.items():
        p = os.path.join(d, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w") as f:
            f.write(text)
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rect = _rect(rig)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
    rig.wait_probe(HERE + ".path", d, 5)
    try:
        assert rig.probe(HITS + ".visible") is False
        rig.key_until("ctrl+alt+f", lambda: rig.probe(HERE + ".inside") is True, 3, what="Ctrl+Alt+F to search inside")
        rig.wait_probe(HITS + ".visible", True, 3)
        rig.type("needle")
        rig.wait_for(lambda: rig.probe(ENGINE + ".busy") is False and rig.probe(ENGINE + ".hitCount") == 2, 8, what="two lines found")
        files = rig.probe("%s.results.map(f => f.rel).join(',')" % ENGINE)
        assert files == "a.txt,sub/b.md", files
        # the name filter is not narrowing the list under it
        assert rig.probe(HERE + ".model.filter") == ""

        # a click on a line: the editor, on that line
        rig.click(*_row(rig, "!r.file && r.path.endsWith('sub/b.md')"))
        rig.wait_probe("Procedures.windowOpen", True, 8)
        rig.wait_probe("(%s?.path ?? '').endsWith('sub/b.md')" % BUF, True, 8)
        rig.wait_probe("%s.doc.lineColumn(%s.edit.cursorPosition).line" % (BUF, BUF), 1, 5)
        rig.ipc("editor", "close")
        rig.wait_probe("Procedures.windowOpen", False, 5)

        # the cap
        rig.probe("%s.search = 'hay'" % HERE)
        rig.wait_for(lambda: rig.probe(ENGINE + ".busy") is False and rig.probe(ENGINE + ".hitCount") == 500, 8, what="the search capped")
        assert rig.probe(ENGINE + ".truncated") is True
        assert rig.probe(HITS + ".status").startswith("500+ LINES"), rig.probe(HITS + ".status")

        # Escape (from the list) ends it; the window stays
        rig.click(*_row(rig, "!r.file"))
        rig.wait_probe("Procedures.windowOpen", True, 8)
        rig.ipc("editor", "close")
        rig.wait_probe("Procedures.windowOpen", False, 5)
        rig.probe(HITS + ".focusList()")
        rig.key_until("Escape", lambda: rig.probe(HERE + ".inside") is False, 3, what="Escape to end the search")
        assert rig.probe(ENGINE + ".busy") is False and rig.probe(ENGINE + ".results.length") == 0
        assert rig.probe("Files.windowOpen") is True, "Escape closed the window"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        rig.ipc("files", "close")
