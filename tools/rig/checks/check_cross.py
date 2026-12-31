# tools/rig/checks/check_cross.py
"""The ✕ of a key that shuts, removes or dismisses (components/Cross.qml,
CrossGlow.qml): it glows alarm red while the pointer is on its key, and
only then. A key's, by its glyph's name (the mark at the end of a line of
the checklist), and a Cross written out (a notification's card in the event
log): at rest the light is not drawn at all; under the pointer it comes on,
the ✕ is Colours.accent and the screen is redder round it; away, it goes
out again."""

RIG = {"group": "cross", "timeout": 120}

CHECKLIST = "root.panel('checklist', '')"
LOG = "root.panel('log', '')"
# how the glow in a glyph stands: [how lit, drawn at all] (root.find passes
# over what is not shown, which a glow at rest is not)
GLOW = ("(g => g ? [g.lit, g.visible] : null)((function w(i) { if (!i) return null; if (i.objectName === 'crossGlow') return i;"
        " for (const k of (i.children || [])) { const r = w(k); if (r) return r; } return null; })(%s))")
RED = "String(Colours.accent)"


def _red(rig, at, reach=14):
    """How many pixels round a place on the screen are red before all
    else."""
    box = (round(at[0]) - reach, round(at[1]) - reach, reach * 2, reach * 2)
    return rig.image(box).count_if(lambda p: p[0] >= 60 and p[0] >= p[1] * 1.6 and p[0] >= p[2] * 1.6)


def _glows(rig, mark, colour, rest, what):
    """The pointer onto the ✕ `mark` (a probe expression of its glyph),
    which `rest` is a place beside, still on what shows it: lit and red
    under the pointer, dark before and after."""
    rig.move(*rest)
    at = rig.wait_for(lambda: rig.at_rest(lambda: rig.probe("root.spot(%s)" % mark)), 5, what="%s on show" % what)
    rig.wait_probe(GLOW % mark, [0, False], 5)
    assert rig.probe("String(%s) === %s" % (colour, RED)) is False, "%s is red with the pointer off it" % what
    dark = _red(rig, at)
    rig.move(*at)
    rig.wait_probe(GLOW % mark, [1, True], 5)
    rig.wait_probe("String(%s) === %s" % (colour, RED), True, 5)
    rig.settle(0.3)
    lit = _red(rig, at)
    assert lit >= dark + 60, "%s is no redder under the pointer: %d red pixels round it, %d before" % (what, lit, dark)
    rig.move(*rest)
    rig.wait_probe(GLOW % mark, [0, False], 5)
    rig.wait_probe("String(%s) === %s" % (colour, RED), False, 5)
    rig.settle(0.3)
    after = _red(rig, at)
    assert after <= dark + 10, "%s is still red with the pointer gone: %d red pixels, %d before" % (what, after, dark)


def check_a_keys_cross_glows(rig):
    """The mark at the end of a checklist line, a Key whose glyph is
    "close": dark with the pointer on its line, lit red with it on the key,
    dark again back on the line."""
    mark = rig.mark()
    rig.ipc("checklist", "clearAll")
    item = rig.ipc("checklist", "add", "a thing to take off", "")
    rig.ipc("checklist", "open")
    rig.wait_plate("checklist")
    try:
        line = "root.find(%s.hitbox, 'modelData', '%s')" % (CHECKLIST, item)
        words = rig.wait_for(lambda: rig.at_rest(lambda: rig.probe("root.spot(root.find(%s, 'objectName', 'checklistWords'))" % line)), 5, what="the line")
        glyph = "root.find(root.find(%s, 'objectName', 'checklistOff'), 'objectName', 'keyGlyph')" % line
        _glows(rig, glyph, glyph + ".color", words, "the checklist's ✕")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        rig.ipc("checklist", "close")
        rig.ipc("checklist", "clearAll")


def check_a_cross_glows(rig):
    """The ✕ of a notification's card in the event log, a Cross: dark with
    the pointer on the card, lit red with it on the ✕, dark again."""
    mark = rig.mark()
    rig.notify("A card to dismiss", "with a cross at its corner", timeout=1000)
    rig.wait_probe("Notifs.list.length > 0", True, 10)
    rig.ipc("notifs", "open")
    rig.wait_plate("log")
    try:
        cross = "root.find(%s.hitbox, 'text', 'close')" % LOG
        rig.wait_probe("%s !== null && %s.hot === false" % (cross, cross), True, 5)
        title = rig.wait_for(lambda: rig.at_rest(lambda: rig.spot("text", "A card to dismiss")), 5, what="the card")
        _glows(rig, cross, cross + ".color", title, "the card's ✕")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        rig.ipc("notifs", "close")
