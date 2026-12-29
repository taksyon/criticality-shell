# tools/rig/checks/check_bar_tucked.py
"""The bar tucked into the frame (bar.persistent off) and the drawer on
its edge, the dashboard at the top or the launcher at the bottom: the
pointer on the drawer's stretch of the edge brings the drawer alone, the
rest of the edge the bar, and neither disturbs the other while it is out
or on its way (modules/drawers/ContentWindow.qml, `edgeDrawer`)."""

import json

RIG = {"group": "bar_tucked", "config": {"bar": {"side": "top", "persistent": False}, "launcher": {"showOnHover": True}}}

F = "root.frame('')"
DRAWERS = (("top", "dashboard"), ("bottom", "launcher"))

# what the bar and the drawer were told to do, in order, and how far the
# bar has been out and the plate has stood from its first place on the edge
WATCH = """import QtQuick
QtObject {
    id: w
    property var frame
    property Item drawer
    property bool flip
    readonly property bool bar: frame.barOpen
    readonly property bool out: drawer.isOpen
    readonly property real reach: frame.barReveal
    // (the edge of the plate that joins the frame)
    readonly property real foot: flip ? drawer.y + drawer.hitbox.y + drawer.hitbox.height : drawer.y + drawer.hitbox.y
    property var said: []
    property real most: 0
    property real least: 1
    property var feet: []
    onBarChanged: said.push(bar ? "bar" : "bar in")
    onOutChanged: said.push(out ? "drawer" : "drawer in")
    onReachChanged: { most = Math.max(most, reach); least = Math.min(least, reach); }
    onFootChanged: if (drawer.reveal > 0) feet.push(foot)
}"""
W = "root.made[root.made.length - 1]"


