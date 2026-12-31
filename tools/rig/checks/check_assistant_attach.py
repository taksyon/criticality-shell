# tools/rig/checks/check_assistant_attach.py
"""The assistant's files to attach, as a small file picker in the
conversation's place (modules/assistant/FileSheet.qml over
components/DirPick.qml): the folder named along its top, folders first and
hidden ones left out, each row with the file manager's icon for its kind; a
click goes into a folder, ".." and the key by the path come out of it; the
keys step through the rows from the one the pointer is on and Enter takes
one; a file taken is attached and the picker put away; the rows keep their
room at text size 1.35."""

import json
import os

RIG = {"group": "assistant-attach", "timeout": 180}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
PICK = "root.find(null, 'objectName', 'attachPicker')"
LOOK = """(function(p) {
    if (!p) return null;
    const rows = [];
    const walk = i => {
        if (!i || i.visible === false) return;
        if (i.objectName === 'dirPickRow') {
            if (i.height <= 0) return;
            let glyph = '', fill = 0, words = 0;
            const g = j => {
                if (!j || j.visible === false) return;
                if (j.fill !== undefined && j.text && glyph === '') { glyph = j.text; fill = j.fill; }
                if (j.fill === undefined && j.elide !== undefined && j.text === i.label) words = j.implicitHeight;
                for (const k of (j.children || [])) g(k);
            };
            g(i);
            const at = i.mapToItem(null, i.width / 2, i.height / 2);
            rows.push({at: i.at, label: i.label, glyph: glyph, fill: fill, x: at.x, y: at.y, h: i.height, words: words});
            return;
        }
        for (const k of (i.children || [])) walk(k);
    };
    walk(p);
    rows.sort((a, b) => a.at - b.at);
    const line = root.find(p, 'objectName', 'dirPickPath');
    let said = '';
    for (const k of (line?.children || [])) if (k.elide === Text.ElideLeft) said = k.text;
    const up = root.find(p, 'objectName', 'dirPickUp');
    const upAt = up ? up.mapToItem(null, up.width / 2, up.height / 2) : null;
    const list = p.view;
    let coast = false;
    for (const k of (list.children || [])) coast = coast || k.target === list;
    return {rows: rows, current: p.current, lead: p.lead, status: p.status, path: p.path, said: said, up: upAt ? [upAt.x, upAt.y] : null, coast: coast, count: list.count};
})(%s)""" % PICK


def _tree(rig):
    top = os.path.join(rig.home, "attach", "top")
    for sub in ("sub", "zeta", ".hidden"):
        os.makedirs(os.path.join(top, sub), exist_ok=True)
    for name, text in (("a.txt", "words\n"), ("b.py", "x = 1\n"), ("pic.png", "not a picture\n"), (".dot", "x\n"), ("sub/inner.md", "# in\n")):
        with open(os.path.join(top, name), "w") as f:
            f.write(text)
    if not os.path.lexists(os.path.join(top, "link")):
        os.symlink("a.txt", os.path.join(top, "link"))
    return top


def _look(rig, path, count):
    """The picker once it shows `path` with `count` entries."""
    return rig.wait_for(lambda: (lambda p: p if p and p["path"] == path and p["status"] == "ready" and p["count"] == count and len(p["rows"]) == p["lead"] + count else None)(rig.probe(LOOK)),
                        10, what="the picker on %s with %d entries" % (path, count))


def _open(rig, top):
    rig.wait_probe("Assistant.loaded", True, 20)
    rig.ipc("assistant", "open")
    rig.wait_probe("%s !== null && %s.shown" % (PANE, PANE), True, 10)
    rig.probe("(%s.browse(%s), true)" % (PANE, json.dumps(top)))
    if rig.probe("%s.sheet" % PANE) != "files":
        rig.probe("(%s.toggleSheet('files'), true)" % PANE)
    rig.wait_probe("%s.sheet" % PANE, "files", 5)


def _shut(rig):
    rig.probe("(p => { if (p) { p.sheet = ''; p.talk.attachments = []; } return true; })(%s)" % PANE)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.plateOut === null", True, 10)


