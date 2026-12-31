# tools/rig/checks/check_checklist.py
"""The checklist (services/Checklist.qml, modules/checklist/ChecklistPlate.qml):
an item added over IPC is a line on the plate and in checklist.json; a
click on a line ticks it, and again unticks it; items stand under their
group's heading, those of no group first; the mark at a line's end and
`checklist remove` take one off, CLEAR TICKED and `checklist clear` the
ticked ones; a line typed at the foot and Enter adds one; the list is back
after a restart of the shell, and follows a file changed by another hand;
at a large text size a long list stays on its plate and scrolls there;
a discrepancy is written on an item over IPC and from the key under the
mark at its line's end, in a box that slides out below it, takes the
typing, and is kept by Enter or SAVE and put away by Escape; what a file's
items hold that the shell has no name for is written back; and it comes
out from its key on the service bay's rail, and of the left
frame along a bar on the right."""

import re

from rig import on_rig

RIG = {"group": "checklist", "timeout": 180}

P = "root.panel('checklist', '')"

# every line and heading on the plate, top to bottom: [objectName, the
# item's id or "#" and the group, what it reads, ticked, struck out]
LINES = """(function(p) { const o = []; (function w(i) { if (!i || i.visible === false) return;
    if (i.objectName === 'checklistLine' || i.objectName === 'checklistHeading') {
        const t = (function f(k) { if (k.objectName === 'checklistWords') return k; for (const c of (k.children || [])) { const r = f(c); if (r) return r; } return null; })(i);
        o.push([i.objectName, i.modelData, i.heading ? i.modelData.slice(1) : t.text, i.done, !i.heading && t.font.strikeout, i.mapToItem(null, 0, 0).y]);
        return;
    }
    for (const k of (i.children || [])) w(k);
})(p.hitbox); o.sort((a, b) => a[5] - b[5]); return o.map(l => l.slice(0, 5)); })(%s)""" % P


def _named(name):
    """A probe expression for the item of that objectName on the plate."""
    return "root.find(%s.hitbox, 'objectName', '%s')" % (P, name)


def _lines(rig):
    return rig.probe(LINES)


def _items(rig):
    return rig.probe("Checklist.items.map(i => [i.text, i.group, i.done])")


def _file(rig):
    return [[i["text"], i["group"], i["done"]] for i in rig.read_state("checklist.json", {}).get("items", [])]


def _until(rig, get, want, what):
    """Wait until get() gives `want`; what it gave last is in the error."""
    def same():
        got = get()
        assert got == want, got
        return True
    rig.wait_for(same, what=what)


def _in_file(rig, want, what):
    _until(rig, lambda: _file(rig), want, what + " in checklist.json")


def _empty(rig):
    """Nothing on the list, the plate away, the line at its foot empty."""
    rig.ipc("checklist", "clearAll")
    rig.probe("(%s.locked = false, %s.text = '', true)" % (P, _named("checklistEntry")) if rig.probe(P + ".isOpen") else "true")
    rig.ipc("checklist", "close")
    rig.wait_probe("[%s.reveal === 0, Checklist.total]" % P, [True, 0])


def _out(rig):
    rig.ipc("checklist", "open")
    rig.wait_probe(P + ".reveal >= 1", True)


def _at(rig, ident):
    """The middle of that item's words on the screen, once the line stands still."""
    return rig.at_rest(lambda: rig.probe("(l => l && root.spot(root.find(l, 'objectName', 'checklistWords')))(root.find(%s.hitbox, 'modelData', '%s'))" % (P, ident)),
                       what="the line of " + ident)


def check_an_item_added_over_ipc_is_a_line_on_the_plate(rig):
    """`checklist add` prints the new item's id; the item is in
    checklist.json and, with the plate out, a line on it, with how many
    are ticked in the header. An empty list says so. No text is no item."""
    _empty(rig)
    mark = rig.mark()
    _out(rig)
    try:
        said = rig.probe("(t => [t.visible, t.text])(%s)" % _named("checklistEmpty"))
        assert said[0] is True and said[1].startswith("Nothing on the list"), said
        ident = rig.ipc("checklist", "add", "the bar's menu opens", "")
        assert re.fullmatch(r"[a-z0-9]{4}", ident), "no id for the new item: %r" % ident
        _until(rig, lambda: _lines(rig), [["checklistLine", ident, "the bar's menu opens", False, False]], "the item on the plate")
        _in_file(rig, [["the bar's menu opens", "", False]], "the item")
        kept = rig.read_state("checklist.json")["items"][0]
        assert sorted(kept) == ["created", "done", "group", "id", "text"] and kept["id"] == ident and kept["created"] > 1700000000000, kept
        assert rig.probe(_named("checklistCount") + ".text") == "0 OF 1"
        assert rig.ipc("checklist", "list") == "%s  [ ]  the bar's menu opens" % ident
        assert rig.ipc("checklist", "add", "   ", "") == "nothing to add: give it a text"
        assert rig.probe("Checklist.total") == 1
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _empty(rig)
    assert rig.ipc("checklist", "list") == "nothing on the list"


