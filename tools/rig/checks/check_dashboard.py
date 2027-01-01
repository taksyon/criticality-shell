# tools/rig/checks/check_dashboard.py
"""The dashboard's core (modules/dashboard/OverviewPage.qml) turns while
it is on screen and is held still, its animation stopped, while it is
not: before the dashboard first comes down, on another page, once the
dashboard goes back up and with the screens off.

It turns in a small window of its own laid over its place
(modules/dashboard/OverviewCore.qml, an AmbientWindow), so its turning
redraws those few pixels and not the screen-sized frame window. The
copy in the frame is held still and shows only while the window does
not carry it: as the plate moves, on the other pages, and while a plate
lies over it. Each hands the other its angle as they change over.

It turns there with appearance.animateCore off (the bar's core still),
as the rig has it: dashboard.spinCore is its own key."""

import os
import re
import time

from rig import REPO, on_rig

# a rig of its own, so the first check meets a dashboard never opened
RIG = {"group": "dashboard", "config": {"appearance": {"animateCore": False}}}

# The core under the dashboard plate (the item named "dashCore") in one
# go: the copy in the frame (`still`) and the one in its window (`live`,
# null while there is no window), each with whether its Timer
# ("coreSpin", components/CoreView.qml) runs and its step in ms, whether
# it shows, its angles and its clock; the window; the core's place on the
# screen (`slot`) and how far the plate is out (its reveal, 0 stowed to 1 down).
# Walked by hand, as the probe's find skips what is hidden.
CORE = """(function () {
    function walk(o) {
        if (!o)
            return null;
        if (o.objectName === "dashCore")
            return o;
        const kids = o.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = walk(kids[i]);
            if (f)
                return f;
        }
        return null;
    }
    function copy(v) {
        if (!v)
            return null;
        const d = v.data || [];
        let spin = null;
        for (let i = 0; i < d.length; i++)
            if (d[i] && d[i].objectName === "coreSpin")
                spin = d[i];
        return {running: spin?.running ?? null, step: spin?.interval ?? null, visible: v.visible, angle: v.dialAngle, band: v.bandAngle, clock: v.clock};
    }
    const plate = root.panel("dashboard", "");
    const c = walk(plate);
    if (!c)
        return null;
    const s = c.mapToItem(null, 0, 0, c.width, c.height);
    const w = c.pane;
    const out = {
        reveal: plate.reveal,
        afloat: c.afloat,
        covered: c.covered,
        slot: [s.x, s.y, s.width, s.height],
        still: copy(c.stillCore),
        live: copy(c.liveCore),
        window: null
    };
    if (w) {
        out.window = {visible: w.visible, shown: w.backingWindowVisible, namespace: w.namespace, rect: [w.margins.left, w.margins.top, w.implicitWidth, w.implicitHeight]};
        out.live.at = [w.margins.left + c.liveCore.x, w.margins.top + c.liveCore.y, c.liveCore.width, c.liveCore.height];
    }
    return out;
})()"""

# the dashCore item itself, for the checks that hold its window's copy
FIND = CORE.split("const s = c.mapToItem")[0] + "return c;\n})()"


def _core(rig):
    core = rig.probe(CORE)
    assert core is not None, "no core under the dashboard"
    return core


def _one_shown(c, what):
    """Never two cores on the screen, nor none while the plate is out: the
    frame's copy shows exactly while the window's does not. (Stowed, the
    plate hides the frame's copy, and the window shows none.)"""
    live = bool(c["live"] and c["live"]["visible"] and c["window"]["shown"])
    if c["reveal"] <= 0:
        assert not live, ("the window's core shown with the dashboard stowed " + what, c)
        return
    assert c["still"]["visible"] != live, ("two cores or none " + what, c)


def _nothing_runs(c):
    return c["still"]["running"] is False and (c["live"] is None or c["live"]["running"] is False)


