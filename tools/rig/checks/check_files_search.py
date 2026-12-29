# tools/rig/checks/check_files_search.py
"""Fuel handling's search inside files (Ctrl+Alt+F, modules/files/
FileHits.qml over components/TextSearch.qml): the pane's field searches
the text of the files here and under, the lines are listed under their
files, a click on a line opens the file in the editor on that line, a
search is capped at 500 lines, and Escape ends the search (and its
ripgrep) without closing the window. One click on the field of the other
directory is enough to type in it."""

import json
import os
import shutil
import signal
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from rig import in_rig  # noqa: E402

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


def _names(rig):
    return rig.probe("(function() { const p = %s; const out = []; for (let i = 0; i < Math.min(p.count, 20); i++) out.push(p.rowAt(i).name); return out; })()" % HERE)


def check_search_leaves_only_the_matches(rig):
    """Typing in the search field leaves only the names that match, with
    vim's keys (`/`) as without them (typing in the list): the cursor on a
    match, Escape bringing the rest back with the cursor where it was. In
    a folder of 5,000 files the list is there within a third of a second."""
    mark = rig.mark()
    home = rig.probe('Quickshell.env("HOME")')
    few, many = (os.path.join(home, "Documents", n) for n in ("few", "crowd"))
    for d, names in ((few, ["ant.txt", "bee.txt", "beetle.txt", "cat.txt", "wasp-bee.txt"]), (many, ["file %04d.txt" % i for i in range(5000)])):
        os.makedirs(d, exist_ok=True)
        for n in names:
            open(os.path.join(d, n), "w").close()
    rig.ipc("files", "open", few)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    slowest = 0
    try:
        for vim in (False, True):
            rig.probe("Config.files.vimKeys = %s" % ("true" if vim else "false"))
            rig.probe(HERE + ".go(%s, false, '')" % json.dumps(few))
            rig.wait_probe(HERE + ".count", 5, 5)
            rect = _rect(rig)
            rig.settle(0.5)
            rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
            rig.probe(HERE + ".setCurrent(3)")
            if vim:
                rig.key("slash")
                rig.type("bee")
            else:
                rig.type("bee")
            rig.wait_for(lambda: _names(rig) == ["bee.txt", "beetle.txt", "wasp-bee.txt"], 5, what="only the matches (vim %s): %r" % (vim, _names(rig)))
            assert rig.probe(HERE + ".currentPath") == os.path.join(few, "bee.txt"), rig.probe(HERE + ".currentPath")
            # Enter: into the list, still only the matches; the next one
            rig.key("Return")
            rig.key("n" if vim else "Down")
            rig.wait_probe(HERE + ".currentPath", os.path.join(few, "beetle.txt"), 5)
            assert len(_names(rig)) == 3
            rig.key("Escape")
            rig.wait_probe(HERE + ".count", 5, 5)
            assert rig.probe(HERE + ".currentPath") == os.path.join(few, "beetle.txt"), rig.probe(HERE + ".currentPath")
            # nothing by that name says so
            rig.probe(HERE + ".search = 'zebra'")
            rig.wait_probe(HERE + ".count", 0, 5)
            rig.probe(HERE + ".endSearch()")

            rig.probe(HERE + ".go(%s, false, '')" % json.dumps(many))
            rig.wait_probe(HERE + ".count", 5000, 10)
            for text in ("4", "49", "499", ""):
                n = sum(text in "%04d" % i for i in range(5000))
                t = time.monotonic()
                rig.probe("%s.search = %s" % (HERE, json.dumps(text)))
                rig.wait_for(lambda: rig.probe(HERE + ".count") == n, 5, interval=0.005, what="%d names with %r (%r)" % (n, text, rig.probe(HERE + ".count")))
                slowest = max(slowest, time.monotonic() - t)
        assert slowest < 0.33, "%.0f ms" % (slowest * 1000)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.files.vimKeys = false")
        rig.ipc("files", "close")
    return "5,000 files: at most %.0f ms, two probes of the shell included" % (slowest * 1000)


