# tools/rig/checks/check_window_zoom.py
"""An app window zooms as a browser zooms a page (components/AppWindow.qml,
services/Zoom.qml): Ctrl and plus, minus or 0 over the settings window
lay its content out at the window's size over the zoom and draw it at the
zoom, with the readout up meanwhile and the text drawn from outlines; the
zoom is kept by window in zoom.json across a restart. A pinch is the
other of a browser's zooms (components/PinchLens.qml): it magnifies the
picture about the pointer with nothing laid out again, never under life
size, moved about in by two fingers, clicked, dragged and typed in where
it is seen, and not kept. A Ctrl+plus the content takes for
itself (the editor's text size) is not the window's; a tool window sized
by the window keeps its content inside the zoomed stage; every text item
of a zoomed window (a field, a combo, a spin box, a list's word, a
TextEdit, the assistant's selection over a Txt) is drawn from outlines;
and a window of another kind with a zoom of its own leaves Txt alone.

What stays untested here: sway's virtual pointer sends no pinch (the
wlr virtual pointer protocol has no gestures), so the pinch is given to
the window's PinchHandler by emitting its scaleChanged(delta), as Qt
does for each step of a touchpad pinch, or to the lens it hands each step
to with the place of the pointer; Qt's delivery of a Wayland
pinch to that handler, and Hyprland's passing a two-finger pinch on to
the window, are not tested. Nor is a pinch the content takes first (the
graph's, a PDF's page)."""

import json
import os
import time

from rig import RigError, on_rig

RIG = {"group": "window-zoom", "timeout": 150}

WIN = "Zoom.open['settings']"
TITLE = "Shell settings"
# a line of the settings' first page, and where it is on the screen
LABEL = "root.find(%s.zoomStage, 'text', 'Colour scheme')" % WIN


def _rect(rig, title):
    found = [w["rect"] for w in rig.windows() if w["title"] == title]
    return found[0] if found else None


def _open_settings(rig):
    rig.ipc("settings", "open")
    rect = rig.wait_for(lambda: _rect(rig, TITLE), 10, what="the settings window")
    rig.wait_for(lambda: rig.probe("(%s ?? null) !== null && %s !== null" % (WIN, LABEL)), 10, what="the settings' first page")
    return rect


def _facts(rig):
    """The zoom, the stage's size against the window's, the label's height
    on the screen against its own, whether it is drawn from outlines, and
    whether the readout is up."""
    return rig.probe("""(() => {
        const w = %s;
        const t = %s;
        const r = t.mapToItem(null, 0, 0, t.width, t.height);
        return {zoom: w.appZoom, stageW: w.zoomStage.width, winW: w.width, scale: w.zoomStage.scale,
                own: t.height, drawn: r.height, curve: t.renderType === Text.CurveRendering,
                shown: w.zoomShown};
    })()""" % (WIN, LABEL))


# The text items under an item still drawn for the screen's pixels (what
# goes soft when the stage is magnified), as "Type 'text'", and those
# drawn over a Txt (the assistant's Pick: a TextEdit with `of`) whose
# render type is not the Txt's, so that its selection would drift.
NATIVE = """(top => {
    const soft = [], drift = [];
    let seen = 0;
    const walk = it => {
        if (!it || it.visible === false)
            return;
        if (it.renderType !== undefined) {
            seen++;
            if (it.renderType === Text.NativeRendering)
                soft.push(String(it).split('(')[0] + ' ' + JSON.stringify(String(it.text ?? '').slice(0, 30)));
            if (it.of !== undefined && it.of && it.renderType !== it.of.renderType)
                drift.push(JSON.stringify(String(it.of.text).slice(0, 30)));
        }
        const kids = it.children || [];
        for (let i = 0; i < kids.length; i++)
            walk(kids[i]);
        if (it.contentItem && it.contentItem !== it && !Array.prototype.includes.call(kids, it.contentItem))
            walk(it.contentItem);
    };
    walk(top);
    return {seen: seen, soft: soft, drift: drift};
})(%s)"""

# one of each form control an app window holds, made on a window's stage
CONTROLS = """import QtQuick
import qs.components
import qs.modules.settings
Column {
    objectName: "rigControls"
    width: 400
    SetField { width: 300; value: "a field" }
    SetCombo { width: 300; options: [{v: "a", l: "A COMBO"}]; value: "a" }
    SetSpin { width: 200; number: 3 }
    ListEditor { width: 300; items: ["a word", "another"] }
    Markdown { width: 300; text: "some *prose*" }
}"""


