# tools/rig/checks/check_window_zoom.py
"""An app window zooms as a browser zooms a page (components/AppWindow.qml,
services/Zoom.qml): Ctrl and plus, minus or 0 over the settings window
lay its content out at the window's size over the zoom and draw it at the
zoom, with the readout up meanwhile and the text drawn from outlines; a
pinch steps it by how far the fingers spread; the zoom is kept by window
in zoom.json across a restart; a Ctrl+plus the content takes for
itself (the editor's text size) is not the window's; a tool window sized
by the window keeps its content inside the zoomed stage; every text item
of a zoomed window (a field, a combo, a spin box, a list's word, a
TextEdit, the assistant's selection over a Txt) is drawn from outlines;
and a window of another kind with a zoom of its own leaves Txt alone.

What stays untested here: sway's virtual pointer sends no pinch (the
wlr virtual pointer protocol has no gestures), so the pinch is given to
the window's PinchHandler by emitting its scaleChanged(delta), as Qt
does for each step of a touchpad pinch; Qt's delivery of a Wayland
pinch to that handler, and Hyprland's passing a two-finger pinch on to
the window, are not tested. Nor is a pinch the content takes first (the
graph's, a PDF's page)."""

import json
import os
import time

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


def check_pinch_zooms_and_is_kept(rig):
    """Two steps of a pinch spreading by 1.2 and then 1.1 zoom the window
    to 132% (followed step by step, the readout up while it goes); it is
    kept in zoom.json and the window opens at it after a restart."""
    _open_settings(rig)
    mark = rig.mark()
    try:
        rig.probe("%s.pinch.scaleChanged(1.2)" % WIN)
        rig.wait_probe("Zoom.factor('settings')", 1.2)
        assert rig.probe("%s.zoomShown" % WIN), "no readout during the pinch"
        rig.probe("%s.pinch.scaleChanged(1.1)" % WIN)
        rig.wait_probe("Zoom.factor('settings')", 1.32)
        rig.wait_for(lambda: _kept(rig) == {"settings": 1.32}, 5, what="zoom.json with 1.32 (%r)" % _kept(rig))
        # fingers drawn together past 100% stop at 100% on the way (a
        # step that lands within 3% of it)
        rig.probe("%s.pinch.scaleChanged(%r)" % (WIN, 1.01 / 1.32))
        rig.wait_probe("Zoom.factor('settings')", 1)
        rig.probe("%s.pinch.scaleChanged(1.32)" % WIN)
        rig.wait_probe("Zoom.factor('settings')", 1.32)
        assert rig.log_errors(since=mark) == [], rig.log_errors(since=mark)
    finally:
        rig.ipc("settings", "close")
    rig.wait_for(lambda: _kept(rig) == {"settings": 1.32}, 5, what="zoom.json with 1.32 (%r)" % _kept(rig))
    rig.restart_shell()
    try:
        _open_settings(rig)
        f = _facts(rig)
        assert f["zoom"] == 1.32 and f["scale"] == 1.32 and abs(f["stageW"] - f["winW"] / 1.32) < 1, "after a restart: %r" % f
    finally:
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
