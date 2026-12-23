# tools/rig/checks/check_editor_header.py
"""The editor's header: the core and the menu key at the top left, the key
sliding the menu bar out (FILE, EDIT, VIEW, HELP), a menu dropping down
from it, its rows doing what the editor's keys do, and the keys back in
the editor once it goes."""

RIG = {"group": "editor-header", "timeout": 120}

PANE = "Procedures.pane"
BAR = "root.find(%s, 'objectName', 'editorMenuBar')" % PANE


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None

    return rig.wait_for(read, 5, what="the editor's window")


def _at(rig, name):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=PANE), 5, what=name)
    rect = _rect(rig)
    return (rect[0] + at[0], rect[1] + at[1])


def _open(rig):
    rig.ipc("editor", "open", rig.home)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 8)
    rect = _rect(rig)
    # (sway gives the window the clicks after the first: one on a quiet
    # spot of the body)
    rig.settle(1.0)
    rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] // 2)
    rig.settle(0.3)


def _menu_shown(rig, i):
    # (the bar is unloaded once it has gone in, and its menus with it)
    return rig.probe("!!%s?.menuAt(%d)?.visible" % (BAR, i))


def check_menu_key_slides_the_bar_out(rig):
    """The menu bar is in until the menu key is pressed, out after, and in
    again at a second press; the title stays at the right."""
    mark = rig.mark()
    _open(rig)
    try:
        assert rig.probe(PANE + ".menuOut") is False
        assert rig.spot("objectName", "editorMenuBar", top=PANE) is None, "the menu bar shows before the key is pressed"
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.wait_for(lambda: rig.spot("objectName", "editorMenuBar", top=PANE), 3, what="the menu bar out")
        rig.wait_probe("root.find(%s, 'text', 'PROCEDURES') !== null" % PANE, True)
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", False, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


def check_menu_row_takes_and_gives_the_keys_back(rig):
    """A click on VIEW drops its menu; Down and Enter take its first row
    (the file tree), which goes away, the menu with the bar; Ctrl+B then
    works in the editor, so the keys came back to it."""
    mark = rig.mark()
    _open(rig)
    try:
        rig.click(*_at(rig, "editorMenuKey"))
        rig.wait_probe(PANE + ".menuOut", True, 3)
        rig.settle(0.5)
        tree = rig.probe(PANE + ".treeShown")
        view = rig.wait_for(lambda: rig.spot("text", "View", top=BAR), 3, what="VIEW")
        rect = _rect(rig)
        rig.click(rect[0] + view[0], rect[1] + view[1])
        rig.wait_for(lambda: _menu_shown(rig, 2), 3, what="the VIEW menu down")
        rig.key("Down")
        rig.key("Return")
        rig.wait_probe(PANE + ".treeShown", not tree, 3)
        rig.wait_probe(PANE + ".menuOut", False, 3)
        assert not _menu_shown(rig, 2)
        rig.settle(0.3)
        rig.key("ctrl+b")
        rig.wait_probe(PANE + ".treeShown", tree, 3)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")