def _still(rig, what):
    """No copy runs or shows in a window, and the dial is where it was a
    while later."""
    rig.wait_for(lambda: _nothing_runs(_core(rig)) and not _core(rig)["afloat"], 5, what="the core stopped " + what)
    a = _core(rig)
    time.sleep(0.6)
    b = _core(rig)
    _one_shown(b, what)
    assert _nothing_runs(b) and (b["still"]["visible"] or b["reveal"] <= 0), (what, b)
    assert b["still"]["angle"] == a["still"]["angle"], ("the core turned " + what, a, b)
    if a["live"] and b["live"]:
        assert b["live"]["angle"] == a["live"]["angle"], ("the window's core turned " + what, a, b)


def _turning(rig, what):
    """It turns in its window, and the frame's copy is hidden and still."""
    rig.wait_for(lambda: _core(rig)["afloat"] is True and _core(rig)["live"]["running"] is True, 5, what="the core turning in its window " + what)
    a = _core(rig)
    time.sleep(0.6)
    b = _core(rig)
    assert b["afloat"] is True and b["live"]["running"] is True, (what, b)
    assert b["window"]["visible"] and b["window"]["shown"], ("its window not up " + what, b)
    assert b["still"]["running"] is False and b["still"]["visible"] is False, ("the frame's copy " + what, b)
    assert b["still"]["angle"] == a["still"]["angle"], ("the frame's copy turned " + what, a, b)
    assert b["live"]["angle"] != a["live"]["angle"], ("the core did not turn " + what, a)
    assert 30 <= b["live"]["step"] <= 40, "the core steps every %s ms, not some thirty times a second" % b["live"]["step"]
    _one_shown(b, what)
    return b


def _close(rig):
    rig.probe('root.panel("dashboard", "").setLocked(false)')
    rig.ipc("dashboard", "close")


def check_core_still_before_opening(rig):
    """Before the dashboard has ever come down its core does not run, and
    it has no window."""
    assert rig.probe("ShellState.dashboardOpen") is False
    _still(rig, "before the dashboard first opens")
    assert _core(rig)["window"] is None, _core(rig)


def check_core_turns_only_on_screen(rig):
    """Down on its first page the core turns; on another page, and once
    the dashboard is back up, it stops."""
    mark = rig.mark()
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _turning(rig, "with the dashboard out on its first page")
        rig.ipc("dashboard", "open", "media")
        rig.wait_probe("ShellState.dashboardTab", 1, 5)
        _still(rig, "on the media page")
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_probe("ShellState.dashboardTab", 0, 5)
        _turning(rig, "back on the first page")
        # stopped and back in the frame as soon as it starts back up, not
        # only once it is stowed: every sample taken while the plate is
        # still partly out has the core stopped and not in its window. The
        # lift is slowed (animationSpeed 4, about 1.3 s) so there is time
        # to take several.
        rig.write_config({"appearance": {"animationSpeed": 4}})
        rig.wait_probe("Tokens.anim.speed", 4, 5)
        rig.ipc("dashboard", "close")
        lifting = []
        end = time.monotonic() + 5
        while time.monotonic() < end:
            c = _core(rig)
            if c["reveal"] <= 0:
                break
            lifting.append(c)
            assert _nothing_runs(c), ("the core still running as the dashboard lifts", c)
            assert c["afloat"] is False and c["still"]["visible"], ("the core in its window as the dashboard lifts", c)
            _one_shown(c, "as the dashboard lifts")
        assert len(lifting) >= 2, ("too few samples during the lift", lifting)
        assert lifting[0]["reveal"] > 0.5, ("first sample too late in the lift", lifting[0])
        rig.wait_plate("dashboard", False, 5)
        rig.wait_probe("ShellState.dashboardOpen", False, 5)
        _still(rig, "with the dashboard stowed")
        # and its window goes a while after
        rig.wait_for(lambda: _core(rig)["window"] is None, 5, what="the core's window to go")
    finally:
        _close(rig)
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.wait_probe("Tokens.anim.speed", 1, 5)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_core_still_with_screens_off(rig):
    """With the screens off (Idle.screensOff) the core stops, and turns
    again once they are back on."""
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _turning(rig, "with the dashboard out")
        rig.probe("Idle.screensOff = true")
        _still(rig, "with the screens off")
        rig.probe("Idle.screensOff = false")
        _turning(rig, "with the screens on again")
    finally:
        rig.probe("Idle.screensOff = false")
        _close(rig)


