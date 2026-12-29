# tools/rig/checks/check_text_slides.py
"""What has text on it and comes out of a key or a panel slides out: the
text travels with the edge that opens, and is never uncovered by a clip
that opens over text standing still (the house rule in CLAUDE.md)."""

import json
import os

RIG = {"group": "text_slides",
       "sway_config": ['for_window [title="^Shell settings$"] floating enable, border none', "floating_maximum_size -1 x -1"]}

SLOW = 4

FOLD = ("import QtQuick\nimport Quickshell\nimport qs.components\n"
        "FloatingWindow { id: w; title: 'rig fold'; visible: true; color: 'black'; implicitWidth: 400; implicitHeight: 300;"
        " readonly property Item fold: tile\n"
        " FoldTile { id: tile; width: 360; icon: 'coffee'; label: 'Fold'\n"
        "  Txt { objectName: 'foldWords'; text: 'one'; height: 80 } } }")


def _watch(rig, item, edge, words, axis):
    """Each step of `item`'s `edge` as it opens, and where the far end of
    `words` stands in it."""
    rig.probe("""(() => { const seen = root.made = []; const it = %s, w = %s;
 it.%sChanged.connect(() => seen.push([it.%s, w.mapToItem(it, w.width, w.height).%s])); return true; })()""" % (item, words, edge, edge, axis))


def _slid(rig, what):
    """The words' far end kept its distance from the edge all the way."""
    steps = [s for s in rig.probe("root.made") if s[0] > 0]
    assert len(steps) > 6, "%s: too few steps to judge: %r" % (what, steps)
    gaps = [edge - end for edge, end in steps]
    assert max(gaps) - min(gaps) < 3, "%s: the words stand still as it opens: %r" % (what, steps)
    assert abs(steps[-1][0] - steps[0][0]) > 20, (what, steps)


def check_the_editors_side_column_slides_out(rig):
    """The text editor's file tree: its names come out with the column's
    edge and go back with it; a splitter's drag leaves them where they are."""
    path = os.path.join(rig.home, "slide.txt")
    with open(path, "w") as f:
        f.write("one\n")
    rig.write_config({"appearance": {"animationSpeed": SLOW}, "editor": {"tree": True}})
    rig.wait_probe("Config.appearance.animationSpeed", SLOW)
    rig.ipc("editor", "open", path)
    try:
        rig.wait_probe("(Procedures.pane?.buffer?.path ?? '').endsWith('slide.txt')", True, 15)
        sled = "root.find(Procedures.pane, 'objectName', 'editorSideSled')"
        column = sled + ".parent"
        rig.probe("(Procedures.pane.treeShown = true)")
        rig.wait_probe("%s.width > 100 && %s.width === %s.width && !%s.sliding" % (column, column, sled, column), True, 8)
        assert rig.probe("%s.x" % sled) == 0
        _watch(rig, column, "width", sled, "x")
        # (kept: out of sight while it is in, it is not found)
        rig.probe("(root.made.column = %s, true)" % column)
        rig.probe("(Procedures.pane.treeShown = false, true)")
        rig.wait_probe("root.made.column.width", 0, 8)
        _slid(rig, "the tree in")
        rig.probe("(root.made.length = 0, Procedures.pane.treeShown = true)")
        rig.wait_probe("%s.width === %s.width" % (column, sled), True, 8)
        _slid(rig, "the tree out")
        assert rig.probe("[%s.x, %s.sliding]" % (sled, column)) == [0, False]
        # wider by hand: what is on it stands still at the left
        rig.probe("(Procedures.pane.treeWidth += 60, true)")
        assert rig.probe("%s.x" % sled) == 0
    finally:
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.ipc("editor", "close")


def check_the_header_menus_slide_out_of_their_key(rig):
    """The file manager's menu key: the words of its menu bar come out of
    the key with the bar's edge, and go back into it."""
    rig.write_config({"appearance": {"animationSpeed": SLOW}})
    rig.wait_probe("Config.appearance.animationSpeed", SLOW)
    pane = "Windows.keeper('files').window.shows"
    rig.ipc("files", "open", "")
    try:
        rig.wait_probe("!!(Windows.keeper('files').window?.shows)", True, 15)
        rig.settle(0.8)
        key = "root.find(%s, 'icon', 'menu')" % pane
        # (out of sight while it is in, so found by the key beside it)
        sled = "%s.parent.menuBar.parent" % key
        slot = sled + ".parent"
        assert rig.probe("%s.objectName" % sled) == "menuSled"
        _watch(rig, slot, "width", sled, "x")
        rig.probe(key + ".clicked()")
        rig.wait_probe("%s.x" % sled, 0, 6)
        rig.wait_probe("%s.width > 40 && %s.width === %s.held" % (slot, slot, slot), True, 6)
        _slid(rig, "the menus out")
        # (this header's run has no rebound)
        assert max(w for w, _ in rig.probe("root.made")) <= rig.probe("%s.held" % slot) + 0.01, "the menus shot past their place"
        rig.probe("(root.made.length = 0, true)")
        rig.probe(key + ".clicked()")
        rig.wait_probe("%s.width" % slot, 0, 6)
        _slid(rig, "the menus in")
    finally:
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.probe("(root.made = [], true)")
        rig.ipc("files", "close")