def check_one_click_on_the_search_field(rig):
    """One click on the search field of the directory the keys are not in
    is enough to type there, and back again; so is one on the bare part of
    its path, and a right click on a crumb moves the keys there."""
    mark = rig.mark()
    home = rig.probe('Quickshell.env("HOME")')
    d = os.path.join(home, "Documents", "oneclick")
    for n in ("ant.txt", "bee.txt"):
        os.makedirs(d, exist_ok=True)
        open(os.path.join(d, n), "w").close()
    rig.ipc("files", "open", d)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    try:
        # (read once it is still: sway lists it at first without its title bar)
        rig.settle(1.0)
        rect = _rect(rig)
        rig.probe("%s.panes[1].go(%s, false, '')" % (PANE, json.dumps(d)))
        rig.wait_probe(PANE + ".panes[1].count", 2, 5)
        rig.click(rect[0] + rect[2] // 3, rect[1] + rect[3] * 3 // 4)
        rig.wait_probe(PANE + ".activeSide", 0, 5)

        def at(side, share):
            # (across the pane's bar: 0.9 is in its search field, 0.6 in the
            # bare end of its path)
            x, y, w = rig.probe("(p => { const o = p.mapToItem(null, 0, 0); return [o.x, o.y, p.width]; })(%s.panes[%d])" % (PANE, side))
            y += rig.probe("(b => b.mapToItem(null, 0, b.height / 2).y)(root.find(%s.panes[%d], 'objectName', 'filesBack'))" % (PANE, side)) - y
            return rect[0] + round(x + w * share), rect[1] + round(y)

        for side, text in ((1, "bee"), (0, "ant")):
            rig.click(*at(side, 0.9))
            # (typing alone proves little: typed in the list, letters go to
            # the field too)
            rig.wait_probe("root.find(%s.panes[%d], 'objectName', 'filesSearch').focus" % (PANE, side), True, 3)
            rig.type(text)
            rig.wait_probe(PANE + ".panes[%d].search" % side, text, 3)
            assert rig.probe(PANE + ".activeSide") == side
        rig.probe("%s.panes.forEach(p => p.endSearch())" % PANE)
        rig.click(*at(1, 0.6))
        rig.wait_probe(PANE + ".panes[1].typing", True, 3)
        rig.key("Escape")
        rig.wait_probe(PANE + ".panes[1].typing", False, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")


def _rss(rig):
    """The rig's shell's resident memory, in kB."""
    with open("/proc/%d/status" % rig.shell_pid()) as f:
        return int([line for line in f if line.startswith("VmRSS:")][0].split()[1])


def _searchers(rig, d):
    """The rig's processes working in folder d (the search's shell, its
    tool, cut and head), by pid: only processes of this rig."""
    found = []
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        try:
            if os.readlink("/proc/%s/cwd" % name) == d and in_rig(int(name), rig.run_dir):
                with open("/proc/%s/cmdline" % name, "rb") as f:
                    argv = f.read().split(b"\0")
                # (the search's shell, and the tools of its pipe)
                if b"search" in argv[:4] or os.path.basename(argv[0]) in (b"rg", b"grep", b"cut", b"head"):
                    found.append((int(name), argv[0].decode(errors="replace")))
        except OSError:
            pass
    return found


def check_search_grep_bounded_and_hostile_names(rig):
    """The grep branch (ripgrep set aside) on a file of one 50 MB line: the
    shell keeps answering and the hit shows, cut. A name holding a
    newline and "..", or a colon and a tab, is its own file: no hit for a
    file outside the folder. A search under way when the window shuts
    leaves no process behind, nor one whose shell is killed outright (what
    the window's closing comes to on a busy machine)."""
    mark = rig.mark()
    home = rig.probe('Quickshell.env("HOME")')
    top = os.path.join(home, "Documents", "hostile-top")
    d = os.path.join(top, "tree")
    os.makedirs(os.path.join(d, "a\n.."), exist_ok=True)
    with open(os.path.join(top, "x"), "w") as f:
        f.write("needle outside the folder\n")
    with open(os.path.join(d, "a\n..", "x"), "w") as f:
        f.write("needle in a\n../x\n")
    with open(os.path.join(d, "c:3:\tz.txt"), "w") as f:
        f.write("needle colon\n")
    big = os.path.join(d, "big.txt")
    with open(big, "w") as f:
        f.write("needle" + "\u00e9" * 25000000 + "\n")
    # (five such lines, 250 MB, which the old grep branch read whole)
    for i in range(4):
        os.link(big, os.path.join(d, "big%d.txt" % i))
    try:
        rig.ipc("files", "open", d)
        rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
        rig.wait_probe(HERE + ".path", d, 5)
        rig.probe(ENGINE + ".ripgrep = false")
        rig.probe(HERE + ".startInside()")
        rig.wait_probe(HITS + ".visible", True, 3)
        rss = _rss(rig)
        rig.probe("%s.search = 'needle'" % HERE)
        worst = 0.0
        start = time.time()
        while time.time() - start < 30:
            t = time.time()
            assert rig.probe("1 + 1") == 2
            worst = max(worst, time.time() - t)
            if rig.probe(ENGINE + ".busy") is False and rig.probe(ENGINE + ".hitCount") > 0:
                break
            time.sleep(0.05)
        rss = _rss(rig) - rss
        assert worst < 1.0 and rss < 150000, "the shell stopped answering for %.2f s and grew by %d kB" % (worst, rss)
        text = rig.probe("(%s.results.find(f => f.rel === 'big.txt')?.hits[0].text ?? '')" % ENGINE)
        assert text.startswith("needle\u00e9") and len(text) <= 300, len(text)
        rels = rig.probe("%s.results.map(f => f.rel)" % ENGINE)
        paths = rig.probe("%s.results.map(f => f.path)" % ENGINE)
        assert sorted(rels) == sorted(["a\n../x", "big.txt", "c:3:\tz.txt"] + ["big%d.txt" % i for i in range(4)]), rels
        assert all(p.startswith(d + "/") for p in paths), paths

        # a long search (the five big files), its shell killed
        def reading():
            return [pid for pid, name in _searchers(rig, d) if os.path.basename(name) == "grep"]
        rig.probe("%s.search = 'nowhere-to-be-found'" % HERE)
        rig.wait_for(reading, 5, interval=0.05, what="the search under way")
        for pid, name in _searchers(rig, d):
            if os.path.basename(name) == "bash":
                os.kill(pid, signal.SIGKILL)
        rig.wait_for(lambda: not reading(), 0.6, interval=0.05, what="grep gone with its shell")

        # another, then the window shut
        rig.probe("%s.search = 'nor-here'" % HERE)
        rig.wait_for(lambda: _searchers(rig, d), 5, interval=0.05, what="the search under way")
        rig.ipc("files", "close")
        rig.wait_probe("Files.windowOpen", False, 5)
        rig.wait_for(lambda: not _searchers(rig, d), 5, what="no search left behind: %r" % _searchers(rig, d))
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
        shutil.rmtree(top, ignore_errors=True)
