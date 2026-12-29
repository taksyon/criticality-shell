# tools/rig/checks/check_darkroom_textbox.py
"""The darkroom's text box (Retouch's `textbox` tool, plugin/src/textbox.cpp,
and its key in modules/shutter/Preview.qml): Shift+T takes it up, a drag
draws a box, what is typed wraps inside it and the box grows down to hold
it. With FILL off only the letters are drawn, with it on the box is the
colour in hand. It opens again for typing with the text box tool, with the
text tool, and by a double click with the select tool, the caret where it
was pressed; its handles resize it and the text wraps anew. Moving, a
colour, a weight, FILL, duplicate, copy and paste, undo and the eraser do
what they do to any mark, and the picture saved is the one on show.

The picture is one plain colour at its own size, so what the box drew is
counted in the pixels of the screen; the text being typed is read through
the probe (typed(), typedBox())."""

import os
import struct
import subprocess
import sys
import zlib

from rig import RigError, on_rig, tool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_darkroom as dark  # noqa: E402

RIG = {"group": "darkroom_textbox"}

DESK, PREVIEW, TOP = dark.DESK, dark.PREVIEW, dark.TOP
BOX = ((60, 60), (260, 100))
WORDS = "The rods go in before the pumps stop"


def _open(rig, name="rig-textbox.png", make=True):
    """The plain picture held up with the desk out. Returns its path and
    the desk on the screen."""
    path = os.path.join(rig.work_dir, name)
    if make:
        dark._png(path, dark.SIZE, dark.GROUND)
    rig.ipc("screenshot", "open", path)
    win = dark._window(rig)
    rig.wait_probe("%s !== null && %s.showing" % (DESK, PREVIEW), True, 10)
    rig.settle(0.8)
    title = rig.wait_for(lambda: rig.spot("text", "EXPOSURE", top=TOP), 10, what="the preview's title")
    rig.click(round(win["rect"][0] + title[0]), round(win["rect"][1] + title[1]))
    rig.key_until("e", lambda: rig.probe(PREVIEW + ".editing") is True and rig.probe(DESK + ".tool") != "", what="the desk out")
    rig.settle(0.8)
    rig.probe("[%s.setInk(%s.palette[0]), %s.weight = 1, %s.fill = false]" % (PREVIEW, PREVIEW, PREVIEW, PREVIEW))
    return path, dark.Desk(rig)


def _typed(rig):
    return rig.probe(DESK + ".typed()")


def _type(rig, text, want):
    """Letters typed into the box, which then holds `want`. A key sent with
    wtype is lost once in some hundred (Rig.key_until): when nothing at
    all came of them they are typed again."""
    was = _typed(rig)
    for _ in range(3):
        rig.type(text)
        try:
            return rig.wait_for(lambda: _typed(rig) == want, 4, what="%r typed (%r)" % (text, _typed(rig)))
        except RigError:
            if _typed(rig) != was:
                raise
    raise AssertionError("%r was typed three times and the box holds %r" % (text, _typed(rig)))


def _done(rig, key="Return"):
    """The typing ended by a key."""
    rig.key_until(key, lambda: rig.probe(DESK + ".typing") is False, what="%s to end the typing" % key)


def _box(rig):
    """The box being typed in: left, top, right, bottom, picture pixels."""
    return rig.probe("(b => [b.x, b.y, b.x + b.width, b.y + b.height])(%s.typedBox())" % DESK)


def _take(rig, key, tool):
    rig.key_until(key, lambda: rig.probe(DESK + ".tool") == tool, what="the %s tool" % tool)


def _draw(rig, desk, words, box=BOX):
    """A text box drawn from corner to corner and typed in, and kept."""
    _take(rig, "shift+t", "textbox")
    rig.drag(desk.at(box[0]), desk.at(box[1]))
    rig.wait_probe(DESK + ".typing", True)
    rig.type(words)
    rig.wait_for(lambda: _typed(rig) == words, 5, what="the words typed")
    at = _box(rig)
    _done(rig)
    return at


def _changes(rig, do, what):
    """`do` makes exactly one change to undo."""
    revision = rig.probe(DESK + ".revision")
    do()
    rig.wait_for(lambda: rig.probe(DESK + ".revision") > revision, 5, what=what)


