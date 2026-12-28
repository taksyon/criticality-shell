# tools/rig/checks/check_darkroom_rulers.py
"""The darkroom's two rulers. The measuring line (Retouch's `measure` tool)
is a mark with its length on it, which follows as an end is pulled, is
undone like any other and goes with the saved picture. The stick ruler
(modules/shutter/StickRuler.qml) lies on the shot and is no part of it: it
is dragged about, lengthened by its ends, says how far along the pointer is
in another colour, and holds such places with a click each."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rig import on_rig  # noqa: E402

import check_darkroom as dark  # noqa: E402
import check_darkroom_textbox as box  # noqa: E402

RIG = {"group": "darkroom_rulers"}

DESK, PREVIEW, TOP = dark.DESK, dark.PREVIEW, dark.TOP


def _item(name, what):
    return "(i => i && i.visible ? %s : null)(root.find(%s, 'objectName', '%s'))" % (what, TOP, name)


def _stick(rig):
    """The stick's two ends, its length and its markers."""
    got = rig.probe(_item("stick", "[i.from.x, i.from.y, i.to.x, i.to.y, i.length].concat(i.markers)"))
    return got and [round(v, 2) for v in got]


def _figure(rig):
    return rig.probe(_item("stickFigure", "[i.text, String(i.color)]"))


def _saved(rig):
    """The bytes of the shot as it would be saved, its marks on it."""
    to = os.path.join(rig.work_dir, "rulers-saved.png")
    assert rig.probe("%s.save('%s', true)" % (DESK, to)) is True
    return open(to, "rb").read()


def check_a_line_with_its_length(rig):
    """G takes up the measuring line (not the shell's own screen ruler). A
    drag puts one mark on the shot that says how many of its pixels long it
    is; an end pulled with the select tool changes the figure, and undo puts
    each back."""
    mark = rig.mark()
    path, desk = box._open(rig)
    try:
        red = dark._palette(rig)[0]
        plain = _saved(rig)
        box._take(rig, "g", "measure")
        before = rig.probe(DESK + ".revision")
        rig.drag(desk.at((100, 100)), desk.at((340, 100)))
        rig.wait_for(lambda: rig.probe(DESK + ".measured()") == "240 px", 5, what="240 px on the line")
        assert rig.probe(DESK + ".revision") == before + 1
        # the line, broken by its figure on a plate of the same colour
        assert desk.count(((100, 100), (180, 100)), red) > 80
        assert desk.count(((190, 90), (250, 110)), red) > 300
        rig.shot("measure")
        # too short to hold the figure: it stands beside
        rig.drag(desk.at((420, 200)), desk.at((420, 230)))
        rig.wait_for(lambda: rig.probe(DESK + ".measured()") == "30 px", 5, what="30 px on the short one")
        assert desk.count(((440, 205), (480, 225)), red) > 200
        assert _saved(rig) != plain
        # an end pulled: the figure follows, as one change
        box._take(rig, "v", "select")
        rig.click(*desk.at((130, 100)))
        rig.wait_probe(DESK + ".selected", True)
        rig.drag(desk.at((340, 100)), desk.at((400, 100)))
        rig.wait_for(lambda: rig.probe(DESK + ".measured()") == "300 px", 5, what="300 px after the pull")
        rig.key("ctrl+z")
        rig.wait_for(lambda: rig.probe(DESK + ".measured()") == "240 px", 5, what="240 px again")
        # (picked up by its figure too)
        rig.click(*desk.at((300, 330)))
        rig.wait_probe(DESK + ".selected", False)
        rig.click(*desk.at((458, 215)))
        rig.wait_probe(DESK + ".selected", True)
        assert rig.probe(DESK + ".measured()") == "30 px"
    finally:
        box._end(rig, mark, path)


