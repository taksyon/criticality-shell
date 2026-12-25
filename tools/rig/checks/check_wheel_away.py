# tools/rig/checks/check_wheel_away.py
"""A wheel beside every plate while the frame holds its focus grab puts
the launcher away, as a click there does (modules/drawers/WheelAway.qml),
once a stroke: the rest of it does nothing, not even to a launcher put
out again meanwhile, and keys typed meanwhile miss the launcher put
away. A wheel over the launcher's list still scrolls it and leaves it
out.

What stays untested here: sway has no focus grab, so it never sends the
frame a wheel outside its input mask, as Hyprland does while the grab is
held. The checks hand the frame window a QWheelEvent of their own
(QtTest's TestEvent, the event a real wheel becomes in Qt) at a point
outside every region of the mask, so Qt's delivery to the items is real
but Hyprland's routing of the tick is not; nor is the grab Hyprland
holds through the rest of a stroke, or the grab's being granted at all
(the catcher follows the grab the frame asks for). A mouse wheel's ticks
come through Qt; a touchpad stroke's phases (ScrollBegin, ScrollUpdate,
ScrollEnd) cannot be given to TestEvent, so they go to the catcher's
`take` directly. Nor is a wheel on another screen, which Hyprland sends
to this frame at a point outside its window, and Qt to no item: there
the wheel leaves the launcher out (a click puts it away), a limit the
manual states. The keys of the rest of a stroke are given to the frame
window by TestEvent too: Hyprland's keeping the keyboard on the frame
while the grab is held is not tested."""

import os
import time

# a rig of its own: it installs desktop entries for the launcher's list
RIG = {"group": "wheel-away"}

CATCHER = "root.find(null, 'objectName', 'wheelAway')"

# A point in the frame window outside every region of its input mask,
# found without the catcher's own test: the regions' items mapped to the
# window as Quickshell does, on a grid from a third of the way down.
OUTSIDE = """(() => {
    const w = root.frame('');
    const boxes = [];
    function add(r) {
        if (r.item)
            boxes.push(r.item.mapToItem(null, 0, 0, r.item.width, r.item.height));
        for (let i = 0; i < r.regions.length; i++)
            add(r.regions[i]);
    }
    add(w.mask);
    for (let y = Math.round(w.height / 3); y < w.height * 0.9; y += 40)
        for (let x = Math.round(w.width / 5); x < w.width * 0.9; x += 40)
            if (!boxes.some(b => x >= b.x - 2 && y >= b.y - 2 && x <= b.x + b.width + 2 && y <= b.y + b.height + 2))
                return [x, y];
    return null;
})()"""

# One mouse-wheel notch (down) at (x, y) in the frame window, as a
# QWheelEvent the window delivers to its items
WHEEL = """(() => {
    const t = Qt.createQmlObject('import QtTest\\nTestEvent {}', root);
    try {
        return t.mouseWheel(%s, %s, %s, 0, 0, 0, -120, -1);
    } finally {
        t.destroy();
    }
})()"""

# the launcher's list of programs: its one ListView on show
LIST = """(() => {
    let v = null;
    function walk(i, d) {
        if (!i || v || d > 40 || i.visible === false)
            return;
        if (i.count !== undefined && i.contentY !== undefined && i.flickableDirection !== undefined) {
            v = i;
            return;
        }
        for (const k of i.children)
            walk(k, d + 1);
    }
    walk(root.panel('launcher', ''), 0);
    return v;
})()"""

OPEN = "ShellState.launcherRequested(false)"
IS_OPEN = "root.panel('launcher', '').isOpen"


def _outside(rig):
    at = rig.probe(OUTSIDE)
    assert at, "no point in the frame lies outside its input mask"
    return at


def _wheel(rig, x, y):
    assert rig.probe(WHEEL % ("root.frame('').contentItem", x, y)) is True


def _open(rig):
    rig.ipc("launcher", "open")
    rig.wait_plate("launcher", True)


def _rest(rig):
    """Wait out the stroke the last tick began, and put the launcher away."""
    rig.wait_probe(CATCHER + ".swallowing", False, 5)
    rig.ipc("launcher", "close")
    rig.wait_plate("launcher", False)


def check_wheel_beside_the_plates_puts_the_launcher_away(rig):
    """A notch over the desktop beside every plate puts the launcher away;
    with nothing holding the grab, the catcher hears nothing."""
    mark = rig.mark()
    x, y = _outside(rig)
    _open(rig)
    _wheel(rig, x, y)
    rig.wait_plate("launcher", False, 3)
    _rest(rig)
    assert rig.probe(CATCHER + ".enabled") is False
    assert rig.probe("root.frame('').grabbing") is False
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