def check_core_still_when_turned_off(rig):
    """dashboard.spinCore false holds it still on its first page."""
    try:
        rig.write_config({"dashboard": {"spinCore": False}})
        rig.wait_probe("Config.dashboard.spinCore", False, 5)
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _still(rig, "with dashboard.spinCore off")
        # (the last check's window goes a while after it stopped)
        rig.wait_for(lambda: _core(rig)["window"] is None, 5, what="no window for the core")
    finally:
        _close(rig)
        rig.write_config({"dashboard": {"spinCore": True}})
        rig.wait_probe("Config.dashboard.spinCore", True, 5)


def _in_place(c, what):
    """The window's copy lies exactly on the frame's: the same corner
    within a pixel, the same size, and the window round it."""
    sx, sy, sw, sh = c["slot"]
    lx, ly, lw, lh = c["live"]["at"]
    assert abs(lx - sx) <= 1 and abs(ly - sy) <= 1, ("the window's core is not on its place " + what, c)
    assert (lw, lh) == (sw, sh), ("the window's core is another size " + what, c)
    wx, wy, ww, wh = c["window"]["rect"]
    assert wx <= sx and wy <= sy and wx + ww >= sx + sw and wy + wh >= sy + sh, ("the window does not hold the core " + what, c)
    # (and no larger than the core with its glow)
    assert ww <= sw * 1.6 + 24 and wh <= sh * 1.6 + 24, ("the window is larger than the core's glow " + what, c)


def _swap_picture(rig, tolerance):
    """The core in the frame and in its window at the same angle look the
    same: a picture of all the window's rect, the core with its glow over
    the card and the text beside it, of each held still. Returns how many
    pixels differ."""
    region = tuple(_core(rig)["window"]["rect"])
    # (the readings beside it held: a sample is taken as the screens come on)
    rig.probe("Plant.monitor.running = false")
    # in the frame, held still: the screens "off" (the rig's screen stays
    # on), the window's copy hands its state back and hides
    rig.probe("Idle.screensOff = true")
    rig.wait_for(lambda: _core(rig)["afloat"] is False, 5, what="the core back in the frame")
    time.sleep(0.4)
    framed = rig.image(region)
    rig.probe("Idle.screensOff = false")
    rig.wait_for(lambda: _core(rig)["afloat"] is True, 5, what="the core back in its window")
    # held still in its window at the frame's copy's state
    rig.probe("(function () { const c = %s; c.liveCore.running = false; c.liveCore.adopt(c.stillCore); return true; })()" % FIND)
    try:
        time.sleep(0.4)
        windowed = rig.image(region)
        assert _core(rig)["still"]["visible"] is False
    finally:
        rig.probe("(function () { const c = %s; c.liveCore.running = Qt.binding(function () { return c.afloat; }); return true; })()" % FIND)
        rig.probe("Plant.monitor.running = true")
    print("  exactly the same but %d px" % framed.diff(windowed, 0))
    return framed.diff(windowed, tolerance), framed.width * framed.height


def _layer_rules():
    """The namespaces hypr/criticality.lua has Hyprland fade in, and those
    it shows at once: {"animation": regex, "no_anim": regex}."""
    rules = {}
    with open(os.path.join(REPO, "hypr", "criticality.lua")) as f:
        for line in f:
            m = re.search(r'hl\.layer_rule\(\{ match = \{ namespace = "([^"]+)" \}, (\w+)', line)
            if m:
                rules[m.group(2)] = m.group(1)
    assert set(rules) >= {"animation", "no_anim"}, ("the layer rules not found in hypr/criticality.lua", rules)
    return rules


