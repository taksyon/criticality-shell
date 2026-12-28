# tools/rig/checks/check_text_cursor.py
"""The pointer over a text box is the text cursor (an I-beam), all over the
box and not only on the line of text in it (components/TextReach.qml), and
a press beside the text types there. What lies over a window or a list to
catch the wheel (PinchLens, Coast) leaves the cursor of what is under it
as it is. Read from what the shell asks the compositor for (its
wp_cursor_shape requests), so what is checked is what is seen. The static
check holds every new field and every such area to it."""

import os
import re
import sys

from rig import REPO, static

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_vim_fields import _body, _code  # noqa: E402

RIG = {"group": "textcursor", "timeout": 120, "env": {"WAYLAND_DEBUG": "client"},
       "sway_config": ['for_window [title="^(Shift calendar|Shift Log)$"] floating enable, border none']}

# ---- every field, every area over others ------------------------------------

# (file, the field's id): why no TextReach (or a Display's `field`) names it.
# A field that says `readOnly: true` is only read, and a TextField is its
# own box: neither needs a line here.
OWN_BOX = {
    ("modules/reader/ReaderPane.qml", "box"): "the margin round it is the page's own",
    ("modules/settings/ListEditor.qml", "word"): "beside it is the row, which a press picks",
    ("modules/assistant/AttachmentChips.qml", "nameEdit"): "it fills its place on the chip",
    ("modules/assistant/NameField.qml", "field"): "its box has an area of its own, which keeps the row's click out too",
    ("modules/assistant/MessageBox.qml", "entry"): "its box has an area of its own",
    ("modules/editor/CodeBuffer.qml", "edit"): "the text editor's, with an area of its own over the text",
    ("modules/planner/PlannerPane.qml", "notesIn"): "it fills its box, its padding in it",
    ("modules/shiftlog/ShiftLogPane.qml", "padText"): "it fills its box, its padding in it",
    ("modules/shiftlog/ShiftLogPane.qml", "orderDesc"): "it fills its box, its padding in it",
    ("modules/shiftlog/ShiftLogPane.qml", "descIn"): "it fills its box, its padding in it",
    ("modules/shiftlog/ShiftLogPane.qml", "summaryIn"): "it fills its box, its padding in it",
}

ITEM = re.compile(r"\b(TextInput|TextEdit|TextField|TextArea|MouseArea)\s*\{")


def _wrong(text):
    """[(line, id, what is wrong)] for the fields and areas of a QML file."""
    code = _code(text)
    out = []
    for m in ITEM.finditer(code):
        own, inner = _body(code, m.end() - 1)
        line = text.count("\n", 0, m.start()) + 1
        fid = re.search(r"^\s*id:\s*(\w+)", own, re.M)
        fid = fid.group(1) if fid else ""
        if m.group(1) == "MouseArea":
            if re.search(r"^\s*acceptedButtons:\s*Qt\.NoButton\s*$", own, re.M) and not re.search(r"^\s*cursorShape:", own, re.M):
                out.append((line, fid, "a MouseArea that takes no buttons gives everything under it an arrow: "
                                       "`cursorShape: undefined` (or the shape it is there for)"))
            continue
        if re.search(r"^\s*readOnly:\s*true\s*$", own, re.M):
            continue
        # (a TextEdit has the cursor of itself, a TextInput has not)
        if m.group(1) in ("TextInput", "TextField") and not any(t == "TextScroll" for t, _ in inner):
            out.append((line, fid, "no TextScroll in it"))
        if m.group(1) in ("TextInput", "TextEdit") and not (fid and re.search(r"\bfield:\s*%s\s*$" % fid, code, re.M)):
            out.append((line, fid, "no TextReach (or Display's `field`) for the box it is in"))
    return out


@static
def check_every_text_box_has_the_text_cursor():
    """Every field that can be typed in has the text cursor over the whole
    of its box, or a line in OWN_BOX that says how it comes by it; every
    area that only catches the wheel leaves the cursor alone."""
    good = "Item {\n TextReach {\n field: a\n }\n TextInput {\n id: a\n TextScroll {}\n }\n}"
    for text, bad in [(good, False), (good.replace("TextScroll {}", ""), True), (good.replace("field: a", "field: b"), True),
                      ("TextEdit {\n readOnly: true\n}", False), ("T.TextField {\n TextScroll {}\n}", False),
                      ("MouseArea {\n acceptedButtons: Qt.NoButton\n}", True),
                      ("MouseArea {\n acceptedButtons: Qt.NoButton\n cursorShape: undefined\n}", False),
                      ("MouseArea {\n onClicked: x()\n}", False)]:
        assert bool(_wrong(text)) is bad, "read wrongly: %r" % text
    wrong, excused, some = [], set(), 0
    for top in ("apps", "components", "config", "modules", "services"):
        for d, _, fs in os.walk(os.path.join(REPO, top)):
            for f in sorted(fs):
                if not f.endswith(".qml"):
                    continue
                path = os.path.join(d, f)
                name = os.path.relpath(path, REPO)
                with open(path, encoding="utf-8") as fh:
                    text = fh.read()
                some += len(re.findall(r"\b(?:TextInput|TextEdit|TextField)\s*\{", text))
                for line, fid, what in _wrong(text):
                    if (name, fid) in OWN_BOX and "TextReach" in what:
                        excused.add((name, fid))
                    else:
                        wrong.append("%s:%d %s: %s" % (name, line, fid or "(no id)", what))
    assert some > 40, "only %d text items found" % some
    assert not wrong, "the cursor over these is wrong:\n  " + "\n  ".join(wrong)
    assert excused == set(OWN_BOX), "OWN_BOX names fields that need no line there: %s" % sorted(set(OWN_BOX) - excused)
    return "%d text items, %d excused" % (some, len(excused))


