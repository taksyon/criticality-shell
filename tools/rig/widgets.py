# tools/rig/widgets.py
"""What the desk widgets' checks share (checks/check_widgets.py, and a
check_widget_<key>.py for each widget): the one rig they all run on, and
how a widget is put out, found on the screen, read, pictured and put away.

A check file of a widget starts

    import widgets
    RIG = dict(widgets.RIG)

so that every widget's checks run on one rig and one shell: put away what
you put out (`with widgets.out(rig, "tank") as box:` does), and put back
any state you set. The wallpaper there is one flat magenta, which nothing
of the shell is: what shows of it is where a window is see-through.

In the rig a widget's window is a window of sway's. The fake Hyprland does
not know it until a check says so (`widgets.listed(rig, key)`), and with
no Hyprland to list it the window counts as seen (`live`) unless the fake
has a fullscreen window on the screen (`rig.ctl("fullscreen", 1)`). Once
listed it goes by its own workspace, its pin and what the fake says of it
(`allowedOverFullscreen`), as on Hyprland."""

import json
import math
import os
import re
import subprocess
from decimal import ROUND_HALF_UP, Decimal

from rig import REPO, tool

# what every widget window's title starts with (services/Hypr.qml)
PREFIX = "Widget: "

RIG = {
    "group": "widgets",
    "config": {"wallpaper": {"colour": "#ff00ff"}},
    # (sway floats a window of one fixed size by itself, and draws a
    # border round it: with none, the window's box is the widget's)
    "sway_config": ['for_window [title="^%s"] floating enable, border none' % PREFIX],
}

# the plugin's limits on a shape (hyprland-plugin/shape/ShapeSpec.hpp and
# ShapeGeom.hpp): a copy, which check_widgets.check_spec_limits holds to
# the numbers in those two headers
MAX_SPEC = 4096
MAX_PARTS = 16
MAX_CONTOURS = 8
MAX_POINTS = 64


def magenta(p):
    """The wallpaper's colour, and nothing drawn over it."""
    return p[0] >= 235 and p[2] >= 235 and p[1] <= 20


def win(key):
    """The probe expression of a widget's window (components/
    WidgetWindow.qml), null while it is away: widgets.win("tank") +
    ".running"."""
    return "Widgets.window(%s)" % json.dumps(key)


def keys(rig):
    """The keys of every widget, in the registry's order."""
    return rig.probe("Widgets.keys")


def title(rig, key):
    return rig.probe("Widgets.title(%s)" % json.dumps(key))


def box(rig, key):
    """Where the widget's window is on the screen, (x, y, w, h), or None
    while sway has no such window."""
    name = title(rig, key)
    return next((w["rect"] for w in rig.windows() if w["title"] == name), None)


def put_out(rig, key, at=None):
    """Put a widget out over IPC and wait for its window: its box on the
    screen, (x, y, w, h). `at` = (x, y) has sway move it there first."""
    said = rig.ipc("widgets", "open", key)
    assert said == key + " out", said
    rig.wait_for(lambda: box(rig, key), 15, what="the %s widget's window" % key)
    if at is not None:
        move(rig, key, at)
    # (it comes on like a tube: wait for that to be over)
    rig.wait_still(box(rig, key), timeout=15)
    return box(rig, key)


def put_away(rig, key):
    """Put a widget away over IPC and wait for its window to go."""
    said = rig.ipc("widgets", "close", key)
    assert said == key + " away", said
    rig.wait_for(lambda: box(rig, key) is None, 15, what="the %s widget's window gone" % key)


class out:
    """`with widgets.out(rig, "tank") as box:` puts the widget out, hands
    over its box on the screen and puts it away again whatever happens."""

    def __init__(self, rig, key, at=None):
        self.rig, self.key, self.at = rig, key, at

    def __enter__(self):
        return put_out(self.rig, self.key, self.at)

    def __exit__(self, failed, *_exc):
        said = self.rig.ipc("widgets", "close", self.key)
        self.rig.wait_for(lambda: box(self.rig, self.key) is None, 15, what="the %s widget's window gone" % self.key)
        # (what it answered is held to, but not over a failure of the
        # check's own, which is the one to report)
        assert failed is not None or said == self.key + " away", said
        return False


