# tools/rig/checks/check_layout.py
"""Layout variants: the bar on each edge, at two text sizes, on two screen
sizes, with the frame tools as slots or as the service bay. Each variant
loads with no error line, has the bar where it should be, opens the main
panels and takes a screenshot (kept as layout-*.png in the run's shots
dir when RIG_KEEP_SHOTS=1 is set; a failure has its own picture).

The big screen is the runner's default rig. The small one is a second rig
that the small checks ask for with @on_rig, so the runner starts it,
reports its failures and stops it; check_small_cold_start is its first
check, on the shell as it has just started.

Settings are changed live, by rewriting shell.json, so the whole file
costs two shell starts of its own, each a cold start in a layout that is
not the default: a restart on the big screen, and the small rig's start."""

import copy
import math
import os
import sys

from rig import KnownBug, RigError, known_bug, on_rig

# the default rig, shared with the other files that use it; a variant
# opens seven panels twice, so give a check more than the usual time
RIG = {"timeout": 300}

BIG = (1800, 1125)
SMALL = (1280, 720)
SIDES = ("left", "right", "top", "bottom")
# appearance.fontScale: 1 is the default; 1.35 is past the 1.1 up to which
# only the text grows, so the bar, the frame and the panels grow with it
FONT_SCALES = (1, 1.35)

# bar.width, bar.height and border.thickness as assets/shell.default.json
# has them, in px at a UI scale of 1 (docs/config.md)
BAR_WIDTH = 52
BAR_HEIGHT = 44
BORDER = 8

# bar.sideSizes filled in with the bar's own sizes. With these in the file
# the shell has nothing to write back when the side changes. Without them
# it writes the size of the edge the bar left, and that write puts back an
# older shell.json (see check_side_live_plain_edit), so the variants here
# are set with these.
KEPT = {"left": BAR_WIDTH, "right": BAR_WIDTH, "top": BAR_HEIGHT, "bottom": BAR_HEIGHT}
NEVER = {"left": 0, "right": 0, "top": 0, "bottom": 0}

# what the small rig starts with: nothing in it is the default, so its
# start is a cold start of a bottom bar, large text and the service bay
SMALL_BASE = {"bar": {"side": "bottom", "sideSizes": KEPT}, "appearance": {"fontScale": 1.35}, "border": {"tools": "bay"}}

# The main panels: (name, IPC call that opens it, its plate as
# rig.wait_plate knows it, a ShellState property that says it is open,
# where there is one). Each is closed again with `panels dismiss`.
PANELS = (
    ("dashboard", ("dashboard", "open", "dashboard"), "dashboard", "ShellState.dashboardOpen"),
    ("launcher", ("launcher", "open"), "launcher", "ShellState.launcherOpen"),
    ("control panel", ("controls", "open"), "controls", None),
    ("apparatus rack", ("apps", "open"), "apps", None),
    ("clock popout", ("bar", "open", "clock"), "clock", None),
    ("event log", ("notifs", "open"), "log", None),
    ("calculator", ("calc", "open"), "calc", None),
)
# the tools that come out of the frame, for the border.tools checks
TOOL_PANELS = tuple(p for p in PANELS if p[0] in ("event log", "calculator", "launcher"))


# ---- what the shell should do, worked out here ------------------------


def js_round(x):
    """Math.round: halves go up."""
    return math.floor(x + 0.5)


def ui_scale(font_scale, size):
    """Tokens.ui (config/Tokens.qml): 1 while the font scale is between
    0.85 and 1.1; past that the shell grows with the text, in steps of
    1/40, as far as its largest panels (1064 x 790 at 1) fit the screen,
    and never under 1 because of the fit."""
    natural = font_scale / max(0.85, min(1.1, font_scale))
    u = js_round(natural * 40) / 40
    if u > 1:
        fit = min(size[0] / 1064, size[1] / 790)
        u = max(1, min(u, math.floor(fit * 40) / 40))
    return u


def px(n, ui):
    """Tokens.s(): a length at the UI scale, whole."""
    return n if ui == 1 else js_round(n * ui)


def sizes(side, font_scale, size):
    """(the bar's thickness, the frame's thickness), in px."""
    ui = ui_scale(font_scale, size)
    return px(BAR_HEIGHT if side in ("top", "bottom") else BAR_WIDTH, ui), px(BORDER, ui)


def usable_want(side, font_scale, size):
    """The part of the screen left to windows: the bar's edge keeps the
    bar's thickness clear and the others the frame's
    (modules/drawers/ContentWindow.qml, exclusiveLeft and the rest)."""
    bar, border = sizes(side, font_scale, size)
    zone = {s: (bar if s == side else border) for s in SIDES}
    return (zone["left"], zone["top"], size[0] - zone["left"] - zone["right"], size[1] - zone["top"] - zone["bottom"])


