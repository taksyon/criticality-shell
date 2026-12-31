# tools/rig/checks/check_bar_screens.py
"""A screen's own bar (bar.screens.<output>: side, width, height, read
through Tokens.bar.sideOn and its neighbours). With nothing of its own a
screen goes by everyone's. Given a side and a size of its own, while
everyone's say something else, the screen is laid out exactly as it is
with those as everyone's: the frame's edges, what is kept clear of
windows, the bar, a panel out of it, the launcher, a slot's plate, a
window's room and the picture itself, on each of the four sides. EDIT
BAR's THIS SCREEN ONLY writes the side and the size into the screen's
entry and leaves everyone's alone, each a step UNDO takes back; the bar
carried to another edge does the same; and a profile carries them. The
rig has one screen: two screens with different sides are not seen here."""

from rig import REPO  # noqa: F401  (the runner's path)

RIG = {"group": "bar-screens", "timeout": 300, "config": {"calculator": {"enabled": True}}}

WIN = "root.frame('')"
BAR = "root.find(null, 'objectName', 'barMenuArea').parent"
POP = "root.panel('popouts', '')"
NAME = "(Quickshell.screens[0]?.name ?? '')"
SETTINGS = "Shell settings"
# the other way up from each side, for everyone's bar while the screen has
# its own: whatever still reads everyone's lays itself out wrongly
OTHER = {"left": "bottom", "right": "top", "top": "right", "bottom": "left"}
SIZES = {"width": 76, "height": 62}


