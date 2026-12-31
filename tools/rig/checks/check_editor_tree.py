# tools/rig/checks/check_editor_tree.py
"""The editor's file tree (modules/editor/FileTree.qml): the key at its head
that collapses every open folder at once, its menu, its scrolling
sideways, the size of its names, the path typed at its head, the icon
there that asks the file picker for a folder, and its names read on the
glass in a light scheme as in a dark one."""

import json
import os
import sys
import threading
import time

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


VIEW = "root.find(%s, 'objectName', 'treeView')" % TREE


def _open_long(rig):
    """The editor on a folder with a name longer than the tree is wide, deep
    in it, and its row shown: the folder, and the long name's path."""
    proj = os.path.join(rig.home, "side")
    deep = os.path.join(proj, "alpha", "inner")
    long = os.path.join(deep, "a_really_long_file_name_that_does_not_fit_in_the_tree.test.txt")
    os.makedirs(deep, exist_ok=True)
    os.makedirs(os.path.join(proj, "box"), exist_ok=True)
    for f in (long, os.path.join(proj, "zeta.txt")):
        with open(f, "w") as out:
            out.write("x\n")
    rig.ipc("editor", "open", proj)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
    rig.wait_for(lambda: _names(rig) == ["alpha", "box", "zeta.txt"], 10, what="the project's rows")
    rig.settle(1)
    rect = _rect(rig)
    rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)
    return proj, long


def check_the_tree_scrolls_sideways(rig):
    """A name longer than the tree is wide is written whole and scrolled to:
    with two fingers, a wheel on its side or with Shift, back again as the
    folder shuts. With every name in sight there is nothing to scroll and no
    bar. A file is still dragged from it onto a folder."""
    mark = rig.mark()
    try:
        proj, long = _open_long(rig)
        x = lambda: rig.probe(VIEW + ".contentX")
        rig.wait_probe("[%s.sideways, root.find(%s, 'objectName', 'treeSideBar') !== null]" % (VIEW, TREE), [False, False], 5)
        rig.probe("(%s.reveal(%s), true)" % (TREE, json.dumps(long)))
        rig.wait_probe(TREE + ".currentPath", long, 5)
        rig.wait_probe("[%s.sideways, root.find(%s, 'objectName', 'treeSideBar') !== null]" % (VIEW, TREE), [True, True], 5)
        name = "root.find(%s, 'text', %s)" % (TREE, json.dumps(os.path.basename(long)))
        assert rig.probe(name + ".truncated") is False, "the long name is cut short"
        assert x() == 0
        end = rig.probe("%s.contentWidth - %s.width" % (VIEW, VIEW))
        assert rig.probe("(n => n.x + n.width)(%s)" % name) <= rig.probe(VIEW + ".contentWidth"), "the name runs past the end"

        at = _row(rig, "zeta.txt")
        rect = _rect(rig)
        rig.move(rect[0] + at[0], rect[1] + at[1])
        rig.pointer.scroll(120, horizontal=True)
        rig.wait_for(lambda: x() > 20, 3, what="scrolled with two fingers")
        rig.wheel(-30, horizontal=True)
        rig.wait_for(lambda: x() == 0, 3, what="back with the wheel on its side")
        # Shift held as the wheel turns
        held = threading.Thread(target=rig._wtype, args=(["-M", "shift", "-s", "1500", "-m", "shift"],))
        held.start()
        time.sleep(0.6)
        rig.wheel(1)
        rig.wait_for(lambda: x() > 20, 3, what="scrolled by the wheel with Shift")
        held.join()
        rig.wheel(30, horizontal=True)
        rig.wait_for(lambda: abs(x() - end) < 1, 3, what="scrolled to the end, no further")

        # the keys to a row whose name starts out of sight on the left
        rig.probe("(%s.setCurrent(0), true)" % TREE)
        rig.wait_for(lambda: x() == 0, 3, what="alpha's name in sight")

        # a quick drag is still the file's, not the view's
        a, b = _row(rig, "zeta.txt"), _row(rig, "box")
        rig.drag((rect[0] + a[0], rect[1] + a[1]), (rect[0] + b[0] + 90, rect[1] + b[1]), steps=3)
        rig.wait_for(lambda: os.path.exists(proj + "/box/zeta.txt"), 5, what="zeta.txt dropped in box")
        assert x() == 0, "the drag scrolled the tree"

        rig.probe("(%s.contentX = 100, true)" % VIEW)
        rig.probe("(%s.foldAll(), true)" % TREE)
        rig.wait_for(lambda: x() == 0 and not rig.probe(VIEW + ".sideways"), 5, what="back at the left with the folders shut")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


