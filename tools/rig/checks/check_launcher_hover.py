# tools/rig/checks/check_launcher_hover.py
"""The launcher brought up by the pointer (launcher.showOnHover,
modules/launcher/Launcher.qml): only the slot drawn in the frame brings
it up, from end stop to end stop and no wider, with the bar on each
edge, tucked away, wide, and at the large text size."""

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