def check_the_files_to_attach_are_a_small_picker(rig):
    top = _tree(rig)
    try:
        _open(rig, top)
        seen = _look(rig, top, 6)
        # folders first, hidden ones left out, each with the icon of its kind
        got = [(r["label"], r["glyph"]) for r in seen["rows"]]
        assert got == [("FILE PICKER…", "folder_open"), ("..", "arrow_upward"), ("sub", "folder"), ("zeta", "folder"),
                       ("a.txt", "article"), ("b.py", "code"), ("link", "draft"), ("pic.png", "image")], got
        assert [r["fill"] for r in seen["rows"][2:4]] == [1, 1], "a folder's icon is not the filled one: %r" % seen["rows"][2:4]
        assert seen["said"] == rig.probe("Format.tilde(%s)" % json.dumps(top)), "the path along the top says %r" % seen["said"]
        assert seen["coast"], "the list has no Coast"
        assert seen["current"] == -1
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.settle(0.4)
            rig.shot("assistant-attach")
        # a click goes into a folder
        sub = seen["rows"][2]
        rig.click(round(sub["x"]), round(sub["y"]))
        inside = _look(rig, os.path.join(top, "sub"), 1)
        assert [r["label"] for r in inside["rows"]] == ["FILE PICKER…", "..", "inner.md"], inside["rows"]
        assert rig.probe("%s.browseDir" % PANE) == os.path.join(top, "sub")
        # ".." comes out of it, and so does the key by the path
        rig.click(round(inside["rows"][1]["x"]), round(inside["rows"][1]["y"]))
        back = _look(rig, top, 6)
        rig.click(round(back["up"][0]), round(back["up"][1]))
        above = rig.wait_for(lambda: (lambda p: p if p and p["path"] == os.path.dirname(top) and p["status"] == "ready" else None)(rig.probe(LOOK)), 10, what="the folder above")
        assert "top" in [r["label"] for r in above["rows"]], above["rows"]
        rig.probe("(%s.browse(%s), true)" % (PANE, json.dumps(top)))
        _look(rig, top, 6)
        return "six entries under two rows of the picker's own, folders first with their icons; into a folder and out by '..' and the key"
    finally:
        _shut(rig)


def check_the_keys_and_the_pointer(rig):
    top = _tree(rig)
    sheet = "%s.parent" % PICK
    try:
        _open(rig, top)
        _look(rig, top, 6)
        # the keys, as what holds the list hands them on: from the first row
        assert rig.probe("(s => { s.current = -1; s.step(1); return s.current; })(%s)" % sheet) == 0
        assert rig.probe("(s => { s.step(1); s.step(1); return s.current; })(%s)" % sheet) == 2
        # (past the ends it stays on the end)
        assert rig.probe("(s => { for (let i = 0; i < 20; i++) s.step(1); return s.current; })(%s)" % sheet) == 7
        assert rig.probe("(s => { for (let i = 0; i < 20; i++) s.step(-1); return s.current; })(%s)" % sheet) == 0
        # Enter on a folder goes into it, the keys on its first row
        rig.probe("(s => { s.step(1); s.step(1); s.enter(); return true; })(%s)" % sheet)
        inside = _look(rig, os.path.join(top, "sub"), 1)
        assert inside["current"] == 2, "in the folder the keys are on row %d" % inside["current"]
        rig.probe("(s => { s.step(-1); s.enter(); return true; })(%s)" % sheet)
        back = _look(rig, top, 6)
        # the pointer moved onto a row: the keys go on from there
        row = back["rows"][5]
        rig.move(round(row["x"]) - 6, round(row["y"]))
        rig.move(round(row["x"]), round(row["y"]))
        rig.wait_probe("%s.current" % PICK, 5, 5)
        assert rig.probe("(s => { s.step(-1); return s.current; })(%s)" % sheet) == 4
        # Enter on a file attaches it and puts the picker away
        assert back["rows"][4]["label"] == "a.txt"
        rig.probe("(s => { s.enter(); return true; })(%s)" % sheet)
        rig.wait_probe("%s.sheet" % PANE, "", 5)
        rig.wait_for(lambda: rig.probe("(t => t.attachments.map(a => a.path).concat(t.reading.map(r => r.path)))(%s.talk)" % PANE) == [os.path.join(top, "a.txt")], 10, what="a.txt attached")
        return "stepped through eight rows, into a folder and out by Enter, on from the row under the pointer, a file attached"
    finally:
        _shut(rig)


def check_the_rows_keep_their_room_at_a_larger_text(rig):
    top = _tree(rig)
    try:
        said = []
        for scale in (1.0, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            _open(rig, top)
            rig.settle(0.6)
            seen = _look(rig, top, 6)
            rows = seen["rows"]
            for r in rows:
                assert 0 < r["words"] <= r["h"] - 4, "at text size %s the row %r is %s high for words %s high" % (scale, r["label"], r["h"], r["words"])
            steps = [round(b["y"] - a["y"]) for a, b in zip(rows, rows[1:])]
            assert all(s == round(rows[0]["h"]) for s in steps), "at text size %s the rows are not one under the other: %r" % (scale, steps)
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("assistant-attach-%s" % scale)
            said.append("%s: rows %d px for words %d px" % (scale, rows[0]["h"], rows[2]["words"]))
            _shut(rig)
        return "; ".join(said)
    finally:
        rig.write_config({"appearance": {"fontScale": 1.0}})
        _shut(rig)
