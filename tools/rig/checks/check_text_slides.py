# tools/rig/checks/check_text_slides.py
"""What has text on it and comes out of a key or a panel slides out: the
text travels with the edge that opens, and is never uncovered by a clip
that opens over text standing still (the house rule in CLAUDE.md)."""

import json

RIG = {"group": "text_slides"}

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
        rig.probe("(root.made.length = 0, true)")
        rig.probe(key + ".clicked()")
        rig.wait_probe("%s.width" % slot, 0, 6)
        _slid(rig, "the menus in")
    finally:
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.probe("(root.made = [], true)")
        rig.ipc("files", "close")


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
