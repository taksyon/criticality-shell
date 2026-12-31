# tools/rig/checks/check_osk.py
"""The on-screen keyboard's swiped words (modules/osk/Keyboard.qml), typed
through the compositor's input method into a field of the shift log: a
word's space goes in ahead of it, after a swiped word and after a tapped
letter ("i", then "am"), and Backspace takes the word and its space back.

And what brings it up by itself (services/Osk.qml, osk.show "touch"): a tap
on the screen in a text field, which the shell knows as the daemon's word
of a tap (osk.inputFile) and the field's own word (the input method)
coming together, and a finger on a text field of the shell's own; never
a tap alone with a field that has focus already."""

import json
import time

RIG = {"group": "osk", "timeout": 150}

FIELD = "root.find(ShiftLog.pane, 'objectName', 'orderEntry')"
BOARD = "root.find(Osk.window.contentItem, 'candPick', 0)"


def _tap(rig, name):
    """A key let go: a letter, or an action by its name."""
    key = "k.spec.a === 'BackSpace'" if name == "BackSpace" else "k.spec.m === 'shift'" if name == "Shift" else "k.spec.t === %s" % json.dumps(name)
    assert rig.probe("(b => b.fire(b.keyItems.find(k => %s)))(%s)" % (key, BOARD)) is True, "%s was refused" % name


def _swipe(rig, word):
    """A finger drawn over the letters of the word and lifted."""
    rig.probe("""(b => {
        const area = root.find(b, 'objectName', 'oskTouch');
        const path = [];
        let was = null;
        for (const c of %s) {
            const k = b.keyItems.find(k => k.spec.t === c), p = k.mapToItem(area, k.width / 2, k.height / 2);
            for (let i = 1; was && i <= 8; i++)
                path.push([was.x + (p.x - was.x) * i / 8, was.y + (p.y - was.y) * i / 8]);
            if (!was)
                path.push([p.x, p.y]);
            was = p;
        }
        b.endSwipe(path);
        return true;
    })(%s)""" % (json.dumps(word), BOARD))


def check_a_swiped_word_after_a_tapped_letter_gets_its_space(rig):
    rig.write_config({"osk": {"enabled": True, "swipe": True}})
    try:
        rig.wait_probe("Osk.enabled && Osk.window !== null", True, 10)
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.pane !== null && !!%s" % FIELD, True, 10)
        rig.ipc("osk", "open")
        rig.probe("(%s.forceActiveFocus(), true)" % FIELD)
        rig.wait_probe("Osk.im.active && Osk.window.visible && Osk.page === 'letters'", True, 10)
        rig.wait_probe("!!%s && %s.canSwipe(%s.keyItems.find(k => k.spec.t === 'a'))" % (BOARD, BOARD, BOARD), True, 15)

        def reads(want):
            rig.wait_probe(FIELD + ".text", want, 5)
        _tap(rig, "i")
        reads("i")
        _swipe(rig, "love")
        reads("i love")
        _swipe(rig, "this")
        reads("i love this")
        # back over both, to the letter tapped: it is that word's again
        _tap(rig, "BackSpace")
        reads("i love")
        _tap(rig, "BackSpace")
        reads("i lov")
        for _ in range(4):
            _tap(rig, "BackSpace")
        reads("i")
        # nothing is owed once something is taken back, or at the start
        _tap(rig, "BackSpace")
        reads("")
        _swipe(rig, "this")
        reads("this")
        # a tapped letter, the word taken back, and the word goes on
        _tap(rig, "BackSpace")
        reads("")
        _tap(rig, "i")
        _swipe(rig, "love")
        reads("i love")
        _tap(rig, "BackSpace")
        reads("i")
        _tap(rig, "t")
        reads("it")
    finally:
        rig.ipc("osk", "close")
        rig.ipc("shiftlog", "close")
        rig.write_config({"osk": {"enabled": False}})


def _cue(rig, word):
    """What the gesture daemon does at a tap, or a key: the word written
    into the file in place."""
    path = rig.probe("Osk.inputPath")
    with open(path, "w") as f:
        f.write(word + "\n")


def _field_at(rig, part):
    """A point in the entry field, `part` of the way along it."""
    x, y, w, h = rig.probe("(f => (r => [r.x, r.y, r.width, r.height])(f.mapToItem(null, 0, 0, f.width, f.height)))(%s)" % FIELD)
    rect = [r["rect"] for r in rig.windows() if r["title"] == "Shift Log"][0]
    return rect[0] + x + w * part, rect[1] + y + h / 2


def _stays_down(rig, what, seconds=1.4):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        assert rig.probe("Osk.shown") is False, "the keyboard came up: " + what
        time.sleep(0.15)


