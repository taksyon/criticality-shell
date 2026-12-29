# tools/rig/checks/check_editor_search.py
"""The editor's search across the project folder's files (Ctrl+Shift+F):
the left column turns to the search panel, a typed query finds the lines
under the files they are in, Aa and \\b narrow them, and a click on a line
opens its file with the cursor on the match (behind tabs too). Down and
Enter in the query open a line, Escape gives the keys to the text, a
folded file stays the row picked, and Ctrl+O brings the tree back. Aa,
.* and \\b, there and in the find bar: a click throws each, and no other."""

import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from rig import in_rig  # noqa: E402

RIG = {"group": "editor-search", "timeout": 120}

PANE = "Procedures.pane"
SEARCH = PANE + ".searchPanel"
BUF = PANE + ".buffer"
LIST = "root.find(%s, 'objectName', 'editorSearchList')" % SEARCH
FILES = {
    "a.txt": "first line\nthe needle here\n",
    "sub/b.txt": "one\ntwo\nNeedle again\n",
    "c.txt": "needles plural\n",
    "d.txt": "nothing to see\n",
    # (behind two tabs: the cursor's column is counted in the file's text)
    "t.go": "package t\n\n\t\tvar needle = 1\n",
}


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _row(rig, rect, test):
    """The screen point of the first row that `test` (JavaScript over a
    row r) holds for, scrolled to."""

    def read():
        at = rig.probe(
            "(function() { const l = %s; const i = %s.rows.findIndex(r => %s); if (i < 0) return null; l.positionViewAtIndex(i, 0); const it = l.itemAtIndex(i); return it ? root.spot(it) : null; })()"
            % (LIST, SEARCH, test)
        )
        return (rect[0] + round(at[0]), rect[1] + round(at[1])) if at else None

    return rig.wait_for(read, 3, what="the row where " + test)


def _searchers(rig, d):
    """This rig's processes working in folder d: the search under way."""
    found = []
    for name in os.listdir("/proc"):
        try:
            if name.isdigit() and os.readlink("/proc/%s/cwd" % name) == d and in_rig(int(name), rig.run_dir):
                with open("/proc/%s/cmdline" % name, "rb") as f:
                    argv = f.read().split(b"\0")
                # (the search's shell, and the tools of its pipe)
                if b"search" in argv[:4] or os.path.basename(argv[0]) in (b"rg", b"grep", b"cut", b"head"):
                    found.append((int(name), argv[0].decode(errors="replace")))
        except OSError:
            pass
    return found


def _files(rig):
    return rig.probe("%s.results.map(f => f.rel).sort().join(',')" % SEARCH)