def _comes_up_at_once(c):
    """The core's window is made again each time the dashboard comes down,
    and the core goes into it as soon as it is up. Hyprland's fade of a
    new layer (half a second) would show the core dim and brighten again
    (sway, the rig's compositor, has none to see): its namespace is one
    hypr/criticality.lua shows at once."""
    ns = c["window"]["namespace"]
    rules = _layer_rules()
    assert ns and re.match(rules["no_anim"], ns), ("the core's window is faded in", ns, rules)
    assert not re.match(rules["animation"], ns), ("the core's window is faded in", ns, rules)


def _window_matches(rig, scale):
    mark = rig.mark()
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        c = _turning(rig, "at scale %s" % scale)
        _in_place(c, "at scale %s" % scale)
        _comes_up_at_once(c)
        # (a busy machine can take a picture before a frame has settled:
        # up to three tries, the best one counts)
        for _ in range(3):
            n, of = _swap_picture(rig, 8)
            print("scale %s: %d of %d px differ by more than 8 between the two copies" % (scale, n, of))
            if n <= of // 400:
                break
            time.sleep(0.3)
        assert n <= of // 400, ("the core looks different in its window", n, of)
        # a change of layout moves and resizes the core: the window is
        # made again round its new place
        rig.write_config({"appearance": {"fontScale": 0.8}})
        rig.wait_probe("Tokens.ui < 1", True, 5)
        rig.wait_for(lambda: _core(rig)["slot"][2] != c["slot"][2], 5, what="the core resized")
        d = _turning(rig, "after a change of scale")
        assert d["slot"][:2] != c["slot"][:2], ("the core did not move", c, d)
        _in_place(d, "after a change of scale")
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.probe("Idle.screensOff = false")
        _close(rig)
        rig.wait_probe("Tokens.ui", 1, 5)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_core_in_its_own_window(rig):
    """Down on its first page the turning core is in a window of its own
    laid exactly over its place, and looks as the frame's copy does; the
    frame's copy is hidden and stopped."""
    _window_matches(rig, 1)


@on_rig(scale=1.6)
def check_core_in_its_own_window_scaled(rig):
    """The same at a fractional scale (1.6)."""
    _window_matches(rig, 1.6)


def check_core_angle_carried_over(rig):
    """Each copy takes up the angle where the other left it: into the
    window as the plate comes to rest, and back as it is covered or the
    screens go off."""
    try:
        rig.write_config({"appearance": {"animationSpeed": 2}})
        rig.wait_probe("Tokens.anim.speed", 2, 5)
        rig.ipc("dashboard", "open", "dashboard")
        # coming down, the frame's copy holds still; sampled until it is
        # in its window: the window's copy starts at the angle the frame's
        # had, and has turned since no more than its clock allows (6 to 12
        # degrees a second for the dial)
        before = None
        end = time.monotonic() + 6
        while time.monotonic() < end:
            c = _core(rig)
            _one_shown(c, "as the dashboard comes down")
            if c["afloat"]:
                break
            assert c["still"]["running"] is False, ("the frame's copy turning as the plate comes down", c)
            before = c["still"]
        assert c["afloat"] and before is not None, ("never in its window, or no sample before", c)
        live = c["live"]
        ran = live["clock"] - before["clock"]
        turned = (live["angle"] - before["angle"]) % 360
        assert 0 <= ran < 1, ("the window's copy did not carry on the frame's clock", before, live)
        assert 1.8 * ran - 0.5 <= turned <= 12 * ran + 0.5, ("the window's copy did not start where the frame's was", before, live)
        # back: the frame's copy takes the window's angle exactly
        rig.probe("Idle.screensOff = true")
        rig.wait_for(lambda: _core(rig)["afloat"] is False, 5, what="the core back in the frame")
        c = _core(rig)
        _one_shown(c, "back in the frame")
        assert c["still"]["angle"] == c["live"]["angle"] and c["still"]["band"] == c["live"]["band"], ("the frame's copy did not take the window's angle", c)
    finally:
        rig.probe("Idle.screensOff = false")
        _close(rig)
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.wait_probe("Tokens.anim.speed", 1, 5)


