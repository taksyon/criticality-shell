# tools/rig/checks/check_files_header.py
"""Fuel handling's header, as the editor's: the menu key at
the top left, the key sliding the menu bar out (FILE, EDIT, VIEW, GO,
HELP), a menu dropping down from it, its rows doing what the file
manager's keys do, and the keys back in the pane once it goes (or with
the field a row opens). Escape takes a menu down and leaves the window
up. In a narrow window the title gives way to the bar.
With the terminal docked, the disks show in the room under the places,
the one the folder shown is on read out first. The list's column heads
sort it."""

RIG = {"group": "files-header", "timeout": 120}

PANE = "Files.pane"
BAR = "root.find(%s, 'objectName', 'filesMenuBar')" % PANE
TITLE = "Fuel handling"


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the file manager's window")


def _at(rig, key, value, top=PANE):
    at = rig.wait_for(lambda: rig.spot(key, value, top=top), 5, what=value)
    rect = _rect(rig)
    return (rect[0] + at[0], rect[1] + at[1])


def _open(rig):
    rig.ipc("files", "open", rig.home)
    rig.wait_probe(PANE + " !== null && Files.windowOpen", True, 8)
    rect = _rect(rig)
    # (sway gives the window the clicks after the first: one on a quiet
    # spot of the body)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)
    rig.settle(0.3)


def _menu_shown(rig, i):
    return rig.probe("!!%s?.menuAt(%d)?.visible" % (BAR, i))