def move(rig, key, at):
    """Have sway put the widget's window at (x, y) of the screen."""
    name = title(rig, key)
    rig.swaymsg('[title="^%s$"] move absolute position %d %d' % (re.escape(name), at[0], at[1]))
    rig.wait_for(lambda: (box(rig, key) or (None, None))[:2] == (at[0], at[1]), 5, what="the %s widget moved" % key)
    return box(rig, key)


def listed(rig, key, workspace=2):
    """Tell the fake Hyprland of the widget's window, as a real Hyprland
    would list it once it has mapped: a client of the shell's own pid with
    the widget's title. Returns its address. (The fake keeps a client for
    good: one of a widget put away stays in its list.)"""
    return rig.ctl("client", workspace, "org.quickshell", title(rig, key), rig.probe("Quickshell.processId"))


def outline(rig, key):
    """The widget's pieces as it draws them now, in the window's own px:
    [[(x, y), ...], ...]."""
    return [[(p[0], p[1]) for p in piece] for piece in rig.probe(win(key) + ".outline()")]


def spec(rig, key):
    """The shape the widget gives Hyprland, in the plugin's language."""
    return rig.probe(win(key) + ".spec")


def spot(rig, key, prop, value):
    """Where on the screen the middle of the widget's first item on show
    whose property `prop` is `value` is, (x, y), or None:
    widgets.spot(rig, "pendant", "objectName", "tile-2")."""
    at = rig.spot(prop, value, top=win(key) + ".contentItem")
    where = box(rig, key)
    return None if at is None or where is None else (where[0] + at[0], where[1] + at[1])


def read(rig, key, name, prop="text"):
    """A property of the widget's first item on show whose objectName is
    `name` (its text, unless `prop` names another), or None while no such
    item is on show: widgets.read(rig, "lattice", "figure")."""
    return rig.probe("(root.find(%s.contentItem, 'objectName', %s) ?? {})[%s] ?? null" % (win(key), json.dumps(name), json.dumps(prop)))


def design(rig, key, x, y):
    """A point of the widget's design (design px) on the screen, (x, y)."""
    unit, unit_y = rig.probe("[%s.unit, %s.unitY]" % (win(key), win(key)))
    where = box(rig, key)
    return (where[0] + x * unit, where[1] + y * unit_y)


def shot(rig, key, path, margin=0):
    """A PNG of the widget's window alone, as it is on the screen now,
    with `margin` px of what is round it. Returns the path."""
    x, y, w, h = box(rig, key)
    return crop(rig, (x - margin, y - margin, w + margin * 2, h + margin * 2), path)


def crop(rig, region, path):
    """A PNG of a region of the rig's screen, (x, y, w, h)."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    r = subprocess.run([tool("grim"), "-g", "%d,%d %dx%d" % tuple(round(v) for v in region), path], env=rig.env(),
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    assert r.returncode == 0, r.stdout
    assert os.path.getsize(path) > 200, "the picture %s is empty" % path
    return path


# ---- geometry ----------------------------------------------------------


def inside(points, x, y):
    """Whether (x, y) is inside the polygon (even-odd)."""
    hit = False
    for i in range(len(points)):
        (ax, ay), (bx, by) = points[i], points[i - 1]
        if (ay > y) != (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax:
            hit = not hit
    return hit


def edge_distance(points, x, y):
    """How far (x, y) is from the polygon's nearest edge."""
    best = float("inf")
    for i in range(len(points)):
        (ax, ay), (bx, by) = points[i], points[i - 1]
        dx, dy = bx - ax, by - ay
        length = dx * dx + dy * dy
        t = 0 if length == 0 else max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / length))
        best = min(best, math.hypot(x - (ax + t * dx), y - (ay + t * dy)))
    return best


def picture_problems(rig, key, step=3, clear=2.0, name=None):
    """Where the picture of the widget on the magenta wallpaper is not its
    outline: a list of texts, [] when every point looked at is right. The
    points are a grid over the window's box, `step` px apart; one further
    than `clear` px from every edge of every piece must be the wallpaper
    when it is outside all of them, and must not be when it is in one.
    `name`: a file to keep the picture in when something is wrong."""
    where = box(rig, key)
    pieces = outline(rig, key)
    img = rig.image(where)
    scale = img.width / float(where[2])
    wrong = []
    looked = [0, 0]
    for py in range(0, where[3], step):
        for px in range(0, where[2], step):
            x, y = px + 0.5, py + 0.5
            if min(edge_distance(p, x, y) for p in pieces) <= clear:
                continue
            within = any(inside(p, x, y) for p in pieces)
            looked[within] += 1
            is_wall = magenta(img.pixel(int(x * scale), int(y * scale)))
            if within == is_wall:
                wrong.append("(%d, %d) is %s" % (px, py, "the wallpaper inside a piece" if within else "drawn on outside every piece"))
    # (a widget with no see-through part, or none drawn, is not looked at)
    if looked[0] < 20 or looked[1] < 20:
        wrong.append("too little to look at: %d points outside the pieces, %d inside" % (looked[0], looked[1]))
    if wrong and name:
        shot(rig, key, name)
    return wrong