def check_the_names_have_a_size_of_their_own(rig):
    """editor.treeFontSize sizes the tree's names, and its rows and icons
    with them; by default they are the panel's small text, and the code
    keeps its own size."""
    mark = rig.mark()
    row = "(n => [n.font.pixelSize, n.parent.height, n.x])(root.find(%s, 'text', 'zeta.txt'))" % TREE
    try:
        proj, long = _open_long(rig)
        assert rig.probe("Config.editor.treeFontSize") == 12
        px, high, left = rig.probe(row)
        assert px == rig.probe("Tokens.font.small") and high == rig.probe("Tokens.t(26)"), (px, high)
        rig.write_config({"editor": {"treeFontSize": 18}})
        rig.wait_for(lambda: rig.probe(row)[0] == rig.probe("Tokens.font.px(18)"), 5, what="the names larger")
        _, higher, further = rig.probe(row)
        assert higher == round(high * 1.5) and further > left, (high, higher, left, further)
        assert rig.probe("Config.editor.fontSize") == 13
        rig.write_config({"editor": {"treeFontSize": 8}})
        rig.wait_for(lambda: rig.probe(row)[1] < high, 5, what="the rows smaller")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.write_config({"editor": {"treeFontSize": 12}})
        rig.ipc("editor", "close")


def check_the_names_read_on_the_glass_in_a_light_scheme(rig):
    """The tree stands on the display glass, dark in every scheme: its
    folder's name at the head, a row's name and the open file's are each
    4.5:1 or more against it in a light scheme and a dark one. (They were
    the plate's brightest text, which a light scheme has dark: 1.5:1.)"""
    mark = rig.mark()
    # the contrast with the glass of the Txt that says `name`
    reads = "((n) => n ? Colours.contrast(n.color, Colours.display) : -1)(root.find(%s, 'text', %%s))" % TREE
    try:
        proj, _long = _open_long(rig)
        rig.ipc("editor", "open", os.path.join(proj, "zeta.txt"))
        rig.wait_probe("(Procedures.pane.buffer?.path ?? '').endsWith('zeta.txt')", True, 10)
        for scheme in ("light", "tokyo-night-day", "dark"):
            rig.probe("Colours.setScheme(%r)" % scheme)
            rig.wait_probe("Colours.current", scheme)
            assert rig.probe("Colours.luminance(Colours.display) < 0.1 && Colours.isLight") is (scheme != "dark"), "%s: its glass is not dark, or it is not the scheme" % scheme
            for what, name in (("the folder's name", "side"), ("a row's name", "alpha"), ("the open file's name", "zeta.txt")):
                got = rig.wait_for(lambda: rig.probe(reads % json.dumps(name)) > 0 and rig.probe(reads % json.dumps(name)), 5, what=what)
                assert got >= 4.5, "%s, %s: %.2f to 1 against the glass" % (scheme, what, got)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Colours.setScheme(Colours.configured)")
        rig.wait_probe("Colours.picked", "")
        rig.ipc("editor", "close")


FIELD = "root.find(%s, 'objectName', 'treePath')" % TREE


def _typing(rig, *args):
    """Keys in one run, under way: between two runs the window has no
    keyboard, and the field goes as it loses the focus."""
    run = threading.Thread(target=rig._wtype, args=(["-d", "30"] + list(args),))
    run.start()
    return run


def check_the_folders_name_is_typed_over(rig):
    """A click on the folder's name at the head makes it a field with the
    whole path picked: Tab completes a folder, Enter goes there, Escape leaves
    it as it was, and a folder that isn't there stays in the field, said."""
    mark = rig.mark()
    try:
        proj, _ = _open_long(rig)

        def click_name():
            _click(rig, rig.spot("objectName", "treeRoot", top=TREE))
            rig.wait_probe(FIELD + "?.selectedText ?? ''", rig.probe("Procedures.tilde(Procedures.root)"), 3)

        click_name()
        assert rig.probe(FIELD + ".text") == "~/side"
        run = _typing(rig, "~/side/al", "-s", "100", "-k", "Tab", "-s", "2000", "-k", "Return")
        try:
            rig.wait_probe(FIELD + "?.text ?? ''", proj + "/alpha", 5)
        finally:
            run.join()
        rig.wait_probe("Procedures.root", proj + "/alpha", 5)
        rig.wait_for(lambda: _names(rig) == ["inner"], 5, what="alpha's rows")
        assert rig.probe(FIELD) is None, "the field stayed"

        # up and beside, from the folder it is on
        click_name()
        _typing(rig, "../box", "-k", "Return").join()
        rig.wait_probe("Procedures.root", proj + "/box", 5)

        click_name()
        run = _typing(rig, "/nowhere/at/all", "-k", "Return", "-s", "1500", "-k", "Escape", "-s", "1200")
        try:
            rig.wait_probe("root.find(%s, 'objectName', 'treePathFault') !== null" % TREE, True, 5)
            assert rig.probe(FIELD + ".text") == "/nowhere/at/all"
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("tree-path")
            rig.wait_probe(FIELD + " === null", True, 5)
            assert rig.probe(TREE + ".listFocus") is True, "Escape did not give the tree the keys"
        finally:
            run.join()
        assert rig.probe("Procedures.root") == proj + "/box", "a folder that isn't there became the root"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