def _bar(rig, shared, own=None):
    """Everyone's side and sizes, and this screen's own (or none)."""
    name = rig.probe(NAME)
    screens = {name: own} if own else {}
    rig.probe("BarLayout.putAll(%s, '', false)" % _js(dict(shared, screens=screens)))
    rig.wait_probe("[Config.bar.side, Config.bar.width, Config.bar.height, JSON.stringify(Config.bar.screens)]",
                   [shared["side"], shared["width"], shared["height"], _js(screens)], 5)
    rig.move(rig.size[0] // 2, rig.size[1] // 2)
    rig.settle(1.2)


def _js(v):
    import json
    return json.dumps(v, separators=(",", ":"))


def _box(rig, expr):
    return rig.probe("(b => [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)])(%s)" % expr)


def _rest(rig, side):
    """The screen at rest, less the bar and a band beside it (the cells'
    rail and the core's glow reach out of the bar, and never stand still)."""
    x, y, w, h = rig.view()
    band = 28
    if side == "left":
        x, w = x + band, w - band
    elif side == "top":
        y, h = y + band, h - band
    elif side == "right":
        w -= band
    else:
        h -= band
    return (x, y, w, h)


def _layout(rig):
    """How the screen is laid out, as numbers: what must be the same for a
    bar of the screen's own as for everyone's with the same side and size."""
    out = {}
    out["frame"] = rig.probe("(w => [w.barSide, w.barAcross, w.barWidth, w.leftEdge, w.rightEdge, w.topEdge, w.bottomEdge, w.exclusiveLeft, w.exclusiveRight,"
                             " w.exclusiveTop, w.exclusiveBottom, w.pocketed, Math.round(w.drawerAt), Math.round(w.pocketCentre), Math.round(w.pocketAngle)])(%s)" % WIN)
    out["bar"] = rig.probe("(b => [b.x, b.y, b.width, b.height, b.across, b.horizontal, b.side, b.wide, b.shown.join()])(%s)" % BAR)
    out["on"] = rig.probe("(n => [Tokens.bar.sideOn(n), Tokens.bar.horizontalOn(n), Tokens.bar.widthOn(n), Tokens.bar.sizeOn(n, false), Tokens.bar.sizeOn(n, true)])(%s)" % NAME)
    out["launcherSlot"] = rig.probe("(l => [Math.round(l.faceWidth), Math.round(l.slotWidth)])(root.panel('launcher', ''))")
    # a panel out of the bar
    rig.ipc("bar", "open", "clock")
    rig.wait_probe(POP + ".current", "clock", 5)
    rig.wait_probe(POP + ".reveal", 1, 5)
    rig.settle(0.5)
    out["panel"] = rig.probe("(p => [p.barSide, p.horizontal, p.barRight, p.barBottom])(%s)" % POP) + _box(rig, POP + ".hitbox")
    rig.ipc("bar", "close")
    rig.wait_probe(POP + ".current", "", 5)
    # the launcher and a slot's plate
    for key, target in (("launcher", "launcher"), ("calc", "calc")):
        rig.ipc(target, "open")
        rig.wait_plate(key, True)
        rig.settle(0.8)
        out[key] = _box(rig, "root.panel('%s', '').hitbox" % key)
        rig.ipc(target, "close")
        rig.wait_plate(key, False)
    # a window: the room the bar and the frame leave it, and where sway
    # puts it
    rig.ipc("settings", "open")
    rig.wait_for(lambda: [w for w in rig.windows() if w.get("title") == SETTINGS], 10, what="the settings window")
    rig.settle(0.8)
    out["window"] = [w["rect"] for w in rig.windows() if w.get("title") == SETTINGS][0]
    out["room"] = rig.probe("(w => [Math.round(w.roomWidth), Math.round(w.roomHeight)])(Zoom.open['settings'])")
    rig.ipc("settings", "close")
    rig.wait_probe("ShellState.settingsOpen", False, 5)
    rig.settle(0.6)
    return out


def check_a_screen_with_nothing_of_its_own_goes_by_everyones(rig):
    """With no bar.screens, and with a screen that has only a list of
    entries there, the screen's side and size are everyone's; a side that
    is no side and a size that is no number are passed over."""
    first = rig.read_config()["bar"]
    name = rig.probe(NAME)
    assert name, "the rig's screen has no name"
    shared = {"side": first["side"], "width": first["width"], "height": first["height"]}
    want = [first["side"], first["side"] in ("top", "bottom"), first["width"], first["height"]]
    on = "(n => [Tokens.bar.sideOn(n), Tokens.bar.horizontalOn(n), Tokens.bar.sizeOn(n, false), Tokens.bar.sizeOn(n, true)])(%s)" % NAME
    try:
        assert rig.probe(on) == want, rig.probe(on)
        assert rig.probe("[Tokens.bar.widthOn(%s), BarLayout.ownPlace(%s)]" % (NAME, NAME)) == [rig.probe("Tokens.bar.width"), False]
        _bar(rig, shared, {"entries": first["entries"]})
        assert rig.probe(on) == want and rig.probe("BarLayout.ownPlace(%s)" % NAME) is False
        _bar(rig, shared, {"side": "sideways", "width": "wide", "height": 0})
        assert rig.probe(on) == want, rig.probe(on)
        # another screen's entry is not this one's
        rig.probe("BarLayout.putAll({ screens: { 'DP-9': { side: 'top', height: 90 } } }, '', false)")
        assert rig.probe(on) == want
        assert rig.probe("[Tokens.bar.sideOn('DP-9'), Tokens.bar.sizeOn('DP-9', true), Tokens.bar.sizeOn('DP-9', false)]") == ["top", 90, first["width"]]
    finally:
        _bar(rig, shared)


def check_own_bar_lays_the_screen_out_as_everyones_would(rig):
    """On each of the four sides: the screen with a side, width and height
    of its own, while everyone's bar is on another edge at another size,
    is laid out as it is with those three as everyone's, to the pixel:
    frame, reserved edges, bar, a bar panel, the launcher and its slot,
    the calculator's plate, a window and its room, and the picture."""
    first = rig.read_config()["bar"]
    shared = {"side": first["side"], "width": first["width"], "height": first["height"]}
    rig.ipc("bar", "close")
    faults = []
    try:
        for side in ("left", "top", "right", "bottom"):
            _bar(rig, dict(SIZES, side=side))
            view = _rest(rig, side)
            picture = rig.wait_still(view)
            want = _layout(rig)
            assert want["frame"][0] == side and want["frame"][1] == rig.probe("Tokens.s(%d)" % SIZES["height" if side in ("top", "bottom") else "width"]), want["frame"]

            _bar(rig, {"side": OTHER[side], "width": 52, "height": 44}, dict(SIZES, side=side))
            assert rig.probe("[Config.bar.side, Tokens.bar.width]") == [OTHER[side], rig.probe("Tokens.s(%d)" % (44 if OTHER[side] in ("top", "bottom") else 52))]
            assert _rest(rig, side) == view, (_rest(rig, side), view)
            off = rig.wait_still(view).diff(picture)
            rig.shot("bar-own-" + side)
            got = _layout(rig)
            for part in want:
                if got[part] != want[part]:
                    faults.append("bar %s, %s: its own %s, everyone's %s" % (side, part, got[part], want[part]))
            if off > 40:
                faults.append("bar %s: the picture differs in %d pixels" % (side, off))
        assert not faults, "\n".join(faults)
    finally:
        rig.ipc("settings", "close")
        _bar(rig, shared)


def _seen(rig, name):
    rig.wait_for(lambda: rig.spot("objectName", name), 5, what=name)
    return rig.at_rest(lambda: rig.spot("objectName", name))


def _edit(rig):
    at = rig.probe("root.spot(%s.spacerItem)" % BAR)
    rig.wait_probe("BarLayout.editing", "")
    rig.click(at[0], at[1], button="right")
    rig.wait_probe(POP + ".current", "barmenu")
    rig.click(*_seen(rig, "barMenu-edit"))
    _seen(rig, "barEdit-track")


def check_edit_bar_this_screen_only(rig):
    """THIS SCREEN ONLY on EDIT BAR's BAR leaf gives the screen its side
    and sizes as its own (bar.screens), begun as what it has; from then on
    a side chip and the size's keys write there and everyone's stay, the
    plate shutting as the bar moves; UNDO takes each back; a profile saved
    holds them and puts them back; the switch off drops them and the bar
    is everyone's again, an own list of entries left in place."""
    first = rig.read_config()["bar"]
    shared = {"side": first["side"], "width": first["width"], "height": first["height"]}
    name = rig.probe(NAME)
    saved = lambda: rig.read_config()["bar"]
    own = lambda: saved().get("screens", {}).get(name)
    rig.ipc("bar", "close")
    try:
        _edit(rig)
        rig.click(*_seen(rig, "barEdit-ownPlace"))
        rig.wait_for(lambda: own() == shared, 5, what="the screen's own side and sizes in shell.json")
        assert rig.probe(POP + ".current") == "barmenu", "the switch shut the page"
        rig.shot("bar-edit-own-place")

        # a side chip: this screen's, not everyone's
        rig.click(*_seen(rig, "barEdit-side-bottom"))
        rig.wait_for(lambda: own() == dict(shared, side="bottom"), 5, what="the screen's own side in shell.json")
        rig.wait_probe(WIN + ".barSide", "bottom")
        rig.wait_probe(POP + ".current", "")
        assert (saved()["side"], rig.probe("Config.bar.side")) == (first["side"], first["side"]), "everyone's side moved with the screen's"
        rig.settle(1)

        # the size: the height now, of this screen
        _edit(rig)
        assert rig.probe("root.find(null, 'objectName', 'barEdit-page').dim") == "height"
        at = _seen(rig, "barEdit-more")
        rig.click(*at)
        rig.click(*at)
        rig.wait_for(lambda: own() == dict(shared, side="bottom", height=first["height"] + 2), 5, what="the screen's own height in shell.json")
        rig.wait_probe(WIN + ".barAcross", rig.probe("Tokens.s(%d)" % (first["height"] + 2)))
        assert (saved()["height"], saved()["width"]) == (first["height"], first["width"]), "everyone's size changed with the screen's"
        rig.settle(0.8)

        # a profile holds the screen's own bar
        rig.probe("BarLayout.saveProfile('mine')")
        rig.wait_for(lambda: saved().get("profiles", {}).get("mine", {}).get("screens") == {name: dict(shared, side="bottom", height=first["height"] + 2)}, 5, what="the profile with the screen's own bar")

        # UNDO: the save, the height, then the side (the plate shuts)
        rig.click(*_seen(rig, "barEdit-undo"))
        rig.wait_for(lambda: "mine" not in saved().get("profiles", {}), 5, what="the profile taken back")
        rig.click(*_seen(rig, "barEdit-undo"))
        rig.wait_for(lambda: own() == dict(shared, side="bottom"), 5, what="the height taken back")
        rig.click(*_seen(rig, "barEdit-undo"))
        rig.wait_for(lambda: own() == shared, 5, what="the side taken back")
        rig.wait_probe(WIN + ".barSide", first["side"])
        rig.wait_probe(POP + ".current", "")
        rig.settle(1)

        # the profile again, put on a bar that is everyone's: the screen
        # has its own back
        rig.probe("BarLayout.putAll({ profiles: { mine: { screens: %s } } }, '', false)" % _js({name: {"side": "right", "width": 70}}))
        _edit(rig)
        rig.click(*_seen(rig, "barEdit-ownPlace"))
        rig.wait_for(lambda: own() is None, 5, what="the screen's own side and sizes dropped")
        assert rig.probe(WIN + ".barSide") == first["side"]
        rig.settle(0.5)
        assert rig.ipc("bar", "profile", "mine").strip() == "ok"
        rig.wait_probe("[%s.barSide, %s.barAcross]" % (WIN, WIN), ["right", rig.probe("Tokens.s(70)")])
        rig.wait_probe(POP + ".current", "")
        assert rig.probe("Config.bar.side") == first["side"]
        rig.settle(1)

        # with a list of its own as well: the switch off leaves the list
        rig.probe("BarLayout.setOwn(%s, true)" % NAME)
        rig.wait_for(lambda: "entries" in (own() or {}), 5, what="the own list")
        rig.probe("BarLayout.setOwnPlace(%s, false)" % NAME)
        rig.wait_for(lambda: own() == {"entries": first["entries"]}, 5, what="the own list left, the place dropped")
        rig.wait_probe(WIN + ".barSide", first["side"])
    finally:
        rig.ipc("bar", "close")
        rig.probe("BarLayout.putAll({ profiles: {}, profile: '' }, '', false)")
        _bar(rig, shared)


def check_own_bar_carried_to_another_edge(rig):
    """The bar of a screen with a side of its own, carried to another edge
    and let go, is written into the screen's entry; everyone's side
    stays. With nothing of its own the same carry writes bar.side, as it
    always did."""
    first = rig.read_config()["bar"]
    shared = {"side": "left", "width": first["width"], "height": first["height"]}
    name = rig.probe(NAME)
    w, h = rig.size
    saved = lambda: rig.read_config()["bar"]

    def carry():
        rig.move(10, h // 2)
        rig.settle(0.6)
        rig.pointer.press()
        rig.pointer.glide(w // 5, h // 2 + 6, steps=12)
        rig.wait_probe(WIN + ".barLifted", True, 5)
        rig.settle(1.5)
        rig.pointer.glide(w // 2, 30, steps=12)
        rig.wait_probe(WIN + ".barTarget", "top", 5)
        rig.settle(0.4)
        rig.pointer.release()
        rig.wait_probe(WIN + ".barLifted", False, 5)
        rig.wait_probe(WIN + ".barSide", "top", 5)

    try:
        _bar(rig, shared, dict(shared))
        carry()
        rig.wait_for(lambda: saved()["screens"] == {name: dict(shared, side="top")}, 5, what="the screen's own side in shell.json")
        assert (saved()["side"], rig.probe("Config.bar.side")) == ("left", "left"), "everyone's side moved with the screen's"
        _bar(rig, shared)
        carry()
        rig.wait_for(lambda: saved()["side"] == "top" and saved()["screens"] == {}, 5, what="everyone's side in shell.json")
    finally:
        rig.pointer.release()
        _bar(rig, {"side": first["side"], "width": first["width"], "height": first["height"]})