# ---- what is asked of the compositor ----------------------------------------

ARROW, HAND, TEXT = 1, 4, 9
SHAPE = re.compile(r"wp_cursor_shape_device_v1[@#]\d+\.set_shape\(\d+, (\d+)\)")


def _shape(rig, x, y):
    """The cursor the shell last asked for, with the pointer at x, y."""
    rig.move(round(x) - 1, round(y))
    rig.move(round(x), round(y))
    rig.settle(0.25)
    with open(rig.shell_log, errors="replace") as f:
        said = SHAPE.findall(f.read())
    return int(said[-1]) if said else ARROW


def _box(rig, item, title=None):
    """The item's box on the screen, in the window of that title."""
    x, y, w, h = rig.probe("(b => { const p = b.mapToItem(null, 0, 0); const q = b.mapToItem(null, b.width, b.height); return [p.x, p.y, q.x - p.x, q.y - p.y]; })(%s)" % item)
    if title:
        at = [v for v in rig.windows() if v["title"] == title][0]["rect"]
        x, y = x + at[0], y + at[1]
    return x, y, w, h


def _all_over(rig, box, what):
    x, y, w, h = box
    for dx, dy in ((4, h / 2), (w / 2, 3), (w / 2, h / 2), (w / 2, h - 4), (w - 5, h / 2)):
        got = _shape(rig, x + dx, y + dy)
        assert got == TEXT, "%s: cursor %d, not the text's, %d,%d in its box of %dx%d" % (what, got, dx, dy, w, h)


def check_calendar_entry(rig):
    """The calendar's entry form: the text cursor all over TITLE's box, a
    hand still on a key and on a day, an arrow beside them; a press at the
    box's edge types into it."""
    title = "Shift calendar"
    try:
        rig.ipc("calendar", "open")
        rig.wait_probe("Agenda.pane !== null", True, 10)
        rig.settle(1)
        x, y, w, _h = [v for v in rig.windows() if v["title"] == title][0]["rect"]
        rig.click(x + w // 2, y + 24)
        rig.key("n")
        entry = "root.find(Agenda.pane, 'text', '%s').parent.parent.parent"
        rig.wait_probe("root.find(Agenda.pane, 'text', 'TITLE \u25b8') !== null", True, 5)
        rig.settle(0.6)
        box = _box(rig, entry % "TITLE \u25b8", title)
        _all_over(rig, box, "TITLE")
        _all_over(rig, _box(rig, entry % "AT \u25b8", title), "AT")
        kx, ky, kw, kh = _box(rig, "root.find(Agenda.pane, 'text', 'Cancel')", title)
        assert _shape(rig, kx + kw / 2, ky + kh / 2) == HAND
        assert _shape(rig, x + w // 2, y + 24) == ARROW
        rig.click(round(box[0] + box[2] - 5), round(box[1] + 3))
        rig.type("pump")
        rig.wait_probe("(%s).text" % (entry % "TITLE \u25b8"), "pump", 5)
        # back in front of the first letter, by a press left of the text
        rig.click(round(box[0] + 5), round(box[1] + box[3] / 2))
        rig.type("a ")
        rig.wait_probe("(%s).text" % (entry % "TITLE \u25b8"), "a pump", 5)
    finally:
        rig.ipc("calendar", "close")
        rig.move(900, 400)


def check_launcher_line(rig):
    """The launcher's line has the text cursor all over its box."""
    try:
        rig.ipc("launcher", "open")
        rig.wait_probe("ShellState.launcherOpen", True)
        rig.settle(0.8)
        _all_over(rig, _box(rig, "root.find(null, 'objectName', 'launcherLine').parent"), "the launcher's line")
    finally:
        rig.ipc("launcher", "close")
        rig.move(900, 400)


def check_shift_log_boxes_and_a_card(rig):
    """The shift log's boxes for a new order have the text cursor, and a
    card's title, in the list under them that Coast lies over, the hand."""
    title = "Shift Log"
    item = "root.find(ShiftLog.pane, 'objectName', '%s')"
    rig.wait_probe("ShiftLog.loaded", True)
    rig.ipc("shiftlog", "wo", "a card to point at")
    try:
        rig.ipc("shiftlog", "open")
        rig.wait_probe("ShiftLog.pane !== null", True)
        rig.wait_probe("!!%s" % (item % "cardHeading"), True, 5)
        rig.settle(1)
        _all_over(rig, _box(rig, item % "orderEntry", title), "the title's box")
        _all_over(rig, _box(rig, item % "orderDescription", title), "the description's box")
        x, y, _w, h = _box(rig, item % "cardHeading", title)
        assert _shape(rig, x + 20, y + h / 2) == HAND
    finally:
        rig.ipc("shiftlog", "close")
        rig.move(900, 400)
