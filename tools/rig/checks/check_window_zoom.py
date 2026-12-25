# tools/rig/checks/check_window_zoom.py
"""An app window zooms as a browser zooms a page (components/AppWindow.qml,
services/Zoom.qml): Ctrl and plus, minus or 0 over the settings window
lay its content out at the window's size over the zoom and draw it at the
zoom, with the readout up meanwhile and the text drawn from outlines; a
pinch steps it by how far the fingers spread; the zoom is kept by window
in zoom.json across a restart; and a Ctrl+plus the content takes for
itself (the editor's text size) is not the window's.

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
        return {zoom: w.zoom, stageW: w.zoomStage.width, winW: w.width, scale: w.zoomStage.scale,
                own: t.height, drawn: r.height, curve: t.renderType === Text.CurveRendering,
                shown: w.zoomShown};
    })()""" % (WIN, LABEL))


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