def check_menu_key_slides_the_bar_out(rig):
    """The menu bar is in until the menu key is pressed, out after, and in
    again at a second press; the old MENU key is gone, the name gives way
    to the bar and is back after. Idle, the header says nothing at the right."""
    mark = rig.mark()
    _open(rig)
    try:
        assert rig.probe(PANE + ".menuOut") is False
        assert rig.spot("objectName", "filesMenuBar", top=PANE) is None, "the menu bar shows before the key is pressed"
        for gone in ("MENU", "COPY", "CUT", "PASTE", "FOLDER", "TRASH", "TERMINAL"):
            assert rig.probe("root.find(%s, 'text', %r) === null" % (PANE, gone)), "the header still has a %s key" % gone
        assert rig.probe("[root.find(%s, 'text', 'IDLE') === null, root.find(%s, 'objectName', 'paneLamp') === null]" % (PANE, PANE)) == [True, True], "idle, the header says so or lights its lamp"
        rig.click(*_at(rig, "objectName", "filesMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.wait_for(lambda: rig.spot("objectName", "filesMenuBar", top=PANE), 3, what="the menu bar out")
        rig.wait_probe("root.find(%s, 'text', 'FUEL HANDLING') === null" % PANE, True, 3)
        rig.click(*_at(rig, "objectName", "filesMenuKey"))
        rig.wait_probe(PANE + ".menuOut", False, 3)
        rig.wait_probe("root.find(%s, 'text', 'FUEL HANDLING') !== null" % PANE, True, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")


def check_menu_row_takes_and_gives_the_keys_back(rig):
    """A click on VIEW drops its menu; Down and Enter take its first row
    (grid or list), which flips, and the menu goes with the bar; Ctrl+G
    then works in the pane, so the keys came back to it. Escape takes an
    open menu down and leaves the window up."""
    mark = rig.mark()
    _open(rig)
    try:
        here = PANE + ".here"
        rig.click(*_at(rig, "objectName", "filesMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        grid = rig.probe(here + ".grid")
        rig.click(*_at(rig, "text", "View", top=BAR))
        rig.wait_for(lambda: _menu_shown(rig, 2), 3, what="the VIEW menu down")
        rig.key("Down")
        rig.key("Return")
        rig.wait_probe(here + ".grid", not grid, 3)
        rig.wait_probe(PANE + ".menuOut", False, 3)
        assert not _menu_shown(rig, 2)
        rig.settle(0.3)
        rig.key("ctrl+g")
        rig.wait_probe(here + ".grid", grid, 3)

        # every menu has rows, and Escape takes one down, not the window
        rig.click(*_at(rig, "objectName", "filesMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        for i in range(5):
            assert rig.probe("%s.menuAt(%d).title" % (BAR, i)) in ("File", "Edit", "View", "Go", "Help")
        rig.click(*_at(rig, "text", "File", top=BAR))
        rig.wait_for(lambda: _menu_shown(rig, 0), 3, what="the FILE menu down")
        assert rig.probe("%s.menuAt(0).count" % BAR) > 10, "the FILE menu is short"
        rig.key("Escape")
        rig.wait_for(lambda: not _menu_shown(rig, 0), 3, what="the FILE menu gone")
        rig.settle(0.3)
        assert rig.probe("Files.windowOpen") is True, "Escape closed the window"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("%s?.dismissAll()" % BAR)
        rig.ipc("files", "close")


def check_clicked_row_keeps_its_field(rig):
    """FILE > New folder taken with the pointer opens the name field and
    it stays open with the keys (the keys going back to the pane as the
    menu shuts must not take them from it); Escape backs out of it and
    leaves the window up."""
    mark = rig.mark()
    _open(rig)
    try:
        here = PANE + ".here"
        rig.click(*_at(rig, "objectName", "filesMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        rig.click(*_at(rig, "text", "File", top=BAR))
        rig.wait_for(lambda: _menu_shown(rig, 0), 3, what="the FILE menu down")
        rig.settle(0.3)
        rig.click(*_at(rig, "text", "New folder", top=BAR + ".menuAt(0).contentItem"))
        rig.wait_probe(here + ".editing", "newdir", 3)
        rig.settle(0.6)
        assert rig.probe(here + ".editing") == "newdir", "the name field shut as the menu went"
        rig.key("Escape")
        rig.wait_probe(here + ".editing", "", 3)
        assert rig.probe("Files.windowOpen") is True, "Escape closed the window"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("%s?.dismissAll()" % BAR)
        rig.ipc("files", "close")


def check_narrow_window_makes_room(rig):
    """At the window's narrowest the menu bar comes out whole (GO and HELP
    inside it), the title giving way beside it, clear of it."""
    mark = rig.mark()
    _open(rig)
    try:
        rig.probe("(function() { const p = Files.pane; p.anchors.fill = undefined; p.width = Tokens.t(560); return true; })()")
        rig.wait_probe(PANE + ".width", rig.probe("Tokens.t(560)"), 3)
        rig.probe(PANE + ".menuOut = true")
        bar = "root.find(%s, 'objectName', 'filesMenuBar')" % PANE
        rig.wait_probe("(function() { const b = %s; return !!b && b.parent.width >= b.implicitWidth - 0.5; })()" % bar, True, 3)
        assert rig.probe("root.find(%s, 'text', 'Help') !== null" % bar)
        rig.settle(0.5)
        clear = "(function() { const b = %s; const t = root.find(%s, 'text', 'FUEL HANDLING'); return !t || t.mapToItem(null, 0, 0).x >= b.mapToItem(null, b.width, 0).x - 0.5 || t.contentWidth <= 0; })()"
        assert rig.probe(clear % (bar, PANE)), "the title runs over the menu bar"
        rig.probe(PANE + ".menuOut = false")
        # with a job done (UNDO and JOBS up) the bar still comes out whole,
        # the job keys stepping aside while it is out
        rig.probe("Files.ops.mkdir(%r)" % (rig.home + "/header-check"))
        rig.wait_probe("root.find(%s, 'text', 'JOBS') !== null || root.find(%s, 'glyph', 'list') !== null" % (PANE, PANE), True, 5)
        rig.probe(PANE + ".menuOut = true")
        rig.wait_probe("(function() { const b = %s; return !!b && b.parent.width >= b.implicitWidth - 0.5; })()" % bar, True, 3)
        rig.probe(PANE + ".menuOut = false")
        rig.wait_probe("root.find(%s, 'glyph', 'list') !== null" % PANE, True, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Files.ops.undo()")
        rig.ipc("files", "close")


def check_header_is_the_editors(rig):
    """The two headers are one part and sit alike: the menu key and the
    name beside it are in the same place, at the same size, in the
    editor's window and in this one."""
    mark = rig.mark()
    # (from the pane's left and top; the two windows are not of one size)
    look = """(function(pane, key, name) {
        const k = root.find(pane, 'objectName', key), h = k?.parent, t = root.find(pane, 'text', name);
        if (!k || !t || !h.menuBar) return null;
        const at = it => { const p = it.mapToItem(pane, 0, 0); return [Math.round(p.x), Math.round(p.y), Math.round(it.width), Math.round(it.height)]; };
        const e = t.mapToItem(pane, 0, 0);
        return { header: at(h).slice(0, 2).concat([Math.round(h.height), Math.round(pane.width - h.width)]), key: at(k),
                 name: [Math.round(e.x), Math.round(e.y), t.font.pixelSize, String(t.color), t.font.letterSpacing] };
    })(%s, '%s', '%s')"""
    _open(rig)
    try:
        rig.ipc("editor", "open", rig.home)
        rig.wait_probe("Procedures.pane !== null && Procedures.windowOpen", True, 8)
        rig.settle(1.0)
        ours = rig.probe(look % (PANE, "filesMenuKey", "FUEL HANDLING"))
        theirs = rig.probe(look % ("Procedures.pane", "editorMenuKey", "PROCEDURES"))
        assert ours and theirs, "no header of the shared part: %r, %r" % (ours, theirs)
        assert ours == theirs, "the headers differ: %r here, %r in the editor" % (ours, theirs)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
        rig.ipc("files", "close")


def check_disks_beside_the_docked_terminal(rig):
    """Docking the terminal brings up STORAGE under the places: the disk
    the folder shown is on read out (filesystem, used and free), a row per
    disk (from df) with how full it is, and reading them starts no du
    (the spent fuel pool window stays shut and idle). A click on a disk
    opens that window on it; the dock away, the panel goes."""
    mark = rig.mark()
    _open(rig)
    try:
        panel = "root.find(%s, 'text', 'STORAGE')" % PANE
        assert rig.probe(panel + " === null"), "STORAGE shows with no terminal docked"
        rig.probe(PANE + ".toggleTerminal()")
        rig.wait_probe(panel + " !== null", True, 5)
        rig.wait_probe("Storage.mounts.length > 0", True, 5)
        rig.wait_for(lambda: rig.spot("objectName", "storageDisk", top=PANE), 5, what="a disk row")
        # the folder's own disk first: its filesystem and what is used
        disk = rig.probe("(m => Storage.mounts.find(d => d.target === m) ?? null)(Storage.mountOf(%s.here.path))" % PANE)
        assert disk and disk["fstype"], disk
        here = "root.find(%s, 'objectName', '%%s')" % PANE
        rig.wait_probe(here % "storageHereType" + "?.text", disk["fstype"].upper(), 5)
        assert rig.probe(here % "storageHereUse" + "?.text").startswith("USED ")
        rig.settle(0.5)
        assert rig.probe("Storage.open") is False and rig.probe("Storage.scanning") is False, "reading the disks started a scan"
        target = rig.probe("Storage.mounts[0].target")
        rig.click(*_at(rig, "objectName", "storageDisk"))
        rig.wait_probe("Storage.open", True, 5)
        rig.wait_probe("Storage.mount", target, 5)
        rig.ipc("storage", "close")
        rig.wait_probe("Storage.open", False, 5)
        rig.probe(PANE + ".toggleTerminal()")
        rig.wait_probe(panel + " === null", True, 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("storage", "close")
        rig.ipc("files", "close")


def check_a_size_fits_its_column(rig):
    """The longest a file's size gets (99.9 MB, 1000 KB) is no wider than
    the column it stands in, at any text size."""
    _open(rig)
    try:
        left = PANE + ".panes[0]"
        for scale in (1, 1.35, 1.6):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            for text in ("99.9 MB", "1000 KB"):
                wide, room = rig.probe(
                    "(() => { const m = Qt.createQmlObject('import qs.components; import qs.config; Txt { visible: false; font.pixelSize: Tokens.font.small }', %s);"
                    " m.text = '%s'; const w = m.implicitWidth; m.destroy(); return [w, %s.sizeW - Tokens.t(8)]; })()" % (left, text, left))
                assert 0 < wide <= room, "%s at %s: %d px in %d" % (text, scale, wide, room)
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.ipc("files", "close")


def check_column_heads_sort_the_list(rig):
    """The list's column heads sort it: a click on Size sorts by size,
    largest first, and its label carries the arrow; a second click turns
    it round; a click on Name goes back to names, A first."""
    mark = rig.mark()
    _open(rig)
    try:
        left = PANE + ".panes[0]"
        state = "[%s.sortBy, %s.reversed]" % (left, left)
        assert rig.probe(state) == ["name", False], rig.probe(state)
        rig.click(*_at(rig, "text", "Size", top=left))
        rig.wait_probe(state, ["size", True], 3)
        assert rig.probe("root.find(%s, 'text', 'Size ▼') !== null" % left), "no arrow on the Size head"
        rig.click(*_at(rig, "text", "Size ▼", top=left))
        rig.wait_probe(state, ["size", False], 3)
        rig.click(*_at(rig, "text", "Name", top=left))
        rig.wait_probe(state, ["name", False], 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("files", "close")
