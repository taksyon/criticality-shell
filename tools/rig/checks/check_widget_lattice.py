# tools/rig/checks/check_widget_lattice.py
"""FUEL LATTICE, the desk widget of the CPU threads
(modules/widgets/FuelLattice.qml): the lattice it cuts for any number of
threads is whole (an outline that goes round exactly its cells in no more
points than the plugin takes, the hot channel clear of it, a shape the
plugin would take) and the one for eight threads is the design's own;
each cell shows its thread's load, teal and amber from plant.loadWarn,
and the hot channel names the hottest thread; a cell pointed at is named
instead; a click opens the processes window, one on the hot channel the
dashboard's performance tab; the core outlet too hot turns the hot
channel red; unseen, no sample is taken; with the ambient tick stopped a
sample is shown at once; and `threads` in its kept state cuts it for
another machine's count.

How it is drawn is held to as well, on the design's own lattice: the web
is one shade, with no knot where three cells meet; a pane has a lit edge
and a sheen; a pellet has a lit core, a sharp line and a glow that stays
in its pane; the numbers stand in the very middle of their cells and can
be read; and the gauge round the hot channel's pane follows the load
named. So are the lamp test, a machine that gives no sample, the warn
line taken from the settings, the edge the pointer lights, a drag that
opens nothing, the picture standing still once a sample has eased in,
every state keeping to the one outline, and the lattice as sharp at a
text scale that grows the plates by a fraction as at a whole one.

The model for a widget's own check file: one rig with every other
widget's checks (widgets.RIG), the widget put out and away by each check,
its state read through the probe and its picture through the screen."""

import json
import math
import os

import widgets
from rig import Skip

RIG = dict(widgets.RIG)

KEY = "lattice"
WIN = widgets.win(KEY)
# where the pictures of a failure are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")
# a spot of bare desktop for the pointer to rest on, and one for the widget
REST = (1500, 900)
AT = (700, 300)

# the design's lattice for eight threads, in design px: rows of 3, 2 and 3
# cells of radius 52, and the hot channel beside the middle row
EIGHT = [(45, 0), (90, 26), (135, 0), (180, 26), (225, 0), (270, 26), (270, 78), (225, 104), (225, 156), (270, 182), (270, 234),
         (225, 260), (180, 234), (135, 260), (90, 234), (45, 260), (0, 234), (0, 182), (45, 156), (45, 104), (0, 78), (0, 26)]
EIGHT_CHANNEL = [(320, 78), (365, 104), (365, 156), (320, 182), (275, 156), (275, 104)]

# loads for the threads, the first the hottest and over plant.loadWarn
LOADS = [0.93, 0.31, 0.12, 0.06, 0.48, 0.04, 0.72, 0.18]

# the figure's colour, asked of the shell: FIGURE % "displayText"
FIGURE = "Qt.colorEqual(root.find(%s.contentItem, 'objectName', 'figure').color, Colours.%%s)" % WIN


def _area(points):
    """The area a polygon closes: positive when it runs clockwise on the
    screen."""
    return sum(points[i - 1][0] * points[i][1] - points[i][0] * points[i - 1][1] for i in range(len(points))) / 2.0


def _sample(rig, figures):
    """Give the lattice a sample of the rig's own (from then on it reads
    the plant's no more) and wait for the cells to come to rest at it."""
    rig.probe(WIN + ".usage = " + json.dumps(figures))
    rig.wait_probe(WIN + ".mix", 1, 5)


def _cells(figures, plan):
    """What each cell that holds threads should show of `figures`: its
    level in hundredths, and the thread it is (the busiest of those that
    share it, the first of equals)."""
    levels, who = [], []
    for k in range(plan["count"]):
        mine = list(range(k * plan["per"], min(len(figures), (k + 1) * plan["per"])))
        top = max(mine, key=lambda j: (figures[j], -j)) if mine else k * plan["per"]
        levels.append(round(figures[top] * 100) / 100.0 if mine else 0)
        who.append(top)
    return levels, who


def _named(thread, load):
    """The hot channel's figure for a thread at a load."""
    return "C%02d %d%%" % (thread, round(load * 100))


def _tints(rig, plan, cell):
    """How many px of the middle of a cell are amber, and how many teal."""
    c = plan["cells"][cell]
    x0, y0 = widgets.design(rig, KEY, c["x"] - plan["hw"] * 0.6, c["y"] - plan["r"] * 0.45)
    x1, y1 = widgets.design(rig, KEY, c["x"] + plan["hw"] * 0.6, c["y"] + plan["r"] * 0.45)
    img = rig.image((round(x0), round(y0), round(x1 - x0), round(y1 - y0)))
    return img.count_if(lambda p: p[0] > p[2] + 40), img.count_if(lambda p: p[2] > p[0] + 15 and p[1] > p[0] + 15)


# ---- the picture, read in px of the design -----------------------------


def _lum(p):
    """How bright a pixel is, 0 to 255."""
    return 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]


def _amber(p):
    """The warning colour, bright or dim, and not the alarm red."""
    return p[0] > p[2] + 40 and p[1] > p[2] + 20 and p[0] < 2 * p[1]


def _teal(p):
    return p[2] > p[0] + 15 and p[1] > p[0] + 15


def _red(p):
    """The alarm red, and not the warning colour."""
    return p[0] > 120 and p[0] > 2 * p[1] and p[0] > 2 * p[2]


def _near(p, q, by=3):
    """Two pixels of one shade, to within `by` a channel."""
    return all(abs(a - b) <= by for a, b in zip(p, q))


def _colour(rig, name):
    """A colour of the shell's by its name, (r, g, b): _colour(rig,
    "displayText")."""
    return tuple(round(v * 255) for v in rig.probe("(function(c) { return [c.r, c.g, c.b]; })(Colours.%s)" % name))


def _hexagon(x, y, r, hw):
    """A point-up hexagon round (x, y), clockwise from its top, as the
    widget makes them."""
    return [(x, y - r), (x + hw, y - r / 2.0), (x + hw, y + r / 2.0), (x, y + r), (x - hw, y + r / 2.0), (x - hw, y - r / 2.0)]


def _cell(plan, cell):
    c = plan["cells"][cell]
    return _hexagon(c["x"], c["y"], plan["r"], plan["hw"])


def _channel(plan):
    return [tuple(p) for p in plan["channel"]]


