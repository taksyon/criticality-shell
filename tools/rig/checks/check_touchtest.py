# tools/rig/checks/check_touchtest.py
"""The touch test page (modules/touchtest, services/TouchTest.qml): its
window, the gesture daemon's gestures read from touch.gestureFile and
said over `ipc call touch gesture`, the frame's touch zones lit and
heard while it is up, the fingers on its pad, and the key in the
settings that opens it; and that with the page shut nothing is read,
heard or drawn. (A rig has no touchscreen: the zones' and the pad's
touches are made by calling what a touch calls.)"""

import json

RIG = {"group": "touchtest", "timeout": 150,
       "sway_config": ['for_window [title="^Shell settings$"] floating enable, border none', "floating_maximum_size -1 x -1"]}

TITLE = "Touch test"
F = "root.frame('')"
PANE = "root.find(Zoom.open['touchtest'].zoomStage, 'objectName', 'touchPad').parent"
# (the probe's own find passes over what is not visible, as a mark is
# while the page is shut)
MARK = ("(n => { const walk = i => { if (i.objectName === n) return i; for (const c of Array.from(i.children ?? []))"
        " { const f = walk(c); if (f) return f; } return null; }; return walk(%s.contentItem); })('zoneMark-%s')")


def _mark(name):
    return MARK % (F, name)


def _say(rig, line):
    """What the daemon does at a gesture: its line written in place."""
    with open(rig.probe("TouchTest.gesturePath"), "w") as f:
        f.write(line + "\n")


def _up(rig):
    rig.ipc("touchtest", "open")
    rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], what="the touch test's window")
    rig.wait_probe("TouchTest.open && !!Zoom.open['touchtest']", True, 10)


def _down(rig):
    rig.ipc("touchtest", "close")
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], what="the touch test's window gone")
    rig.wait_probe("TouchTest.open", False, 10)


def _gestures(rig):
    return [[g["kind"], g["fingers"], g["direction"], g["by"], g["at"] > 0] for g in rig.probe("TouchTest.gestures")]


def check_the_daemons_gestures_are_listed(rig):
    """The line that stood in the file as the page opened is listed as
    made before; each new line after it is a gesture, the same one made
    again too (its count went up), and a line read twice is one; one said
    over IPC is listed as that. The window shows them, the latest first."""
    mark = rig.mark()
    try:
        _say(rig, "4 swipe 3 up")
        _up(rig)
        rig.wait_for(lambda: _gestures(rig) == [["swipe", 3, "up", "file", False]], what="the line that was there, as made before")
        _say(rig, "5 pinch 4 in")
        rig.wait_for(lambda: _gestures(rig)[:1] == [["pinch", 4, "in", "file", True]], what="a new line read")
        _say(rig, "5 pinch 4 in")
        _say(rig, "6 pinch 4 in")
        rig.wait_for(lambda: len(_gestures(rig)) == 3, what="the same gesture again, once")
        rig.settle(0.4)
        assert len(_gestures(rig)) == 3, _gestures(rig)
        _say(rig, "7 tap 1 -")
        rig.wait_for(lambda: _gestures(rig)[:1] == [["tap", 1, "", "file", True]], what="a tap read")
        rig.ipc("touch", "gesture", "swipe", "4", "left")
        rig.wait_for(lambda: _gestures(rig)[:1] == [["swipe", 4, "left", "ipc", True]], what="a gesture said over IPC")
        rows = rig.probe("(s => { const out = []; const walk = i => { if (i.objectName === 'touchGesture' && i.visible) out.push(i.name);"
                         " for (const c of Array.from(i.children)) walk(c); }; walk(s); return out; })(Zoom.open['touchtest'].zoomStage)")
        assert rows[:3] == ["swipe 4 left", "tap", "pinch 4 in"], rows
        state = json.loads(rig.ipc("touch", "state"))
        assert state["open"] is True and len(state["gestures"]) == 5, state
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _down(rig)


