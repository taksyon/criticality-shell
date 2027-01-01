# tools/rig/checks/check_controls_scale.py
"""The control panel drawn smaller (controls.scale, modules/controls): its
rows are laid out at their full size and drawn at the scale, so the plate is
that much shorter and narrower; at 1 it is as it was; and while it is out
and drawn smaller its text is drawn from outlines (Zoom.framed), and no
longer once it is away."""

RIG = {"group": "controls-scale", "timeout": 120}

PANEL = "root.frame('').panels.controls"
KEY = "root.find(%s, 'objectName', 'recordKey')" % PANEL
# how wide the record key is on the screen, over how wide it is laid out
DRAWN = "(function(k) { return (k.mapToItem(null, k.width, 0).x - k.mapToItem(null, 0, 0).x) / k.width; })(%s)" % KEY


def _scale(rig, k):
    rig.write_config({"controls": {"scale": k}})
    rig.wait_probe("%s.shrink" % PANEL, k)


def check_the_panel_is_drawn_smaller(rig):
    try:
        _scale(rig, 1)
        rig.ipc("controls", "open")
        rig.wait_plate("controls")
        full = rig.probe("[%s.bodyWidth, %s.bodyHeight]" % (PANEL, PANEL))
        assert abs(rig.probe(DRAWN) - 1) < 0.01, rig.probe(DRAWN)
        assert rig.probe("Zoom.framed") == 0, "at its full size its text is drawn from outlines"
        _scale(rig, 0.7)
        rig.settle(0.5)
        small = rig.probe("[%s.bodyWidth, %s.bodyHeight]" % (PANEL, PANEL))
        assert abs(rig.probe(DRAWN) - 0.7) < 0.01, "the record key is drawn at %s of its size" % rig.probe(DRAWN)
        for was, now, what in zip(full, small, ("wide", "tall")):
            assert 0.68 * was <= now <= 0.8 * was, "the plate is %d %s at 0.7, %d at 1" % (now, what, was)
        assert rig.probe("Zoom.framed") == 1, rig.probe("Zoom.framed")
        rig.ipc("controls", "close")
        rig.wait_plate("controls", False)
        rig.wait_probe("Zoom.framed", 0)
    finally:
        rig.ipc("controls", "close")
        rig.write_config({"controls": {"scale": 0.7}})