def check_a_tap_brings_it_up_only_in_a_text_field(rig):
    """With a field that has focus: a tap alone (somewhere else on the
    screen) brings no keyboard; a tap with the field speaking at that
    moment (its cursor moved to it) does, whichever of the two is heard
    first; a key puts it away. A finger on a field of the shell's own
    needs no word of a tap, and one beside the field brings nothing."""
    rig.write_config({"osk": {"enabled": True, "show": "touch"}})
    try:
        rig.wait_probe("Osk.enabled && Osk.window !== null && Osk.im.available", True, 10)
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.pane !== null && !!%s" % FIELD, True, 10)
        rig.wait_for(lambda: [r for r in rig.windows() if r["title"] == "Shift Log"], what="the shift log's window")
        rig.settle(0.5)
        _cue(rig, "keys")
        rig.probe("(%s.text = 'one two three four five six', true)" % FIELD)
        # the pointer gives the field focus, as a mouse would
        rig.click(*_field_at(rig, 0.02))
        rig.wait_probe("Osk.im.active && %s.activeFocus" % FIELD, True, 10)
        rig.wait_probe("Osk.lastInput", "keys")
        # (and past the moment in which a tap would still be the one that
        # gave it focus)
        _stays_down(rig, "a field took focus by the pointer", 1.3)

        # a stray tap: the daemon's word alone
        _cue(rig, "touch")
        rig.wait_probe("Osk.lastInput", "touch")
        _stays_down(rig, "a tap alone, with a field that had focus already")
        assert rig.probe("Osk.everyTap") is False, "one write of the file was taken for two taps"

        # a tap in the field: the field speaks (its cursor moves), and the
        # daemon says the tap as the finger lifts
        _cue(rig, "keys")
        rig.wait_probe("Osk.lastInput", "keys")
        at = rig.probe(FIELD + ".cursorPosition")
        rig.click(*_field_at(rig, 0.2))
        rig.wait_for(lambda: rig.probe(FIELD + ".cursorPosition") != at, what="the cursor moved by the click")
        _cue(rig, "touch")
        rig.wait_probe("Osk.shown", True, 5)
        # a hardware key puts it away
        _cue(rig, "keys")
        rig.wait_probe("Osk.shown", False, 5)

        # the other way round: the tap is heard first
        _cue(rig, "touch")
        rig.wait_probe("Osk.lastInput", "touch")
        rig.click(*_field_at(rig, 0.05))
        rig.wait_probe("Osk.shown", True, 5)
        # put away by hand, the tap that did it brings nothing back
        rig.ipc("osk", "close")
        _stays_down(rig, "after it was shut by hand", 0.8)

        # a finger on the shell's own field, empty: no word from the daemon
        # (told as keys), none from the field (its cursor has nowhere to go)
        _cue(rig, "keys")
        rig.wait_probe("Osk.lastInput", "keys")
        rig.probe("(%s.text = '', true)" % FIELD)
        rig.settle(1.0)
        assert rig.probe("Osk.im.tapped(%s, -6, 4)" % FIELD) is False, "a finger beside the field counted as on it"
        assert rig.probe("Osk.im.tapped(ShiftLog.pane, 40, 40)") is False, "a finger on the pane counted as on a field"
        _stays_down(rig, "a finger off the field", 0.6)
        assert rig.probe("Osk.im.tapped(%s, 6, 4)" % FIELD) is True, "a finger on the field with focus was not seen"
        rig.wait_probe("Osk.shown", True, 5)
        rig.ipc("osk", "close")

        # folded into a tablet (tablet.keyboard): no tap, and no keys left,
        # so the field that has focus gets it; folded back, it goes
        rig.probe("(Osk.folded(true), true)")
        rig.wait_probe("Osk.shown", True, 5)
        rig.probe("(Osk.folded(false), true)")
        rig.wait_probe("Osk.shown", False, 5)
    finally:
        _cue(rig, "keys")
        rig.ipc("osk", "close")
        rig.probe("(%s.text = '', Osk.everyTap = false, true)" % FIELD)
        rig.ipc("shiftlog", "close")
        rig.write_config({"osk": {"enabled": False}})


def check_a_field_taking_focus_wants_a_tap_once_every_tap_is_told(rig):
    """A daemon that says only the first tap after a key: a field taking
    focus while touch was last still brings the keyboard, as it did. Once
    the daemon is seen to say every tap, a field that takes focus with no
    tap at that moment brings none, and one that takes it at a tap does."""
    rig.write_config({"osk": {"enabled": True, "show": "touch"}})

    # (a window that comes with its field: given back by code alone inside
    # one window, a field has the keys again but the compositor is not told
    # it wants typing)
    def back():
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.pane !== null && !!%s" % FIELD, True, 10)
        rig.probe("(%s.forceActiveFocus(), true)" % FIELD)
        rig.wait_probe("Osk.im.active", True, 10)

    def away():
        rig.ipc("shiftlog", "close")
        rig.wait_probe("Osk.im.active", False, 10)

    try:
        rig.wait_probe("Osk.enabled && Osk.window !== null && Osk.im.available", True, 10)
        _cue(rig, "keys")
        rig.wait_probe("Osk.lastInput", "keys")
        assert rig.probe("Osk.everyTap") is False

        _cue(rig, "touch")
        rig.wait_probe("Osk.lastInput", "touch")
        rig.settle(1.2)
        back()
        rig.wait_probe("Osk.shown", True, 5)
        rig.ipc("osk", "close")
        away()

        # a second tap, told too
        _cue(rig, "touch")
        rig.wait_probe("Osk.everyTap", True, 5)
        rig.settle(1.2)
        back()
        _stays_down(rig, "a field took focus long after the last tap")
        away()
        # and at a tap
        back()
        _cue(rig, "touch")
        rig.wait_probe("Osk.shown", True, 5)
    finally:
        _cue(rig, "keys")
        rig.ipc("osk", "close")
        rig.probe("(Osk.everyTap = false, true)")
        rig.ipc("shiftlog", "close")
        rig.write_config({"osk": {"enabled": False}})