def check_search_the_folder(rig):
    proj = os.path.join(rig.home, "proj")
    for rel, text in FILES.items():
        path = os.path.join(proj, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)
    # a file that cannot be read: the tool says so, which is no fault of
    # the query's
    locked = os.path.join(proj, "locked.txt")
    with open(locked, "w") as f:
        f.write("needle behind a lock\n")
    os.chmod(locked, 0)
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
        rig.key_until("ctrl+shift+f", lambda: rig.probe(PANE + ".side") == "search", 3, what="the search out")
        rig.wait_probe(SEARCH + ".visible", True, 3)
        rig.settle(0.3)
        rig.type("needle")
        rig.wait_for(lambda: _files(rig) == "a.txt,c.txt,sub/b.txt,t.go", 8, what="four files found")
        assert rig.probe(SEARCH + ".hitCount") == 4
        rig.probe(SEARCH + ".word = true")
        rig.wait_for(lambda: _files(rig) == "a.txt,sub/b.txt,t.go", 8, what="whole words: three files")
        rig.probe(SEARCH + ".caseSensitive = true")
        rig.wait_for(lambda: _files(rig) == "a.txt,t.go", 8, what="case: two files")
        rig.probe(SEARCH + ".caseSensitive = false")
        rig.wait_for(lambda: _files(rig) == "a.txt,sub/b.txt,t.go", 8, what="three files again")

        # a click on b.txt's line opens it there
        rig.click(*_row(rig, rect, "!r.file && r.path.endsWith('sub/b.txt')"))
        rig.wait_probe("(%s?.path ?? '').endsWith('sub/b.txt')" % BUF, True, 5)
        rig.wait_probe("%s.doc.lineColumn(%s.edit.cursorPosition).line" % (BUF, BUF), 2, 5)

        # and on t.go's, with the cursor on the match behind its two tabs
        rig.click(*_row(rig, rect, "!r.file && r.path.endsWith('t.go')"))
        rig.wait_probe("(%s?.path ?? '').endsWith('t.go')" % BUF, True, 5)
        rig.wait_probe("%s.doc.lineColumn(%s.edit.cursorPosition).line" % (BUF, BUF), 2, 5)
        rig.wait_probe("%s.doc.lineColumn(%s.edit.cursorPosition).column" % (BUF, BUF), 6, 5)

        # a click on a file folds it: its row is the one picked, not the first
        i = rig.probe("%s.rows.findIndex(r => r.file && r.path.endsWith('t.go'))" % SEARCH)
        assert i > 0, "t.go should not be the first file: %r" % i
        n = rig.probe(SEARCH + ".rows.length")
        rig.click(*_row(rig, rect, "r.file && r.path.endsWith('t.go')"))
        rig.wait_probe(SEARCH + ".rows.length", n - 1, 3)
        rig.wait_probe(LIST + ".currentIndex", i, 3)
        rig.click(*_row(rig, rect, "r.file && r.path.endsWith('t.go')"))
        rig.wait_probe(SEARCH + ".rows.length", n, 3)

        # the query's keys: Down twice is the first file's first line, Enter
        # opens it, Escape gives the keys to the text
        rig.key_until("ctrl+shift+f", lambda: rig.probe(SEARCH + ".busy") is False and rig.probe(LIST + ".currentIndex") == -1, 3, what="the search again")
        rig.settle(0.3)
        first = rig.probe(SEARCH + ".rows[1].path")
        rig.key("Down")
        rig.key("Down")
        rig.wait_probe(LIST + ".currentIndex", 1, 3)
        rig.key("Return")
        rig.wait_probe(BUF + ".path", first, 5)
        rig.key_until("ctrl+shift+f", lambda: rig.probe(SEARCH + ".busy") is False and rig.probe(LIST + ".currentIndex") == -1, 3, what="the search once more")
        rig.settle(0.3)
        rig.key("Escape")
        rig.settle(0.3)
        rig.type("zq")
        rig.wait_probe("%s.edit.text.indexOf('zq') >= 0" % BUF, True, 3)
        assert rig.probe("Procedures.windowOpen"), "Escape closed the editor"
        assert rig.probe(PANE + ".side") == "search", "Escape put the search away"
        assert rig.probe(SEARCH + ".query") == "needle", rig.probe(SEARCH + ".query")

        # nothing found, beside a file that cannot be read: NO MATCHES, not
        # the tool's complaint about the file
        # (a row picked by hand: the search, made again, picks none)
        rig.probe(LIST + ".currentIndex = 0")
        rig.key_until("ctrl+shift+f", lambda: rig.probe(SEARCH + ".busy") is False and rig.probe(LIST + ".currentIndex") == -1, 3, what="the search a last time")
        rig.settle(0.3)
        rig.type("nowhere-at-all")
        rig.wait_for(lambda: rig.probe(SEARCH + ".query") == "nowhere-at-all" and _files(rig) == "" and rig.probe(SEARCH + ".busy") is False, 8, what="nothing found")
        assert rig.probe(SEARCH + ".error") == "", rig.probe(SEARCH + ".error")

        # the panel put away and back: what was found stays, and is not
        # searched again
        rig.probe(SEARCH + ".open('needle')")
        rig.wait_for(lambda: _files(rig) == "a.txt,sub/b.txt,t.go" and rig.probe(SEARCH + ".busy") is False, 8, what="three files once more")
        rig.probe(PANE + ".side = 'tree'")
        rig.wait_probe(SEARCH + ".visible", False, 3)
        assert _files(rig) == "a.txt,sub/b.txt,t.go", _files(rig)
        rig.probe(PANE + ".side = 'search'")
        rig.wait_probe(SEARCH + ".visible", True, 3)
        rig.settle(0.5)
        assert rig.probe(SEARCH + ".busy") is False and _files(rig) == "a.txt,sub/b.txt,t.go", _files(rig)
        # a long search (grep, without case, over forty lines of 50 MB
        # that are not ASCII: many seconds) put away under way: its
        # processes go, and it is made again once the panel is back
        big = os.path.join(proj, "big")
        os.makedirs(big)
        with open(os.path.join(big, "0.txt"), "w") as f:
            f.write("\u00e9" * 25000000 + "\n")
        for i in range(1, 40):
            os.link(os.path.join(big, "0.txt"), os.path.join(big, "%d.txt" % i))
        rig.probe(SEARCH + ".engine.ripgrep = false")
        rig.probe(SEARCH + ".open('nowhere-zz')")
        rig.wait_for(lambda: _searchers(rig, proj), 5, interval=0.05, what="the long search under way")
        time.sleep(0.5)
        assert rig.probe(SEARCH + ".busy") is True
        rig.probe(PANE + ".side = 'tree'")
        rig.wait_for(lambda: not _searchers(rig, proj), 5, what="the search stopped while away")
        rig.probe(SEARCH + ".engine.ripgrep = true")
        rig.probe(PANE + ".side = 'search'")
        rig.wait_for(lambda: rig.probe(SEARCH + ".busy") is False and _files(rig) == "", 30, what="the search made again")
        for i in range(40):
            os.unlink(os.path.join(big, "%d.txt" % i))
        os.rmdir(big)

        # Ctrl+O is the tree with the keys: it comes in place of the search
        rig.key_until("ctrl+o", lambda: rig.probe(PANE + ".side") == "tree", 3, what="the tree at Ctrl+O")
        rig.wait_probe(PANE + ".fileTree.visible", True, 3)

        # Ctrl+Shift+E: the tree back
        rig.key_until("ctrl+shift+f", lambda: rig.probe(PANE + ".side") == "search", 3, what="the search out again")
        rig.key_until("ctrl+shift+e", lambda: rig.probe(PANE + ".side") == "tree", 3, what="the tree back")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        # (zq was typed into the file shown: saved, the editor closes unasked)
        rig.probe("Procedures.pane?.buffer?.doc.save()")
        rig.ipc("editor", "close")