PICK = "root.find(%s, 'objectName', 'treeRootPick')" % TREE


def check_the_folders_icon_asks_the_picker(rig):
    """The icon before the folder's name at the head is a key: the pointer
    resting on it says so, a click brings the file picker up for a folder,
    on the folder the tree shows, and the one picked is the tree's from
    then on. The name beside it is typed over still. At the default text
    size and at 1.35. In a workspace the folder picked is added to it."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import check_picker as picker
    mark = rig.mark()
    try:
        proj, _ = _open_long(rig)
        for scale in (1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 5)
            rig.ipc("editor", "open", proj)
            rig.wait_probe("Procedures.root", proj, 5)
            rig.settle(1)
            assert rig.probe(PICK + " !== null"), "the icon is no key"
            at = rig.spot("objectName", "treeRootPick", top=TREE)
            name = rig.spot("objectName", "treeRoot", top=TREE)
            # (the two do not lie over each other)
            edges = rig.probe("[%s.width, root.find(%s, 'objectName', 'treeRoot').x]" % (PICK, TREE))
            assert edges[0] <= edges[1], edges
            rect = _rect(rig)
            rig.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
            rig.wait_probe(PICK + ".tip.visible", True, 4)
            assert rig.probe(PICK + ".tip.text") == "Click to pick another folder", rig.probe(PICK + ".tip.text")
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("tree-pick-%s" % scale)
            _click(rig, at)
            picker.up(rig)
            assert rig.probe("FilePicker.requests[0].mode") == "folder"
            assert rig.probe(picker.PANE + ".path") == proj, rig.probe(picker.PANE + ".path")
            assert rig.probe("Procedures.root") == proj, "the tree went before anything was picked"
            rig.click(*picker.row(rig, os.path.join(proj, "box")))
            picker.press(rig, "pickerAccept")
            picker.gone(rig)
            rig.wait_probe("Procedures.root", proj + "/box", 5)
            # (a check before this one may have left a file in it)
            rig.wait_for(lambda: sorted(_names(rig)) == sorted(os.listdir(proj + "/box")), 5, what="box's rows")

            # shut without a pick: the tree is left as it was
            _click(rig, rig.spot("objectName", "treeRootPick", top=TREE))
            picker.up(rig)
            rig.probe("FilePicker.requests[0].cancel()")
            picker.gone(rig)
            assert rig.probe("Procedures.root") == proj + "/box"

            # the name is a field still
            _click(rig, rig.spot("objectName", "treeRoot", top=TREE))
            rig.wait_probe(FIELD + "?.selectedText ?? ''", "~/side/box", 3)
            rig.key("Escape")
            rig.wait_probe(FIELD + " === null", True, 5)

        # in a workspace the folder picked is added to it, and the workspace kept
        book = os.path.join(rig.home, "picked.procedure")
        rig.probe("Procedures.newWorkspace(%s, true)" % json.dumps(book))
        rig.wait_probe("Procedures.workspace", book, 5)
        rig.settle(0.6)
        at = rig.spot("objectName", "treeRootPick", top=TREE)
        rect = _rect(rig)
        rig.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
        rig.wait_probe(PICK + ".tip.visible", True, 4)
        assert rig.probe(PICK + ".tip.text") == "Click to pick a folder to add", rig.probe(PICK + ".tip.text")
        _click(rig, at)
        picker.up(rig)
        assert rig.probe("FilePicker.requests[0].mode") == "folder"
        rig.probe("FilePicker.requests[0].take([%s], false, [])" % json.dumps(proj))
        picker.gone(rig)
        rig.wait_probe("Procedures.folders", [proj], 5)
        assert rig.probe("Procedures.workspace") == book, "the workspace was left"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Procedures.leaveWorkspace()")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.ipc("editor", "close")