def spec_of(pieces, width, height):
    """The shape spec of pieces in design px ([[(x, y), ...], ...]) for a
    design of width x height: what components/WidgetWindow.qml makes."""
    def share(v, whole):
        # (rounded as JavaScript's toFixed does it there: a share half way
        # between two hundredths goes up, where "%.2f" takes the even one)
        text = str(Decimal(max(0.0, min(100.0, v / whole * 100))).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))
        return ("0.00" if text == "-0.00" else text) + "%"

    return " | ".join("poly:" + ",".join(share(x, width) + " " + share(y, height) for x, y in piece) for piece in pieces) + " nodraw"


def spec_problems(spec):
    """What the plugin would refuse in a widget's shape spec, as a list of
    texts; [] for a spec it takes. A widget's spec is poly: parts joined by
    " | " and ends in " nodraw"; every number is a percentage with two
    decimals, from 0 to 100 (a negative one counts from the far edge)."""
    wrong = []
    if len(spec) > MAX_SPEC:
        wrong.append("%d characters, more than %d" % (len(spec), MAX_SPEC))
    if not spec.endswith(" nodraw"):
        wrong.append("it does not end in nodraw: the plugin would draw a border of its own")
        body = spec
    else:
        body = spec[:-len(" nodraw")]
    parts = [p.strip() for p in body.split("|")]
    if len(parts) > MAX_PARTS:
        wrong.append("%d parts, more than %d" % (len(parts), MAX_PARTS))
    if len(parts) > MAX_CONTOURS:
        wrong.append("%d polygons, more than the %d contours a shape may have" % (len(parts), MAX_CONTOURS))
    boxes = []
    for n, part in enumerate(parts):
        if not part.startswith("poly:"):
            wrong.append("part %d is no poly: %r" % (n, part[:40]))
            continue
        points = part[len("poly:"):].split(",")
        if not 3 <= len(points) <= MAX_POINTS:
            wrong.append("part %d has %d points: 3 to %d" % (n, len(points), MAX_POINTS))
        xs, ys = [], []
        for point in points:
            m = re.fullmatch(r"(\d+\.\d\d)% (\d+\.\d\d)%", point)
            if not m or float(m.group(1)) > 100 or float(m.group(2)) > 100:
                wrong.append("part %d: %r is not two percentages from 0.00 to 100.00" % (n, point))
                continue
            xs.append(float(m.group(1)))
            ys.append(float(m.group(2)))
        if xs:
            boxes.append((n, min(xs), min(ys), max(xs), max(ys)))
    # (boxes that touch are apart: the plugin's test is strict too)
    for i, (n, ax0, ay0, ax1, ay1) in enumerate(boxes):
        for m, bx0, by0, bx1, by1 in boxes[i + 1:]:
            if ax0 < bx1 and bx0 < ax1 and ay0 < by1 and by0 < ay1:
                wrong.append("the boxes round parts %d and %d overlap" % (n, m))
    return wrong


def registry():
    """The widgets as services/Widgets.qml lists them, read from the file:
    [{"key", "type", "name", "legend", "icon", "about", "spot"}], `spot`
    two numbers (left out of an entry that gives none so written)."""
    with open(os.path.join(REPO, "services", "Widgets.qml")) as f:
        text = f.read()
    found = []
    for block in re.finditer(r"\n        \{\n(.*?)\n        \}", text[text.index("readonly property var all: ["):text.index("readonly property var keys")], re.S):
        entry = dict(re.findall(r'^            (\w+): "([^"]*)",?$', block.group(1), re.M))
        spot = re.search(r"^            spot: \[([\d.]+), ([\d.]+)\],?$", block.group(1), re.M)
        if spot:
            entry["spot"] = [float(spot.group(1)), float(spot.group(2))]
        found.append(entry)
    return found