class _Edge:
    """One side: its drawer, its watch, and the pointer on its edge."""

    def __init__(self, rig, side, key):
        self.rig, self.side, self.key = rig, side, key
        self.plate = "root.panel('%s', '')" % key
        self.w, self.h = rig.size
        self.y = 1 if side == "top" else self.h - 2
        self.into = 1 if side == "top" else -1
        rig.write_config({"bar": {"side": side}})
        rig.wait_probe(F + ".barSide", side)
        rig.ipc(key, "close")
        self.rest()
        rig.probe("(() => { const w = root.make(%s); w.flip = %s; w.drawer = %s; w.frame = %s; return true; })()"
                  % (json.dumps(WATCH), json.dumps(side == "bottom"), self.plate, F))

    def rest(self):
        """The pointer off everything, bar and drawer in and still."""
        self.rig.move(self.w // 2, self.h * 5 // 6 if self.side == "top" else self.h // 6)
        self.rig.wait_probe("%s.barReveal === 0 && !%s.barOpen && %s.reveal === 0" % (F, F, self.plate), True, 8)
        self.rig.settle(0.3)

    def clear(self):
        self.rig.probe("(() => { const w = %s; w.said = []; w.feet = []; w.most = w.frame.barReveal; w.least = w.most; return true; })()" % W)

    def said(self):
        return self.rig.probe("[%s.said, %s.most, %s.least, %s.feet]" % (W, W, W, W))

    def out(self):
        self.rig.wait_probe(self.plate + ".reveal === 1", True, 5)

    def on(self, x):
        self.rig.move(x, self.y)

    @property
    def at(self):
        """Where the drawer comes out along the edge, bar out or in."""
        return round(self.rig.probe(F + ".drawerAt"))


def _each(rig, one):
    try:
        for side, key in DRAWERS:
            one(_Edge(rig, side, key))
    finally:
        for _, key in DRAWERS:
            rig.ipc(key, "close")
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        rig.probe("(root.made = [], true)")
        rig.write_config({"bar": {"side": "top"}})


def check_the_drawers_stretch_brings_the_drawer_alone(rig):
    """The pointer resting where the drawer comes out: the drawer, once,
    its plate standing still on the frame, and no bar; along the edge off
    the plate the drawer goes, and only then does the bar come."""
    def one(e):
        e.clear()
        e.on(e.at)
        e.out()
        rig.settle(1.2)
        said, most, _, feet = e.said()
        assert said == ["drawer"], "%s: resting there gave %s" % (e.side, said)
        assert most == 0, "%s: the bar came %s of the way out" % (e.side, most)
        assert not feet or max(feet) - min(feet) < 1.5, "%s: the plate moved off the frame: %s" % (e.side, feet)
        e.clear()
        e.on(60)
        rig.wait_probe(F + ".barReveal === 1", True, 6)
        said = e.said()[0]
        assert said == ["drawer in", "bar"], "%s: along the edge off the plate gave %s" % (e.side, said)
        assert rig.probe(e.plate + ".reveal") == 0, "%s: the bar was out before the drawer had gone" % e.side
        e.rest()
    _each(rig, one)


def check_the_drawer_has_one_place(rig):
    """The drawer comes out at one place along its edge: out of the bare
    frame where it does out of the bar's pocket, from a start with the bar
    in (it has not been out yet on the first edge) and after it was out."""
    def one(e):
        shown = "[%s.x + %s.hitbox.x + %s.hitbox.width / 2, %s.slotCentre, %s.drawerAt]" % (e.plate, e.plate, e.plate, e.plate, F)

        def bare():
            rig.ipc(e.key, "open", *([""] if e.key == "dashboard" else []))
            e.out()
            assert rig.probe(F + ".barReveal") == 0
            got = rig.probe(shown)
            rig.ipc(e.key, "close")
            e.rest()
            return got
        first = bare()
        e.on(60)
        rig.wait_probe(F + ".barReveal === 1", True, 5)
        rig.settle(0.4)
        pocket = rig.probe(F + ".pocketCentre")
        e.on(round(pocket))
        e.out()
        rig.settle(0.3)
        through = rig.probe(shown)
        e.rest()
        again = bare()
        for what, got in (("first", first), ("through the bar", through), ("again", again)):
            assert all(abs(x - pocket) < 2 for x in got), "%s: %s it was at %s, the pocket is at %s" % (e.side, what, got, pocket)
        # and the pocket is not simply the middle of the screen here
        assert abs(pocket - e.w / 2) > 4, "the pocket is in the middle: this shows nothing"
    _each(rig, one)


def check_the_rest_of_the_edge_brings_the_bar(rig):
    """Elsewhere on the edge the bar comes alone; along it to the pocket
    the drawer comes out of the bar, which stays out under it, with the
    pointer on the edge and on the plate, and goes in after the drawer."""
    def one(e):
        e.clear()
        e.on(60)
        rig.wait_probe(F + ".barReveal === 1", True, 5)
        rig.settle(0.4)
        said = e.said()[0]
        assert said == ["bar"], "%s: the edge gave %s" % (e.side, said)
        assert rig.probe(F + ".pocketed") is True, "no pocket in the bar"
        at = round(rig.probe(F + ".pocketCentre"))
        e.clear()
        e.on(at)
        e.out()
        rig.settle(0.8)
        rig.move(at, e.y + e.into * 200)
        rig.settle(0.8)
        said, _, least, _ = e.said()
        assert said == ["drawer"], "%s: the pocket gave %s" % (e.side, said)
        assert least > 0.99, "%s: the bar went back to %s under the drawer" % (e.side, least)
        e.clear()
        e.rest()
        assert e.said()[0] == ["drawer in", "bar in"], "%s: leaving gave %s" % (e.side, e.said()[0])
    _each(rig, one)


def check_swept_along_the_edge(rig):
    """The pointer run along the edge onto the drawer's stretch, the bar
    half out as it gets there: the bar comes all the way, then the drawer
    out of it, each once."""
    def one(e):
        e.clear()
        for x in range(60, e.at + 1, 60):
            e.on(x)
        e.out()
        rig.settle(1)
        said = e.said()[0]
        assert said == ["bar", "drawer"], "%s: the sweep gave %s" % (e.side, said)
        at = round(rig.probe(F + ".pocketCentre"))
        e.rest()
        # one flick, right onto the drawer's own slot: it doesn't jump in
        e.clear()
        e.on(60)
        e.on(at)
        e.out()
        rig.settle(1)
        said = e.said()[0]
        assert said == ["bar", "drawer"], "%s: the flick gave %s" % (e.side, said)
        e.rest()
    _each(rig, one)


def check_a_drawer_that_stays_lets_the_bar_out_under_it(rig):
    """A drawer opened to stay does not keep the bar in: it comes out for
    the pointer, under the plate, which does not move."""
    def one(e):
        rig.ipc(e.key, "open", *([""] if e.key == "dashboard" else []))
        e.out()
        rig.settle(0.3)
        e.clear()
        e.on(60)
        rig.wait_probe(F + ".barReveal === 1", True, 5)
        rig.settle(0.3)
        said, _, _, feet = e.said()
        assert said == ["bar"], "%s: %s" % (e.side, said)
        assert not feet, "%s: the bar pushed the plate along: %s" % (e.side, feet)
        rig.ipc(e.key, "close")
        e.rest()
    _each(rig, one)


def check_a_side_edge_has_the_bar_alone(rig):
    """Nothing else hangs from the edge of a tucked bar up a side: down its
    whole length the bar comes, once, and no plate."""
    w, h = rig.size
    try:
        for side, x in (("left", 1), ("right", w - 2)):
            rig.move(w // 2, h // 2)
            rig.write_config({"bar": {"side": side}})
            rig.wait_probe(F + ".barSide", side)
            rig.wait_probe(F + ".barReveal === 0", True, 5)
            for y in range(4, h - 4, h // 24):
                rig.move(x, y)
                rig.settle(0.06)
                out = [k for k, on in rig.plates().items() if on and k not in ("popouts", "current")]
                # (a lamp under the pointer brings its own panel)
                assert not out, "%s: %s came out at %d of %d" % (side, out, y, h)
            assert rig.probe(F + ".barOpen") is True, "no bar on the %s" % side
    finally:
        rig.move(w // 2, h // 2)
        rig.write_config({"bar": {"side": "top"}})