# ---- reading the rig ----------------------------------------------------


def usable(rig):
    """What sway leaves to windows after the shell's exclusive zones."""
    return rig.usable_area()


def strip(img, edge, near, far, margin, scale=1):
    """The band of the picture along an edge, from `near` to `far` px in
    from it, without `margin` px at each end (logical px)."""
    w, h = img.width / scale, img.height / scale
    if edge == "left":
        box = (near, margin, far - near, h - 2 * margin)
    elif edge == "right":
        box = (w - far, margin, far - near, h - 2 * margin)
    elif edge == "top":
        box = (margin, near, w - 2 * margin, far - near)
    else:
        box = (margin, h - far, w - 2 * margin, far - near)
    return img.crop(*(round(v * scale) for v in box))


def lit(img):
    """How many pixels are lit: drawn in a bright colour, not the dark of
    the plates, the frame and the empty desktop."""
    return img.count_if(lambda p: max(p) >= 110)


def bar_ink(rig, side, font_scale):
    """Lit pixels inside each edge's band of the bar's thickness, clear of
    the frame and of the corners: {edge: count}."""
    bar, border = sizes(side, font_scale, rig.size)
    img = rig.image()
    margin = px(70, ui_scale(font_scale, rig.size))
    return {e: lit(strip(img, e, border + 3, bar - 2, margin, rig.scale)) for e in SIDES}


def errors_since(rig, mark):
    return rig.log_errors(since=mark)


# ---- setting a variant and looking at it --------------------------------


def set_variant(rig, side, font_scale, tools="slots"):
    """Rewrite shell.json for a variant and wait until the shell has it."""
    rig.write_config({"bar": {"side": side, "sideSizes": KEPT}, "appearance": {"fontScale": font_scale}, "border": {"tools": tools}})
    rig.wait_probe("[Config.bar.side, Config.appearance.fontScale, Config.border.tools]", [side, font_scale, tools], 15)


def restore(rig, saved):
    """Put shell.json back as `saved`, and wait for the bar. In two steps:
    the side first with the kept sizes still in the file (see KEPT), then
    the rest, which the shell does not answer with a write of its own."""
    if rig.read_config()["bar"]["side"] != saved["bar"]["side"] or rig.probe("Config.bar.side") != saved["bar"]["side"]:
        rig.write_config({"bar": {"side": saved["bar"]["side"], "sideSizes": KEPT}})
        rig.wait_probe("Config.bar.side", saved["bar"]["side"], 15)
        # the shell looks at the move a turn of its event loop later
        rig.settle(0.4)
    rig.write_config(saved)
    want = [saved["bar"]["side"], saved["appearance"]["fontScale"], saved["border"]["tools"], saved["bar"]["sideSizes"]["left"]]
    rig.wait_probe("[Config.bar.side, Config.appearance.fontScale, Config.border.tools, Config.bar.sideSizes.left]", want, 15)
    rect = usable_want(saved["bar"]["side"], saved["appearance"]["fontScale"], rig.size)
    rig.wait_for(lambda: usable(rig) == rect, 15, what="the bar back on the %s" % saved["bar"]["side"])


def put_back(rig, saved):
    """restore(), for a `finally`. When the check is failing already, a
    failure to put the settings back must not hide why."""
    if sys.exc_info()[0] is None:
        restore(rig, saved)
        return
    try:
        restore(rig, saved)
    except Exception:
        pass


def assert_bar_on(rig, side, font_scale):
    """The bar stands on `side`: the settings say so, the shell's sizes are
    the documented ones, sway has that edge's space kept for it, and the
    picture has the bar's lamps and digits on that edge and no other."""
    size = rig.size
    label = "%s bar at font scale %s on %dx%d" % (side, font_scale, size[0], size[1])
    bar, border = sizes(side, font_scale, size)
    want = usable_want(side, font_scale, size)
    try:
        rig.wait_for(lambda: usable(rig) == want, 15, what="the windows' space")
    except RigError:
        raise AssertionError("%s: windows have %s, not %s" % (label, usable(rig), want))
    got = rig.probe("[Config.bar.side, Tokens.ui, Tokens.bar.width, Tokens.border.thickness, Tokens.bar.horizontal]")
    assert got == [side, ui_scale(font_scale, size), bar, border, side in ("top", "bottom")], "%s: the shell has %s" % (label, got)

    def drawn():
        ink = bar_ink(rig, side, font_scale)
        others = max(n for e, n in ink.items() if e != side)
        assert ink[side] >= 150 and others * 10 <= ink[side], ink
        return ink

    try:
        rig.wait_for(drawn, 10, interval=0.5, what="the bar's picture")
    except RigError:
        raise AssertionError("%s: lit pixels in each edge's band are %s" % (label, bar_ink(rig, side, font_scale)))


