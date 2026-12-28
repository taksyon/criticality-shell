# tools/rig/checks/check_editor_workspace.py
"""The editor's workspaces (NAME.procedure, services/WorkspaceFile): a
blank one is made and opened with nothing in its tree; folders are added,
each a root, one beside the file written from there; the search, git and
the vty go by the folder of the file shown or the one picked; a folder is
taken out and never renamed or deleted from there; the file opened from
the tree, by IPC or from the file manager opens the workspace; it comes
back with the session; and what a file says is data only."""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_picker as picker  # noqa: E402

RIG = {"group": "editor-workspace", "timeout": 150, "config": {"appearance": {"fontScale": 1.1}}}

PANE = "Procedures.pane"
TREE = PANE + ".fileTree"
MENU = TREE + ".menu"


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)
    return path


def _rect(rig):
    def read():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        return found[0] if found else None
    return rig.wait_for(read, 10, what="the editor's window")


def _click(rig, at, **kw):
    rect = _rect(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]), **kw)


def _rows(rig):
    return rig.probe(TREE + ".rows.map(r => r.depth + r.name)")


def _folders(rig):
    return rig.probe("Procedures.folders")


def _open(rig, path):
    assert rig.ipc("editor", "open", path) == ""
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen && Procedures.paneReady", True, 10)


def _acts(rig):
    return rig.probe("(m => { const out = []; for (let i = 0; i < m.count; i++) { const it = m.itemAt(i); if (it?.action && it.enabled) out.push(it.text); } return out; })(%s)" % MENU)