def _zoom(rig, key, f):
    """The window known by `key` (a probe expression) zoomed to f, set
    again till it holds: zoom.json written just before by the check can
    be read back by the shell after the first set, and put it back."""
    rig.wait_for(lambda: rig.probe("(k => { if (Zoom.factor(k) !== %r) Zoom.set(k, %r); return Zoom.factor(k); })(%s)" % (f, f, key)) == f
                 and (time.sleep(0.3) or rig.probe("Zoom.factor(%s)" % key) == f), 10, what="the zoom at %r" % f)


def _kept(rig):
    return rig.read_state("zoom.json", {})


def check_ctrl_keys_zoom_the_window(rig):
    """Ctrl+plus twice goes 1.1, 1.25: the stage is laid out at the
    window's width over the zoom, the label is drawn that much taller,
    from outlines, and the readout is up; zoom.json has it. Ctrl+minus
    steps back, Ctrl+0 is 1 again, with the type the screen's own."""
    rig.write_state("zoom.json", {})
    rig.restart_shell()
    x, y, w, h = _open_settings(rig)
    mark = rig.mark()
    try:
        start = _facts(rig)
        assert start["zoom"] == 1 and not start["curve"] and abs(start["stageW"] - start["winW"]) < 1, start
        rig.click(x + w // 2, y + h // 2)
        time.sleep(0.3)
        rig.key_until(["ctrl+equal"], lambda: rig.probe("Zoom.factor('settings')") == 1.1, what="Ctrl+plus to zoom to 110%")
        one = _facts(rig)
        assert one["shown"], "no readout as the zoom changed: %r" % one
        rig.key("ctrl+equal")
        rig.wait_probe("Zoom.factor('settings')", 1.25)
        f = _facts(rig)
        assert abs(f["stageW"] - f["winW"] / 1.25) < 1, "laid out at %r for a window %r wide at 125%%" % (f["stageW"], f["winW"])
        assert f["scale"] == 1.25 and abs(f["drawn"] - f["own"] * 1.25) < 0.5, f
        assert f["curve"], "the text is still drawn for the screen's pixels at 125%%: %r" % f
        rig.wait_for(lambda: _kept(rig) == {"settings": 1.25}, 5, what="zoom.json with 1.25 (%r)" % _kept(rig))
        rig.key("ctrl+minus")
        rig.wait_probe("Zoom.factor('settings')", 1.1)
        rig.key("ctrl+0")
        rig.wait_probe("Zoom.factor('settings')", 1)
        f = _facts(rig)
        assert not f["curve"] and abs(f["stageW"] - f["winW"]) < 1 and f["scale"] == 1, f
        rig.wait_for(lambda: _kept(rig) == {}, 5, what="zoom.json emptied (%r)" % _kept(rig))
        rig.wait_probe("%s.zoomShown" % WIN, False, 4)
    finally:
        rig.ipc("settings", "close")
    assert rig.log_errors(since=mark) == [], rig.log_errors(since=mark)


def check_zoom_opens_again_after_a_restart(rig):
    """The window opens at the zoom it was left at, after a restart too."""
    rig.write_state("zoom.json", {})
    _open_settings(rig)
    try:
        _zoom(rig, "'settings'", 1.32)
        rig.wait_for(lambda: _kept(rig) == {"settings": 1.32}, 5, what="zoom.json with 1.32 (%r)" % _kept(rig))
    finally:
        rig.ipc("settings", "close")
    rig.restart_shell()
    try:
        _open_settings(rig)
        f = _facts(rig)
        assert f["zoom"] == 1.32 and f["scale"] == 1.32 and abs(f["stageW"] - f["winW"] / 1.32) < 1, "after a restart: %r" % f
    finally:
        rig.ipc("settings", "close")
        rig.write_state("zoom.json", {})


# Everything laid out in the window: where each item stands on the stage,
# its size, how many lines a text has, and its words.
LAID = """(stage => {
    const out = [];
    const walk = it => {
        if (!it || it.visible === false)
            return;
        const p = it.mapToItem(stage, 0, 0);
        out.push([p.x, p.y, it.width, it.height, it.lineCount ?? 0].map(v => Math.round(v * 10)).join(' ') + ' ' + String(it.text ?? '').slice(0, 40));
        const kids = it.children || [];
        for (let i = 0; i < kids.length; i++)
            walk(kids[i]);
    };
    walk(stage);
    return out;
})(%s.zoomStage)""" % WIN

# what a hand does to a window's content, on a sheet of its own over the
# settings: where it is pressed and let go, words to select, a combo, and
# a list that scrolls
SHEET = """import QtQuick
import qs.services
import qs.config
import qs.components
import qs.modules.settings
Rectangle {
    objectName: "rigSheet"
    property var pressed: []
    property var let_go: []
    readonly property var picked: combo.value
    readonly property string words: edit.selectedText
    readonly property real listY: list.contentY
    readonly property bool over: hand.containsMouse
    x: 200; y: 150; width: 420; height: 320; z: 50
    color: Colours.crust
    MouseArea {
        id: hand
        objectName: "hand"
        width: 200; height: 60
        hoverEnabled: true
        onPressed: m => parent.pressed = [m.x, m.y]
        onReleased: m => parent.let_go = [m.x, m.y]
    }
    TextEdit {
        id: edit
        y: 70; width: 400
        readOnly: true
        selectByMouse: true
        color: Colours.text
        renderType: Zoom.renderType(edit)
        font.family: Tokens.font.fixed; font.pixelSize: 16
        text: "the rods go in before the pumps stop"
    }
    SetCombo { id: combo; objectName: "combo"; y: 110; width: 200; options: [{v: "a", l: "Alpha"}, {v: "b", l: "Beta"}]; value: "a"; onPicked: v => value = v }
    Flickable {
        id: list
        y: 160; width: 420; height: 160
        contentHeight: 900
        clip: true
        Coast { target: list }
        Repeater { model: 30; Txt { required property int index; y: index * 30; text: "row " + index } }
    }
}"""
ON_SHEET = "root.made.find(o => o.objectName === 'rigSheet')"


def _sheet(rig):
    rig.probe("(() => { const o = root.make(%s); o.parent = %s.zoomStage; return true; })()" % (json.dumps(SHEET), WIN))
    rig.wait_for(lambda: rig.probe("%s.width" % ON_SHEET) == 420, 5, what="the sheet")


def _no_sheet(rig):
    rig.probe("(() => { const o = root.made.find(m => m.objectName === 'rigSheet'); root.made = root.made.filter(m => m !== o);"
              " if (o) o.destroy(); return true; })()")


def _seen(rig, x, y):
    """Where on the screen a point of the sheet is seen."""
    p = rig.probe("(p => [p.x, p.y])(%s.mapToItem(null, %g, %g))" % (ON_SHEET, x, y))
    # (sway's border of 2 px, left of what the window draws)
    r = _rect(rig, TITLE)
    return round(r[0] + 2 + p[0]), round(r[1] + p[1])


def _pinch(rig, factor, x=0, y=0):
    """The picture magnified by so much more about a point of the window,
    in steps, as the pinch's handler does with the fingers' spread."""
    rig.probe("(w => { for (let i = 0; i < 8; i++) w.lens.by(Math.pow(%r, 1 / 8), Qt.point(%r, %r)); return true; })(%s)" % (factor, x, y, WIN))


def _lens(rig):
    return rig.probe("(l => ({power: l.power, x: l.panX, y: l.panY}))(%s.lens)" % WIN)


def _at_rest(rig):
    """What is laid out in the window, once it holds still, the pointer out
    of it: a pinch by a script is not about the pointer, and the settings'
    side sheet says what it is over."""
    rig.move(20, 400)
    was = []
    for _ in range(20):
        time.sleep(0.3)
        now = rig.probe(LAID)
        if now == was and len(now) > 100:
            return now
        was = now
    raise RigError("the window never holds still")


def _same_place(rig, laid):
    time.sleep(0.3)
    now = rig.probe(LAID)
    moved = [(a, b) for a, b in zip(laid, now) if a != b]
    assert len(laid) == len(now) and not moved, "%d of %d items (%d now) laid out anew, as %r" % (len(moved), len(laid), len(now), moved[:4])


def check_pinch_magnifies_and_lays_out_nothing(rig):
    """A pinch draws the picture larger about the pointer: what was under
    it stays there, every item of the window keeps its place, its size and
    its lines, the window's own zoom and zoom.json are left alone, and the
    text goes to outlines. Drawn together again it ends at life size, no
    smaller; shut and opened again it is at life size."""
    rig.write_state("zoom.json", {})
    _open_settings(rig)
    mark = rig.mark()
    try:
        laid, f = _at_rest(rig), _facts(rig)
        # (the handler's own steps, as a touchpad's come)
        rig.probe("%s.pinch.scaleChanged(1.2)" % WIN)
        rig.probe("%s.pinch.scaleChanged(1.25)" % WIN)
        rig.wait_for(lambda: abs(_lens(rig)["power"] - 1.5) < 1e-6, 5, what="the pinch's steps to 150%% (%r)" % _lens(rig))
        assert rig.probe("%s.zoomShown" % WIN), "no readout during the pinch"
        rig.probe("%s.pinch.scaleChanged(0.1)" % WIN)
        assert _lens(rig) == {"power": 1, "x": 0, "y": 0}, "drawn together it does not end at life size: %r" % _lens(rig)

        at = [f["winW"] * 0.6, 300]
        under = "(p => [p.x, p.y])(%s.zoomStage.mapFromItem(null, %r, %r))" % (WIN, at[0], at[1])
        was = rig.probe(under)
        _pinch(rig, 2.2, *at)
        now = rig.probe(under)
        assert abs(now[0] - was[0]) < 0.5 and abs(now[1] - was[1]) < 0.5, "what was under the pointer went from %r to %r" % (was, now)
        g = _facts(rig)
        assert g["zoom"] == 1 and g["stageW"] == f["stageW"] and abs(g["drawn"] - g["own"] * 2.2) < 0.5, (f, g)
        assert g["curve"], "the text is still drawn for the screen's pixels, magnified: %r" % g
        _same_place(rig, laid)
        # out of the corner no edge is left bare
        rig.probe("%s.lens.move(-1e6, 1e6)" % WIN)
        r = rig.probe("(s => { const a = s.mapToItem(null, 0, 0), b = s.mapToItem(null, s.width, s.height); return [a.x, a.y, b.x, b.y]; })(%s.zoomStage)" % WIN)
        assert abs(r[0]) < 0.5 and r[1] < 0 and r[2] > f["winW"] and abs(r[3] - rig.probe("%s.height" % WIN)) < 0.5, r
        assert rig.probe("Zoom.factors") == {}, rig.probe("Zoom.factors")
        rig.shot("pinch-settings")
        time.sleep(0.6)
        assert _kept(rig) == {}, "the pinch was kept: %r" % _kept(rig)
        # Ctrl+plus still lays out anew under it, and Ctrl+0 ends both
        rig.click(*[round(v) for v in (lambda r: (r[0] + r[2] // 2, r[1] + r[3] // 2))(_rect(rig, TITLE))])
        rig.key_until(["ctrl+0"], lambda: _lens(rig)["power"] == 1, what="Ctrl+0 to end it")
        assert not _facts(rig)["curve"], "the type is not the screen's own again"
        _pinch(rig, 2, 100, 100)
        assert _lens(rig)["power"] > 1.9
    finally:
        rig.ipc("settings", "close")
    rig.wait_for(lambda: _rect(rig, TITLE) is None, 10, what="the window gone")
    assert rig.probe("[Zoom.lenses, Zoom.any]") == [0, False], "a window gone is still counted as magnified"
    _open_settings(rig)
    try:
        assert _lens(rig)["power"] == 1, "the pinch was kept"
    finally:
        rig.ipc("settings", "close")
    assert rig.log_errors(since=mark) == [], rig.log_errors(since=mark)


def _hands_on(rig):
    """Press, drag, hover, select, a popup and two fingers on the sheet,
    each where it is seen."""
    near = lambda a, b, by=1.5: len(a) == 2 and abs(a[0] - b[0]) <= by and abs(a[1] - b[1]) <= by  # noqa: E731
    rig.drag(_seen(rig, 30, 20), _seen(rig, 150, 45))
    rig.wait_for(lambda: near(rig.probe(ON_SHEET + ".let_go"), (150, 45)), 5, what="the drag let go where it is seen (%r)" % rig.probe(ON_SHEET + ".let_go"))
    assert near(rig.probe(ON_SHEET + ".pressed"), (30, 20)), rig.probe(ON_SHEET + ".pressed")
    rig.move(*_seen(rig, 190, 50))
    rig.wait_probe(ON_SHEET + ".over", True)
    rig.move(*_seen(rig, 210, 50))
    rig.wait_probe(ON_SHEET + ".over", False)
    # words selected: from the t of "the" to the end of "rods"
    wide = rig.probe("(o => { const e = o.children[1]; return [e.positionToRectangle(0).x, e.positionToRectangle(8).x]; })(%s)" % ON_SHEET)
    rig.drag(_seen(rig, wide[0] + 1, 80), _seen(rig, wide[1] + 1, 80))
    rig.wait_probe(ON_SHEET + ".words", "the rods")
    # the combo's list, under it where it is seen, and picked from there
    rig.click(*_seen(rig, 100, 122))
    pop = "(o => { const c = root.find(o, 'objectName', 'combo'), p = c.popup; const a = c.mapToItem(null, 0, c.height), b = p.contentItem.mapToItem(null, 0, 0); return p.opened ? [a.x, a.y, b.x, b.y] : null; })(%s)" % ON_SHEET
    where = rig.wait_for(lambda: rig.probe(pop), 5, what="the combo's list")
    assert abs(where[0] - where[2]) < 12 and -4 < where[3] - where[1] < 24, "the list is not under the combo as it is seen: %r" % (where,)
    row = rig.wait_for(lambda: rig.spot("text", "Beta", top="root.find(%s, 'objectName', 'combo').popup.contentItem" % ON_SHEET), 5, what="its second row")
    r = _rect(rig, TITLE)
    rig.click(round(r[0] + 2 + row[0]), round(r[1] + row[1]))
    rig.wait_probe(ON_SHEET + ".picked", "b")


def check_a_magnified_window_is_worked_where_it_is_seen(rig):
    """Pinched to 180%, a press, a drag, the hover, words selected and a
    combo's list land where they are seen. Two fingers move the picture
    about, and once it is at its edge the next scroll is the list's under
    them."""
    rig.write_state("zoom.json", {})
    _open_settings(rig)
    mark = rig.mark()
    try:
        _sheet(rig)
        _hands_on(rig)
        rig.probe("%s.picked === 'b' && (root.find(%s, 'objectName', 'combo').value = 'a')" % (ON_SHEET, ON_SHEET))
        _pinch(rig, 1.8, 330, 260)
        rig.settle(0.3)
        _hands_on(rig)
        rig.shot("pinch-sheet")
        # two fingers
        rig.move(*_seen(rig, 150, 240))
        lens = _lens(rig)
        rig.pointer.scroll(90)
        rig.wait_for(lambda: _lens(rig)["y"] > lens["y"] + 40, 5, what="two fingers to move the picture down")
        rig.pointer.scroll(60, horizontal=True)
        rig.wait_for(lambda: _lens(rig)["x"] > lens["x"] + 30, 5, what="and across")
        assert rig.probe(ON_SHEET + ".listY") == 0, "the list scrolled with the picture"
        # (the sheet to the foot of the window, to be seen from there)
        rig.probe("(o => { o.y = %s.zoomStage.height - 340; %s.lens.move(%s.lens.panX, 1e6); return true; })(%s)" % (WIN, WIN, WIN, ON_SHEET))
        rig.wait_probe("%s.lens.vy" % WIN, 0, 5)
        y = _lens(rig)["y"]
        rig.move(*_seen(rig, 150, 200))
        rig.pointer.scroll(80)
        rig.wait_for(lambda: rig.probe(ON_SHEET + ".listY") > 20, 5, what="the list to scroll once the picture is at its edge")
        assert _lens(rig)["y"] == y
        assert rig.log_errors(since=mark) == [], rig.log_errors(since=mark)
    finally:
        _no_sheet(rig)
        rig.ipc("settings", "close")


@on_rig(config={"appearance": {"fontScale": 1.2}}, size=(1000, 700))
def check_pinch_on_a_small_screen_at_large_text(rig):
    """The same on a small window at text scale 1.2, with the window's own
    zoom at 90% under the pinch."""
    rig.write_state("zoom.json", {"settings": 0.9})
    rig.restart_shell()
    _open_settings(rig)
    mark = rig.mark()
    try:
        laid = _at_rest(rig)
        _pinch(rig, 1.7, 400, 300)
        _same_place(rig, laid)
        assert rig.probe("Zoom.factors") == {"settings": 0.9}
        assert abs(rig.probe("%s.zoomStage.scale" % WIN) - 0.9 * 1.7) < 1e-6
        rig.shot("pinch-small")
        _sheet(rig)
        rig.probe("(o => { o.x = 60; o.y = 60; %s.lens.move(0, 0); return true; })(%s)" % (WIN, ON_SHEET))
        rig.settle(0.3)
        _hands_on(rig)
        assert rig.log_errors(since=mark) == [], rig.log_errors(since=mark)
    finally:
        _no_sheet(rig)
        rig.ipc("settings", "close")
        rig.write_state("zoom.json", {})


def check_content_keeps_its_own_ctrl_plus(rig):
    """In the editor Ctrl+plus is the text size's (Procedures.zoom): the
    window's zoom stays at 100%."""
    path = os.path.join(rig.home, "zoom-own.txt")
    with open(path, "w") as f:
        f.write("some text to zoom\n" * 20)
    rig.ipc("editor", "open", path)
    try:
        rig.wait_probe("Procedures.pane !== null && Procedures.windowOpen", True, 8)
        x, y, w, h = rig.wait_for(lambda: _rect(rig, "Procedures"), 8, what="the editor's window")
        before = rig.probe("Procedures.zoom")
        rig.click(x + w // 2, y + h // 2)
        time.sleep(0.3)
        rig.key_until(["ctrl+equal"], lambda: rig.probe("Procedures.zoom") != before, what="Ctrl+plus to the editor's text size")
        time.sleep(0.3)
        assert rig.probe("Zoom.factor('editor')") == 1, "the editor's window zoomed too: %r" % rig.probe("Zoom.factors")
        rig.key("ctrl+0")
    finally:
        rig.ipc("editor", "close")
        rig.write_state("zoom.json", {})


def check_tool_window_fits_its_stage(rig):
    """The converter at 150%: its page and what is on it (sized by the
    window, not by what it holds) lie inside the stage, which is the
    window's size over the zoom; sized from the window's own width they
    ran half as wide again off the right edge."""
    rig.write_state("zoom.json", {"Converter": 1.5})
    rig.restart_shell()
    win = "Zoom.open['Converter']"
    rig.probe("Instruments.converterOpen = true")
    try:
        rig.wait_for(lambda: _rect(rig, "Converter"), 10, what="the converter's window")
        rig.wait_probe("(%s?.appZoom ?? 0)" % win, 1.5)
        page = "root.find(%s.zoomStage, 'objectName', 'converterPage')" % win
        rig.wait_for(lambda: rig.probe("%s !== null && %s.contentItem.childrenRect.width > 0" % (page, page)), 10, what="the converter's page")
        got = rig.probe("""((w, p) => {
            const s = w.zoomStage, c = p.contentItem.childrenRect;
            const r = p.mapToItem(s, 0, 0, p.width, p.height);
            return {stage: [s.width, s.height], win: [w.width, w.height], room: [w.stageWidth, w.stageHeight],
                    page: [r.x + r.width, r.y + r.height, p.width], content: c.x + c.width};
        })(%s, %s)""" % (win, page))
        assert abs(got["room"][0] - got["win"][0] / 1.5) < 1 and abs(got["room"][1] - got["win"][1] / 1.5) < 1, got
        assert got["page"][0] <= got["stage"][0] + 1 and got["page"][1] <= got["stage"][1] + 1, "the page runs off the stage: %r" % got
        assert got["content"] <= got["page"][2] + 1, "the converter's content runs past its page at 150%%: %r" % got
    finally:
        rig.probe("Instruments.converterOpen = false")
        rig.write_state("zoom.json", {})
        rig.restart_shell()


def check_every_kind_of_text_goes_to_outlines(rig):
    """At 125% no text item in the settings window (with one of each form
    control made on its stage: field, combo, spin box, list editor,
    Markdown) nor in the assistant's window (a conversation with words
    you can select over each Txt) is drawn for the screen's pixels, and
    every selection over a Txt has the Txt's render type; at 100% they
    are all the screen's again."""
    rig.write_state("zoom.json", {})
    _open_settings(rig)
    for i in range(3):
        rig.probe("Assistant.chat.add('you', %s)" % json.dumps("question %d about the pumps" % i))
        rig.probe("Assistant.chat.add('claude', %s)" % json.dumps("a reply about **the pumps**, and `code`"))
    mark = rig.mark()
    try:
        rig.probe("(() => { const o = root.make(%s); o.parent = %s.zoomStage; return true; })()" % (json.dumps(CONTROLS), WIN))
        _zoom(rig, "'settings'", 1.25)
        rig.wait_probe("%s.appZoom" % WIN, 1.25)
        got = rig.probe(NATIVE % ("%s.zoomStage" % WIN))
        made = rig.probe(NATIVE % ("root.made.find(o => o.objectName === 'rigControls')"))
        assert made["seen"] >= 6 and got["seen"] > made["seen"], (got, made)
        assert made["soft"] == [], "form controls drawn for the screen's pixels at 125%%: %r" % made["soft"]
        assert got["soft"] == [], "text in the settings drawn for the screen's pixels at 125%%: %r" % got["soft"]
        _zoom(rig, "'settings'", 1)
        rig.wait_probe("%s.appZoom" % WIN, 1)
        back = rig.probe(NATIVE % ("root.made.find(o => o.objectName === 'rigControls')"))
        assert len(back["soft"]) == back["seen"], "not the screen's own type again at 100%%: %r" % back

        rig.ipc("assistant-window", "open")
        aw = "Windows.keeper('assistant').window"
        rig.wait_probe("(%s ?? null) !== null" % aw, True, 10)
        _zoom(rig, aw + ".zoomKey", 1.25)
        rig.wait_probe("%s.appZoom" % aw, 1.25)
        rig.wait_for(lambda: rig.probe(NATIVE % ("%s.zoomStage" % aw))["seen"] > 6, 10, what="the conversation laid out")
        got = rig.probe(NATIVE % ("%s.zoomStage" % aw))
        assert got["soft"] == [], "text in the assistant drawn for the screen's pixels at 125%%: %r" % got["soft"]
        assert got["drift"] == [], "a selection over a Txt drawn unlike it: %r" % got["drift"]
        picks = rig.probe("""(top => { let n = 0; const walk = it => { if (!it || it.visible === false) return;
            if (it.of !== undefined && it.of && it.renderType === Text.CurveRendering) n++;
            for (const k of (it.children || [])) walk(k);
            if (it.contentItem && it.contentItem !== it) walk(it.contentItem); }; walk(top); return n; })(%s.zoomStage)""" % aw)
        assert picks > 0, "no selection over a Txt found in the conversation"
        _zoom(rig, aw + ".zoomKey", 1)
        assert rig.log_errors(since=mark) == [], rig.log_errors(since=mark)
    finally:
        rig.probe("(() => { const o = root.made.find(m => m.objectName === 'rigControls'); root.made = root.made.filter(m => m !== o);"
                  " if (o) o.destroy(); return true; })()")
        rig.ipc("assistant-window", "close")
        rig.ipc("settings", "close")
        rig.probe("Assistant.chat.reset()")
        rig.write_state("zoom.json", {})


# a window of the shell's that is no AppWindow, with a zoom of its own
OTHER = """import QtQuick
import Quickshell
import qs.components
FloatingWindow {
    objectName: "rigOtherZoom"
    title: "rig other zoom"
    property real zoom: 2
    implicitWidth: 300
    implicitHeight: 200
    Txt { objectName: "rigOtherTxt"; text: "not an app window" }
}"""


def check_other_zoom_leaves_txt_alone(rig):
    """While an app window is zoomed (so Zoom.any), a Txt in a window
    that is no app window but has a `zoom` of its own (as the lens, the
    fuel map and the cheat sheet have) stays drawn for the screen's
    pixels."""
    rig.write_state("zoom.json", {})
    _open_settings(rig)
    try:
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(OTHER))
        txt = "root.find(root.made.find(o => o.objectName === 'rigOtherZoom').contentItem, 'objectName', 'rigOtherTxt')"
        rig.wait_for(lambda: rig.probe("%s?.QsWindow.window?.zoom ?? 0" % txt) == 2, 10, what="the other window's Txt in its window")
        _zoom(rig, "'settings'", 1.5)
        rig.wait_probe("root.find(%s.zoomStage, 'text', 'Colour scheme').renderType === Text.CurveRendering" % WIN, True)
        assert rig.probe("%s.renderType === Text.NativeRendering" % txt), "a Txt in a window with a zoom of its own went to outlines"
    finally:
        rig.probe("(() => { const o = root.made.find(m => m.objectName === 'rigOtherZoom'); root.made = root.made.filter(m => m !== o);"
                  " if (o) o.destroy(); return true; })()")
        rig.ipc("settings", "close")
        rig.write_state("zoom.json", {})