def open_panels(rig, label, panels=PANELS):
    """Open each panel over IPC and put it away again: the plate asked for
    is out (the frame's own state, through the probe) and away again, and
    nothing is logged. Returns the faults found (an empty list when all is
    well)."""
    faults = []
    rig.ipc("panels", "dismiss")
    for name, call, plate, state in panels:
        mark = rig.mark()
        rig.ipc(*call)
        try:
            rig.wait_plate(plate, True, 10)
            if state:
                rig.wait_probe(state, True, 10)
            # let it come out and draw: what it loads, it loads now
            rig.settle(0.7)
        except RigError as e:
            faults.append("%s: the %s did not open: %s" % (label, name, e))
        answer = rig.ipc("panels", "dismiss")
        if answer != "closed":
            faults.append("%s: the %s was not out (panels dismiss said %r)" % (label, name, answer))
        try:
            rig.wait_plate(plate, False, 10)
            if state:
                rig.wait_probe(state, False, 10)
            rig.wait_for(lambda: rig.ipc("panels", "dismiss") == "none", 10, what="nothing left out")
        except RigError as e:
            faults.append("%s: the %s did not close: %s" % (label, name, e))
        for line in errors_since(rig, mark):
            faults.append("%s: the %s logged: %s" % (label, name, line))
    return faults


def save_shot(rig, name):
    """A screenshot of the variant can be taken. It is kept only when
    RIG_KEEP_SHOTS=1 is set (a green run then leaves about 30 pictures)."""
    path = rig.shot(name)
    assert os.path.getsize(path) > 2000, "the screenshot %s is empty" % path
    if os.environ.get("RIG_KEEP_SHOTS") != "1":
        os.remove(path)
    return path


def side_variants(rig, side):
    """One edge, at both font scales: loads clean, the bar is there, the
    panels open, a screenshot is saved."""
    saved = rig.read_config()
    faults = []
    try:
        for font_scale in FONT_SCALES:
            label = "%s bar, font scale %s, %dx%d" % (side, font_scale, rig.size[0], rig.size[1])
            mark = rig.mark()
            set_variant(rig, side, font_scale)
            assert_bar_on(rig, side, font_scale)
            save_shot(rig, "layout-%dx%d-%s-%s" % (rig.size[0], rig.size[1], side, font_scale))
            faults += open_panels(rig, label)
            faults += ["%s logged: %s" % (label, line) for line in errors_since(rig, mark) if not any(line in f for f in faults)]
    finally:
        put_back(rig, saved)
    assert not faults, "%d faults:\n%s" % (len(faults), "\n".join(faults[:20]))


