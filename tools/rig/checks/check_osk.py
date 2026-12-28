# tools/rig/checks/check_osk.py
"""The on-screen keyboard's swiped words (modules/osk/Keyboard.qml), typed
through the compositor's input method into a field of the shift log: a
word's space goes in ahead of it, after a swiped word and after a tapped
letter ("i", then "am"), and Backspace takes the word and its space back."""

import json

RIG = {"group": "osk", "timeout": 90}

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
