# tools/rig/checks/check_pick.py
"""The pick mode (services/PickMode.qml, modules/pick, the plugin's
ItemNamer): off, nothing of it is there; `pick at` names what is drawn at a
point by its type, the file and line it is written at (the line read back
from the file), its id and the named things it lies in, and the windows it
looked into are still there after; on, the outline follows the pointer over
a bar entry, a plate's key and a row of an app's window, and neither the
hover nor a press reaches what is under it; a press holds the thing and the
card says it; a line of the card steps out to what it lies in; COPY puts
all of it on the clipboard; ORDER hangs a work order with it written in and
opens the shift log on it; Escape, a right press and the card's key leave;
with tools.pickKeys the card is worked from the keyboard."""

import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_shiftlog as log  # noqa: E402

RIG = {"group": "pick", "timeout": 150}

TREE = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
PLATE = "root.panel('checklist', '')"
# the checklist's lock: a key that latches, on its plate's header
LOCK = "root.find(%s, 'latch', true)" % PLATE
REST = (900, 500)


def _on(rig):
    rig.ipc("pick", "on")
    rig.wait_probe("PickMode.panes.length", 1)
    rig.wait_probe("PickMode.eye !== null", True)


def _off(rig):
    rig.ipc("pick", "off")
    rig.wait_probe("PickMode.eye === null && PickMode.panes.length === 0", True)


def _under(rig):
    """The line of what the pointer is on, then of each named thing it
    lies in, or None."""
    return rig.probe("PickMode.under ? [PickMode.under, ...PickMode.eye.within(PickMode.under)].map(i => PickMode.line(PickMode.eye.describe(i))) : null")


def _over(rig, at, want):
    """The pointer put at a place: what it is on there, once that holds
    the line wanted."""
    rig.move(*REST)
    rig.move(round(at[0]), round(at[1]))

    def there():
        lines = _under(rig)
        return lines if lines and any(want in line for line in lines) else None

    return rig.wait_for(there, 5, what="the pointer to be on %s (on %s)" % (want, _under(rig)))


def _written(line):
    """The source line a card's line names: `Key id lockKey (a/B.qml:12)`
    gives the text of line 12 of a/B.qml."""
    found = re.search(r"\(([\w/.-]+\.qml):(\d+)\)", line)
    assert found, "no file and line in %r" % line
    with open(os.path.join(TREE, found.group(1))) as f:
        return f.read().splitlines()[int(found.group(2)) - 1]


def _plate(rig):
    rig.ipc("checklist", "open")
    rig.wait_plate("checklist")
    return rig.at_rest(lambda: rig.probe("root.spot(%s)" % LOCK))


def check_nothing_of_it_while_off(rig):
    """Off, there is no namer, no window of the picker's, and nothing held:
    what it costs then is an IPC target and a shortcut."""
    assert rig.probe("PickMode.on") is False
    assert rig.probe("PickMode.eye === null") is True, "a namer is alive with the mode off"
    assert rig.probe("PickMode.panes.length") == 0, "a pane of the picker's is up with the mode off"
    assert rig.probe("PickMode.held === null && PickMode.facts === null") is True
    assert rig.ipc("pick", "held").strip() == "the pick mode is off"