def check_a_click_on_a_line_ticks_it(rig):
    """A click on a line ticks its item: struck out on the plate, counted
    in the header, `done` in the file. A second click takes the tick off.
    Over IPC an item is ticked by its id or by words only it holds; words
    two items hold tick neither."""
    _empty(rig)
    a = rig.ipc("checklist", "add", "the menu opens", "")
    b = rig.ipc("checklist", "add", "the menu closes again", "")
    _out(rig)
    try:
        rig.click(*_at(rig, a))
        _until(rig, lambda: _lines(rig)[0], ["checklistLine", a, "the menu opens", True, True], "the first line ticked")
        _in_file(rig, [["the menu opens", "", True], ["the menu closes again", "", False]], "the tick")
        assert rig.probe("[%s.text, %s.text]" % (_named("checklistCount"), _named("checklistLeft"))) == ["1 OF 2", "1 LEFT"]
        rig.click(*_at(rig, a))
        _until(rig, lambda: _lines(rig)[0][3:], [False, False], "the tick taken off")
        _in_file(rig, [["the menu opens", "", False], ["the menu closes again", "", False]], "the tick taken off")
        # over IPC
        assert rig.ipc("checklist", "tick", "the menu").startswith("2 items hold that")
        assert _items(rig) == [["the menu opens", "", False], ["the menu closes again", "", False]]
        assert rig.ipc("checklist", "tick", "CLOSES") == "ticked: the menu closes again"
        assert rig.ipc("checklist", "tick", b) == "ticked already: the menu closes again"
        assert rig.ipc("checklist", "tick", a) == "ticked: the menu opens"
        assert rig.ipc("checklist", "tick", "no such thing") == "no item holds that"
        _until(rig, lambda: [l[3] for l in _lines(rig)], [True, True], "both ticked on the plate")
        assert rig.probe(_named("checklistLeft") + ".text") == "ALL DONE"
        assert rig.ipc("checklist", "list") == "%s  [x]  the menu opens\n%s  [x]  the menu closes again" % (a, b)
        assert rig.ipc("checklist", "untick", a) == "unticked: the menu opens"
        _in_file(rig, [["the menu opens", "", False], ["the menu closes again", "", True]], "the untick")
    finally:
        _empty(rig)


def check_items_stand_under_their_groups_heading(rig):
    """Items of no group come first, then each group under its heading, in
    the order the groups were first named, whatever order the items were
    added in. `list` says them in that order, each with its group."""
    _empty(rig)
    ids = [rig.ipc("checklist", "add", text, group) for text, group in
           (("b one", "Beta"), ("loose", ""), ("a one", "Alpha"), ("b two", "Beta"))]
    _out(rig)
    try:
        want = [["checklistLine", ids[1], "loose"], ["checklistHeading", "#Beta", "Beta"], ["checklistLine", ids[0], "b one"],
                ["checklistLine", ids[3], "b two"], ["checklistHeading", "#Alpha", "Alpha"], ["checklistLine", ids[2], "a one"]]
        _until(rig, lambda: [l[:3] for l in _lines(rig)], want, "the lines under their headings")
        assert rig.ipc("checklist", "list").splitlines() == [
            "%s  [ ]  loose" % ids[1], "%s  [ ]  Beta: b one" % ids[0], "%s  [ ]  Beta: b two" % ids[3], "%s  [ ]  Alpha: a one" % ids[2]]
        # a group's last item gone, its heading goes with it
        assert rig.ipc("checklist", "remove", ids[2]) == "removed: a one"
        _until(rig, lambda: [l[1] for l in _lines(rig)], [ids[1], "#Beta", ids[0], ids[3]], "Alpha's heading gone")
    finally:
        _empty(rig)


