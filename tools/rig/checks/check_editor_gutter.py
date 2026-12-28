# tools/rig/checks/check_editor_gutter.py
"""The editor's line numbers (plugin/src/codegutter.h): smaller than the code
they stand beside, in a gutter that is narrower for it"""

import os

RIG = {"group": "editor-gutter"}

GUTTER = "root.find(Procedures.pane, 'objectName', 'gutter')"


def check_numbers_are_smaller_than_the_code(rig):
    """The line numbers are set at four fifths of the code's size: their
    ink is lower, and the gutter narrower, than with numbers as large as
    the code."""
    path = os.path.join(rig.home, "lines.txt")
    with open(path, "w") as f:
        f.write("\n" * 200)

    def ink():
        """How many px high the numbers are, below the first line and its
        tint: the middle one of their heights."""
        x, y, w = rig.probe("(g => { const p = g.mapToItem(null, 0, 0); return [p.x, p.y, g.width]; })(%s)" % GUTTER)
        r = rig.wait_for(lambda: next((v for v in rig.windows() if v["title"].startswith("Procedures")), None), 10, what="the editor's window")["rect"]
        image = rig.image((round(r[0] + 2 + x), round(r[1] + y) + 40, round(w), 200))
        ground = sum(image.pixel(0, 0)[:3])
        heights, n = [], 0
        for j in range(image.height):
            if any(sum(image.pixel(i, j)[:3]) > ground + 60 for i in range(image.width)):
                n += 1
            elif n:
                heights.append(n)
                n = 0
        assert len(heights) >= 5, "no numbers seen: %s" % heights
        return sorted(heights)[len(heights) // 2]

    rig.ipc("editor", "open", path)
    try:
        rig.wait_probe("Procedures.pane !== null && Procedures.windowOpen && (%s?.width ?? 0) > 0" % GUTTER, True, 15)
        rig.settle(1)
        rig.shot("numbers")
        assert rig.probe(GUTTER + ".numberScale") == 0.8
        small, narrow = ink(), rig.probe(GUTTER + ".implicitWidth")
        rig.probe("(%s.numberScale = 1, true)" % GUTTER)
        rig.settle(0.5)
        large, wide = ink(), rig.probe(GUTTER + ".implicitWidth")
        assert small < large, "the numbers are %d px high, and %d at the code's size" % (small, large)
        assert narrow < wide, "the gutter is %s px wide, and %s at the code's size" % (narrow, wide)
    finally:
        rig.ipc("editor", "close")