def check_at_names_a_point(rig):
    """`pick at` on a key of a plate: its type, the file and line (which is
    where that type is written in that file), its id, the plate and the
    frame it lies in. The mode stays off, and after the script has let go
    of what it was handed the frame is still up (a window handed to QML as
    a function's answer is QML's to delete unless it is told otherwise)."""
    mark = rig.mark()
    at = _plate(rig)
    try:
        said = rig.ipc("pick", "at", str(round(at[0])), str(round(at[1])), "").strip()
        first = said.splitlines()[0].split(" > ")
        assert first[-1] == "ContentWindow", said
        key = [p for p in first if p.startswith("Key id lockKey (components/SlotDrawer.qml:")]
        assert key, "the lock key is not among what it lies in: %s" % said
        assert re.match(r"\s*Key \{", _written(key[0])), "that line of the file is not where the Key is written: %r" % _written(key[0])
        plate = [p for p in first if p.startswith("ChecklistPlate id checklist (modules/drawers/ContentWindow.qml:")]
        assert plate, said
        assert re.match(r"\s*ChecklistPlate \{", _written(plate[0])), _written(plate[0])
        # the thing itself: a glyph of the key's, written in Key.qml
        assert re.match(r"\w+( id \w+)? \(components/Key\.qml:\d+\)$", first[0]), said
        assert first[0].split(" ")[0] + " {" in _written(first[0]), (first[0], _written(first[0]))
        assert "\nsize: " in said and " in ContentWindow" in said, said
        # a type of the shell's own names its file
        legend = rig.ipc("pick", "at", "26", "40", "")
        assert "type: Txt (components/Txt.qml)" in legend and "> Workspaces (modules/bar/Bar.qml:" in legend, legend
        assert rig.probe("PickMode.on") is False and rig.probe("PickMode.eye === null") is True
        for _ in range(3):
            rig.probe("gc()")
            rig.settle(0.2)
        assert rig.probe("root.frame('').backingWindowVisible") is True, "the frame window went with the script that named it"
        assert rig.ipc("pick", "at", "26", "40", "").startswith("Txt "), "the frame is not found any more"
        # nothing drawn there, and a window that is not there
        assert rig.ipc("pick", "at", "900", "500", "").strip() == "nothing drawn there"
        assert "no window" in rig.ipc("pick", "at", "5", "5", "No Such Window")
    finally:
        rig.ipc("checklist", "close")
        rig.wait_plate("checklist", False)
    assert not rig.log_errors(since=mark)


def check_hover_and_press_stay_with_the_picker(rig):
    """On, the pointer over a bar entry whose panel comes out under it:
    the entry is outlined and no panel comes; over a plate's latching key:
    the key is named, a press holds it and the key is not pressed. Off
    again, the same hover brings the panel and the same press latches the
    key: both were real."""
    mark = rig.mark()
    clock = rig.spot("popoutName", "clock")
    assert clock, "no clock on the bar"
    at = _plate(rig)
    _on(rig)
    try:
        lines = _over(rig, clock, "(modules/bar/Bar.qml:")
        assert rig.probe("PickMode.underSpot.fills") is True
        rig.settle(0.9)
        assert rig.plates()["current"] == "", "the hover reached the bar: its panel came out"
        lines = _over(rig, at, "Key id lockKey")
        assert lines[0].endswith(")") and "(components/Key.qml:" in lines[0], lines
        assert rig.probe("%s.lit" % LOCK) is False
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("PickMode.held !== null", True)
        rig.settle(0.4)
        assert rig.probe("%s.lit" % LOCK) is False, "the press reached the key under the picker"
        assert rig.probe("%s.pressed" % LOCK) is False, "the press reached the key under the picker, without its release"
        assert rig.plates()["checklist"] is True
        held = rig.ipc("pick", "held")
        assert "Key id lockKey (components/SlotDrawer.qml:" in held and held.strip().splitlines()[0].endswith("> ContentWindow"), held
        # the card is up by it, on the screen whole
        box = rig.wait_for(lambda: rig.probe("(c => c && c.width > 0 ? [c.x, c.y, c.width, c.height] : null)(root.find(PickMode.panes[0].contentItem, 'objectName', 'pickCard'))"), 5, what="the card")
        assert box[0] >= 0 and box[1] >= 0 and box[0] + box[2] <= 1800 and box[1] + box[3] <= 1125, "the card is off the screen: %s" % box
        # a right press lets go of it, and another leaves the mode
        rig.click(round(at[0]), round(at[1]), "right")
        rig.wait_probe("PickMode.held === null && PickMode.on", True)
        rig.click(round(at[0]), round(at[1]), "right")
        rig.wait_probe("PickMode.on", False)
        rig.wait_probe("PickMode.eye === null && PickMode.panes.length === 0", True)
        assert rig.probe("%s.lit" % LOCK) is False and rig.plates()["checklist"] is True
        # off: the press is the key's again, and the hover the bar's
        rig.move(*REST)
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("%s.lit" % LOCK, True)
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("%s.lit" % LOCK, False)
        rig.move(*REST)
        rig.move(round(clock[0]), round(clock[1]))
        rig.wait_for(lambda: rig.plates()["current"] == "clock", 5, what="the clock's panel, with the mode off")
    finally:
        _off(rig)
        rig.move(*REST)
        rig.ipc("panels", "dismiss")
        rig.ipc("checklist", "close")
        rig.wait_plate("checklist", False)
    assert not rig.log_errors(since=mark)