def _throw(rig, rect, top, tip, prop):
    """One of a search's keys clicked: what it stands for, before and after."""
    key = "root.find(%s, 'tip', %r)" % (top, tip)
    states = "[%s].concat(%s.on)" % (", ".join("%s.%s" % (top, p) for p in ("caseSensitive", "regex", "word")), key)
    was = rig.probe(states)
    at = rig.at_rest(lambda: rig.probe("root.spot(%s)" % key), what=tip)
    rig.click(rect[0] + round(at[0]), rect[1] + round(at[1]))
    rig.wait_probe("%s.%s" % (top, prop), not was[-1], 3)
    now = rig.probe(states)
    assert now[-1] is (not was[-1]), "%s was thrown and its key is not lit by it" % tip
    assert sum(a != b for a, b in zip(was[:-1], now[:-1])) == 1, "%s threw another key too: %s, then %s" % (tip, was, now)


def check_the_keys_of_both_searches(rig):
    """Aa, .* and \\b in the find bar and in the search panel: a click
    throws the one clicked and lights it, a second one takes it back."""
    path = os.path.join(rig.home, "keys", "k.txt")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write("Rod rod\n")
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", path)
        rig.wait_probe("(%s?.path ?? '').endsWith('k.txt') && Procedures.windowOpen" % BUF, True, 8)
        rig.settle(1.0)
        rect = rig.at_rest(lambda: _rect(rig), 10, what="the editor's window")
        rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
        rig.settle(0.3)
        for keys, top, up in (("ctrl+f", PANE + ".finder", PANE + ".finder.mode === 'find'"), ("ctrl+shift+f", SEARCH, PANE + ".side === 'search'")):
            rig.key_until(keys, lambda: rig.probe(up), 3, what="the search out")
            rig.settle(0.5)
            for tip, prop in (("Match case", "caseSensitive"), ("Regular expression", "regex"), ("Whole words", "word")):
                _throw(rig, rect, top, tip, prop)
                _throw(rig, rect, top, tip, prop)
            if top != SEARCH:
                rig.probe(top + ".close()")
                rig.settle(0.3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(%s.side = 'tree', 1)" % PANE)
        rig.ipc("editor", "close")