def check_the_zones_are_lit_and_heard_only_while_it_is_up(rig):
    """Shut: no zone of the frame is drawn, a touch on one is not noted,
    a gesture written or said is not read. Up: the zones are drawn where
    they are, and a tap on one, a stroke, a finger resting and a hand
    turned down are each listed."""
    zone = _mark("launcher") + ".zone"
    try:
        rig.wait_probe("!!%s" % _mark("launcher"), True, 10)
        for name in ("launcher", "dashboard", "controls", "rack"):
            assert rig.probe(_mark(name) + ".visible") is False, "the %s zone is drawn with the page shut" % name
        rig.probe("(%s.tapped(), true)" % zone)
        rig.wait_plate("launcher", True)
        rig.ipc("launcher", "close")
        rig.wait_plate("launcher", False)
        _say(rig, "20 swipe 3 down")
        rig.ipc("touch", "gesture", "swipe", "3", "down")
        rig.settle(0.6)
        assert rig.probe("[TouchTest.gestures.length, TouchTest.zones.length, TouchTest.lastCount]") == [0, 0, -1], \
            "something was read or noted with the page shut"

        _up(rig)
        rig.wait_probe(_mark("launcher") + ".visible", True, 5)
        x, y, w, h = rig.probe("(m => (r => [r.x, r.y, r.width, r.height])(m.mapToItem(null, 0, 0, m.width, m.height)))(%s)" % _mark("launcher"))
        assert w >= 100 and h >= 8 and y + h >= rig.size[1] - 1, "the launcher's zone is drawn at %s" % [x, y, w, h]
        assert rig.probe(_mark("dashboard") + ".visible") is True
        rig.shot("touchtest-zones")
        rig.probe("(%s.tapped(), true)" % zone)
        rig.wait_plate("launcher", True)
        rig.ipc("launcher", "close")
        rig.probe("(%s.swiped(), true)" % zone)
        rig.wait_plate("launcher", True)
        rig.ipc("launcher", "close")
        rig.wait_for(lambda: [[z["zone"], z["what"]] for z in rig.probe("TouchTest.zones")] == [["launcher", "stroke"], ["launcher", "tap"]],
                     what="the tap and the stroke listed")
        # a finger resting there, lifted as a grip (palm rejection)
        rig.probe("(z => { z.count = 1; return true; })(%s)" % zone)
        rig.wait_probe("TouchTest.heldNames", "launcher", 5)
        rig.probe("(z => { z.rejected = true; z.count = 0; return true; })(%s)" % zone)
        rig.wait_probe("TouchTest.heldNames", "", 5)
        rig.wait_for(lambda: rig.probe("TouchTest.zones")[0]["what"] == "hand", what="the hand turned down listed")
        rig.probe("(z => { z.rejected = false; return true; })(%s)" % zone)
    finally:
        rig.ipc("launcher", "close")
        _down(rig)
    assert rig.probe(_mark("launcher") + ".visible") is False, "the zones stayed lit after the page was shut"
    assert rig.probe("[TouchTest.gestures.length, TouchTest.zones.length]") == [0, 0], "what it listed was kept after it was shut"


def check_the_pad_counts_the_fingers(rig):
    """Fingers on the pad are drawn one by one and counted in the
    header's line; lifted, the line says how many the touch had."""
    try:
        _up(rig)
        rig.wait_probe("!!%s" % PANE, True, 10)
        line = "root.find(Zoom.open['touchtest'].zoomStage, 'objectName', 'touchLine').text"
        assert rig.probe(line) == "NO TOUCH YET", rig.probe(line)
        points = "[{pressed: true, pointId: 0, x: 40, y: 50}, {pressed: true, pointId: 1, x: 140.4, y: 90}, {pressed: false, pointId: 2, x: 1, y: 1}]"
        rig.probe("(%s.took(%s), true)" % (PANE, points))
        assert rig.probe("%s.fingers" % PANE) == [{"n": 0, "x": 40, "y": 50}, {"n": 1, "x": 140, "y": 90}]
        rig.wait_probe(line, "2 FINGERS ON THE PAD", 5)
        rig.shot("touchtest-pad")
        rig.probe("(%s.took([{pressed: true, pointId: 1, x: 150, y: 95}]), true)" % PANE)
        rig.wait_probe(line, "1 FINGER ON THE PAD", 5)
        rig.probe("(%s.took([]), true)" % PANE)
        rig.wait_probe(line, "LAST TOUCH: 2 FINGERS", 5)
        # the mouse is not a finger
        rect = [w["rect"] for w in rig.windows() if w["title"] == TITLE][0]
        rig.click(rect[0] + 200, rect[1] + rect[3] // 2)
        rig.settle(0.3)
        assert rig.probe("%s.fingers" % PANE) == []
    finally:
        _down(rig)


def check_the_settings_have_its_key(rig):
    """The key under the touch settings (Screens, Tablet) opens the page."""
    top = "Zoom.open['settings'].zoomStage"
    key = "root.find(%s, 'objectName', 'groupTool-touchtest')" % top
    try:
        rig.probe("(k => { k.openW = 1300; k.openH = 900; return true; })(Windows.keeper('settings'))")
        rig.ipc("settings", "section", "screens")
        rig.wait_probe("!!Zoom.open['settings']", True, 15)
        shows = "Zoom.open['settings'].shows"
        pages = rig.probe("%s.here.pages.map(p => p.title)" % shows)
        rig.probe("(%s.page = %d, true)" % (shows, pages.index("Tablet")))
        rig.wait_probe("!!%s && %s.visible" % (key, key), True, 10)
        rig.settle(0.6)
        # (it is under the fold of a long page: by its own click)
        rig.probe("(%s.clicked(), true)" % key)
        rig.wait_probe("TouchTest.open", True, 10)
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], what="the touch test's window")
    finally:
        rig.ipc("settings", "close")
        _down(rig)