def _on(hexagon, side, part=0.5, inset=0.0):
    """A point of a hexagon's side (0: the one from its top corner
    clockwise), `part` of the way along it and `inset` px in from it,
    towards the hexagon's middle."""
    a, b = hexagon[side], hexagon[(side + 1) % 6]
    cx, cy = sum(p[0] for p in hexagon) / 6.0, sum(p[1] for p in hexagon) / 6.0
    mx, my = (a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0
    d = math.hypot(cx - mx, cy - my)
    return (a[0] + (b[0] - a[0]) * part + (cx - mx) / d * inset, a[1] + (b[1] - a[1]) * part + (cy - my) / d * inset)


class _Look:
    """The picture of the lattice as it stands, once it has stopped
    changing, read in px of its design."""

    def __init__(self, rig):
        self.box = widgets.box(rig, KEY)
        self.unit, self.unit_y = rig.probe("[%s.unit, %s.unitY]" % (WIN, WIN))
        self.img = rig.wait_still(self.box)
        self.scale = self.img.width / float(self.box[2])

    def at(self, x, y):
        """The pixel a point of the design is in."""
        return self.img.pixel(int(x * self.unit * self.scale), int(y * self.unit_y * self.scale))

    def ink(self, x, y, across, down, test):
        """The box round the pixels that `test` holds for, of those within
        `across` and `down` px of a point of the design: (x0, y0, x1, y1)
        in design px, or None when there is none."""
        fx, fy = self.unit * self.scale, self.unit_y * self.scale
        found = [(px, py) for py in range(int((y - down) * fy), int((y + down) * fy) + 1)
                 for px in range(int((x - across) * fx), int((x + across) * fx) + 1) if test(self.img.pixel(px, py))]
        if not found:
            return None
        return (min(p[0] for p in found) / fx, min(p[1] for p in found) / fy, (max(p[0] for p in found) + 1) / fx, (max(p[1] for p in found) + 1) / fy)


def _column(look, x0, x1, y):
    """The brightest of the px columns x0 to x1 on a row of a picture, in
    px of the screen: where it is, how bright, and how much brighter
    either column beside it is than the next one out. Of a line that is
    one sharp column that is a twentieth of its own light at the most (a
    stroke's edge is feathered that far), and of one that lies across two
    columns a fifth or more."""
    lum = lambda x: _lum(look.img.pixel(x, y))
    at = max(range(x0, x1 + 1), key=lum)
    return at, lum(at), max(abs(lum(at - 1) - lum(at - 2)), abs(lum(at + 1) - lum(at + 2)))


class _cut:
    """`with _cut(rig) as plan:` puts the lattice out cut for eight
    threads (its kept state says so) with the pointer at rest, hands over
    its plan, and puts it away and its state back whatever happens. How
    the lattice is drawn is looked at on the design's own lattice,
    whatever machine the rig runs on."""

    def __init__(self, rig, threads=8):
        self.rig, self.threads = rig, threads

    def __enter__(self):
        rig = self.rig
        assert rig.probe("Widgets.setState('lattice', 'threads', %d)" % self.threads) is True
        try:
            widgets.put_out(rig, KEY, at=AT)
            rig.move(*REST)
            assert rig.probe(WIN + ".threads") == self.threads, "not cut for %d threads" % self.threads
            return rig.probe(WIN + ".plan")
        except BaseException:
            self.__exit__(True)
            raise

    def __exit__(self, failed, *_exc):
        rig = self.rig
        try:
            rig.move(*REST)
            if widgets.box(rig, KEY) is not None:
                rig.ipc("widgets", "close", KEY)
                rig.wait_for(lambda: widgets.box(rig, KEY) is None, 15, what="the lattice's window gone")
        finally:
            rig.probe("Widgets.setState('lattice', 'threads', null)")
        if failed is None:
            rig.wait_for(lambda: "lattice" not in rig.read_state("widgets.json", {}).get("state", {}), 5, what="the lattice's state as it was")
        return False


# ---- the lattice and what it shows -------------------------------------


def check_a_lattice_for_any_count(rig):
    """lattice(n) for 1 to 128 threads and some counts past that: every
    thread has a cell, the rows interlock, the outline goes round exactly
    the cells (its area is theirs, each corner once, every side a cell's)
    in 64 points at most and within 400 by 340, the hot channel is a cell
    of the largest size clear of the lattice's box, and the two make a
    shape the plugin would take. Eight threads are the design's lattice."""
    with widgets.out(rig, KEY, at=AT):
        for n in list(range(1, 129)) + [160, 192, 256, 384, 512, 1024]:
            plan = rig.probe("%s.lattice(%d)" % (WIN, n))
            what = "%d threads" % n
            per, count, rows, r, hw = plan["per"], plan["count"], plan["rows"], plan["r"], plan["hw"]
            cells = [(c["x"], c["y"]) for c in plan["cells"]]
            outline = [tuple(p) for p in plan["outline"]]
            channel = [tuple(p) for p in plan["channel"]]
            assert per * count >= n > per * (count - 1), "%s: %d cells of %d threads each" % (what, count, per)
            assert count <= len(cells) == sum(rows) and count <= 80, "%s: %d cells for %d, in rows %s" % (what, len(cells), count, rows)
            assert all(abs(a - b) == 1 for a, b in zip(rows, rows[1:])), "%s: the rows %s do not interlock" % (what, rows)
            assert len(set(cells)) == len(cells), "%s: two cells at one place" % what
            # the outline
            assert 6 <= len(outline) <= widgets.MAX_POINTS, "%s: an outline of %d points" % (what, len(outline))
            assert len(set(outline)) == len(outline), "%s: the outline passes one corner twice" % what
            assert abs(_area(outline) - len(cells) * 3 * r * hw) < 0.5, "%s: the outline does not go round exactly its cells" % what
            assert all(widgets.inside(outline, x, y) for x, y in cells), "%s: a cell outside the outline" % what
            for a, b in zip(outline, outline[1:] + outline[:1]):
                assert (abs(a[0] - b[0]), abs(a[1] - b[1])) in ((0, r), (hw, r / 2.0)), "%s: %s to %s is no side of a cell" % (what, a, b)
            xs, ys = [p[0] for p in outline], [p[1] for p in outline]
            assert (min(xs), min(ys)) == (0, 0) and max(xs) <= 400 and max(ys) <= 340, "%s: the lattice is %s by %s" % (what, max(xs), max(ys))
            # the hot channel
            cx, cy = plan["channelAt"]["x"], plan["channelAt"]["y"]
            assert channel == [(cx, cy - 52), (cx + 45, cy - 26), (cx + 45, cy + 26), (cx, cy + 52), (cx - 45, cy + 26), (cx - 45, cy - 26)], "%s: %s" % (what, channel)
            assert cx - 45 >= max(xs) + 5 and cx + 45 == plan["width"], "%s: the hot channel is not clear of the lattice" % what
            assert cy - 52 >= 0 and cy + 52 <= plan["height"] and max(ys) <= plan["height"], "%s: the window is too low" % what
            assert plan["numbered"] == (r >= 30), what
            spec = widgets.spec_of([outline, channel], plan["width"], plan["height"])
            assert widgets.spec_problems(spec) == [], "%s: %s" % (what, widgets.spec_problems(spec))
            if n == 8:
                assert (outline, channel, plan["width"], plan["height"]) == (EIGHT, EIGHT_CHANNEL, 365, 260), "eight threads are not the design's lattice: %s" % plan


def check_cells_show_the_load(rig):
    """The lattice is cut for the machine's threads. Each cell shows its
    thread's load: its level, and a pellet that is teal, and amber from
    plant.loadWarn up. The hot channel names the hottest thread, its load
    and the peaking factor; a thread that is no more than a hair hotter
    does not take the hottest's place, one clearly hotter does."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        threads = rig.probe(WIN + ".threads")
        assert threads == rig.probe("Plant.monitor.coreCount") and threads >= 1, "cut for %s threads, the machine has %s" % (threads, rig.probe("Plant.monitor.coreCount"))
        plan = rig.probe(WIN + ".plan")
        assert plan == rig.probe("%s.lattice(%d)" % (WIN, threads))
        figures = [LOADS[i % len(LOADS)] for i in range(threads)]
        _sample(rig, figures)
        levels, who = _cells(figures, plan)
        assert rig.probe(WIN + ".levels") == levels, "the cells show %s of %s" % (rig.probe(WIN + ".levels"), figures)
        assert rig.probe(WIN + ".hot") == 0
        assert widgets.read(rig, KEY, "hot") == "HOT"
        assert widgets.read(rig, KEY, "figure") == _named(who[0], levels[0]), widgets.read(rig, KEY, "figure")
        total = 0.0
        for v in levels:
            total += v
        factor = float(widgets.read(rig, KEY, "factor").split()[1])
        assert abs(factor - levels[0] / (total / len(levels))) < 0.006, "Fq %s of %s" % (factor, levels)
        # drawn: the hottest amber, the next one teal
        assert levels[0] >= rig.probe("Config.plant.loadWarn") > 0.31
        rig.wait_still(widgets.box(rig, KEY))
        amber, teal = _tints(rig, plan, 0)
        assert amber > 40 and teal == 0, "the hottest cell has %d amber px and %d teal" % (amber, teal)
        if len(levels) > 1:
            amber, teal = _tints(rig, plan, 1)
            assert teal > 20 and amber == 0, "a cell at 31%% has %d teal px and %d amber" % (teal, amber)
            # a hair hotter, then clearly hotter
            _sample(rig, [0.93, 0.94] + figures[2:])
            assert rig.probe(WIN + ".hot") == 0, "the hottest gave way to one a hundredth hotter"
            assert widgets.read(rig, KEY, "figure") == _named(who[0], 0.93)
            _sample(rig, [0.93, 0.97] + figures[2:])
            level, thread = _cells([0.93, 0.97] + figures[2:], plan)
            hot = max(range(len(level)), key=lambda k: (level[k], -k))
            assert rig.probe(WIN + ".hot") == hot, "the hottest is cell %s, not %d" % (rig.probe(WIN + ".hot"), hot)
            assert widgets.read(rig, KEY, "figure") == _named(thread[hot], level[hot]), widgets.read(rig, KEY, "figure")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_warn_line_is_the_settings(rig):
    """plant.loadWarn is the load a pellet turns amber at, and the hot
    channel's figure with it: with the line lowered under a cell's load
    that cell is amber, and teal again once the line is put back."""
    warn = rig.read_config()["plant"]["loadWarn"]
    assert warn > 0.6, "plant.loadWarn is %s to begin with" % warn
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            plan = rig.probe(WIN + ".plan")
            _sample(rig, [0.6] * rig.probe(WIN + ".threads"))
            rig.wait_for(lambda: rig.probe(FIGURE % "displayText"), 5, what="the figure in the glass's text colour")
            rig.wait_still(widgets.box(rig, KEY))
            amber, teal = _tints(rig, plan, 0)
            assert teal > 20 and amber == 0, "under the warn line a cell has %d teal px and %d amber" % (teal, amber)
            rig.write_config({"plant": {"loadWarn": 0.5}})
            rig.wait_probe("Config.plant.loadWarn", 0.5, 10)
            rig.wait_for(lambda: _tints(rig, plan, 0)[0] > 40, 5, what="the cell amber over the lowered warn line")
            assert _tints(rig, plan, 0)[1] == 0, "a cell over the warn line has teal in it"
            rig.wait_for(lambda: rig.probe(FIGURE % "displayHazard"), 5, what="the figure in the warning colour")
            rig.write_config({"plant": {"loadWarn": warn}})
            rig.wait_probe("Config.plant.loadWarn", warn, 10)
            rig.wait_for(lambda: (lambda amber, teal: amber == 0 and teal > 20)(*_tints(rig, plan, 0)), 5, what="the cell teal again")
    finally:
        rig.write_config({"plant": {"loadWarn": warn}})
    rig.wait_probe("Config.plant.loadWarn", warn, 10)


def check_a_cell_pointed_at_is_named(rig):
    """The pointer on a cell: the hot channel names that cell and its load
    and says FUEL over CHANNEL, not HOT. On the hot channel itself, and off the widget,
    it names the hottest again."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        plan = rig.probe(WIN + ".plan")
        figures = [LOADS[i % len(LOADS)] for i in range(rig.probe(WIN + ".threads"))]
        _sample(rig, figures)
        levels, who = _cells(figures, plan)
        last = plan["count"] - 1
        rig.move(*widgets.design(rig, KEY, plan["cells"][last]["x"], plan["cells"][last]["y"]))
        rig.wait_probe(WIN + ".pointing", last, 5)
        rig.wait_for(lambda: widgets.read(rig, KEY, "figure") == _named(who[last], levels[last]), 5, what="the cell pointed at named")
        assert widgets.read(rig, KEY, "hot") == "FUEL", "a cell pointed at is called %r" % widgets.read(rig, KEY, "hot")
        rig.move(*widgets.design(rig, KEY, plan["channelAt"]["x"], plan["channelAt"]["y"]))
        rig.wait_probe(WIN + ".pointedPiece", 1, 5)
        assert rig.probe(WIN + ".pointing") == -1
        assert widgets.read(rig, KEY, "figure") == _named(who[0], levels[0]) and widgets.read(rig, KEY, "hot") == "HOT"
        rig.move(*REST)
        rig.wait_probe(WIN + ".pointedPiece", -1, 5)
        assert rig.probe(WIN + ".pointing") == -1 and widgets.read(rig, KEY, "figure") == _named(who[0], levels[0])


def check_the_pointer_lights_an_edge(rig):
    """The pane of the cell pointed at has its edge in the glass's text
    colour, on the walls that face the light and on those that do not,
    and its own again once the pointer has left; the hot channel's pane
    brightens under the pointer."""
    with _cut(rig) as plan:
        # (half load on the hottest: the gauge is lit down the hot
        # channel's right side and its left wall is the pane's own)
        _sample(rig, [0.5, 0.2] + [0.05] * 6)
        text = _lum(_colour(rig, "displayText"))
        cell = _cell(plan, 7)
        walls = lambda: [_lum(_Look(rig).at(*_on(cell, side, 0.5, 5.5))) for side in (1, 4)]
        before = walls()
        assert max(before) < text - 60, "a pane's edge is as bright as %s with no pointer on it (the text colour is %d)" % (before, text)
        rig.move(*widgets.design(rig, KEY, plan["cells"][7]["x"], plan["cells"][7]["y"]))
        rig.wait_probe(WIN + ".pointing", 7, 5)
        rig.wait_for(lambda: min(walls()) > text - 12, 5, what="the edge of the cell pointed at in the text colour")
        wall = lambda: _lum(_Look(rig).at(*_on(_channel(plan), 4, 0.5, 5.5)))
        dim = wall()
        rig.move(*widgets.design(rig, KEY, plan["channelAt"]["x"], plan["channelAt"]["y"]))
        rig.wait_probe(WIN + ".pointedPiece", 1, 5)
        rig.wait_for(lambda: wall() > dim + 60, 5, what="the hot channel's pane brighter under the pointer")
        rig.wait_for(lambda: walls() == before, 5, what="the cell's own edge once the pointer has left it")
        rig.move(*REST)
        rig.wait_probe(WIN + ".pointedPiece", -1, 5)
        rig.wait_for(lambda: wall() == dim, 5, what="the hot channel's own edge once the pointer has left it")


def check_a_click_opens_the_plant(rig):
    """A click on a cell opens the processes window; one on the hot
    channel brings the dashboard down on its performance tab."""
    mark = rig.mark()
    processes = lambda: [w for w in rig.windows() if w["title"] == "Processes"]
    try:
        with widgets.out(rig, KEY, at=AT):
            plan = rig.probe(WIN + ".plan")
            rig.click(*widgets.design(rig, KEY, plan["cells"][0]["x"], plan["cells"][0]["y"]))
            rig.wait_for(processes, 15, what="the processes window")
            assert rig.probe("ShellState.dashboardOpen") is False
            rig.ipc("processes", "close")
            rig.wait_for(lambda: not processes(), 10, what="the processes window gone")
            rig.click(*widgets.design(rig, KEY, plan["channelAt"]["x"], plan["channelAt"]["y"]))
            rig.wait_probe("ShellState.dashboardOpen", True, 10)
            rig.wait_probe("ShellState.dashboardTab", rig.probe("ShellState.tabIndex('performance')"), 5)
            assert not processes(), "a click on the hot channel opened the processes window"
    finally:
        rig.ipc("dashboard", "close")
        rig.ipc("processes", "close")
        rig.move(*REST)
    rig.wait_probe("ShellState.dashboardOpen", False, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_held_by_a_cell_it_moves_and_opens_nothing(rig):
    """A drag that starts on a cell, or on the hot channel, moves the
    lattice and is no click: no processes window, and no dashboard."""
    mark = rig.mark()
    processes = lambda: [w for w in rig.windows() if w["title"] == "Processes"]
    try:
        with widgets.out(rig, KEY, at=AT) as box:
            plan = rig.probe(WIN + ".plan")
            start = widgets.design(rig, KEY, plan["cells"][0]["x"], plan["cells"][0]["y"])
            rig.drag(start, (start[0] + 120, start[1] + 60), steps=60)
            rig.wait_for(lambda: widgets.box(rig, KEY) != box, 5, what="the lattice moved by a cell")
            rig.wait_still(widgets.box(rig, KEY))
            now = widgets.box(rig, KEY)
            assert now[0] - box[0] > 90 and now[1] - box[1] > 40, "dragged by 120, 60 it went from %s to %s" % (box[:2], now[:2])
            start = widgets.design(rig, KEY, plan["channelAt"]["x"], plan["channelAt"]["y"])
            rig.drag(start, (start[0] - 80, start[1] + 40), steps=60)
            rig.wait_for(lambda: widgets.box(rig, KEY) != now, 5, what="the lattice moved by the hot channel")
            rig.settle(0.6)
            assert not processes(), "a drag from a cell opened the processes window"
            assert rig.probe("ShellState.dashboardOpen") is False, "a drag from the hot channel brought the dashboard down"
    finally:
        rig.ipc("dashboard", "close")
        rig.ipc("processes", "close")
        rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_too_hot_turns_the_hot_channel_red(rig):
    """With the core outlet over plant.tempWarn the hot channel's edge and
    its figure are the alarm red, and the lattice's own edge is not; back
    under it they are as before."""
    if not rig.probe("Plant.hasTemperature"):
        raise Skip("this machine reports no temperature")
    red = lambda p: p[0] > p[1] + 60 and p[0] > p[2] + 60
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            plan = rig.probe(WIN + ".plan")
            _sample(rig, [0.2] * rig.probe(WIN + ".threads"))
            if rig.probe("Plant.overTemp"):
                raise Skip("this machine is over plant.tempWarn as it is")
            # the last px of the hot channel's right side, and the first
            # of the lattice's left (its leftmost cell's)
            edge = widgets.design(rig, KEY, plan["width"] - 0.5, plan["channelAt"]["y"])
            own = widgets.design(rig, KEY, 0.5, min(plan["cells"], key=lambda c: c["x"])["y"])
            rig.wait_for(lambda: rig.probe(FIGURE % "displayText"), 5, what="the figure in the glass's text colour")
            assert not red(rig.pixel(*edge)) and not widgets.magenta(rig.pixel(*edge)), rig.pixel(*edge)
            rig.write_config({"plant": {"tempWarn": 1}})
            rig.wait_probe("Plant.overTemp", True, 10)
            rig.wait_for(lambda: red(rig.pixel(*edge)), 5, what="the hot channel's edge red")
            rig.wait_for(lambda: rig.probe(FIGURE % "displayAccent"), 5, what="the figure red")
            assert not red(rig.pixel(*own)), "the lattice's own edge is red too"
            rig.write_config({"plant": {"tempWarn": 0}})
            rig.wait_probe("Plant.overTemp", False, 10)
            rig.wait_for(lambda: not red(rig.pixel(*edge)), 5, what="the hot channel's edge as it was")
    finally:
        rig.write_config({"plant": {"tempWarn": 0}})


def check_too_hot_is_the_hot_channels_alone(rig):
    """The core outlet too hot, as the widget reads it (the rig says so
    itself here: no machine needs a sensor for this), is drawn on the hot
    channel and nowhere else. Its outline, its gauge and its figure are
    the alarm red, while the lattice's outline is not and the hottest
    cell's pellet stays amber; cooled, all is as it was."""
    with _cut(rig) as plan:
        _sample(rig, LOADS)
        edge = (plan["width"] - 0.5, plan["channelAt"]["y"])
        own = (0.5, plan["cells"][0]["y"])
        bar = _on(_channel(plan), 1, 0.5, 6.5)
        rig.wait_for(lambda: rig.probe(FIGURE % "displayHazard"), 5, what="the figure in the warning colour")
        look = _Look(rig)
        assert _amber(look.at(*bar)) and not _red(look.at(*edge)), "before: the gauge is %s, the hot channel's edge %s" % (look.at(*bar), look.at(*edge))
        rig.probe(WIN + ".overTemp = true")
        rig.wait_probe(WIN + ".tooHot", True, 5)
        rig.wait_for(lambda: _red(_Look(rig).at(*edge)), 5, what="the hot channel's edge red")
        rig.wait_for(lambda: rig.probe(FIGURE % "displayAccent"), 5, what="the figure red")
        look = _Look(rig)
        assert _red(look.at(*bar)), "the gauge is %s while the core outlet is too hot" % (look.at(*bar),)
        assert not _red(look.at(*own)) and _teal(look.at(*own)), "the lattice's own edge is %s" % (look.at(*own),)
        amber, teal = _tints(rig, plan, 0)
        assert amber > 40 and teal == 0, "the hottest cell has %d amber px and %d teal while the core outlet is too hot" % (amber, teal)
        assert not any(_red(look.at(*_on(_cell(plan, 0), side, 0.5, 5.5))) for side in range(6)), "the hottest cell's edge is red"
        rig.probe(WIN + ".overTemp = false")
        rig.wait_probe(WIN + ".tooHot", False, 5)
        rig.wait_for(lambda: _amber(_Look(rig).at(*bar)) and not _red(_Look(rig).at(*edge)), 5, what="the hot channel as it was")
        rig.wait_for(lambda: rig.probe(FIGURE % "displayHazard"), 5, what="the figure in the warning colour again")


def check_the_lamp_test_lights_every_cell(rig):
    """While the annunciator's lamp test is held every cell that holds a
    thread is a lit lamp, the gauge is lit all the way round, and the hot
    channel reads C88 888% and Fq 8.88 under HOT, whatever is pointed at;
    after it the lattice shows its sample again."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            plan = rig.probe(WIN + ".plan")
            figures = [LOADS[i % len(LOADS)] for i in range(rig.probe(WIN + ".threads"))]
            _sample(rig, figures)
            levels, who = _cells(figures, plan)
            last = plan["count"] - 1
            # (with the pointer on a cell: the test is shown all the same)
            rig.move(*widgets.design(rig, KEY, plan["cells"][last]["x"], plan["cells"][last]["y"]))
            rig.wait_probe(WIN + ".pointing", last, 5)
            rig.probe("Alarms.lampTest = true")
            rig.wait_probe(WIN + ".testing", True, 5)
            shown = [widgets.read(rig, KEY, name) for name in ("hot", "figure", "factor")]
            assert shown == ["HOT", "C88 888%", "Fq 8.88"], shown
            assert widgets.read(rig, KEY, "gauge", "share") == 1
            rig.wait_still(widgets.box(rig, KEY))
            for cell in sorted({0, 1 % plan["count"], last}):
                amber, teal = _tints(rig, plan, cell)
                assert amber > 40 and teal == 0, "under the lamp test cell %d has %d amber px and %d teal" % (cell, amber, teal)
            if len(plan["cells"]) > plan["count"]:
                assert _tints(rig, plan, len(plan["cells"]) - 1) == (0, 0), "the lamp test lit a cell with no thread"
            look = _Look(rig)
            lit = [look.at(*_on(_channel(plan), side, 0.5, 6.5)) for side in range(6)]
            assert all(_amber(p) and _lum(p) > 100 for p in lit), "under the lamp test the gauge's bars are %s" % lit
            rig.probe("Alarms.lampTest = false")
            rig.wait_probe(WIN + ".testing", False, 5)
            assert widgets.read(rig, KEY, "figure") == _named(who[last], levels[last]), widgets.read(rig, KEY, "figure")
            assert widgets.read(rig, KEY, "hot") == "FUEL" and widgets.read(rig, KEY, "gauge", "share") == levels[last]
            rig.move(*REST)
            rig.wait_probe(WIN + ".pointing", -1, 5)
            assert widgets.read(rig, KEY, "figure") == _named(who[0], levels[0]), widgets.read(rig, KEY, "figure")
            if plan["count"] > 1:
                rig.wait_for(lambda: _tints(rig, plan, 1)[0] == 0 and _tints(rig, plan, 1)[1] > 20, 5, what="a cell at 31% teal again")
    finally:
        rig.probe("Alarms.lampTest = false")
        rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_no_sample_reads_dashes(rig):
    """With no sample to show (the plant gives no thread's load) the hot
    channel names no thread: C-- --% and Fq -.--, a dark gauge, and no
    cell's edge lit as the hottest. The next sample is shown as any."""
    mark = rig.mark()
    with _cut(rig) as plan:
        _sample(rig, LOADS)
        wall = _on(_cell(plan, 0), 1, 0.5, 5.5)
        assert rig.probe(WIN + ".sampled") is True and widgets.read(rig, KEY, "figure") == _named(0, 0.93)
        assert _amber(_Look(rig).at(*wall)), "the hottest cell's edge is %s" % (_Look(rig).at(*wall),)
        _sample(rig, [])
        assert rig.probe(WIN + ".sampled") is False, "given no thread's load, the lattice says it has a sample"
        shown = [widgets.read(rig, KEY, name) for name in ("hot", "figure", "factor")]
        assert shown == ["HOT", "C-- --%", "Fq -.--"], shown
        assert widgets.read(rig, KEY, "gauge", "share") == 0 and rig.probe(WIN + ".levels") == [0] * 8
        look = _Look(rig)
        assert not _amber(look.at(*wall)), "with no sample a cell's edge is lit as the hottest: %s" % (look.at(*wall),)
        lit = [look.at(*_on(_channel(plan), side, 0.5, 6.5)) for side in range(6)]
        assert not any((_amber(p) or _teal(p)) and _lum(p) > 100 for p in lit), "with no sample the gauge's bars are %s" % lit
        assert all(_tints(rig, plan, cell)[0] == 0 for cell in range(8)), "with no sample a cell is amber"
        _sample(rig, LOADS)
        assert rig.probe(WIN + ".sampled") is True and widgets.read(rig, KEY, "figure") == _named(0, 0.93)
        assert widgets.read(rig, KEY, "factor") != "Fq -.--" and widgets.read(rig, KEY, "gauge", "share") == 0.93
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_unseen_it_takes_no_sample(rig):
    """While a fullscreen window covers its screen the lattice is not live
    and a new sample changes nothing in it, nor does a lamp test or the
    core outlet too hot; seen again it shows the last sample, and the
    other two as they are then."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        plan = rig.probe(WIN + ".plan")
        figures = [LOADS[i % len(LOADS)] for i in range(rig.probe(WIN + ".threads"))]
        _sample(rig, figures)
        state = "[%s.after, %s.levels, %s.since, %s.testing, %s.tooHot]" % (WIN, WIN, WIN, WIN, WIN)
        shown = rig.probe(state)
        assert shown[3:] == [False, False], shown[3:]
        figure = widgets.read(rig, KEY, "figure")
        other = [round(1 - f, 2) for f in figures]
        try:
            rig.ctl("fullscreen", 1)
            rig.wait_probe(WIN + ".live", False, 5)
            rig.probe(WIN + ".usage = " + json.dumps(other))
            rig.probe(WIN + ".lampTest = true")
            rig.probe(WIN + ".overTemp = true")
            rig.settle(0.7)
            assert rig.probe(state) == shown, "a sample, a lamp test or too hot was taken unseen: %s" % rig.probe(state)
            assert rig.probe(WIN + ".mix") == 1 and widgets.read(rig, KEY, "figure") == figure
            rig.probe(WIN + ".lampTest = false")
        finally:
            rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".live", True, 5)
        rig.wait_for(lambda: rig.probe(WIN + ".levels") == _cells(other, plan)[0], 5, what="the last sample shown once it is seen again")
        assert rig.probe("[%s.testing, %s.tooHot]" % (WIN, WIN)) == [False, True], "seen again it shows a lamp test that is over, or not the core outlet too hot"
        rig.probe(WIN + ".overTemp = false")
        rig.wait_probe(WIN + ".tooHot", False, 5)


def check_with_the_tick_stopped_a_sample_is_shown_at_once(rig):
    """With the ambient tick stopped (appearance.ambientFps 0) nothing
    eases: a sample is shown whole in the moment it is taken, where an
    ease begun on a tick that never comes would leave the old one
    standing. On the tick, a sample is eased to."""
    fps = rig.read_config()["appearance"]["ambientFps"]
    assert fps > 0 and rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
    taken = "(function(w) { w.usage = %s; return [w.mix, w.levels]; })(" + WIN + ")"
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            plan = rig.probe(WIN + ".plan")
            figures = [LOADS[i % len(LOADS)] for i in range(rig.probe(WIN + ".threads"))]
            other = [round(1 - f, 2) for f in figures]
            _sample(rig, figures)
            mix, levels = rig.probe(taken % json.dumps(other))
            assert mix < 1 and levels == _cells(figures, plan)[0], "a sample on the tick was not eased to: mix %s" % mix
            rig.write_config({"appearance": {"ambientFps": 0}})
            rig.wait_probe("Pulse.running", False, 10)
            rig.wait_for(lambda: rig.probe("[%s.mix, %s.levels]" % (WIN, WIN)) == [1, _cells(other, plan)[0]], 5, what="the sample before shown whole")
            got = rig.probe(taken % json.dumps(figures))
            assert got == [1, _cells(figures, plan)[0]], "with no tick a sample is not shown at once: mix %s, %s" % (got[0], got[1])
    finally:
        rig.write_config({"appearance": {"ambientFps": fps}})
    rig.wait_probe("Pulse.running", True, 10)


def check_a_sample_eased_in_stands_still(rig):
    """A sample eases in on the ambient tick, in under a second, and then
    nothing of the lattice moves: its picture is the same px for px a
    second on, with the tick still running."""
    assert rig.probe("Pulse.running") is True, "the ambient tick is stopped"
    with _cut(rig):
        _sample(rig, [0.0] * 8)
        rig.wait_still(widgets.box(rig, KEY))
        mix = rig.probe("(function(w) { w.usage = %s; return w.mix; })(%s)" % (json.dumps(LOADS), WIN))
        assert mix < 1, "a sample on the tick was not eased to: mix %s" % mix
        rig.wait_probe(WIN + ".mix", 1, 1.5)
        assert rig.probe(WIN + ".levels") == LOADS
        first = rig.wait_still(widgets.box(rig, KEY))
        rig.settle(1.0)
        assert rig.probe("Pulse.running") is True
        moved = rig.image(widgets.box(rig, KEY)).diff(first)
        assert moved == 0, "%d px of the lattice changed in a second at rest" % moved


def check_with_the_bar_hidden_a_sample_still_eases_in(rig):
    """The ambient tick runs only while something counts itself in
    (Pulse.users), and with the bar hidden nothing else need: the lattice
    counts itself in while a sample eases in, so the ease ends as it does
    with the bar up, and out again once it has, so the tick stops."""
    assert rig.probe("Pulse.running") is True, "the ambient tick is stopped"
    with _cut(rig):
        _sample(rig, [0.0] * 8)
        # (a hidden bar still shows under a pointer at its edge: REST is not)
        rig.ipc("bar", "toggle")
        try:
            rig.wait_probe("Pulse.ticking", False, 10)
            mix = rig.probe("(function(w) { w.usage = %s; return w.mix; })(%s)" % (json.dumps(LOADS), WIN))
            assert mix < 1, "a sample on the tick was not eased to: mix %s" % mix
            got = rig.probe("[%s.pulseCounted, Pulse.ticking]" % WIN)
            assert got == [True, True], "the lattice did not keep the tick going as it eased: counted in, ticking = %s" % got
            rig.wait_probe(WIN + ".mix", 1, 3)
            assert rig.probe(WIN + ".levels") == LOADS
            assert rig.probe(WIN + ".pulseCounted") is False, "the lattice is still counted in at rest"
            rig.wait_probe("Pulse.ticking", False, 3)
        finally:
            rig.ipc("bar", "toggle")
    rig.wait_probe("Pulse.ticking", True, 10)


def check_cut_for_another_count(rig):
    """`threads` in the widget's kept state cuts the lattice for that many
    when it is next put out: a window of that lattice's size, in its
    shape, with a spec the plugin would take. The last thread's load
    reaches the last cell that holds one (past 80 threads cells are
    shared: the cell names the busiest of its threads), and the cells of a
    patch past the count stay dark."""
    mark = rig.mark()
    scale = rig.probe("Tokens.ui")
    try:
        for n in (2, 4, 6, 9, 12, 16, 32, 96):
            assert rig.probe("Widgets.setState('lattice', 'threads', %d)" % n) is True
            with widgets.out(rig, KEY) as box:
                rig.move(*REST)
                plan = rig.probe(WIN + ".plan")
                assert rig.probe(WIN + ".threads") == n and plan == rig.probe("%s.lattice(%d)" % (WIN, n)), "not cut for %d threads" % n
                assert (box[2], box[3]) == (round(plan["width"] * scale), round(plan["height"] * scale)), "%d threads: a window of %dx%d" % (n, box[2], box[3])
                assert widgets.spec_problems(widgets.spec(rig, KEY)) == [], widgets.spec_problems(widgets.spec(rig, KEY))
                figures = [0.0] * (n - 1) + [0.9]
                _sample(rig, figures)
                last = plan["count"] - 1
                assert rig.probe(WIN + ".hot") == last and rig.probe(WIN + ".threadOf")[last] == n - 1
                assert widgets.read(rig, KEY, "figure") == _named(n - 1, 0.9), widgets.read(rig, KEY, "figure")
                rig.wait_still(widgets.box(rig, KEY))
                wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-lattice-%d.png" % n))
                assert not wrong, "%d threads (picture in %s): %s" % (n, SHOTS, wrong[:6])
                assert _tints(rig, plan, last)[0] > 8, "%d threads: the last thread's cell is not lit" % n
                if len(plan["cells"]) > plan["count"]:
                    assert _tints(rig, plan, len(plan["cells"]) - 1) == (0, 0), "%d threads: a cell with no thread is lit" % n
    finally:
        rig.probe("Widgets.setState('lattice', 'threads', null)")
    rig.wait_for(lambda: "lattice" not in rig.read_state("widgets.json", {}).get("state", {}), 5, what="the lattice's state as it was")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_every_state_keeps_to_the_outline(rig):
    """Whatever it shows (a sample, an idle machine, the lamp test, the
    core outlet too hot, a cell pointed at, no sample) the lattice gives
    Hyprland one and the same shape, which the plugin would take, and
    draws on every px of it and on none outside."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        plan = rig.probe(WIN + ".plan")
        threads = rig.probe(WIN + ".threads")
        spec = widgets.spec(rig, KEY)
        assert widgets.spec_problems(spec) == [], widgets.spec_problems(spec)

        def held(what):
            rig.wait_still(widgets.box(rig, KEY))
            assert widgets.spec(rig, KEY) == spec, "%s: the shape is another" % what
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-lattice-%s.png" % what.replace(" ", "-")))
            assert not wrong, "%s (picture in %s): %s" % (what, SHOTS, wrong[:6])

        _sample(rig, [LOADS[i % len(LOADS)] for i in range(threads)])
        held("a sample")
        _sample(rig, [1.0] * threads)
        held("every thread flat out")
        _sample(rig, [0.0] * threads)
        held("an idle machine")
        rig.probe(WIN + ".lampTest = true")
        rig.wait_probe(WIN + ".testing", True, 5)
        held("the lamp test")
        rig.probe(WIN + ".lampTest = false")
        rig.probe(WIN + ".overTemp = true")
        rig.wait_probe(WIN + ".tooHot", True, 5)
        held("too hot")
        rig.probe(WIN + ".overTemp = false")
        rig.move(*widgets.design(rig, KEY, plan["cells"][0]["x"], plan["cells"][0]["y"]))
        rig.wait_probe(WIN + ".pointing", 0, 5)
        held("a cell pointed at")
        rig.move(*REST)
        _sample(rig, [])
        held("no sample")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


# ---- how it is drawn (on the design's own lattice) ---------------------


def check_the_web_is_one_shade(rig):
    """The web between the panes stands a shade over the plate, and the
    glass of a pane is darker than it. Where the outline turns inwards
    and three cells meet, the web is the shade it is between two cells:
    no knot of the body's own lines there."""
    with _cut(rig) as plan:
        _sample(rig, [0.0] * 8)
        look = _Look(rig)
        cells = plan["cells"]
        web = look.at((cells[0]["x"] + cells[1]["x"]) / 2.0, cells[0]["y"])
        plate = _colour(rig, "base")
        assert _lum(web) > _lum(plate) + 6, "the web is %s on a plate of %s" % (web, plate)
        glass = look.at(*_on(_cell(plan, 1), 4, 0.5, 14))
        assert _lum(glass) < _lum(web) - 6, "a pane's glass is %s in a web of %s" % (glass, web)
        outline = [tuple(p) for p in plan["outline"]]
        turns = 0
        for i, p in enumerate(outline):
            a, b = outline[i - 1], outline[(i + 1) % len(outline)]
            # (the outline runs clockwise: where it turns the other way,
            # two cells meet at the corner and the web between them runs
            # on from it into the lattice, away from both sides)
            if (p[0] - a[0]) * (b[1] - p[1]) - (p[1] - a[1]) * (b[0] - p[0]) >= 0:
                continue
            turns += 1
            away = [-(a[k] - p[k]) / math.hypot(a[0] - p[0], a[1] - p[1]) - (b[k] - p[k]) / math.hypot(b[0] - p[0], b[1] - p[1]) for k in (0, 1)]
            for far in (7.5, 9.5, 12):
                got = look.at(p[0] + away[0] * far, p[1] + away[1] * far)
                assert _near(got, web), "%s px in from the corner at %s the web is %s, and %s between two cells" % (far, p, got, web)
        assert turns == 8, "the design's lattice turns inwards at %d corners" % turns


def check_a_pane_has_depth(rig):
    """A pane's edge can be seen against its glass all the way round, and
    is brighter on the three walls that face the light (the right and the
    two lower ones) than on the others; a sheen lies along its two top
    facets, the brighter on the left one, and none along the lower ones."""
    with _cut(rig) as plan:
        # (cell 0 is the hottest, whose edge is lit otherwise: the panes
        # looked at are the idle ones)
        _sample(rig, [0.5] + [0.0] * 7)
        look = _Look(rig)
        for cell in (1, 4, 7):
            hexagon = _cell(plan, cell)
            glass = _lum(look.at(*_on(hexagon, 4, 0.5, 14)))
            wall = [_lum(look.at(*_on(hexagon, side, 0.5, 5.5))) for side in range(6)]
            lit, unlit = [wall[1], wall[2], wall[3]], [wall[4], wall[5], wall[0]]
            assert min(unlit) > glass + 25, "cell %d: an edge of %s on glass of %d" % (cell, unlit, glass)
            assert min(lit) > max(unlit) + 20, "cell %d: the walls that face the light are %s, the others %s" % (cell, lit, unlit)
            inside = [_lum(look.at(*_on(hexagon, side, 0.5, 8))) for side in range(6)]
            sheen, none = [inside[5], inside[0]], [inside[1], inside[2], inside[3], inside[4]]
            assert min(sheen) > max(none) + 6 and sheen[0] > sheen[1], "cell %d: under the top facets the glass is %s, under the others %s" % (cell, sheen, none)


def check_a_pellet_is_lit_from_within(rig):
    """A pellet has a core brighter than its rim and a sharp line round
    it, brighter than what is on either side of it. Its glow lies between
    it and its pane's walls and nowhere past them: the web beside a cell
    at full load is the shade it is beside an idle one."""
    with _cut(rig) as plan:
        _sample(rig, [0.93, 0.7] + [0.0] * 6)
        look = _Look(rig)
        cells, hw = plan["cells"], plan["hw"]
        web = look.at((cells[6]["x"] + cells[7]["x"]) / 2.0, cells[6]["y"])
        for cell, tinted, name in ((0, _amber, "amber"), (1, _teal, "teal")):
            c = cells[cell]
            # the pellet's upright sides, px from the cell's middle
            half = widgets.read(rig, KEY, "pellet-%d" % cell, "size") * widgets.read(rig, KEY, "pellet-%d" % cell, "flat")
            assert abs(half - round(half)) < 0.01 and 14 < half < hw - 5, "cell %d: a pellet %s px wide to a side" % (cell, half)
            core = look.at(c["x"] - 10.5, c["y"])
            rim = look.at(c["x"] - half + 2.5, c["y"])
            line = look.at(c["x"] - half + 0.5, c["y"])
            glow = look.at(c["x"] - half - 2.5, c["y"])
            said = "cell %d: core %s, rim %s, line %s, glow %s" % (cell, core, rim, line, glow)
            assert all(tinted(p) for p in (core, rim, line, glow)), "not all %s: %s" % (name, said)
            assert _lum(core) > _lum(rim) + 8, "no lit core: " + said
            assert _lum(line) > _lum(rim) + 15 and _lum(line) > _lum(glow) + 25, "no sharp line: " + said
            # (the web between this cell and the next: 2.5 px past the pane's wall)
            past = look.at(c["x"] + hw - 2.5, c["y"])
            assert _near(past, web), "cell %d: the web beside it is %s, and %s beside an idle cell" % (cell, past, web)


def check_the_numbers_stand_in_the_middle(rig):
    """A cell's number stands in the very middle of its cell, by its ink
    and not by the box of its line, and can be read: in the glass's text
    colour on a dim pellet, dark on a lit one."""
    with _cut(rig) as plan:
        assert plan["numbered"] is True
        _sample(rig, [0.93, 0.04, 0.02, 0.06, 0.03, 0.01, 0.05, 0.02])
        look = _Look(rig)
        text = _lum(_colour(rig, "displayText"))
        for cell, c in enumerate(plan["cells"]):
            # (its ground: the pellet beside the number)
            ground = _lum(look.at(c["x"] - 9.5, c["y"] - 6))
            lit = ground > 100
            ink = look.ink(c["x"], c["y"], 8, 6, (lambda p: _lum(p) < ground - 60) if lit else (lambda p: _lum(p) > ground + 60))
            assert ink, "cell %d: no number to be seen on a ground of %d" % (cell, ground)
            off = ((ink[0] + ink[2]) / 2.0 - c["x"], (ink[1] + ink[3]) / 2.0 - c["y"])
            assert abs(off[0]) <= 1 and abs(off[1]) <= 0.5, "cell %d: its number is %s px off the middle (its ink is %s)" % (cell, off, ink)
            assert 9 <= ink[2] - ink[0] <= 14 and 6 <= ink[3] - ink[1] <= 10, "cell %d: ink of %s" % (cell, ink)
            inks = [_lum(look.at(x + 0.5, y + 0.5)) for y in range(int(ink[1]), int(ink[3])) for x in range(int(ink[0]), int(ink[2]))]
            if lit:
                assert cell == 0 and min(inks) < 40, "cell %d: on a lit pellet its number is no darker than %d" % (cell, min(inks))
            else:
                assert cell > 0 and max(inks) > text - 25, "cell %d: its number is no brighter than %d (the text colour is %d)" % (cell, max(inks), text)


def check_the_gauge_follows_the_load_named(rig):
    """Round the hot channel's pane a gauge is lit clockwise from the top,
    a bar to a side, as far as the load named: teal, and amber from
    plant.loadWarn. With the pointer on a cell it is that cell's load;
    with no load none of it is lit, but its six bars stand faint."""
    with _cut(rig) as plan:
        channel = _channel(plan)
        share = lambda: widgets.read(rig, KEY, "gauge", "share")

        def bars():
            """Which of the six bars are lit, in teal and in amber."""
            look = _Look(rig)
            lit = [look.at(*_on(channel, side, 0.5, 6.5)) for side in range(6)]
            return [_teal(p) and _lum(p) > 100 for p in lit], [_amber(p) and _lum(p) > 100 for p in lit]

        none = [False] * 6
        _sample(rig, [0.4, 0.2] + [0.05] * 6)
        assert share() == 0.4
        assert bars() == ([True, True, False, False, False, False], none), "at 40%%: teal %s, amber %s" % bars()
        _sample(rig, [0.9, 0.2] + [0.05] * 6)
        assert share() == 0.9
        assert bars() == (none, [True] * 5 + [False]), "at 90%%: teal %s, amber %s" % bars()
        rig.move(*widgets.design(rig, KEY, plan["cells"][1]["x"], plan["cells"][1]["y"]))
        rig.wait_probe(WIN + ".pointing", 1, 5)
        assert share() == 0.2
        rig.wait_for(lambda: bars() == ([True] + [False] * 5, none), 5, what="the gauge at the load of the cell pointed at")
        rig.move(*REST)
        rig.wait_probe(WIN + ".pointing", -1, 5)
        assert share() == 0.9
        _sample(rig, [0.0] * 8)
        assert share() == 0
        assert bars() == (none, none), "at no load: teal %s, amber %s" % bars()
        # the unlit bars are still there, faint: a gauge, not a lone tick
        # (with no bars there it reads under 40, with them 55 to 80)
        look = _Look(rig)
        track = [_lum(look.at(*_on(channel, side, 0.5, 6.5))) for side in range(6)]
        assert all(48 < t < 100 for t in track), "at no load the unlit bars read %s" % track


def check_between_two_scales_it_is_as_sharp(rig):
    """At a text scale that grows the plates by a fraction
    (appearance.fontScale 1.35) the lattice is as sharp as at a whole
    one. The upright wall of every pane and the upright sides of every
    pellet are one column of px each, with none of their light in the
    columns beside them, and the gauge's upright bar is whole columns of
    one shade: the cells are set on whole px of the screen, wherever the
    scale would have put them. A cell's number still stands in the
    middle of its cell by its ink (at this scale the middle of its line's
    box is a px off that). The sheen stays in step with the cells: in
    the largest lattice it lies under the top left wall of every pane as
    it does under the first's."""
    mark = rig.mark()
    scale = rig.read_config()["appearance"]["fontScale"]
    try:
        rig.write_config({"appearance": {"fontScale": 1.35}})
        rig.wait_probe("Config.appearance.fontScale", 1.35, 15)
        inset, bar = rig.probe("[Tokens.s(5), Tokens.s(7) - Tokens.s(5)]")
        with _cut(rig) as plan:
            # (over five sixths: the gauge is lit down the hot channel's
            # left side too, the one that is not at the window's edge)
            _sample(rig, [0.9] + [0.5] * 7)
            look = _Look(rig)
            assert look.scale == 1 and abs(look.unit - round(look.unit)) > 0.05, "the lattice is at a whole scale: %s" % look.unit
            for cell in range(1, 8):
                c = plan["cells"][cell]
                row = int(c["y"] * look.unit_y)
                wall = int((c["x"] + plan["hw"]) * look.unit) - inset
                at, lit, beside = _column(look, wall - 4, wall + 1, row)
                assert lit > 80 and beside <= lit / 10.0, "cell %d: its right wall is %d bright in column %d, and %d of that is in the next" % (cell, lit, at, beside)
                # the pellet's line: the px just inside either upright side
                name = "pellet-%d" % cell
                middle = widgets.read(rig, KEY, name, "x") + widgets.read(rig, KEY, name, "width") / 2.0
                level = widgets.read(rig, KEY, name, "y") + widgets.read(rig, KEY, name, "height") / 2.0
                half = widgets.read(rig, KEY, name, "size") * widgets.read(rig, KEY, name, "flat")
                for side in (middle - half, middle + half - 1):
                    assert abs(side - round(side)) < 0.01, "cell %d: a side of its pellet stands at %s" % (cell, side)
                    at, lit, beside = _column(look, round(side) - 1, round(side) + 1, row)
                    assert at == round(side) and lit > 80 and beside <= lit / 10.0, "cell %d: its pellet's side at %d is %d bright in column %d, and %d of that is in the next" % (cell, round(side), lit, at, beside)
                # the number, against the middle of the cell as it is set
                ground = _lum(look.at(c["x"] - 9.5, c["y"] - 6))
                ink = look.ink(c["x"], c["y"], 8, 6, lambda p: _lum(p) > ground + 60)
                assert ink, "cell %d: no number to be seen on a ground of %d" % (cell, ground)
                off = ((ink[0] + ink[2]) / 2.0 * look.unit - middle, (ink[1] + ink[3]) / 2.0 * look.unit_y - level)
                assert abs(off[0]) <= 1.01 and abs(off[1]) <= 0.51, "cell %d: its number is %s px off the middle" % (cell, off)
            row = int(plan["channelAt"]["y"] * look.unit_y)
            first = int(_channel(plan)[5][0] * look.unit)
            lit = [x for x in range(first, first + inset + bar + 6) if _amber(look.img.pixel(x, row)) and _lum(look.img.pixel(x, row)) > 100]
            shades = [round(_lum(look.img.pixel(x, row))) for x in lit]
            assert len(lit) == bar and lit[-1] - lit[0] == bar - 1 and max(shades) - min(shades) <= 6, "the gauge's left bar is the columns %s, as bright as %s" % (lit, shades)
        with _cut(rig, 96) as plan:
            _sample(rig, [0.0] * 96)
            look = _Look(rig)
            # 3 px in from each pane's top left wall, towards the wall's
            # left end (clear of the pellet)
            sheen = [round(_lum(look.at(*_on(_cell(plan, cell), 5, 0.3, (inset + 3) / look.unit)))) for cell in range(len(plan["cells"]))]
            assert sheen[0] > 8 and max(abs(v - sheen[0]) for v in sheen) <= 8, "the sheen is %d in the first pane, and in all of them %s" % (sheen[0], sheen)
    finally:
        rig.write_config({"appearance": {"fontScale": scale}})
    rig.wait_probe("Config.appearance.fontScale", scale, 15)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)