def check_a_workspace_of_folders(rig):
    """Made blank, filled, worked in, emptied and closed."""
    mark = rig.mark()
    top = os.path.join(rig.home, "plant")
    one, two = os.path.join(top, "reactor"), os.path.join(rig.home, "turbine")
    a = _write(os.path.join(one, "rods", "a.txt"), "needle one\n")
    b = _write(os.path.join(two, "b.txt"), "needle two\n")
    book = os.path.join(top, "unit.procedure")
    try:
        _open(rig, top)
        rig.settle(1)
        rect = _rect(rig)
        rig.click(rect[0] + rect[2] * 2 // 3, rect[1] + rect[3] // 2)

        # a blank one, by the FILE menu's file picker: no rows, and it is
        # what is open. (One that is there is not written over.)
        rig.probe("(%s.pickWorkspace(true), true)" % PANE)
        picker.up(rig)
        rig.wait_probe(picker.PANE + ".path", top, 5)
        picker.press(rig, "pickerName")
        rig.key("ctrl+a")
        rig.type("unit", enter=True)
        picker.gone(rig)
        rig.wait_probe("Procedures.workspace", book, 5)
        assert json.load(open(book)) == {"folders": []}
        rig.wait_for(lambda: _rows(rig) == [], 5, what="no rows")
        rig.wait_for(lambda: rig.spot("text", "unit", top=TREE), 5, what="its name at the head")
        rig.wait_for(lambda: rig.spot("objectName", "treeAddFolder", top=TREE), 5, what="the key that adds a folder")
        rig.settle(0.4)
        rig.shot("workspace-blank")

        # its folders: one under the file is written from there; the head's
        # field adds one too; one inside another is not taken
        assert rig.probe(PANE + ".addFolder('%s')" % one) is True
        rig.wait_for(lambda: _rows(rig) == ["0reactor", "1rods"], 5, what="the first folder, open")
        _click(rig, rig.spot("objectName", "treeRoot", top=TREE))
        rig.wait_for(lambda: rig.spot("objectName", "treePath", top=TREE), 4, what="the head's field")
        rig.type("~/turbine", enter=True)
        rig.wait_for(lambda: _rows(rig) == ["0reactor", "1rods", "0turbine", "1b.txt"], 5, what="the second folder")
        assert json.load(open(book)) == {"folders": ["reactor", two]}
        for bad in (os.path.join(one, "rods"), top, one, b):
            assert rig.probe(PANE + ".addFolder('%s')" % bad) is False, bad
        assert _folders(rig) == [one, two]

        # what is worked in goes with the file shown, or the chip picked;
        # the vty stays where it was picked
        rig.probe("Procedures.open('%s', -1, 0)" % a)
        rig.wait_probe("Procedures.root", one, 5)
        rig.wait_for(lambda: _rows(rig) == ["0reactor", "1rods", "2a.txt", "0turbine", "1b.txt"], 5, what="the file shown in the tree")
        vty = rig.probe("Procedures.vtyRoot")
        rig.probe("Procedures.open('%s', -1, 0)" % b)
        rig.wait_probe("Procedures.root", two, 5)
        assert rig.probe(PANE + ".gitPanel.root") == two and rig.probe(PANE + ".searchPanel.root") == two
        assert rig.probe("Procedures.vtyRoot") == vty
        rig.settle(0.4)
        rig.shot("workspace-tree")
        rig.probe(PANE + ".searchPanel.open('needle')")
        rig.probe(PANE + ".side = 'search'")
        rig.wait_probe(PANE + ".searchPanel.results.map(f => f.rel).join()", "b.txt", 10)
        _click(rig, rig.wait_for(lambda: rig.spot("objectName", "editorFolder-" + one, top=PANE), 5, what="the first folder's chip"))
        rig.wait_probe("Procedures.root === '%s' && Procedures.vtyRoot === '%s'" % (one, one), True, 5)
        rig.wait_probe(PANE + ".searchPanel.results.map(f => f.rel).join()", "rods/a.txt", 10)
        rig.settle(0.4)
        rig.shot("workspace-search")
        rig.probe(PANE + ".showTree()")

        # a root is not renamed, moved or deleted: Delete does nothing to
        # it, and the menu takes it out, the folder left where it is
        rig.probe("%s.setCurrent(%s.rows.findIndex(r => r.path === '%s'))" % (TREE, TREE, two))
        _click(rig, rig.wait_for(lambda: rig.spot("text", "turbine", top=TREE), 5, what="the second folder's row"), button="right")
        rig.wait_probe(MENU + ".visible", True, 5)
        acts = _acts(rig)
        assert "Take it out of the workspace" in acts, acts
        assert not {"Cut", "Rename", "Move to the trash", "Delete for good\u2026"} & set(acts), acts
        rig.key("Escape")
        rig.wait_probe(MENU + ".visible", False, 5)
        rig.settle(0.3)
        rig.key("Delete")
        rig.settle(0.8)
        assert os.path.isdir(two) and _folders(rig) == [one, two]
        # (whatever else the file holds, and a change made to it meanwhile,
        # are kept)
        _write(book, json.dumps({"note": "ours", "folders": ["reactor", two, "later"]}))
        os.makedirs(os.path.join(top, "later"))
        rig.probe("Procedures.removeFolder('%s')" % two)
        rig.wait_probe("Procedures.folders", [one, os.path.join(top, "later")], 5)
        assert json.load(open(book)) == {"note": "ours", "folders": ["reactor", "later"]}
        assert os.path.exists(b)

        # closed: the one folder again
        rig.probe("Procedures.leaveWorkspace()")
        rig.wait_for(lambda: _rows(rig)[:1] == ["0rods"], 5, what="the folder by itself")
        assert rig.probe("Procedures.root") == one

        # opened from the tree, and by IPC over a folder opened since
        rig.probe("Procedures.open('%s', -1, 0)" % top)
        rig.wait_for(lambda: "0unit.procedure" in _rows(rig), 5, what="the file in the tree")
        rig.probe("%s.openRow(%s.rows.find(r => r.name === 'unit.procedure'))" % (TREE, TREE))
        rig.wait_probe("Procedures.workspace", book, 5)
        _open(rig, two)
        rig.wait_probe("Procedures.workspace", "", 5)
        rig.probe("Procedures.newWorkspace('%s', false)" % book[:-len(".procedure")])
        assert json.load(open(book))["note"] == "ours" and rig.probe("Procedures.workspace") == "", "written over"
        _open(rig, book)
        rig.wait_probe("Procedures.workspace", book, 5)
        assert rig.probe(PANE + ".buffers.some(b => b.path === '%s')" % book) is False
        # and from the file manager, with editor.openText off
        _open(rig, two)
        assert rig.probe("Config.editor.openText") is False
        rig.probe("Files.open('%s')" % book)
        rig.wait_probe("Procedures.workspace", book, 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.ipc("editor", "close")


def check_a_workspace_file_is_data(rig):
    """One that is no workspace is said and opens as text; entries that are
    no folder names are passed over, and none is trusted."""
    mark = rig.mark()
    top = os.path.join(rig.home, "strange")
    good = os.path.join(top, "good")
    os.makedirs(good, exist_ok=True)
    rig.probe("Procedures.leaveWorkspace()")
    try:
        broken = _write(os.path.join(top, "broken.procedure"), "{ \"folders\": [")
        _open(rig, broken)
        rig.wait_probe("%s.buffer?.path" % PANE, broken, 5)
        assert rig.probe("Procedures.workspace") == ""
        odd = _write(os.path.join(top, "odd.procedure"), json.dumps(
            {"folders": [7, None, "", "a\nb", "./good/../good", "good", "$(touch pwned)", {"path": "/"}, "good/in"], "run": "touch pwned", "trusted": True}))
        _open(rig, odd)
        rig.wait_probe("Procedures.workspace", odd, 5)
        assert _folders(rig) == [good, os.path.join(top, "$(touch pwned)")]
        rig.settle(0.5)
        assert not os.path.exists(os.path.join(top, "pwned")) and not os.path.exists(os.path.join(rig.home, "pwned"))
        assert rig.probe("EditorTrust.folders") == []
        assert rig.probe(PANE + ".gitPanel.work.trusted") is False
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Procedures.leaveWorkspace()")
        rig.ipc("editor", "close")


def check_the_session_keeps_the_workspace(rig):
    """After a restart of the shell the workspace is back, the folder worked
    in with it; its file gone, the folder alone."""
    top = os.path.join(rig.home, "kept")
    for name in ("x", "y"):
        _write(os.path.join(top, name, name + ".txt"), name + "\n")
    book = _write(os.path.join(top, "kept.procedure"), json.dumps({"folders": ["x", "y"]}))
    try:
        _open(rig, book)
        rig.wait_probe("Procedures.workspace", book, 5)
        rig.probe("Procedures.open('%s', -1, 0)" % os.path.join(top, "y", "y.txt"))
        rig.wait_probe("Procedures.root", os.path.join(top, "y"), 5)
        rig.wait_for(lambda: (rig.read_state("procedures.json") or {}).get("workspace") == book, 8, what="the session written")
        rig.settle(1.2)
        rig.restart_shell()
        _open(rig, "")
        rig.wait_probe("Procedures.workspace", book, 10)
        assert rig.probe("Procedures.root") == os.path.join(top, "y")
        rig.wait_for(lambda: _rows(rig) == ["0x", "1x.txt", "0y", "1y.txt"], 8, what="its folders in the tree")
        os.unlink(book)
        rig.settle(1.5)
        rig.restart_shell()
        _open(rig, "")
        rig.wait_for(lambda: _rows(rig) == ["0y.txt"], 8, what="the one folder")
        assert rig.probe("Procedures.workspace") == ""
    finally:
        rig.ipc("editor", "close")