def check_card_steps_out_and_copies(rig):
    """What is held is on the card; the first line under INSIDE, pressed,
    steps out to that thing (and Down's way back in is kept); COPY puts on
    the clipboard what `pick held` says; the card's own key leaves."""
    mark = rig.mark()
    at = _plate(rig)
    _on(rig)
    try:
        _over(rig, at, "Key id lockKey")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("PickMode.held !== null", True)
        card = "root.find(PickMode.panes[0].contentItem, 'objectName', 'pickCard')"
        rig.wait_probe("(%s)?.width > 0" % card, True)
        was = rig.probe("PickMode.line(PickMode.facts)")
        outer = rig.probe("PickMode.chain.map(c => PickMode.line(c.facts))")
        assert rig.probe("root.find(%s, 'objectName', 'pickType').text" % card).startswith(was.split(" (")[0].split(" id ")[0])
        step = rig.at_rest(lambda: rig.probe("root.spot(root.find(%s, 'objectName', 'pickStep'))" % card))
        rig.click(round(step[0]), round(step[1]))
        rig.wait_probe("PickMode.line(PickMode.facts)", outer[0])
        assert rig.probe("PickMode.chain.map(c => PickMode.line(c.facts))") == outer[1:]
        assert rig.probe("%s.lit" % LOCK) is False
        rig.probe("PickMode.stepIn()")
        rig.wait_probe("PickMode.line(PickMode.facts)", was)
        # COPY
        copy = rig.at_rest(lambda: rig.probe("root.spot(root.find(%s, 'objectName', 'pickCopy'))" % card))
        rig.click(round(copy[0]), round(copy[1]))
        want = rig.ipc("pick", "held").strip()
        rig.wait_for(lambda: (rig.probe("Quickshell.clipboardText") or "").strip() == want, 5, what="the card's text on the clipboard")
        assert want.splitlines()[0].startswith(was + " > ") and "\ntype: " in want and "\nsize: " in want, want
        # LEAVE
        leave = rig.at_rest(lambda: rig.probe("root.spot(root.find(%s, 'objectName', 'pickLeave'))" % card))
        rig.click(round(leave[0]), round(leave[1]))
        rig.wait_probe("PickMode.on", False)
        rig.wait_probe("PickMode.eye === null && PickMode.panes.length === 0", True)
    finally:
        _off(rig)
        rig.move(*REST)
        rig.ipc("checklist", "close")
        rig.wait_plate("checklist", False)
    assert not rig.log_errors(since=mark)