@on_rig(config={"appearance": {"fontScale": 1.2}})
def check_the_stick_ruler(rig):
    """Shift+G lays the stick on the shot and takes it off, whatever tool is
    in hand. Its figure is its length, and under the pointer how far along
    that is, in the colour of the line there; a click holds the place, as
    many as wanted, and one on such a marker takes it off. It moves by its body and lengthens by its ends, stays
    on the same pixels zoomed in, and never makes a mark."""
    mark = rig.mark()
    path, desk = box._open(rig)
    try:
        plain = _saved(rig)
        box._take(rig, "p", "pen")
        rig.move(*desk.at((300, 380)))
        rig.key_until("shift+g", lambda: rig.probe(PREVIEW + ".stick") is True, what="the stick laid")
        assert rig.probe(DESK + ".tool") == "pen"
        x0, y0, x1, y1, long = _stick(rig)
        assert (long, y0) == (300, y1), _stick(rig)
        assert (x0, x1) == (150, 450)
        rest = _figure(rig)
        assert rest[0] == "300 px", rest
        rig.shot("stick")

        # the pointer on it: the figure is the place's, in the line's colour
        rig.move(*desk.at((220, y0)))
        rig.wait_for(lambda: _figure(rig)[0] == "70 px", 5, what="70 px under the pointer")
        accent = rig.probe("String(Colours.accent)")
        assert _figure(rig)[1] == accent != rest[1]
        assert rig.probe(_item("stickLine", "String(i.color)")) == accent
        rig.click(*desk.at((220, y0)))
        rig.wait_for(lambda: _stick(rig)[5:] == [70], 5, what="the marker at 70")
        # away again: its length, and the marker holds its own figure
        rig.move(*desk.at((400, y0)))
        rig.wait_for(lambda: _figure(rig)[0] == "250 px", 5, what="250 px under the pointer")
        rig.shot("stick-marker")
        rig.move(*desk.at((300, 380)))
        rig.wait_for(lambda: _figure(rig) == rest, 5, what="the length again")
        assert rig.probe(_item("stickMarkerTag0", "i.y")) is not None
        # more of them, three so close that their figures take turns; none
        # covers another
        for x, all_ in ((400, [70, 250]), (232, [70, 82, 250]), (244, [70, 82, 94, 250])):
            rig.click(*desk.at((x, y0)))
            rig.wait_for(lambda: _stick(rig)[5:] == all_, 5, what="markers at %s" % all_)
        rig.move(*desk.at((300, 380)))
        tags = [rig.probe(_item("stickMarkerTag%d" % i, "[i.x, i.y, i.width, i.height]")) for i in range(4)]
        for i, a in enumerate(tags):
            for b in tags[i + 1:]:
                assert a[0] + a[2] <= b[0] or b[0] + b[2] <= a[0] or a[1] + a[3] <= b[1] or b[1] + b[3] <= a[1], tags
        rig.settle(0.3)
        rig.shot("stick-markers")
        # each off by a click on it (or a hair beside it), the others stay
        for x, all_ in ((234, [70, 94, 250]), (400, [70, 94]), (220, [94]), (244, [])):
            rig.click(*desk.at((x, y0)))
            rig.wait_for(lambda: _stick(rig)[5:] == all_, 5, what="markers left at %s" % all_)
        assert rig.probe(_item("stickMarkerTag0", "i.y")) is None

        # moved by its body, whole (and no click comes of it)
        rig.drag(desk.at((220, y0)), desk.at((180, y0 - 60)))
        rig.wait_for(lambda: _stick(rig) == [110, y0 - 60, 410, y0 - 60, 300], 5, what="the stick moved: %r" % _stick(rig))
        # and by an end alone: longer, then turned
        rig.drag(desk.at((410, y0 - 60)), desk.at((510, y0 - 60)))
        rig.wait_for(lambda: _stick(rig)[:5] == [110, y0 - 60, 510, y0 - 60, 400], 5, what="the stick longer: %r" % _stick(rig))
        rig.drag(desk.at((110, y0 - 60)), desk.at((210, y0 + 160)))
        rig.wait_for(lambda: _stick(rig)[:4] == [210, y0 + 160, 510, y0 - 60], 5, what="the stick turned: %r" % _stick(rig))
        assert round(_stick(rig)[4]) == 372
        rig.click(*desk.at((300, y0 + 94)))
        rig.wait_for(lambda: len(_stick(rig)) == 6 and _stick(rig)[5] > 100, 5, what="a marker on it, turned")
        rig.shot("stick-turned")
        rig.click(*desk.at((300, y0 + 94)))

        # looked at closer it is on the same pixels
        at = _stick(rig)
        rig.key("ctrl+1")
        rig.key("ctrl+equal")
        rig.wait_for(lambda: rig.probe(DESK + ".zoom") > 1.2, 5, what="zoomed in")
        assert _stick(rig) == at
        spot = rig.probe(_item("stickTo", "(p => [p.x + i.width / 2, p.y + i.height / 2])(i.parent.mapToItem(%s, i.x, i.y))" % DESK))
        view = rig.probe("(v => [v.x, v.y, v.width])(%s.view)" % DESK)
        k = dark.SIZE[0] / view[2]
        assert abs(spot[0] - (at[2] - view[0]) * k) < 1 and abs(spot[1] - (at[3] - view[1]) * k) < 1, (spot, view, at)
        rig.shot("stick-zoomed")
        rig.key("ctrl+0")

        # pulled short and upright: its figure stands beside it, and a
        # marker past its new end is gone
        rig.wait_probe(DESK + ".zoom", 1)
        rig.move(*desk.at((360, y0 + 50)))
        rig.click(*desk.at((360, y0 + 50)))
        rig.wait_for(lambda: len(_stick(rig)) == 6 and _stick(rig)[5] > 100, 5, what="a marker again")
        rig.drag(desk.at((510, y0 - 60)), desk.at((210, y0 + 120)))
        rig.wait_for(lambda: _stick(rig)[4:] == [40], 5, what="the stick short: %r" % _stick(rig))
        rig.move(*desk.at((400, 30)))
        rig.wait_for(lambda: rig.probe(_item("stickShortTag", "root.find(i, 'text', '40 px') !== null")) is True, 5, what="40 px beside it")
        assert _figure(rig) is None
        rig.shot("stick-short")
        at = _stick(rig)

        # nothing of it is the picture's
        assert rig.probe(DESK + ".edited") is False
        assert _saved(rig) == plain
        # the desk away and back: it is there; its key: it is gone
        rig.key_until("shift+g", lambda: rig.probe(PREVIEW + ".stick") is False, what="the stick off")
        assert _stick(rig) is None
        desk.press("stickKey")
        rig.wait_for(lambda: (_stick(rig) or [])[:4] == at[:4], 5, what="the stick back where it was")
    finally:
        box._end(rig, mark, path)