def check_the_settings_header_slides_from_both_sides(rig):
    """The settings window's menus come out of the key at the left and its
    search out of the one at the right, each with the edge that opens. In a
    window too narrow for both, the menus go back into their key as the
    search comes, though the room they had is no longer theirs."""
    top = "(Object.values(Zoom.open).find(w => w.title === 'Shell settings')?.zoomStage ?? null)"
    desk = "Zoom.open['settings'].shows"

    def watch(slot, key, value):
        """Each step of a slide: its width, and where a word in it is."""
        rig.probe("""(() => { const s = root.find(%s, 'objectName', '%s'), w = root.find(s, '%s', '%s'), seen = root.made = [];
 s.widthChanged.connect(() => seen.push([s.width, w.mapToItem(s, 0, 0).x])); root.made.slot = s; return true; })()""" % (top, slot, key, value))
        return rig.probe("root.made.slot.width")

    def slid(what, full, stands):
        # (aside: the servo's rebound, past its place and past the key, and
        # the first px, where a row just come into sight is not laid out)
        steps = [s for s in rig.probe("root.made") if 8 < s[0] <= full]
        assert len(steps) > 6 and max(w for w, _ in steps) - min(w for w, _ in steps) > 100, (what, steps)
        gaps = [x if stands else w - x for w, x in steps]
        assert max(gaps) - min(gaps) < 3, "%s: the words do not go with the edge: %r" % (what, steps)

    rig.write_config({"appearance": {"animationSpeed": SLOW}})
    rig.wait_probe("Config.appearance.animationSpeed", SLOW)
    try:
        for width in (1300, 620):
            rig.probe("(k => { k.openW = %d; k.openH = 700; return true; })(Windows.keeper('settings'))" % width)
            rig.ipc("settings", "section", "appearance")
            rig.wait_probe(top + " !== null", True, 15)
            rig.settle(0.8)
            for flag, slot, key, value, stands in (("menuOut", "settingsMenus", "text", "File", False),
                                                   ("findOut", "settingsFinder", "objectName", "settingsSearch", True)):
                rig.probe("(%s.%s = true)" % (desk, flag))
                rig.wait_probe("(s => !!s && s.goal > 100 && s.width === s.goal)(root.find(%s, 'objectName', '%s'))" % (top, slot), True, 8)
                full = watch(slot, key, value)
                rig.probe("(%s.%s = false, true)" % (desk, flag))
                rig.wait_probe("root.made.slot.width", 0, 8)
                slid(slot + " in", full, stands)
                rig.probe("(root.made.length = 0, %s.%s = true)" % (desk, flag))
                rig.wait_probe("root.made.slot.width", full, 8)
                slid(slot + " out", full, stands)
                rig.probe("(%s.%s = false, true)" % (desk, flag))
                rig.wait_probe("root.made.slot.width", 0, 8)
            if width == 620:
                rig.probe("(%s.menuOut = true)" % desk)
                rig.wait_probe("(s => !!s && s.goal > 100 && s.width === s.goal)(root.find(%s, 'objectName', 'settingsMenus'))" % top, True, 8)
                full = watch("settingsMenus", "text", "File")
                rig.probe("(%s.find(), true)" % desk)
                rig.wait_probe("root.made.slot.width", 0, 8)
                assert rig.probe(desk + ".menuOut") is False, "there is room for both"
                slid("the menus giving way to the search", full, False)
            rig.probe("(root.made = [], true)")
            rig.ipc("settings", "close")
            rig.wait_probe(top + " === null", True, 10)
    finally:
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.probe("(root.made = [], true)")
        rig.ipc("settings", "close")


def check_a_fold_row_slides_open(rig):
    """A row that opens (keep awake, night light): what it holds comes down
    out of it with its foot, and never over the row itself."""
    rig.write_config({"appearance": {"animationSpeed": SLOW}})
    rig.wait_probe("Config.appearance.animationSpeed", SLOW)
    rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(FOLD))
    try:
        win = "root.made.find(o => o.title === 'rig fold')"
        rig.wait_probe("!!%s?.fold" % win, True, 5)
        rig.probe("""(() => { const o = %s, f = o.fold, w = f.children[f.children.length - 1].children[0]; const steps = [];
 f.heightChanged.connect(() => steps.push([f.height, w.mapToItem(f, 0, w.height).y])); root.made = [o, steps]; f.expanded = true; return true; })()""" % win)
        rig.wait_probe("root.made[0].fold.height === root.made[0].fold.full", True, 8)
        steps = rig.probe("root.made[1]")
        assert len(steps) > 6, steps
        gaps = [h - end for h, end in steps]
        assert max(gaps) - min(gaps) < 3, "the words stand still as the row opens: %r" % steps
        assert steps[-1][0] - steps[0][0] > 40, steps
    finally:
        rig.probe("(() => { const o = root.made.find(m => m.title === 'rig fold'); root.made = []; if (o) o.destroy(); return true; })()")
        rig.write_config({"appearance": {"animationSpeed": 1}})