# One key (a "q") to the frame window, as a QKeyEvent it delivers to its
# item with the active focus
KEY = """(() => {
    const t = Qt.createQmlObject('import QtTest\\nTestEvent {}', root.frame('').contentItem);
    try {
        return t.keyClick(Qt.Key_Q, 0, -1);
    } finally {
        t.destroy();
    }
})()"""

LINE = "root.find(root.panel('launcher', ''), 'objectName', 'launcherLine')"


def check_keys_after_a_wheel_away_miss_the_launcher(rig):
    """Through the rest of a stroke that put the launcher away, the frame
    holds the grab, and with it (on Hyprland) the keyboard: a key then
    goes to nothing, not to the launcher put away, so its line stays as
    it was and it is not pinned (nor would Enter launch its pick)."""
    mark = rig.mark()
    x, y = _outside(rig)
    _open(rig)
    # (in one go: the line is found while the launcher is on show)
    seen = rig.probe("""(() => {
        const line = %s;
        line.text = 'rigwheel';
        %s;
        const out = [%s, %s.swallowing, line.activeFocus, %s];
        out.push(line.text, root.panel('launcher', '').pinned);
        line.text = '';
        return out;
    })()""" % (LINE, WHEEL % ("root.frame('').contentItem", x, y), IS_OPEN, CATCHER, KEY))
    assert seen == [False, True, False, True, "rigwheel", False], seen
    _rest(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_wheel_over_the_list_scrolls_it(rig):
    """With more programs than it shows, a notch over the launcher's list
    scrolls it, and the launcher stays out, the catcher not stirred."""
    apps = os.path.join(rig.dir, "data", "applications")
    os.makedirs(apps, exist_ok=True)
    paths = []
    for i in range(30):
        paths.append(os.path.join(apps, "rigwheel-%02d.desktop" % i))
        with open(paths[-1], "w") as f:
            f.write("[Desktop Entry]\nType=Application\nName=Rigwheel %02d\nExec=rigwheelprog-%02d\n" % (i, i))
    try:
        _open(rig)
        rig.wait_probe(LIST + ".count >= 30", True, 20)
        rig.wait_probe(LIST + ".contentHeight > %s.height" % LIST, True, 5)
        assert rig.probe(LIST + ".contentY") == 0
        assert rig.probe(WHEEL % (LIST, LIST + ".width / 2", LIST + ".height / 2")) is True
        rig.wait_probe(LIST + ".contentY > 0", True, 3)
        time.sleep(0.5)
        assert rig.probe(IS_OPEN) is True
        assert rig.probe(CATCHER + ".swallowing") is False
        rig.ipc("launcher", "close")
        rig.wait_plate("launcher", False)
    finally:
        for p in paths:
            os.unlink(p)


def check_one_stroke_puts_away_once(rig):
    """A mouse wheel spun beside the plates: its first notch puts the
    launcher away, and one more notch at once leaves a launcher put out
    meanwhile alone; once the notches have stopped a moment, the next
    puts it away again. A touchpad stroke: its ScrollBegin puts the
    launcher away, the moves after it leave a new one alone, its
    ScrollEnd (and that end's echo) ends it, and the next stroke puts the
    launcher away."""
    mark = rig.mark()
    x, y = _outside(rig)
    _open(rig)
    # (in one go, so the second notch comes well inside the stroke)
    seen = rig.probe("""(() => {
        const out = [];
        const wheel = () => %s;
        wheel();
        out.push(%s);
        %s;
        out.push(%s);
        wheel();
        out.push(%s, %s.swallowing, root.frame('').grabbing);
        return out;
    })()""" % (WHEEL % ("root.frame('').contentItem", x, y), IS_OPEN, OPEN, IS_OPEN, IS_OPEN, CATCHER))
    assert seen == [False, True, True, True, True], seen
    rig.wait_probe(CATCHER + ".swallowing", False, 5)
    _wheel(rig, x, y)
    rig.wait_plate("launcher", False, 3)
    _rest(rig)

    _open(rig)
    seen = rig.probe("""(() => {
        const c = %s;
        const out = [];
        out.push(c.take(%s, %s, Qt.ScrollBegin), %s);
        %s;
        for (let i = 0; i < 5; i++)
            c.take(%s, %s, Qt.ScrollUpdate);
        out.push(%s, c.swallowing);
        c.take(%s, %s, Qt.ScrollEnd);
        out.push(c.swallowing);
        out.push(c.take(%s, %s, Qt.ScrollEnd), %s);
        out.push(c.take(%s, %s, Qt.ScrollBegin), %s);
        return out;
    })()""" % (CATCHER, x, y, IS_OPEN, OPEN, x, y, IS_OPEN, x, y, x, y, IS_OPEN, x, y, IS_OPEN))
    assert seen == [True, False, True, True, False, True, True, True, False], seen
    _rest(rig)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
