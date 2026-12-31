# tools/rig/checks/check_launcher_hover.py
"""The launcher brought up by the pointer (launcher.showOnHover,
modules/launcher/Launcher.qml): only the slot drawn in the frame brings
it up, from end stop to end stop and no wider, with the bar on each
edge, tucked away, wide, and at the large text size; and one brought up
that way stays while the pointer rests on any part of it, the grips that
size it (modules/drawers/PlateGrips.qml) included, and while one is
dragged."""

import json

RIG = {"group": "launcher-hover", "timeout": 300, "config": {"launcher": {"showOnHover": True}}}

F = "root.frame('')"
L = "root.panel('launcher', '')"
UP = L + ".isOpen"

# bar.sideSizes filled in, so the shell writes nothing back as the side
# changes (check_layout.py, KEPT); WIDE is a bar three times as thick
KEPT = {"left": 52, "right": 52, "top": 44, "bottom": 44}
WIDE = {"left": 150, "right": 150, "top": 120, "bottom": 120}

# (the bar's side, out or tucked away, the text size, the frame's tools,
# a wide bar)
VARIANTS = (
    ("left", True, 1, "slots", False),
    ("bottom", True, 1, "slots", False),
    ("bottom", True, 1.35, "bay", False),
    ("bottom", True, 1.35, "bay", True),
    ("bottom", False, 1.35, "bay", False),
    ("top", True, 1.35, "dark", False),
    ("right", True, 1, "slots", True),
)


def _set(rig, side, out, scale, tools, wide):
    rig.write_config({"bar": {"side": side, "persistent": out, "sideSizes": WIDE if wide else KEPT},
                      "appearance": {"fontScale": scale}, "border": {"tools": tools}})
    rig.wait_probe("[%s.barSide, Config.bar.persistent, Config.appearance.fontScale, Config.border.tools, Config.bar.sideSizes.left]" % F,
                   [side, out, scale, tools, (WIDE if wide else KEPT)["left"]], 15)


def _rest(rig):
    """The pointer off every edge, the launcher and a tucked bar in."""
    w, h = rig.size
    rig.move(w // 2, h // 3)
    rig.wait_probe("%s.reveal === 0 && !%s" % (L, UP), True, 8)
    rig.wait_probe("Config.bar.persistent || (%s.barReveal === 0 && !%s.barOpen)" % (F, F), True, 8)
    rig.settle(0.3)


def _slot(rig):
    """The slot as it is drawn, on the screen: from the outside of one end
    stop to the outside of the other (each a diamond 12 units in from the
    end of the slot's face), and the frame it is machined into:
    [x, y, w, h]."""
    x, y, w, h, inset = rig.probe("(b => (r => [r.x, r.y, r.width, r.height, Tokens.s(10)])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.handle)" % L)
    assert w > 4 * inset and h > 0, "no slot drawn: %s" % [x, y, w, h]
    return x + inset, y, w - 2 * inset, h


def _on(rig, x, y):
    """The pointer down onto the edge at x, as a hand brings it."""
    rig.move(x, y - 160)
    rig.pointer.glide(x, y, steps=8)


def check_only_the_slot_brings_it_up(rig):
    """Beside the slot, a few px past either end stop and well past it,
    the pointer on the edge brings no launcher; just inside either end
    and in the middle it does."""
    try:
        for variant in VARIANTS:
            _set(rig, *variant)
            rig.ipc("launcher", "close")
            _rest(rig)
            x, y, w, h = _slot(rig)
            at = min(rig.size[1] - 2, round(y + h / 2))
            for off in (-6, -40, -110, w + 6, w + 40, w + 110):
                _on(rig, round(x + off), at)
                rig.settle(0.9)
                assert rig.probe("%s || %s.reveal > 0" % (UP, L)) is False, \
                    "%s: the launcher came up with the pointer %d px %s the slot (%d wide, at %d)" % (
                        variant, -off if off < 0 else off - w, "left of" if off < 0 else "right of", w, x)
                _rest(rig)
                # (a tucked bar that came out may have moved the slot)
                x, y, w, h = _slot(rig)
                at = min(rig.size[1] - 2, round(y + h / 2))
            for off in (4, w / 2, w - 4):
                _on(rig, round(x + off), at)
                rig.wait_probe(UP, True, 5)
                _rest(rig)
    finally:
        rig.ipc("launcher", "close")
        rig.move(rig.size[0] // 2, rig.size[1] // 3)
        _set(rig, "left", True, 1, "slots", False)


def _grips(rig):
    """Where the launcher's grips lie on the screen: [x, y, w, h]."""
    return rig.probe("(p => (g => (r => [r.x, r.y, r.width, r.height])(g.mapToItem(null, 0, 0, g.width, g.height)))"
                     "(Array.from(p.children).find(c => c.entry !== undefined && c.plate === p)))(%s)" % L)


def check_it_stays_with_the_pointer_on_a_grip(rig):
    """Brought up by the pointer, it stays with the pointer resting on
    the grip of each free edge, through a drag of one that takes the
    pointer off the plate, and afterwards with the pointer still on it;
    it goes once the pointer has left it."""
    try:
        for side, scale in (("left", 1), ("bottom", 1.35)):
            _set(rig, side, True, scale, "slots", False)
            rig.ipc("launcher", "close")
            _rest(rig)
            x, y, w, h = _slot(rig)
            _on(rig, round(x + w / 2), min(rig.size[1] - 2, round(y + h / 2)))
            rig.wait_probe(L + ".reveal >= 1", True, 8)
            assert rig.probe(L + ".pinned") is False
            gx, gy, gw, gh = _grips(rig)
            spots = {"left": (gx + 2, gy + gh / 2), "right": (gx + gw - 2, gy + gh / 2), "top": (gx + gw / 2, gy + 2)}
            # up the middle of the plate first: the way to a grip is over it
            rig.pointer.glide(gx + gw / 2, gy + gh / 2, steps=8)
            for edge, (px, py) in spots.items():
                rig.pointer.glide(px, py, steps=10)
                rig.settle(1.4)
                assert rig.probe(UP) is True, "bar %s: it went with the pointer resting on its %s grip" % (side, edge)
                assert rig.probe(L + ".pinned") is False
            # the top grip dragged down, then up off the plate and back
            px, py = spots["top"]
            rig.pointer.press()
            rig.pointer.glide(px, py + 60, steps=8)
            rig.pointer.glide(px, max(4, py - 200), steps=10)
            rig.settle(1.2)
            assert rig.probe(UP) is True, "bar %s: it went while its top grip was held" % side
            gx, gy, gw, gh = _grips(rig)
            rig.pointer.glide(gx + gw / 2, gy + 2, steps=8)
            rig.pointer.release()
            rig.settle(1.4)
            assert rig.probe(UP) is True, "bar %s: it went once the grip was let go, the pointer still on it" % side
            # and off it, it goes as before
            rig.pointer.glide(gx + gw / 2, max(4, gy - 150), steps=8)
            rig.wait_probe(UP, False, 5)
            rig.probe("(['', 'w', 'h'].forEach(a => PlateSizes.reset('launcher', a)), true)")
    finally:
        rig.pointer.release()
        rig.ipc("launcher", "close")
        rig.probe("(['', 'w', 'h', 'x'].forEach(a => PlateSizes.reset('launcher', a)), true)")
        rig.move(rig.size[0] // 2, rig.size[1] // 3)
        _set(rig, "left", True, 1, "slots", False)