def check_the_mark_at_a_lines_end_takes_it_off(rig):
    """The mark that takes a line off shows only while the pointer is on
    the line; a click on it removes that item and no other, and ticks
    nothing. `checklist remove` does the same by id or by words."""
    _empty(rig)
    a, b, c = [rig.ipc("checklist", "add", t, "") for t in ("first", "second", "third")]
    # (the check before left the pointer where these lines come out)
    rig.move(rig.size[0] // 2, rig.size[1] // 2)
    _out(rig)
    try:
        off = "(l => root.find(l, 'objectName', 'checklistOff'))(root.find(%s.hitbox, 'modelData', '%s'))" % (P, b)
        rig.wait_probe(off + " === null", True, 5)
        rig.move(*_at(rig, b))
        rig.wait_probe(off + " !== null", True, 5)
        rig.click(*rig.probe("root.spot(%s)" % off))
        _until(rig, lambda: [l[1] for l in _lines(rig)], [a, c], "the second line gone")
        _in_file(rig, [["first", "", False], ["third", "", False]], "the removal")
        assert rig.ipc("checklist", "remove", "THIRD") == "removed: third"
        assert rig.ipc("checklist", "remove", "third") == "no item holds that"
        _in_file(rig, [["first", "", False]], "the removal over IPC")
    finally:
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        _empty(rig)


def check_clear_takes_the_ticked_ones_off(rig):
    """CLEAR TICKED is dead with nothing ticked; with some, it takes those
    off and leaves the rest. `checklist clear` says how many went, and
    `clearAll` empties the list."""
    _empty(rig)
    a, b, c, d = [rig.ipc("checklist", "add", t, "G" if t == "three" else "") for t in ("one", "two", "three", "four")]
    _out(rig)
    try:
        key = _named("checklistClear")
        assert rig.probe(key + ".enabled") is False
        assert rig.ipc("checklist", "clear") == "nothing ticked"
        rig.ipc("checklist", "tick", a)
        rig.ipc("checklist", "tick", c)
        rig.wait_probe(key + ".enabled", True, 5)
        rig.click(*rig.at_rest(lambda: rig.probe("root.spot(%s)" % key)))
        _until(rig, lambda: [l[1] for l in _lines(rig)], [b, d], "the ticked ones gone")
        _in_file(rig, [["two", "", False], ["four", "", False]], "what was left")
        rig.ipc("checklist", "tick", d)
        assert rig.ipc("checklist", "clear") == "1 ticked taken off, 1 left"
        assert rig.ipc("checklist", "clearAll") == "1 taken off"
        assert rig.ipc("checklist", "clearAll") == "nothing on the list"
        _in_file(rig, [], "the empty list")
    finally:
        _empty(rig)


def check_a_line_typed_and_enter_adds_an_item(rig):
    """With the plate out its line has the keyboard: what is typed and
    Enter is a new item, and the line is empty for the next. "group: text"
    goes under a group there already is and is otherwise the item as
    typed. The first Escape empties the line, the second puts the plate
    away."""
    _empty(rig)
    rig.ipc("checklist", "add", "from a script", "After the rebuild")
    _out(rig)
    try:
        entry = _named("checklistEntry")
        # (sway gives a layer the keyboard only after a click)
        rig.click(*rig.at_rest(lambda: rig.probe("root.spot(%s)" % entry)))
        rig.type("typed by hand", enter=True)
        _until(rig, lambda: _items(rig)[1:], [["typed by hand", "", False]], "the typed item")
        rig.wait_probe(entry + ".text", "", 5)
        rig.type("after the rebuild: the slot lights", enter=True)
        rig.type("No such group: stays as typed", enter=True)
        want = [["from a script", "After the rebuild", False], ["typed by hand", "", False], ["the slot lights", "After the rebuild", False],
                ["No such group: stays as typed", "", False]]
        _until(rig, lambda: _items(rig), want, "the typed items")
        _in_file(rig, want, "the typed items")
        _until(rig, lambda: [l[2] for l in _lines(rig)], ["typed by hand", "No such group: stays as typed", "After the rebuild", "from a script", "the slot lights"], "the typed lines on the plate")
        rig.type("not wanted")
        rig.wait_probe(entry + ".text", "not wanted", 5)
        rig.key("Escape")
        rig.wait_probe("[%s.text, %s.isOpen]" % (entry, P), ["", True], 5)
        rig.key("Escape")
        rig.wait_probe(P + ".reveal === 0", True)
        assert _items(rig) == want
    finally:
        _empty(rig)


def check_the_list_is_back_after_a_restart(rig):
    """What is on the list, ticked or not, group and all, is there again
    after the shell has been restarted, with the ids it had."""
    _empty(rig)
    a = rig.ipc("checklist", "add", "kept, and ticked", "Kept")
    b = rig.ipc("checklist", "add", "kept, not ticked", "")
    rig.ipc("checklist", "tick", a)
    want = [["kept, and ticked", "Kept", True], ["kept, not ticked", "", False]]
    _in_file(rig, want, "the list")
    try:
        rig.restart_shell()
        rig.wait_probe("Checklist.loaded && Checklist.items.map(i => [i.id, i.text, i.group, i.done])", [[a, "kept, and ticked", "Kept", True], [b, "kept, not ticked", "", False]], 15)
        _out(rig)
        _until(rig, lambda: [l[1:4] for l in _lines(rig)], [[b, "kept, not ticked", False], ["#Kept", "Kept", False], [a, "kept, and ticked", True]], "the list on the plate after the restart")
    finally:
        _empty(rig)


def check_a_file_changed_by_another_hand_is_taken(rig):
    """checklist.json written by another program is the list from then on:
    an item with no id is given one, one with no text is left out, and the
    next change through the shell is made on it. (The shell started with
    the file there: StateFile watches no file made after its start.)"""
    _empty(rig)
    rig.ipc("checklist", "add", "the shell's own", "")
    _in_file(rig, [["the shell's own", "", False]], "the first item")
    # (a file that was not there as the shell started is not watched: on a
    # rig of this check's own the list's first file is only just made)
    rig.restart_shell()
    rig.wait_probe("Checklist.loaded && Checklist.total", 1, 15)
    try:
        rig.write_state("checklist.json", {"items": [{"id": "hand", "text": "written by hand", "group": "Hand", "done": True, "created": 1},
                                                    {"text": "with no id"}, {"id": "none", "text": "  "}]})
        _until(rig, lambda: _items(rig), [["written by hand", "Hand", True], ["with no id", "", False]], "the file taken")
        ids = rig.probe("Checklist.items.map(i => i.id)")
        assert ids[0] == "hand" and re.fullmatch(r"[a-z0-9]{4}", ids[1]), ids
        assert rig.ipc("checklist", "tick", "with no id") == "ticked: with no id"
        _in_file(rig, [["written by hand", "Hand", True], ["with no id", "", True]], "the change made on it")
    finally:
        _empty(rig)


def check_a_long_list_fits_its_plate_at_a_large_text_size(rig):
    """At appearance.fontScale 1.3, with thirty items (a sentence long, one
    a single long word) under headings: the plate is whole on the screen,
    each line's words are wrapped inside it and none cut, the header's
    count and the foot's key are read whole, and the list is longer than
    its glass and scrolls there. A tick far down the list leaves it where
    it was scrolled to."""
    _empty(rig)
    was = rig.probe("Config.appearance.fontScale")
    try:
        rig.probe("Config.appearance.fontScale = 1.3")
        ids = []
        for n in range(30):
            text = "W" * 70 if n == 3 else "Item %d: after the rebuild, open the bar's menu and see that EDIT BAR lists every entry in its order" % n
            ids.append(rig.ipc("checklist", "add", text, "" if n < 4 else "After the rebuild" if n < 18 else "On the other machine"))
        rig.ipc("checklist", "tick", ids[1])
        _out(rig)
        rig.settle(0.5)
        rig.shot("checklist-large-text")
        x, y, w, h = rig.probe("(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.hitbox)" % P)
        assert x >= 0 and y >= 0 and x + w <= rig.size[0] and y + h <= rig.size[1], "the plate is off the screen: %s on %s" % ([x, y, w, h], rig.size)
        # every text on the plate: inside it, and not cut
        texts = rig.probe("""(function(p) { const o = [], box = p.hitbox.mapToItem(null, 0, 0, p.hitbox.width, p.hitbox.height); (function w(i) {
            if (!i || i.visible === false) return;
            if (i.text !== undefined && i.truncated !== undefined && i.text !== '' && i.width > 0) {
                const r = i.mapToItem(null, 0, 0, i.width, i.height);
                o.push([String(i.text).slice(0, 24), i.truncated, r.x >= box.x - 0.5 && r.x + Math.min(i.width, i.contentWidth) <= box.x + box.width + 0.5, i.objectName]);
            }
            for (const k of (i.children || [])) w(k);
        })(p.hitbox); return o; })(%s)""" % P)
        assert len(texts) > 30, texts
        bad = [t for t in texts if t[1] or not t[2]]
        assert not bad, "texts cut or past the plate's sides: %s" % bad
        assert rig.probe(_named("checklistCount") + ".text") == "1 OF 30"
        # the list: longer than its glass, which is inside the plate
        view = _named("checklistView")
        top, tall, full = rig.probe("(v => [v.mapToItem(null, 0, 0).y, v.height, v.contentHeight])(%s)" % view)
        assert full > tall + 100, "thirty long items do not overflow the glass: %s in %s" % (full, tall)
        assert top >= y and top + tall <= y + h, "the list's glass is not on the plate: %s, %s in %s" % (top, tall, [y, h])
        foot = rig.probe("(k => (r => [r.y, r.y + r.height])(k.mapToItem(null, 0, 0, k.width, k.height)))(%s)" % _named("checklistClear"))
        assert top + tall <= foot[0] and foot[1] <= y + h, "the foot's key is not under the list on the plate: %s" % foot
        # it scrolls, and a tick down there leaves it where it is
        rig.move(x + w / 2, top + tall / 2)
        rig.wheel(6)
        rig.wait_probe(view + ".contentY > 100", True, 5)
        rig.probe("(v => (v.contentY = v.contentHeight - v.height, true))(%s)" % view)
        at = rig.probe(view + ".contentY")
        rig.click(*_at(rig, ids[29]))
        rig.wait_probe("Checklist.items[29].done", True, 5)
        rig.settle(0.3)
        assert abs(rig.probe(view + ".contentY") - at) <= 1, "the list moved as a line was ticked: %s from %s" % (rig.probe(view + ".contentY"), at)
        rig.shot("checklist-large-text-end")
    finally:
        rig.probe("Config.appearance.fontScale = %s" % was)
        _empty(rig)


def _on_line(ident, name):
    """A probe expression for the item of that objectName on that item's line."""
    return "(l => l && root.find(l, 'objectName', '%s'))(root.find(%s.hitbox, 'modelData', '%s'))" % (name, P, ident)


def _spot(rig, expr, what):
    return rig.at_rest(lambda: rig.probe("(i => i && i.visible ? root.spot(i) : null)(%s)" % expr), what=what)


def _box_out(rig, ident, out=True):
    """Wait for the discrepancy box of that item to be all out (or gone)."""
    rig.wait_probe("(l => [l.noting, l.out])(root.find(%s.hitbox, 'modelData', '%s'))" % (P, ident), [True, 1] if out else [False, 0], 5)


def _note_key(rig, ident):
    """Click the discrepancy key of that item's line (it shows under the pointer)."""
    rig.move(*_at(rig, ident))
    rig.click(*_spot(rig, _on_line(ident, "checklistNote"), "the discrepancy key"))


def check_a_discrepancy_is_written_over_ipc(rig):
    """`checklist discrepancy` writes one on the item named by id or by
    words, in place of the one it had; it is in checklist.json, under the
    item in `list`, and `discrepancies` prints only the items that have
    one, group and all, in full. "" takes it off, and the item's key with
    it. A tick leaves it where it is."""
    _empty(rig)
    a = rig.ipc("checklist", "add", "the menu opens", "After the rebuild")
    b = rig.ipc("checklist", "add", "the slot lights", "")
    try:
        assert rig.ipc("checklist", "discrepancies") == "no discrepancies written"
        long = "it opens under the bar, and  its last row is cut; " + "seen twice " * 30
        assert rig.ipc("checklist", "discrepancy", a, long) == "discrepancy written: the menu opens"
        said = " ".join(long.split())
        _until(rig, lambda: rig.read_state("checklist.json")["items"][0].get("discrepancy"), said, "the discrepancy in checklist.json")
        assert "discrepancy" not in rig.read_state("checklist.json")["items"][1]
        assert rig.probe("Checklist.written") == 1
        assert rig.ipc("checklist", "discrepancies") == "%s  [ ]  After the rebuild: the menu opens\n      discrepancy: %s" % (a, said)
        assert rig.ipc("checklist", "list") == "%s  [ ]  the slot lights\n%s  [ ]  After the rebuild: the menu opens\n      discrepancy: %s" % (b, a, said)
        assert rig.ipc("checklist", "discrepancy", a, long) == "written already: the menu opens"
        assert rig.ipc("checklist", "discrepancy", "no such thing", "x") == "no item holds that"
        assert rig.ipc("checklist", "tick", a) == "ticked: the menu opens"
        assert rig.ipc("checklist", "discrepancy", "SLOT", "stays dark") == "discrepancy written: the slot lights"
        assert rig.ipc("checklist", "discrepancies") == "%s  [ ]  the slot lights\n      discrepancy: stays dark\n%s  [x]  After the rebuild: the menu opens\n      discrepancy: %s" % (b, a, said)
        assert rig.ipc("checklist", "discrepancy", a, "") == "discrepancy taken off: the menu opens"
        assert rig.ipc("checklist", "discrepancy", a, " ") == "none written: the menu opens"
        _until(rig, lambda: [sorted(i) for i in rig.read_state("checklist.json")["items"]],
               [["created", "done", "group", "id", "text"], ["created", "discrepancy", "done", "group", "id", "text"]], "the keys of the two items in the file")
    finally:
        _empty(rig)


def check_what_an_item_holds_besides_is_written_back(rig):
    """A checklist.json from before discrepancies loads as it is, and
    gains nothing by a change; a field an item holds that this build has no
    name for (a later build's) is still in the file after a change made
    through the shell, as is a discrepancy written by another hand."""
    _empty(rig)
    rig.ipc("checklist", "add", "the shell's own", "")
    _in_file(rig, [["the shell's own", "", False]], "the first item")
    rig.restart_shell()
    rig.wait_probe("Checklist.loaded && Checklist.total", 1, 15)
    try:
        rig.write_state("checklist.json", {"items": [{"id": "olda", "text": "from an old build", "group": "", "done": False, "created": 5},
                                                    {"id": "newa", "text": "from a later build", "group": "G", "done": False, "created": 6, "owner": {"who": "x"}, "discrepancy": "by hand"}]})
        _until(rig, lambda: _items(rig), [["from an old build", "", False], ["from a later build", "G", False]], "the file taken")
        assert rig.probe("Checklist.items.map(i => i.discrepancy ?? null)") == [None, "by hand"]
        assert rig.ipc("checklist", "tick", "olda") == "ticked: from an old build"
        _until(rig, lambda: rig.read_state("checklist.json")["items"],
               [{"id": "olda", "text": "from an old build", "group": "", "done": True, "created": 5},
                {"id": "newa", "text": "from a later build", "group": "G", "done": False, "created": 6, "owner": {"who": "x"}, "discrepancy": "by hand"}], "the file after a tick")
    finally:
        _empty(rig)


def check_the_key_under_the_mark_writes_a_discrepancy(rig):
    """With the pointer on a line, a key stands right under the mark that
    takes the line off, and says ADD DISCREPANCY. A click on it slides a
    box out below the line, which has the keyboard: letters and spaces
    typed land in it, tick nothing and add no item; Enter keeps them on the
    item, in amber under its words, and the box goes. The key then says
    EDIT, the box comes out with what is written, Escape puts it away
    with nothing changed, SAVE keeps a change, and TAKE OFF removes it."""
    _empty(rig)
    a = rig.ipc("checklist", "add", "the menu opens", "")
    b = rig.ipc("checklist", "add", "the menu closes again", "")
    rig.move(rig.size[0] // 2, rig.size[1] // 2)
    _out(rig)
    mark = rig.mark()
    try:
        key = _on_line(a, "checklistNote")
        # (root.find passes over what is not shown)
        rig.wait_probe(key + " === null", True, 5)
        rig.move(*_at(rig, a))
        rig.wait_probe(key + " !== null", True, 5)
        off = rig.probe("(k => (r => [r.x, r.y, r.width, r.height])(k.mapToItem(null, 0, 0, k.width, k.height)))(%s)" % _on_line(a, "checklistOff"))
        at = rig.probe("(k => (r => [r.x, r.y, r.width, r.height])(k.mapToItem(null, 0, 0, k.width, k.height)))(%s)" % key)
        assert abs(at[0] - off[0]) <= 1 and off[1] + off[3] <= at[1] <= off[1] + off[3] + 4, "the key is not right under the mark: %s under %s" % (at, off)
        line = rig.probe("(l => (r => [r.y, r.y + r.height])(l.mapToItem(null, 0, 0, l.width, l.height)))(root.find(%s.hitbox, 'modelData', '%s'))" % (P, a))
        assert at[1] + at[3] <= line[1] + 1, "the key hangs out of its line: %s in %s" % (at, line)
        assert rig.probe(key + ".tip") == "Add discrepancy"
        rig.click(*rig.probe("root.spot(%s)" % key))
        _box_out(rig, a)
        field = _on_line(a, "checklistNoteIn")
        top = rig.probe("[%s.mapToItem(null, 0, 0).y, root.find(%s.hitbox, 'modelData', '%s').mapToItem(null, 0, 0).y]" % (field, P, b))
        assert line[0] < top[0] < top[1], "the box is not between its line and the next: %s, line %s" % (top, line)
        rig.shot("checklist-discrepancy-box")
        # (sway gives a layer the keyboard only after a click: that click
        # was the key's)
        rig.type("it opens under the bar")
        rig.wait_probe(field + ".text", "it opens under the bar", 5)
        assert rig.probe("[%s.text, Checklist.ticked, Checklist.total]" % _named("checklistEntry")) == ["", 0, 2]
        rig.key("Return")
        _box_out(rig, a, False)
        _until(rig, lambda: rig.probe("Checklist.items.map(i => [i.done, i.discrepancy ?? null])"), [[False, "it opens under the bar"], [False, None]], "the discrepancy kept")
        said = _on_line(a, "checklistSaid")
        assert rig.probe("(t => [t.visible, t.text, t.color === Colours.displayHazard])(%s)" % said) == [True, "it opens under the bar", True]
        assert rig.probe(_on_line(b, "checklistSaid") + " === null") is True
        # under its words, over the next line
        ys = rig.probe("[root.spot(%s)[1], root.spot(%s)[1], root.find(%s.hitbox, 'modelData', '%s').mapToItem(null, 0, 0).y]" % (_on_line(a, "checklistWords"), said, P, b))
        assert ys[0] < ys[1] < ys[2], "the discrepancy is not under its item's words: %s" % ys
        # a click on the line still ticks it, and the discrepancy stays
        rig.click(*_at(rig, a))
        _until(rig, lambda: rig.probe("Checklist.items.map(i => [i.done, i.discrepancy ?? null])")[0], [True, "it opens under the bar"], "the line ticked with its discrepancy")
        # again: what is written is in the box; Escape keeps it as it was
        rig.wait_probe(key + ".tip", "Edit discrepancy", 5)
        _note_key(rig, a)
        _box_out(rig, a)
        rig.wait_probe(field + ".text", "it opens under the bar", 5)
        rig.type(" and stays")
        rig.wait_probe(field + ".text", "it opens under the bar and stays", 5)
        rig.key("Escape")
        _box_out(rig, a, False)
        assert rig.probe("[Checklist.items[0].discrepancy, %s.isOpen]" % P) == ["it opens under the bar", True]
        # SAVE keeps a change; a click in the box ticks nothing
        _note_key(rig, a)
        _box_out(rig, a)
        rig.click(*_spot(rig, field, "the box's field"))
        rig.key("ctrl+End")
        rig.type(" twice")
        rig.wait_probe(field + ".text", "it opens under the bar twice", 5)
        rig.click(*_spot(rig, _on_line(a, "checklistNoteSave"), "SAVE"))
        _until(rig, lambda: rig.probe("Checklist.items.map(i => [i.done, i.discrepancy ?? null])"), [[True, "it opens under the bar twice"], [False, None]], "the change kept by SAVE")
        # the plate's own line has the keyboard again
        _box_out(rig, a, False)
        rig.type("typed after", enter=True)
        _until(rig, lambda: [i[0] for i in _items(rig)], ["the menu opens", "the menu closes again", "typed after"], "an item typed after the box went")
        # TAKE OFF
        _note_key(rig, a)
        _box_out(rig, a)
        rig.click(*_spot(rig, _on_line(a, "checklistNoteOff"), "TAKE OFF"))
        _until(rig, lambda: rig.probe("Checklist.items.map(i => i.discrepancy ?? null)"), [None, None, None], "the discrepancy taken off")
        rig.wait_probe(said + " === null", True, 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(%s.endNote(false), true)" % P)
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        _empty(rig)


def check_a_discrepancy_fits_its_plate_at_a_large_text_size(rig):
    """At appearance.fontScale 1.35 a long discrepancy is wrapped under its
    item and not cut, and the box it is written in, with its keys, is whole
    on the plate; what is typed stays in the box while the plate is away."""
    _empty(rig)
    was = rig.probe("Config.appearance.fontScale")
    try:
        rig.probe("Config.appearance.fontScale = 1.35")
        a = rig.ipc("checklist", "add", "Open the bar's menu after the rebuild and see that EDIT BAR lists every entry in its order", "After the rebuild")
        b = rig.ipc("checklist", "add", "short", "After the rebuild")
        rig.ipc("checklist", "discrepancy", a, "EDIT BAR lists the entries of the other bar, and the last two are cut off at the foot of the menu " + "W" * 60)
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        _out(rig)
        _note_key(rig, b)
        _box_out(rig, b)
        rig.type("a long thing typed in the box so that it wraps on to a second line of it")
        field = _on_line(b, "checklistNoteIn")
        rig.wait_probe(field + ".lineCount > 1", True, 5)
        rig.settle(0.4)
        rig.shot("checklist-discrepancy-large-text")
        x, y, w, h = rig.probe("(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.hitbox)" % P)
        assert x >= 0 and y >= 0 and x + w <= rig.size[0] and y + h <= rig.size[1], "the plate is off the screen: %s on %s" % ([x, y, w, h], rig.size)
        texts = rig.probe("""(function(p) { const o = [], box = p.hitbox.mapToItem(null, 0, 0, p.hitbox.width, p.hitbox.height); (function w(i) {
            if (!i || i.visible === false) return;
            if (i.text !== undefined && i.truncated !== undefined && i.text !== '' && i.width > 0) {
                const r = i.mapToItem(null, 0, 0, i.width, i.height);
                o.push([String(i.text).slice(0, 24), i.truncated, r.x >= box.x - 0.5 && r.x + Math.min(i.width, i.contentWidth) <= box.x + box.width + 0.5, i.objectName]);
            }
            for (const k of (i.children || [])) w(k);
        })(p.hitbox); return o; })(%s)""" % P)
        bad = [t for t in texts if t[1] or not t[2]]
        assert not bad, "texts cut or past the plate's sides: %s" % bad
        assert [t for t in texts if t[3] == "checklistSaid"], texts
        for name in ("checklistNoteIn", "checklistNoteSave"):
            r = rig.probe("(k => (r => [r.x, r.y, r.width, r.height])(k.mapToItem(null, 0, 0, k.width, k.height)))(%s)" % _on_line(b, name))
            assert r[0] >= x and r[0] + r[2] <= x + w and r[1] >= y and r[1] + r[3] <= y + h, "%s is not on the plate: %s in %s" % (name, r, [x, y, w, h])
        # away and out again: the box is still out, with what was typed
        rig.ipc("checklist", "close")
        rig.wait_probe(P + ".reveal === 0", True)
        _out(rig)
        _box_out(rig, b)
        assert rig.probe(field + ".text").startswith("a long thing typed in the box")
        assert rig.probe("Checklist.items[1].discrepancy ?? null") is None
    finally:
        rig.probe("(%s.endNote(false), true)" % P)
        rig.probe("Config.appearance.fontScale = %s" % was)
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        _empty(rig)


@on_rig(config={"windows": {"vimFields": True}})
def check_the_discrepancy_box_with_vim_fields_on(rig):
    """With windows.vimFields on the box types at once (insert mode); the
    first Escape is Vim's and leaves the box out, the second puts it away;
    Enter keeps what was typed."""
    _empty(rig)
    a = rig.ipc("checklist", "add", "the menu opens", "")
    rig.move(rig.size[0] // 2, rig.size[1] // 2)
    _out(rig)
    try:
        assert rig.probe("Config.windows.vimFields") is True
        _note_key(rig, a)
        _box_out(rig, a)
        field = _on_line(a, "checklistNoteIn")
        rig.type("a b c")
        rig.wait_probe(field + ".text", "a b c", 5)
        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe("(l => l.noting)(root.find(%s.hitbox, 'modelData', '%s'))" % (P, a)) is True, "Vim's Escape put the box away"
        # (normal mode: x takes the letter under the cursor)
        rig.type("x")
        rig.wait_probe(field + ".text", "a b ", 5)
        rig.key("Return")
        _box_out(rig, a, False)
        _until(rig, lambda: rig.probe("Checklist.items[0].discrepancy ?? null"), "a b", "the discrepancy kept from normal mode")
        _note_key(rig, a)
        _box_out(rig, a)
        rig.key("Escape")
        rig.key("Escape")
        _box_out(rig, a, False)
        assert rig.probe("[Checklist.items[0].discrepancy, Checklist.ticked, %s.isOpen]" % P) == ["a b", 0, True]
    finally:
        rig.probe("(%s.endNote(false), true)" % P)
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        _empty(rig)


BAY = ("(function walk(i) { if (!i) return null; if (i.edge !== undefined && i.bodyTop !== undefined && i.fingered !== undefined) return i;"
       " for (const k of (i.children || [])) { const f = walk(k); if (f) return f; } return null; })(root.frame('').contentItem)")


def check_it_comes_out_of_the_bay_and_of_the_left_frame(rig):
    """With the tools in the service bay (border.tools "bay") and the bar on
    the right, the rail has a CHECKLIST key that says how many items are
    left; a click on it brings the plate out of the left frame, where a
    click on a line still ticks it and what is on it reads the right way
    round."""
    _empty(rig)
    side, tools = rig.probe("[Config.bar.side, Config.border.tools]")
    try:
        rig.write_config({"bar": {"side": "right"}, "border": {"tools": "bay"}})
        rig.wait_probe("[%s.mirrored, FrameTools.bay]" % P, [True, True])
        ident = rig.ipc("checklist", "add", "read from the left frame", "")
        rig.ipc("bay", "open")
        rig.wait_probe(BAY + ".shown", True, 5)
        assert "checklist" in rig.probe(BAY + ".tools"), rig.probe(BAY + ".tools")
        assert rig.probe("(b => [b.legend('checklist'), b.readout('checklist')])(%s)" % BAY) == ["CHECKLIST", "1 LEFT"]
        rig.settle(0.4)
        y = rig.probe("(b => b.y + b.zoneY(b.tools.indexOf('checklist')) + b.keyH / 2)(%s)" % BAY)
        rig.click(50, round(y))
        rig.wait_probe(P + ".reveal >= 1", True)
        rig.wait_probe(BAY + ".shown", False, 5)
        x, _, w, _ = rig.probe("(b => (r => [r.x, r.y, r.width, r.height])(b.mapToItem(null, 0, 0, b.width, b.height)))(%s.hitbox)" % P)
        assert x < 40 and w > 200, "the plate is not out of the left frame: %s" % [x, w]
        rig.shot("checklist-left-frame")
        # the title starts left of the count: not read backwards
        ends = rig.probe("[root.spot(root.find(%s.hitbox, 'text', 'CHECKLIST'))[0], root.spot(%s)[0]]" % (P, _named("checklistCount")))
        assert ends[0] < ends[1], "the header reads backwards: %s" % ends
        rig.click(*_at(rig, ident))
        _until(rig, lambda: _items(rig), [["read from the left frame", "", True]], "the line ticked in the left frame")
        assert rig.probe("%s.readout('checklist')" % BAY) == "ALL DONE"
    finally:
        rig.write_config({"bar": {"side": side}, "border": {"tools": tools}})
        rig.wait_probe("[%s.mirrored, FrameTools.bay]" % P, [side == "right", tools == "bay"])
        rig.move(rig.size[0] // 2, rig.size[1] // 2)
        _empty(rig)