def rail_region(rig, side, font_scale):
    """Where the service bay's rail comes out, as a region for rig.image:
    the middle half of the tool edge (the right one, or the left along a
    bar on the right), from the frame 140 px into the screen. Nothing of
    the shell moves there at rest; the core, the clock and the brackets'
    pips are elsewhere."""
    w, h = rig.size
    ui = ui_scale(font_scale, rig.size)
    border = px(BORDER, ui)
    deep = px(140, ui)
    x = border if side == "right" else w - border - deep
    return (x, h // 4, deep, h // 2)


def still(rig, region):
    """Wait until the picture there has stopped changing, and return it."""
    return rig.wait_still(region, 20, interval=0.5)


def tools_variants(rig):
    """border.tools "slots" and "bay" with the bar on the left, then the
    bay with the bar on every other edge at the large font scale."""
    saved = rig.read_config()
    faults = []
    try:
        ink = {}
        for tools in ("slots", "bay"):
            label = "tools %s, %dx%d" % (tools, rig.size[0], rig.size[1])
            mark = rig.mark()
            set_variant(rig, "left", 1, tools)
            assert rig.probe("[FrameTools.mode, FrameTools.bay]") == [tools, tools == "bay"], rig.probe("[FrameTools.mode, FrameTools.bay]")
            assert_bar_on(rig, "left", 1)
            # the lit slots are in the right frame, across from the bar
            rig.settle(0.8)
            ink[tools] = lit(strip(rig.image(), "right", 0, BORDER, 60, rig.scale))
            region = rail_region(rig, "left", 1)
            before = still(rig, region)
            rig.ipc("bay", "open")
            if tools == "bay":
                try:
                    rig.wait_for(lambda: rig.image(region).diff(before) > 3000, 10, interval=0.4, what="the rail")
                except RigError:
                    faults.append("%s: bay open changed only %d pixels" % (label, rig.image(region).diff(before)))
                rig.settle(0.5)
                save_shot(rig, "layout-%dx%d-bay-rail" % rig.size)
                rig.ipc("bay", "close")
                try:
                    rig.wait_for(lambda: rig.image(region).diff(before) < 50, 10, interval=0.4, what="the rail to go back")
                except RigError:
                    faults.append("%s: bay close left %d pixels changed" % (label, rig.image(region).diff(before)))
            else:
                # there is no bay to put out with slots
                rig.settle(1.0)
                changed = rig.image(region).diff(before)
                rig.ipc("bay", "close")
                if changed >= 50:
                    faults.append("%s: bay open changed %d pixels with no bay" % (label, changed))
            save_shot(rig, "layout-%dx%d-tools-%s" % (rig.size[0], rig.size[1], tools))
            faults += open_panels(rig, label, TOOL_PANELS)
            faults += ["%s logged: %s" % (label, line) for line in errors_since(rig, mark) if not any(line in f for f in faults)]
        # "slots": a lit slot for each tool; "bay": no slots at all
        if not (ink["slots"] >= 40 and ink["bay"] * 4 <= ink["slots"]):
            faults.append("lit pixels in the right frame: %s" % ink)
        for side in ("right", "top", "bottom"):
            label = "tools bay, %s bar, font scale 1.35, %dx%d" % (side, rig.size[0], rig.size[1])
            mark = rig.mark()
            set_variant(rig, side, 1.35, "bay")
            assert_bar_on(rig, side, 1.35)
            region = rail_region(rig, side, 1.35)
            before = still(rig, region)
            rig.ipc("bay", "open")
            try:
                rig.wait_for(lambda: rig.image(region).diff(before) > 3000, 10, interval=0.4, what="the rail")
            except RigError:
                faults.append("%s: bay open changed only %d pixels" % (label, rig.image(region).diff(before)))
            rig.settle(0.5)
            save_shot(rig, "layout-%dx%d-bay-%s-1.35" % (rig.size[0], rig.size[1], side))
            rig.ipc("bay", "close")
            try:
                rig.wait_for(lambda: rig.image(region).diff(before) < 50, 10, interval=0.4, what="the rail to go back")
            except RigError:
                faults.append("%s: bay close left %d pixels changed" % (label, rig.image(region).diff(before)))
            faults += ["%s logged: %s" % (label, line) for line in errors_since(rig, mark)]
    finally:
        rig.ipc("bay", "close")
        put_back(rig, saved)
    assert not faults, "%d faults:\n%s" % (len(faults), "\n".join(faults[:20]))


def cold_start(rig, side, font_scale, tools, mark):
    """The shell has just started in this layout: it settles with no error
    line and the bar is where the settings put it."""
    label = "cold start, %s bar, font scale %s, tools %s, %dx%d" % (side, font_scale, tools, rig.size[0], rig.size[1])
    rig.wait_for(lambda: "Configuration Loaded" in rig.log(mark), 30, what="the configuration to load")
    got = rig.probe("[Config.bar.side, Config.appearance.fontScale, FrameTools.mode]")
    assert got == [side, font_scale, tools], "%s: the shell started with %s" % (label, got)
    assert_bar_on(rig, side, font_scale)
    # what starts late (timers, first polls) has run after a few seconds
    rig.settle(3)
    save_shot(rig, "layout-%dx%d-cold-%s-%s-%s" % (rig.size[0], rig.size[1], side, font_scale, tools))
    faults = open_panels(rig, label)
    errors = errors_since(rig, mark)
    assert not errors and not faults, "%s:\n%s" % (label, "\n".join(errors[:20] + faults[:20]))
    assert rig.shell_pid(), "the shell is not running"


# ---- the big screen: the runner's rig ---------------------------------


def check_big_left(rig):
    """1800x1125, bar on the left, font scale 1 and 1.35."""
    side_variants(rig, "left")


def check_big_right(rig):
    """1800x1125, bar on the right, font scale 1 and 1.35."""
    side_variants(rig, "right")


def check_big_top(rig):
    """1800x1125, bar along the top, font scale 1 and 1.35."""
    side_variants(rig, "top")


def check_big_bottom(rig):
    """1800x1125, bar along the bottom, font scale 1 and 1.35."""
    side_variants(rig, "bottom")


def check_big_tools(rig):
    """1800x1125, border.tools "slots" and "bay"; the bay on every edge."""
    tools_variants(rig)


def check_side_live_round(rig):
    """Rewriting bar.side in shell.json moves the bar round all four edges
    of a running shell (bar.sideSizes filled in)."""
    saved = rig.read_config()
    pid = rig.shell_pid()
    mark = rig.mark()
    try:
        set_variant(rig, "left", 1)
        assert_bar_on(rig, "left", 1)
        seen = [usable(rig)]
        for side in ("top", "right", "bottom", "left"):
            rig.write_config({"bar": {"side": side}})
            rig.wait_probe("Config.bar.side", side, 15)
            assert_bar_on(rig, side, 1)
            assert rig.read_config()["bar"]["side"] == side, "the shell wrote bar.side back as " + rig.read_config()["bar"]["side"]
            seen.append(usable(rig))
        assert len(set(seen)) == 4 and seen[0] == seen[-1], seen
        assert rig.shell_pid() == pid, "the shell restarted (%s, was %s)" % (rig.shell_pid(), pid)
        assert not errors_since(rig, mark), errors_since(rig, mark)
    finally:
        put_back(rig, saved)


@known_bug("services/ShellJson.qml putAll writes bar.sideSizes from the shell.json of before an outside edit, which puts bar.side back")
def check_side_live_plain_edit(rig):
    """A plain edit of bar.side in shell.json moves the bar and stays, and
    the shell keeps the size of the edge it left (bar.sideSizes)."""
    saved = rig.read_config()
    start = copy.deepcopy(saved)
    start["bar"].update({"side": "left", "sideSizes": dict(NEVER), "width": BAR_WIDTH, "height": BAR_HEIGHT})
    start["appearance"]["fontScale"] = 1
    pid = rig.shell_pid()
    mark = rig.mark()
    try:
        restore(rig, start)
        assert_bar_on(rig, "left", 1)
        # the edit a person makes: the side and nothing else
        rig.write_config({"bar": {"side": "right"}})
        # not a wait for a state: the fault is that the bar comes back, a
        # moment after it went
        rig.settle(2)
        bar = rig.read_config()["bar"]
        now = rig.probe("Config.bar.side")
        if bar["side"] == "left" and now == "left" and bar["sideSizes"] == dict(NEVER, left=BAR_WIDTH, right=BAR_WIDTH):
            raise KnownBug(
                "the shell put bar.side back to left. Its own write of bar.sideSizes.left (services/ShellJson.qml putAll) "
                "started from the shell.json of before the edit, so the edit was lost, and the move back was kept as sideSizes.right"
            )
        assert bar["side"] == "right" and now == "right", "bar.side is %r in the file and %r in the shell" % (bar["side"], now)
        assert_bar_on(rig, "right", 1)
        # docs/config.md, bar.sideSizes: the size it stood at on the edge it left
        assert bar["sideSizes"] == dict(NEVER, left=BAR_WIDTH), bar["sideSizes"]
        assert rig.shell_pid() == pid, "the shell restarted (%s, was %s)" % (rig.shell_pid(), pid)
        assert not errors_since(rig, mark), errors_since(rig, mark)
    finally:
        put_back(rig, saved)


def check_big_cold_start(rig):
    """1800x1125: the shell starts clean with the bar along the top, font
    scale 1.35 and the service bay."""
    saved = rig.read_config()
    try:
        set_variant(rig, "top", 1.35, "bay")
        mark = rig.mark()
        rig.restart_shell()
        cold_start(rig, "top", 1.35, "bay", mark)
    finally:
        put_back(rig, saved)


# ---- the small screen: a second rig, asked for with @on_rig ---------------

small = on_rig(size=SMALL, config=SMALL_BASE)


@small
def check_small_cold_start(rig):
    """1280x720: the shell starts clean with the bar along the bottom, font
    scale 1.35 and the service bay."""
    cold_start(rig, "bottom", 1.35, "bay", 0)


@small
def check_small_left(rig):
    """1280x720, bar on the left, font scale 1 and 1.35."""
    side_variants(rig, "left")


@small
def check_small_right(rig):
    """1280x720, bar on the right, font scale 1 and 1.35."""
    side_variants(rig, "right")


@small
def check_small_top(rig):
    """1280x720, bar along the top, font scale 1 and 1.35."""
    side_variants(rig, "top")


@small
def check_small_bottom(rig):
    """1280x720, bar along the bottom, font scale 1 and 1.35."""
    side_variants(rig, "bottom")


@small
def check_small_tools(rig):
    """1280x720, border.tools "slots" and "bay"; the bay on every edge."""
    tools_variants(rig)