def _end(rig, mark, *paths):
    rig.probe("[%s.weight = 1, %s.fill = false]" % (PREVIEW, PREVIEW))
    for p in paths:
        dark._put_away(rig, p)
    errors = rig.log_errors(since=mark)
    assert not errors, "\n".join(errors[:12])


def check_text_wraps_in_the_box(rig):
    """Drawn 200 px wide and one line high, the box keeps every letter
    between its sides and grows down for the lines it needs. Nothing but
    letters is drawn, and one undo takes it all off."""
    mark = rig.mark()
    path, desk = _open(rig)
    try:
        red = dark._palette(rig)[0]
        key = rig.probe("(t => t ? [t.key, t.label, %s.tools.findIndex(x => x.name === 'textbox') - %s.tools.findIndex(x => x.name === 'text')] : null)(%s.tools.find(x => x.name === 'textbox'))" % (PREVIEW, PREVIEW, PREVIEW))
        assert key == ["⇧T", "text box", 1], "the text box is not next to the text tool: %r" % (key,)
        left, top, right, bottom = _draw(rig, desk, WORDS)
        # (sway's border is within the few px of it)
        assert abs(left - 60) <= 3 and abs(top - 60) <= 3 and abs(right - 260) <= 3, (left, top, right, bottom)
        assert bottom > 100 + 5, "the box did not grow for its text: %r" % ([left, top, right, bottom],)
        drawn = ((left, top), (right, bottom))
        dark._wait_colour(desk, drawn, red, 150, "red letters in the box")
        # every pixel that is not the picture's own is inside the box (the
        # shot less its corners, which the frame's marks lie over; the box
        # with sway's border's worth of room)
        all_of_it = desk.rig.image((round(desk.x) + 14, round(desk.y) + 14, 570, 370))
        inside = all_of_it.crop(round(left) - 16, round(top) - 16, round(right - left) + 6, round(bottom - top) + 4)
        other = lambda p: max(abs(p[i] - dark.GROUND[i]) for i in range(3)) > 8  # noqa: E731
        assert all_of_it.count_if(other) == inside.count_if(other), "letters outside the box"
        assert inside.count_if(other) < (right - left) * (bottom - top) * 0.6, "the box is filled with FILL off"
        # two lines at least: letters in the box's lower half as well
        half = inside.crop(0, inside.height // 2 + 2, inside.width, inside.height // 2)
        assert half.count(red, 40) > 30, "the text did not wrap"
        rig.key_until("ctrl+z", lambda: rig.probe(DESK + ".canRedo") is True, what="Ctrl+Z")
        dark._wait_gone(desk, drawn, red, "one Ctrl+Z to take the box off", most=0)
        rig.key_until("ctrl+y", lambda: rig.probe(DESK + ".canRedo") is False, what="Ctrl+Y")
        dark._wait_colour(desk, drawn, red, 150, "Ctrl+Y to bring it back")
        # a box with nothing typed in it leaves nothing, and a click makes
        # one of a line
        revision = rig.probe(DESK + ".revision")
        rig.click(*desk.at((60, 300)))
        rig.wait_probe(DESK + ".typing", True)
        at = _box(rig)
        assert at[2] - at[0] > 100 and at[3] - at[1] < 60, "a click's box: %r" % (at,)
        _done(rig)
        assert rig.probe(DESK + ".revision") == revision, "an empty box was kept"
    finally:
        _end(rig, mark, path)


def check_opens_again_with_either_text_tool(rig):
    """A press on the box with the text box tool, with the text tool, and
    a double click with the select tool each open it for typing, the caret
    where it was pressed; the arrows, Home, End and Delete go about in it;
    each keep is one undo, and Escape puts it back as it was."""
    mark = rig.mark()
    path, desk = _open(rig)
    try:
        at = _draw(rig, desk, "pump rods", ((60, 60), (300, 100)))
        start, end = (at[0] + 3, (at[1] + at[3]) / 2 - 6), (at[2] - 6, at[1] + 12)
        # the text box tool: pressed at its end, then the keys about it
        rig.click(*desk.at(end))
        rig.wait_probe(DESK + ".typing", True)
        assert _typed(rig) == "pump rods"
        _type(rig, "!", "pump rods!")
        rig.key_until(["Home", "Delete"], lambda: _typed(rig) == "ump rods!", what="Home and Delete")
        _type(rig, "P", "Pump rods!")
        rig.key_until(["End", "Left", "BackSpace"], lambda: _typed(rig) == "Pump rod!", what="End, Left and BackSpace")
        _changes(rig, lambda: _done(rig), "the box kept")
        # the text tool, pressed at its start
        _take(rig, "t", "text")
        rig.click(*desk.at(start))
        rig.wait_probe(DESK + ".typing", True)
        assert _typed(rig) == "Pump rod!"
        _type(rig, "A ", "A Pump rod!")
        rig.key_until("shift+Return", lambda: _typed(rig) == "A \nPump rod!", what="Shift+Return")
        rig.key("Up")
        _type(rig, "x", "xA \nPump rod!")
        # Escape: as it was
        _done(rig, "Escape")
        # the select tool, a double click
        _take(rig, "v", "select")
        rig.click(*desk.at(start))
        rig.pointer.click(*desk.at(start))
        rig.wait_probe(DESK + ".typing", True)
        assert _typed(rig) == "Pump rod!", "Escape did not put it back: %r" % _typed(rig)
        _done(rig)
        # and the box tool opens a plain text, as the text tool does
        _take(rig, "t", "text")
        rig.click(*desk.at((60, 300)))
        rig.wait_probe(DESK + ".typing", True)
        _type(rig, "plain", "plain")
        _done(rig)
        _take(rig, "shift+t", "textbox")
        rig.click(*desk.at((75, 300)))
        rig.wait_for(lambda: _typed(rig) == "plain", 5, what="the box tool on a plain text")
        _done(rig)
        # undone one keep at a time
        rig.key("ctrl+z", "ctrl+z")
        rig.click(*desk.at(end))
        rig.wait_for(lambda: _typed(rig) == "pump rods", 5, what="two undos to the first text (%r)" % _typed(rig))
        rig.key("Escape")
    finally:
        _end(rig, mark, path)


def check_the_foot_of_the_box_stays_in_the_picture(rig):
    """Drawn near the foot of the picture, the box moves up as its text
    needs more lines than there is room for under it, so that every line
    is seen and saved, and comes down again as the lines go; one drawn out
    past the foot ends at it. Taller than the picture, it starts at the
    top."""
    mark = rig.mark()
    path, desk = _open(rig)
    foot = dark.SIZE[1]
    try:
        red = dark._palette(rig)[0]
        _take(rig, "shift+t", "textbox")
        rig.drag(desk.at((60, 345)), desk.at((200, 385)))
        rig.wait_probe(DESK + ".typing", True)
        drawn = _box(rig)
        rig.type(WORDS)
        rig.wait_for(lambda: _typed(rig) == WORDS, 5, what="the words typed")
        at = _box(rig)
        assert at[3] - at[1] > foot - drawn[1] + 5, "the words fit under it: nothing is checked (%r)" % (at,)
        assert at[3] <= foot + 0.01, "the box runs past the picture's foot (%d): %r" % (foot, at)
        assert abs(at[3] - foot) < 0.01 and at[0] == drawn[0], "it moved further than it had to: %r" % (at,)
        rig.key(*["BackSpace"] * (len(WORDS) - 3))
        rig.wait_for(lambda: _typed(rig) == WORDS[:3], 5, what="most of it taken out again")
        assert _box(rig) == drawn, "with one line it is not where it was drawn: %r, not %r" % (_box(rig), drawn)
        rig.type(WORDS[3:])
        _done(rig)
        # its last line is on the picture (clear of the frame's corner marks)
        dark._wait_colour(desk, ((at[0], foot - 24), (at[2], foot - 4)), red, 20, "the last line of it")
        # drawn from above the foot to well past it
        rig.drag(desk.at((330, 340)), desk.at((420, foot + 30)))
        rig.wait_probe(DESK + ".typing", True)
        at = _box(rig)
        assert abs(at[3] - foot) < 0.01 and abs(at[1] - 340) <= 3, "drawn out past the foot: %r" % (at,)
        many = " ".join([WORDS] * 6)
        rig.type(many)
        rig.wait_for(lambda: _typed(rig) == many, 20, what="many words typed")
        at = _box(rig)
        assert at[3] - at[1] > foot, "all of it fits the picture: nothing is checked (%r)" % (at,)
        assert abs(at[1]) < 0.01, "taller than the picture, it does not start at its top: %r" % (at,)
        rig.key("Escape")
    finally:
        _end(rig, mark, path)


def check_undo_while_typing_can_be_taken_back(rig):
    """Ctrl+Z while a text is typed takes it off, and Ctrl+Y brings it
    back, with either text tool and for a placed text opened again (which
    goes back to how it was). With nothing typed it only ends the typing:
    no earlier change is undone by it."""
    mark = rig.mark()
    path, desk = _open(rig)
    ends = lambda what: (rig.key("ctrl+z"), rig.wait_for(lambda: rig.probe(DESK + ".typing") is False, 5, what=what))  # noqa: E731

    def opened(at, want):
        rig.click(*desk.at(at))
        rig.wait_for(lambda: _typed(rig) == want, 5, what="the text opened again as %r (%r)" % (want, _typed(rig)))

    try:
        red = dark._palette(rig)[0]
        for key, tool, spot, on in (("shift+t", "textbox", (BOX[0], (260, 160)), (70, 72)), ("t", "text", ((60, 285), (360, 315)), (70, 300))):
            _take(rig, key, tool)
            if tool == "textbox":
                rig.drag(desk.at(BOX[0]), desk.at(BOX[1]))
            else:
                rig.click(*desk.at((60, 300)))
            rig.wait_probe(DESK + ".typing", True)
            rig.type(WORDS)
            rig.wait_for(lambda: _typed(rig) == WORDS, 5, what="the words typed")
            ends("Ctrl+Z to end the typing (%s)" % tool)
            dark._wait_gone(desk, spot, red, "Ctrl+Z to take the text off (%s)" % tool, most=0)
            assert rig.probe(DESK + ".canRedo") is True, "nothing to bring back after Ctrl+Z while typing (%s)" % tool
            rig.key("ctrl+y")
            dark._wait_colour(desk, spot, red, 100, "Ctrl+Y to bring the text back (%s)" % tool)
            # opened again and nothing changed: only the typing ends
            opened(on, WORDS)
            ends("Ctrl+Z to end the typing of a text not changed")
            dark._wait_colour(desk, spot, red, 100, "the text as it was (%s)" % tool)
            # and changed: on to the change and back from it
            opened(on, WORDS)
            rig.key("BackSpace" if tool == "text" else "Delete")
            rig.wait_for(lambda: len(_typed(rig)) == len(WORDS) - 1, 5, what="one letter less")
            less = _typed(rig)
            ends("Ctrl+Z to end the typing of a changed text")
            rig.key("ctrl+y")
            rig.wait_probe(DESK + ".canRedo", False)
            opened(on, less)
            _done(rig, "Escape")
            rig.key("ctrl+z")
            rig.settle(0.3)
            opened(on, WORDS)
            _done(rig, "Escape")
        # a new box with nothing in it: the texts already there stay
        _take(rig, "shift+t", "textbox")
        rig.drag(desk.at((330, 200)), desk.at((430, 240)))
        rig.wait_probe(DESK + ".typing", True)
        revision = rig.probe(DESK + ".revision")
        ends("Ctrl+Z in an empty box")
        assert rig.probe(DESK + ".revision") == revision, "an empty box's Ctrl+Z undid something else"
        dark._wait_colour(desk, spot, red, 100, "the texts still there")
    finally:
        _end(rig, mark, path)


def check_fill_and_the_rest_of_the_desk(rig):
    """FILL makes the box the colour in hand and its letters read on it,
    while it is typed in and after; a colour, a weight, a move, a side
    dragged in (the text wraps anew, taller), duplicate, copy, paste and
    the eraser do as with other marks; and the picture saved, held up
    again, is the picture that was on show."""
    mark = rig.mark()
    path, desk = _open(rig)
    kept = os.path.join(rig.work_dir, "rig-textbox-kept.png")
    try:
        red, _, _, _, _, blue = dark._palette(rig)[:6]
        _take(rig, "shift+t", "textbox")
        rig.drag(desk.at(BOX[0]), desk.at(BOX[1]))
        rig.wait_probe(DESK + ".typing", True)
        rig.type(WORDS)
        rig.wait_for(lambda: _typed(rig) == WORDS, 5, what="the words typed")
        box = _box(rig)
        area = (box[2] - box[0]) * (box[3] - box[1])
        spot = ((box[0], box[1]), (box[2], box[3]))
        # the FILL key, with the box still typed in
        desk.press("fillKey")
        dark._wait_colour(desk, spot, red, area * 0.6, "the box filled as it is typed in")
        assert _typed(rig) == WORDS and rig.probe(DESK + ".typing") is True
        # a handle of it, while it is typed in
        rig.drag(desk.at((box[2] + 4, (box[1] + box[3]) / 2)), desk.at((box[2] - 96, (box[1] + box[3]) / 2)))
        slim = rig.wait_for(lambda: (lambda b: b if b[2] < box[2] - 80 else None)(_box(rig)), 5, what="its side dragged in")
        assert slim[3] > box[3] + 5, "narrower, it is no taller: %r then %r" % (box, slim)
        _done(rig)
        # picked up: a colour, FILL off and on, a weight
        _take(rig, "v", "select")
        middle = ((slim[0] + slim[2]) / 2, (slim[1] + slim[3]) / 2)
        spot = ((slim[0], slim[1]), (slim[2], slim[3]))
        area = (slim[2] - slim[0]) * (slim[3] - slim[1])
        rig.click(*desk.at(middle))
        rig.wait_probe(DESK + ".selected", True)
        dark._step(rig, "6", lambda: desk.count(spot, blue) > area * 0.6, "the box in blue", again=False)
        dark._step(rig, "f", lambda: desk.count(spot, blue) < area * 0.5, "F to empty it", again=False)
        assert desk.count(spot, blue) > 100, "the letters are not in the colour with FILL off"
        dark._step(rig, "f", lambda: desk.count(spot, blue) > area * 0.6, "F to fill it", again=False)
        below = ((slim[0], slim[3] + 12), (slim[2], slim[3] + 30))
        assert desk.count(below, blue, pad=0) == 0
        dark._step(rig, "bracketright", lambda: desk.count(below, blue, pad=0) > 200, "a weight up, larger letters and a taller box", again=False)
        dark._step(rig, "ctrl+z", lambda: desk.count(below, blue, pad=0) == 0, "Ctrl+Z to the smaller letters")
        # moved, duplicated, copied and pasted
        rig.drag(desk.at(middle), desk.at((middle[0] + 60, middle[1] + 20)))
        moved = ((slim[0] + 60, slim[1] + 20), (slim[2] + 60, slim[3] + 20))
        dark._wait_colour(desk, moved, blue, area * 0.6, "the box moved")
        whole = ((6, 6), (594, 394))
        one = desk.count(whole, blue, pad=0)
        # (its handles, while it is picked up, lie over a pixel or two)
        alone = lambda: abs(desk.count(whole, blue, pad=0) - one) < one * 0.03  # noqa: E731
        rig.key("ctrl+d")
        rig.wait_for(lambda: desk.count(whole, blue, pad=0) > one * 1.05, 5, what="a duplicate")
        rig.key("ctrl+z")
        rig.wait_for(alone, 5, what="the duplicate undone")
        rig.click(*desk.at((middle[0] + 60, middle[1] + 20)))
        rig.wait_probe(DESK + ".selected", True)
        assert rig.probe(DESK + ".copyMark()") is True
        rig.probe("%s.pasteMark(470, 250)" % PREVIEW)
        rig.wait_for(lambda: desk.count(whole, blue, pad=0) > one * 1.9, 5, what="a pasted box")
        # the eraser takes the pasted one
        _take(rig, "w", "eraser")
        rig.click(*desk.at((470, 250)))
        rig.wait_for(alone, 5, what="the eraser on it")
        # FILL off as well on a second one, then saved and held up again
        rig.probe(PREVIEW + ".fill = false")
        rig.probe("%s.setInk(%s.palette[0])" % (PREVIEW, PREVIEW))
        _draw(rig, desk, "see through to what is under it", ((330, 180), (560, 210)))
        rig.settle(0.4)
        region = (round(desk.x), round(desk.y), 600, 400)
        # (the corner marks of the frame lie over the shot's corners)
        seen = rig.image(region).crop(12, 12, 576, 376)
        rig.shot("textbox-desk")
        assert rig.probe("%s.save(%r)" % (DESK, kept)) is True
        dark._put_away(rig, path)
        _, desk = _open(rig, os.path.basename(kept), make=False)
        rig.settle(0.4)
        again = rig.image((round(desk.x), round(desk.y), 600, 400)).crop(12, 12, 576, 376)
        off = seen.diff(again, 24)
        assert off <= 20, "%d pixels of the saved picture differ from what was on show" % off
    finally:
        _end(rig, mark, path, kept)


def check_a_colour_while_typing_is_for_the_next_text(rig):
    """With the text tool or the text box tool in hand a swatch pressed
    while a text is typed leaves that text in its own colour, the letters
    typed after it too, and the next text is in the new one. With the
    select tool the swatch goes to the text: picked up, and opened by a
    double click."""
    mark = rig.mark()
    path, desk = _open(rig)
    try:
        red, _, _, green, _, blue = dark._palette(rig)[:6]
        inks = {"red": red, "green": green, "blue": blue}

        def only(spot, name, what):
            dark._wait_colour(desk, spot, inks[name], 80, "%s in %s" % (what, name))
            for other, c in inks.items():
                assert other == name or desk.count(spot, c) == 0, "%s has %s in it" % (what, other)

        for key, tool, y in (("t", "text", 80), ("shift+t", "textbox", 200)):
            rig.probe("%s.setInk(%s.palette[0])" % (PREVIEW, PREVIEW))
            _take(rig, key, tool)

            def begin(x):
                if tool == "text":
                    rig.click(*desk.at((x, y)))
                else:
                    rig.drag(desk.at((x, y - 15)), desk.at((x + 200, y + 15)))
                rig.wait_probe(DESK + ".typing", True)

            first, second = ((40, y - 15), (240, y + 15)), ((320, y - 15), (520, y + 15))
            begin(40)
            _type(rig, "pump", "pump")
            only(first, "red", "the %s being typed" % tool)
            desk.press("swatch5")
            rig.wait_probe("String(%s.ink)" % PREVIEW, "#%02x%02x%02x" % blue)
            assert rig.probe(DESK + ".typing") is True, "the swatch ended the typing"
            _type(rig, " rods", "pump rods")
            only(first, "red", "the %s after a swatch" % tool)
            _done(rig)
            only(first, "red", "the %s kept" % tool)
            begin(320)
            _type(rig, "scram", "scram")
            only(second, "blue", "the next %s" % tool)
            _done(rig)
            # the select tool: picked up, then opened by a double click
            _take(rig, "v", "select")
            rig.click(*desk.at((60, y)))
            rig.wait_probe(DESK + ".selected", True)
            desk.press("swatch3")
            only(first, "green", "the %s picked up" % tool)
            rig.settle(0.6)
            rig.click(*desk.at((60, y)))
            rig.pointer.click(*desk.at((60, y)))
            rig.wait_probe(DESK + ".typing", True)
            desk.press("swatch5")
            only(first, "blue", "the %s opened with the select tool" % tool)
            _done(rig)
            only(first, "blue", "the %s opened with the select tool and kept" % tool)
    finally:
        _end(rig, mark, path)


def _clip(rig, text=None):
    """The rig's clipboard set, as another app would, or read by one."""
    if text is not None:
        subprocess.run([tool("wl-copy"), "--type", "text/plain;charset=utf-8"], input=text, env=rig.env(), text=True, timeout=5, check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return text
    r = subprocess.run([tool("wl-paste"), "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL, text=True, timeout=5)
    return r.stdout if r.returncode == 0 else None


def check_text_in_the_box_is_selected_copied_and_pasted(rig):
    """In a text box a drag, a double click on a word, Shift with an arrow,
    Home or a click, and Ctrl+A select, and what is selected is washed in
    the box's ink; Ctrl+C gives it to other apps, Ctrl+V takes theirs (its
    lines kept, its tabs spaces), Ctrl+X cuts, and Delete and typing take
    its place. Ctrl+Z brings each back in turn, Ctrl+Y does it again, and
    only with none of those left does Ctrl+Z take the text off."""
    mark = rig.mark()
    path, desk = _open(rig)
    selected = lambda: rig.probe(DESK + ".typedSelection()")  # noqa: E731
    holds = lambda want, what: rig.wait_for(lambda: _typed(rig) == want, 5, what="%s (%r, not %r)" % (what, _typed(rig), want))  # noqa: E731
    picks = lambda want, what: rig.wait_for(lambda: selected() == want, 5, what="%s (%r, not %r)" % (what, selected(), want))  # noqa: E731
    try:
        _take(rig, "shift+t", "textbox")
        rig.drag(desk.at((60, 60)), desk.at((400, 100)))
        rig.wait_probe(DESK + ".typing", True)
        _type(rig, "pump rods and scram", "pump rods and scram")
        at = _box(rig)
        # (clear of the handles in the middle of its sides)
        y, left, right = (at[1] + at[3]) / 2, at[0] + 7, at[2] - 12
        spot = ((at[0], at[1]), (at[2], at[3]))
        wash = lambda: rig.image((round(desk.x + at[0]) + 4, round(desk.y + at[1]) + 4, 150, 20)).mean()[0]  # noqa: E731
        plain = wash()
        # by the pointer: a drag over all of it, a word, a click lets go
        rig.drag(desk.at((left, y)), desk.at((right, y)))
        picks("pump rods and scram", "a drag over all of it")
        rig.wait_for(lambda: wash() > plain + 15, 5, what="the selected text to show it (%r, plain %r)" % (wash(), plain))
        rig.shot("textbox-selected")
        rig.click(*desk.at((right, y)))
        picks("", "a click")
        rig.wait_for(lambda: abs(wash() - plain) < 3, 5, what="the wash to go")
        rig.settle(0.6)
        rig.click(*desk.at((left + 8, y)))
        rig.pointer.click(*desk.at((left + 8, y)))
        picks("pump", "a double click on a word")
        # out to another app, and one's text in for what is selected
        rig.key_until("ctrl+c", lambda: _clip(rig) == "pump", what="Ctrl+C")
        holds("pump rods and scram", "copied, the text is as it was")
        assert rig.probe(DESK + ".typing") is True and rig.probe(PREVIEW + ".copied") is False, "Ctrl+C with letters selected copied the shot"
        _clip(rig, "two\tcontrol\r\nbank")
        rig.key("ctrl+v")
        holds("two control\nbank rods and scram", "Ctrl+V over a word")
        rig.key("ctrl+z")
        holds("pump rods and scram", "Ctrl+Z after the paste")
        rig.key("ctrl+y")
        holds("two control\nbank rods and scram", "Ctrl+Y")
        rig.key("ctrl+z")
        holds("pump rods and scram", "Ctrl+Z again")
        # by the keys
        rig.key("End", "shift+Left", "shift+Left")
        picks("am", "Shift and Left, twice")
        rig.key("shift+Home")
        picks("pump rods and scram", "Shift+Home")
        rig.key("Left")
        picks("", "Left out of it")
        rig.key("shift+End")
        picks("pump rods and scram", "Shift+End from its start")
        rig.key("Home")
        rig.pointer.click(*desk.at((left, y)))
        rig.key("End", "shift+Left", "shift+Left", "shift+Left", "shift+Left", "shift+Left", "ctrl+x")
        holds("pump rods and ", "Ctrl+X")
        rig.wait_for(lambda: _clip(rig) == "scram", 5, what="the cut word on the clipboard")
        rig.key("Home", "ctrl+v")
        holds("scrampump rods and ", "Ctrl+V with nothing selected")
        rig.key("ctrl+z", "ctrl+z")
        holds("pump rods and scram", "Ctrl+Z for the paste and for the cut")
        # Delete, and typing over
        rig.key("ctrl+a")
        picks("pump rods and scram", "Ctrl+A")
        rig.key("Delete")
        holds("", "Delete on all of it")
        rig.key("ctrl+z")
        holds("pump rods and scram", "Ctrl+Z after Delete")
        rig.key("ctrl+a")
        picks("pump rods and scram", "Ctrl+A again")
        _type(rig, "x", "x")
        rig.key("ctrl+z")
        holds("pump rods and scram", "Ctrl+Z after typing over it")
        # none left: the text off, and back, as without a selection
        rig.key("ctrl+z")
        rig.wait_probe(DESK + ".typing", False)
        dark._wait_gone(desk, spot, dark._palette(rig)[0], "Ctrl+Z to take the text off", most=0)
        rig.key("ctrl+y")
        dark._wait_colour(desk, spot, dark._palette(rig)[0], 80, "Ctrl+Y to bring it back")
        # opened again by a press that goes on into a drag
        rig.settle(0.6)
        rig.drag(desk.at((left, y)), desk.at((right, y)))
        picks("pump rods and scram", "a drag that opened the box")
        _done(rig)
    finally:
        _end(rig, mark, path)


@on_rig(config={"appearance": {"fontScale": 1.2}}, size=(1280, 800))
def check_its_key_is_drawn_small_and_at_large_text(rig):
    """At text scale 1.2 on a small screen the key with the dotted square
    is in the TEXT group beside T's, whole inside its cap."""
    mark = rig.mark()
    path, _ = _open(rig)
    try:
        sign = rig.wait_for(lambda: rig.probe("""(m => { if (!m) return null; const k = m.parent, r = m.mapToItem(k, 0, 0, m.width, m.height);
            return [r.x, r.y, r.x + r.width, r.y + r.height, k.width, k.height]; })(root.find(%s, 'objectName', 'textBoxMark'))""" % TOP), 5, what="the dotted square")
        assert sign[0] >= 0 and sign[1] >= 0 and sign[2] <= sign[4] and sign[3] <= sign[5], sign
        rig.shot("textbox-key")
    finally:
        _end(rig, mark, path)


def _reds(path):
    """How many pixels of a PNG (8 bits a channel, not interlaced, as Qt
    writes it) are red: the first of the desk's inks, on a ground of none."""
    with open(path, "rb") as f:
        raw = f.read()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        return 0
    at, body = 8, b""
    while at < len(raw):
        n, kind = struct.unpack(">I4s", raw[at:at + 8])
        if kind == b"IHDR":
            w, h, bits, colour, _, _, laced = struct.unpack(">IIBBBBB", raw[at + 8:at + 21])
        elif kind == b"IDAT":
            body += raw[at + 8:at + 8 + n]
        at += 12 + n
    assert bits == 8 and colour in (2, 6) and not laced, (bits, colour, laced)
    step = 3 if colour == 2 else 4
    data, over, reds = zlib.decompress(body), bytes(w * step), 0
    for y in range(h):
        kind, line = data[y * (w * step + 1)], bytearray(data[y * (w * step + 1) + 1:(y + 1) * (w * step + 1)])
        for i in range(len(line)):
            a, b, c = line[i - step] if i >= step else 0, over[i], over[i - step] if i >= step else 0
            if kind == 1:
                line[i] = (line[i] + a) & 255
            elif kind == 2:
                line[i] = (line[i] + b) & 255
            elif kind == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                line[i] = (line[i] + min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]) & 255
        reds += sum(1 for x in range(0, len(line), step) if line[x] > line[x + 1] + 80 and line[x] > line[x + 2] + 80)
        over = line
    return reds


def check_copy_takes_the_text_being_typed(rig):
    """COPY pressed, or Ctrl+C with nothing selected, while a text is still
    being typed (with either text tool, and with no other mark on the shot):
    the picture on the clipboard has the text on it, and the text is a mark."""
    mark = rig.mark()
    path, desk = _open(rig)
    shot = os.path.join(rig.dir, "copied.png")

    def copied():
        with open(shot, "wb") as out:
            r = subprocess.run([tool("wl-paste"), "--type", "image/png"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.DEVNULL, timeout=5)
        if r.returncode != 0:
            return 0
        return _reds(shot)

    try:
        for name, key, how in (("text", "t", "the COPY key"), ("textbox", "shift+t", "Ctrl+C")):
            _clip(rig, "nothing yet")
            _take(rig, key, name)
            rig.click(*desk.at((80, 80)))
            rig.wait_probe(DESK + ".typing", True)
            _type(rig, "pump rods", "pump rods")
            assert rig.probe(DESK + ".edited") is False, "there is a mark on the shot before the text is one"
            if how == "Ctrl+C":
                rig.key("ctrl+c")
            else:
                rig.probe("(%s.copy(), 1)" % PREVIEW)
            rig.wait_for(lambda: copied() > 60 or None, 8, what="the text on the picture copied by %s (%s tool)" % (how, name))
            assert rig.probe("[%s.typing, %s.edited]" % (DESK, DESK)) == [False, True], "the text was not kept as a mark"
            rig.key_until("ctrl+z", lambda: rig.probe(DESK + ".edited") is False, what="Ctrl+Z")
    finally:
        _end(rig, mark, path)