def check_card_says_the_sounds(rig):
    """The sounds a thing is written to make are on the card and in its
    text: a key's are its type's (key-down, key-up), a chip's the one its
    `sound` holds, a row's the ones its own lines name; a thing that makes
    none has those of the nearest thing it lies in that does, said to be
    of it; each is a sound the shell has."""
    mark = rig.mark()
    at = _plate(rig)
    _on(rig)
    try:
        heard = rig.probe("PickMode.eye.sounds(%s)" % LOCK)
        assert "key-down" in heard and "key-up" in heard, "the lock key's sounds: %r" % (heard,)
        card = "root.find(PickMode.panes[0].contentItem, 'objectName', 'pickCard')"
        _over(rig, at, "Key id lockKey")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("PickMode.held !== null", True)
        rig.wait_probe("(%s)?.width > 0" % card, True)
        # up to the key itself, whatever of it the press held
        rig.wait_for(lambda: rig.probe("PickMode.facts.type === 'Key' || (PickMode.stepOut(0), false)"), 5, what="the key held")
        said = rig.probe("PickMode.sounds(PickMode.facts, PickMode.chain.map(c => c.facts))")
        assert said == {"names": heard, "of": ""}, said
        shown = rig.probe("(function(f) { return [f.visible, f.value]; })(root.find(%s, 'objectName', 'pickSounds'))" % card)
        assert shown == [True, ", ".join(heard)], shown
        assert "\nsounds: " + ", ".join(heard) + "\n" in rig.ipc("pick", "held"), rig.ipc("pick", "held")
        # a chip of the card's own: what its `sound` holds, first
        chip = rig.probe("PickMode.eye.sounds(root.find(%s, 'objectName', 'pickCopy'))" % card)
        assert chip[:1] == ["tick"], chip
        # the key's legend makes none: the key's, said to be the key's
        inner = rig.probe("(function(k) { const f = PickMode.eye.describe(k); const out = PickMode.eye.within(k).map(i => PickMode.eye.describe(i)); return [f.sounds, PickMode.sounds(f, out)]; })(PickMode.inner[0] ?? null)")
        if inner and inner[0] == []:
            assert inner[1]["names"] and inner[1]["of"] != "", inner
        # every name is a sound there is
        names = sorted({n.split(" ")[0] for n in heard + chip})
        known = rig.probe("Sounds.names")
        missing = [n for n in names if n not in known]
        assert not missing, "named on the card, but no such sound: %r" % (missing,)
    finally:
        _off(rig)
        rig.move(*REST)
        rig.ipc("checklist", "close")
        rig.wait_plate("checklist", False)
    assert not rig.log_errors(since=mark)


def check_keys_when_the_keyboard_is_taken(rig):
    """tools.pickKeys: the picker's window takes the keyboard while the
    mode is on, and the card is worked by its keys. Up steps out and Down
    back in, C copies, Escape leaves; the plate under it all stays out."""
    mark = rig.mark()
    rig.write_config({"tools": {"pickKeys": True}})
    rig.wait_probe("Config.tools.pickKeys", True)
    at = _plate(rig)
    _on(rig)
    try:
        _over(rig, at, "Key id lockKey")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("PickMode.held !== null", True)
        was = rig.probe("PickMode.line(PickMode.facts)")
        outer = rig.probe("PickMode.chain.map(c => PickMode.line(c.facts))")
        rig.key_until("Up", lambda: rig.probe("PickMode.line(PickMode.facts)") == outer[0], what="Up to step out")
        rig.key_until("Down", lambda: rig.probe("PickMode.line(PickMode.facts)") == was, what="Down to step back in")
        want = rig.ipc("pick", "held").strip()
        rig.key_until("c", lambda: (rig.probe("Quickshell.clipboardText") or "").strip() == want, what="C to copy")
        rig.key_until("Escape", lambda: rig.probe("PickMode.on") is False, what="Escape to leave")
        rig.wait_probe("PickMode.eye === null && PickMode.panes.length === 0", True)
        assert rig.plates()["checklist"] is True, "Escape went on to the plate"
    finally:
        _off(rig)
        rig.write_config({"tools": {"pickKeys": False}})
        rig.wait_probe("Config.tools.pickKeys", False)
        rig.move(*REST)
        rig.ipc("checklist", "close")
        rig.wait_plate("checklist", False)
    assert not rig.log_errors(since=mark)