def check_core_back_in_frame_when_covered(rig):
    """A plate over the dashboard that lies across the core (the tool rack,
    over a locked dashboard) has the core back in the frame, held still,
    so the window does not draw over the plate; once the plate goes it is
    back in its window."""
    mark = rig.mark()
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        rig.probe('root.panel("dashboard", "").setLocked(true)')
        _turning(rig, "on a locked dashboard")
        rig.ipc("tools", "open")
        rig.wait_plate("tools", True, 5)
        # the rack lies across the core's window (else this proves nothing)
        cross = rig.probe("(function () { const c = %s; const b = root.panel('tools', '').hitbox; const r = b.mapToItem(null, 0, 0, b.width, b.height); const w = c.frameRect; return r.x < w.x + w.width && w.x < r.x + r.width && r.y < w.y + w.height && w.y < r.y + r.height; })()" % FIND)
        assert cross, "the tool rack does not lie across the core here"
        c = rig.wait_for(lambda: (lambda c: c if c["covered"] else None)(_core(rig)), 5, what="the core seen as covered")
        _still(rig, "under the tool rack")
        c = _core(rig)
        assert c["covered"] is True and c["afloat"] is False, c
        rig.ipc("tools", "close")
        rig.wait_plate("tools", False, 5)
        _turning(rig, "with the tool rack gone")
    finally:
        rig.ipc("tools", "close")
        _close(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


# A plate of the frame's lies across the core's window: its hitbox or a
# tray of it, on the screen.
CROSSES = """(function () {
    const c = %s;
    const f = root.frame("");
    const w = c.frameRect;
    const boxes = [f.plateItems["%%s"].hitbox].concat(f.trays["%%s"] || []);
    for (const b of boxes) {
        if (!b || !b.visible || b.width <= 0 || b.height <= 0)
            continue;
        const r = b.mapToItem(null, 0, 0, b.width, b.height);
        if (r.x < w.x + w.width && w.x < r.x + r.width && r.y < w.y + w.height && w.y < r.y + r.height)
            return true;
    }
    return false;
})()""" % FIND

# The notification popups' cards as they are drawn (a card on its way
# out slides on past the list's own box, which lets go of it at once),
# those that lie across the core's window, with whether the core is in
# it: in one go, so they are seen at the same moment.
CARDS = """(function () {
    const c = %s;
    const f = root.frame("");
    let list = null;
    for (let i = 0; i < f.data.length; i++)
        if (f.data[i] && f.data[i].cardWidth !== undefined && f.data[i].hitbox)
            list = f.data[i].hitbox;
    const w = c.frameRect;
    const over = [];
    const kids = list.contentItem.children;
    for (let i = 0; i < kids.length; i++) {
        const k = kids[i];
        if (!k.visible || k.width <= 0 || k.height <= 0)
            continue;
        const r = k.mapToItem(null, 0, 0, k.width, k.height);
        if (r.x < w.x + w.width && w.x < r.x + r.width && r.y < w.y + w.height && w.y < r.y + r.height)
            over.push([r.x, r.y, r.width, r.height]);
    }
    return {afloat: c.afloat, covered: c.covered, over: over, count: list.count};
})()""" % FIND


@on_rig(size=(1280, 800))
def check_core_back_in_frame_when_covered_small(rig):
    """On a smaller screen the panels that come out over an open dashboard
    (the control panel, the event log) and the notification popups lie
    across the core: each has it back in the frame while it is there, the
    dashboard staying down, and in its window again once it has gone. A
    popup's card going away slides on out after the list has let go of
    it: the core stays in the frame until the card is past."""
    mark = rig.mark()
    try:
        # (the control panel at its full size: drawn smaller it stops
        # short of the core on this screen)
        rig.write_config({"controls": {"scale": 1}})
        rig.wait_probe("Config.controls.scale", 1, 5)
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _turning(rig, "on the small screen")
        for plate, target in (("controls", "controls"), ("log", "notifs")):
            rig.ipc(target, "open")
            rig.wait_plate(plate, True, 5)
            # (once it has slid that far: asked the moment the plate is
            # said to be out, a quick machine finds it short of the core)
            rig.wait_for(lambda: rig.probe(CROSSES % (plate, plate)), 3, what="the %s to lie across the core here" % plate)
            rig.wait_for(lambda: _core(rig)["covered"], 5, what="the core seen as covered by the " + plate)
            _still(rig, "under the " + plate)
            assert rig.probe("ShellState.dashboardOpen") is True, "the %s put the dashboard away" % plate
            rig.ipc(target, "close")
            rig.wait_plate(plate, False, 5)
            _turning(rig, "with the %s gone" % plate)
        # slowed (animationSpeed 4) so the card's slide out is sampled
        rig.write_config({"appearance": {"animationSpeed": 4}})
        rig.wait_probe("Tokens.anim.speed", 4, 5)
        rig.notify("Core check", "a body long enough to wrap onto a second line of the card and then onto a third, so it reaches down", timeout=2500)
        seen = []
        end = time.monotonic() + 12
        while time.monotonic() < end:
            k = rig.probe(CARDS)
            seen.append(k)
            assert not (k["afloat"] and k["over"]), ("the core in its window over a notification", k)
            if len(seen) > 5 and not k["over"] and k["count"] == 0 and any(s["over"] for s in seen):
                break
        assert any(s["over"] and s["count"] > 0 for s in seen), ("the popup never lay across the core", seen[-3:])
        leaving = [s for s in seen if s["over"] and s["count"] == 0]
        assert leaving, ("no sample of the card going away across the core", seen[-5:])
        _turning(rig, "with the notification gone")
    finally:
        rig.ipc("controls", "close")
        rig.ipc("notifs", "close")
        rig.write_config({"appearance": {"animationSpeed": 1}, "controls": {"scale": 0.7}})
        _close(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_core_window_goes_on_lock_and_fullscreen(rig):
    """The session locked takes the core out of its window (the lock
    screen lies over the frame's layer anyway); a window going fullscreen
    puts the dashboard away, and the core's window with it."""
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        _turning(rig, "before the lock")
        rig.probe("ShellState.sessionLocked = true")
        _still(rig, "with the session locked")
        rig.probe("ShellState.sessionLocked = false")
        _turning(rig, "unlocked again")
        # (the fake Hyprland's workspace 2 has windows to make fullscreen)
        rig.ctl("workspace", 2)
        rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", 2)
        rig.ctl("fullscreen", 1)
        rig.wait_probe('root.frame("").fullscreen', True, 5)
        rig.wait_plate("dashboard", False, 5)
        _still(rig, "with a window fullscreen")
        rig.wait_for(lambda: _core(rig)["window"] is None, 5, what="the core's window to go")
    finally:
        rig.probe("ShellState.sessionLocked = false")
        rig.ctl("fullscreen", 0)
        rig.wait_probe('root.frame("").fullscreen', False, 5)
        rig.ctl("workspace", 1)
        rig.wait_probe("Hyprland.focusedWorkspace?.id ?? null", 1)
        _close(rig)


# the core monitor popout's core, the same kind of item under the bar's
# popout plate
POPCORE = CORE.replace('"dashCore"', '"popoutCore"').replace('root.panel("dashboard", "")', 'root.panel("popouts", "")')


@on_rig(config={"appearance": {"animateCore": True}})
def check_popout_core_turns_in_its_own_window(rig):
    """The core monitor's core turns in a window of its own once the drawer
    is out, never in the frame (where it had the whole screen redrawn every
    frame), and nothing of it runs once the drawer is shut."""
    rig.ipc("bar", "open", "core")
    try:
        rig.wait_plate("core", True)

        def core():
            c = rig.probe(POPCORE)
            assert c is not None, "no core in the core monitor"
            return c
        rig.wait_for(lambda: core()["afloat"] is True and core()["live"]["running"] is True, 8, what="the popout's core turning in its window")
        a = core()
        time.sleep(0.6)
        b = core()
        assert b["window"]["visible"] and b["window"]["shown"], ("its window not up", b)
        assert b["still"]["running"] is False and b["still"]["visible"] is False, ("the frame's copy runs or shows", b)
        assert b["live"]["angle"] != a["live"]["angle"], ("the core did not turn", a, b)
    finally:
        rig.ipc("bar", "close")
        rig.wait_for(lambda: rig.plates()["current"] == "", 10, what="the bar's panel to close")
    # gone with the drawer, or held still in it: no FrameAnimation runs
    rig.wait_for(lambda: (lambda c: c is None or _nothing_runs(c))(rig.probe(POPCORE)), 5, what="the popout's core stopped")


def check_performance_rows_kept_between_samples(rig):
    """The performance page's storage rows are the same items from one
    telemetry sample to the next (a new array as their model had every row
    built again every 2 s): a row marked stays marked over a few samples."""
    find = "root.find(null, 'objectName', '%s')"
    rig.ipc("dashboard", "open", "performance")
    try:
        rig.wait_plate("dashboard", True, 5)
        rig.wait_probe(find % "diskRow" + " !== null", True, 10)
        rig.probe("(function(){ %s.objectName = 'diskRowSeen'; return true; })()" % (find % "diskRow"))
        time.sleep(5)
        assert rig.probe(find % "diskRowSeen" + " !== null"), "the storage rows were built again"
    finally:
        rig.ipc("dashboard", "close")
        rig.wait_plate("dashboard", False, 5)


def _tab_key(rig, name):
    """Where the selector's key for page `name` is, once the plate is all
    the way down (a key clicked while it still runs out would miss)."""
    rig.wait_probe('root.panel("dashboard", "").reveal', 1, 5)
    at = rig.spot("objectName", "dashTab-" + name, top='root.panel("dashboard", "")')
    assert at is not None, ("no key for the page " + name, rig.plates())
    return round(at[0]), round(at[1])


def check_second_click_on_a_tab_closes(rig):
    """A click on the selector's key of the page already up puts the
    dashboard away, as a click elsewhere does; a click on another key turns
    the page and leaves it down. A page opened from elsewhere (here over
    IPC) is not a first click, and the lock still holds the plate down."""
    try:
        rig.ipc("dashboard", "open", "dashboard")
        rig.wait_plate("dashboard", True, 5)
        rig.click(*_tab_key(rig, "media"))
        rig.wait_probe("ShellState.dashboardTab", 1, 5)
        time.sleep(0.5)
        assert rig.probe("ShellState.dashboardOpen") is True, "a click on another page's key put the dashboard away"
        rig.click(*_tab_key(rig, "media"))
        rig.wait_probe("ShellState.dashboardOpen", False, 5)
        rig.wait_plate("dashboard", False, 5)

        # opened on a page over IPC: it stays down, and a click on that
        # page's key is the first one the selector has had, so it closes
        rig.ipc("dashboard", "open", "weather")
        rig.wait_plate("dashboard", True, 5)
        rig.wait_probe("ShellState.dashboardTab", 3, 5)
        time.sleep(0.5)
        assert rig.probe("ShellState.dashboardOpen") is True, "opening on a page over IPC put the dashboard away"
        rig.click(*_tab_key(rig, "weather"))
        rig.wait_probe("ShellState.dashboardOpen", False, 5)
        rig.wait_plate("dashboard", False, 5)

        # locked down, a second click leaves it be
        rig.ipc("dashboard", "open", "media")
        rig.wait_plate("dashboard", True, 5)
        rig.probe('root.panel("dashboard", "").setLocked(true)')
        rig.click(*_tab_key(rig, "media"))
        time.sleep(0.5)
        assert rig.probe("ShellState.dashboardOpen") is True, "a second click put a locked dashboard away"
        assert rig.probe("ShellState.dashboardTab") == 1
    finally:
        _close(rig)
        rig.wait_plate("dashboard", False, 5)