def check_row_of_a_window_and_the_order(rig):
    """A work order's card in the shift log's window: the pointer over its
    title names the Txt, written in ShiftLogPane.qml, in the pane, in the
    window by its title, and the outline is drawn inside that window (the
    picker's own covers the screen, and the window's place is not known to
    it). A press holds it and opens nothing. ORDER hangs a new order with
    all of that as its description, leaves the mode, and has the shift log
    on the new card with its title open to be finished. Escape, with a
    window of the shell's holding the keyboard, leaves the mode and is not
    the window's."""
    mark = rig.mark()
    assert rig.ipc("shiftlog", "wo", "pick check order").strip() == "work order hung"
    win = log._open(rig, "open")
    try:
        rig.wait_probe("ShiftLog.leaf", "orders")
        _on(rig)
        spot = log._still(rig, lambda: rig.spot("text", "pick check order", top=log.PANE), "the order's title")
        rect = log._rect(rig)
        at = (rect[0] + spot[0], rect[1] + spot[1])
        lines = _over(rig, at, "ShiftLogPane id pane (modules/shiftlog/ShiftLogWindow.qml:")
        assert re.match(r"Txt( id \w+)? \(modules/shiftlog/ShiftLogPane\.qml:\d+\)$", lines[0]), lines
        assert "Txt" in _written(lines[0]), _written(lines[0])
        assert rig.probe("PickMode.underSpot.fills") is False
        # its outline is in the window it is in, not in the picker's
        assert rig.probe("(m => !!m && m.visible)(Array.from(PickMode.underSpot.top.children).find(c => c.objectName === 'pickMark'))") is True, "no outline in the window"
        changing = rig.probe("ShiftLog.pane.changing")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("PickMode.held !== null", True)
        assert rig.probe("PickMode.windowName") == "Shift Log"
        assert rig.probe("PickMode.facts.text") == "pick check order"
        rig.settle(0.3)
        assert rig.probe("ShiftLog.pane.changing") == changing, "the press reached the card"
        held = rig.ipc("pick", "held").strip()
        assert held.splitlines()[0].endswith("> Shift Log") and 'says: "pick check order"' in held, held
        # Escape is the picker's while the window has the keys
        rig.key("Escape")
        rig.wait_probe("PickMode.on", False)
        assert any(w["title"] == "Shift Log" for w in rig.windows())
        # ORDER
        _on(rig)
        _over(rig, at, "ShiftLogPane id pane")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe("PickMode.held !== null", True)
        before = rig.probe("ShiftLog.orders.length")
        said = rig.probe("PickMode.order()")
        assert said.startswith("work order hung: Txt (ShiftLogPane.qml:"), said
        rig.wait_probe("ShiftLog.orders.length", before + 1)
        made = rig.probe("ShiftLog.orders[0]")
        assert made["title"].startswith("Txt (ShiftLogPane.qml:") and made["title"].endswith(":"), made
        assert made["description"].strip() == held, (made["description"], held)
        rig.wait_probe("PickMode.on", False)
        rig.wait_probe("PickMode.eye === null && PickMode.panes.length === 0", True)
        rig.wait_probe("ShiftLog.pane.changing", made["id"])
        assert rig.probe("Array.from(PickMode.underSpot?.top?.children ?? []).length") == 0
        # CANCEL on that card takes the order back: none hangs, none is in
        # the archive, and a card opened later by hand only loses its edits
        assert rig.probe("ShiftLog.pane.fresh") == made["id"]
        rig.probe("ShiftLog.pane.endOrder(false)")
        rig.wait_probe("ShiftLog.orders.length", before)
        rig.settle(0.5)
        gone = rig.read_state("shiftlog-archive.json") or {}
        assert made["id"] not in str(gone), "the unhung order has a page in the archive"
        kept = rig.probe("ShiftLog.orders[0]")
        rig.probe("ShiftLog.pane.beginOrder(ShiftLog.orders[0])")
        rig.probe("ShiftLog.pane.endOrder(false)")
        rig.settle(0.3)
        assert rig.probe("ShiftLog.orders[0].id") == kept["id"], "CANCEL on a card opened by hand took the order"
    finally:
        _off(rig)
        rig.probe("ShiftLog.pane?.endOrder(false)")
        for o in rig.probe("ShiftLog.orders.map(o => o.id)"):
            rig.probe("ShiftLog.removeOrder(%r)" % o)
        rig.ipc("shiftlog", "close")
        rig.move(*REST)
    assert not rig.log_errors(since=mark)
