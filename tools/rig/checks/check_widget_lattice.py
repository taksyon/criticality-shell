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

The model for a widget's own check file: one rig with every other
widget's checks (widgets.RIG), the widget put out and away by each check,
its state read through the probe and its picture through the screen."""

import json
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


def check_a_cell_pointed_at_is_named(rig):
    """The pointer on a cell: the hot channel names that cell and its load
    and no longer says HOT. On the hot channel itself, and off the widget,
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
        assert widgets.read(rig, KEY, "hot") is None, "a cell pointed at is called the hot channel"
        rig.move(*widgets.design(rig, KEY, plan["channelAt"]["x"], plan["channelAt"]["y"]))
        rig.wait_probe(WIN + ".pointedPiece", 1, 5)
        assert rig.probe(WIN + ".pointing") == -1
        assert widgets.read(rig, KEY, "figure") == _named(who[0], levels[0]) and widgets.read(rig, KEY, "hot") == "HOT"
        rig.move(*REST)
        rig.wait_probe(WIN + ".pointedPiece", -1, 5)
        assert rig.probe(WIN + ".pointing") == -1 and widgets.read(rig, KEY, "figure") == _named(who[0], levels[0])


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


def check_too_hot_turns_the_hot_channel_red(rig):
    """With the core outlet over plant.tempWarn the hot channel's edge and
    its figure are the alarm red, and the lattice's own edge is not; back
    under it they are as before."""
    if not rig.probe("Plant.hasTemperature"):
        raise Skip("this machine reports no temperature")
    red = lambda p: p[0] > p[1] + 60 and p[0] > p[2] + 60
    figure = "Qt.colorEqual(root.find(%s.contentItem, 'objectName', 'figure').color, Colours.%%s)" % WIN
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
            rig.wait_for(lambda: rig.probe(figure % "displayText"), 5, what="the figure in the glass's text colour")
            assert not red(rig.pixel(*edge)) and not widgets.magenta(rig.pixel(*edge)), rig.pixel(*edge)
            rig.write_config({"plant": {"tempWarn": 1}})
            rig.wait_probe("Plant.overTemp", True, 10)
            rig.wait_for(lambda: red(rig.pixel(*edge)), 5, what="the hot channel's edge red")
            rig.wait_for(lambda: rig.probe(figure % "displayAccent"), 5, what="the figure red")
            assert not red(rig.pixel(*own)), "the lattice's own edge is red too"
            rig.write_config({"plant": {"tempWarn": 0}})
            rig.wait_probe("Plant.overTemp", False, 10)
            rig.wait_for(lambda: not red(rig.pixel(*edge)), 5, what="the hot channel's edge as it was")
    finally:
        rig.write_config({"plant": {"tempWarn": 0}})


def check_unseen_it_takes_no_sample(rig):
    """While a fullscreen window covers its screen the lattice is not live
    and a new sample changes nothing in it; seen again it shows the last
    sample."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        plan = rig.probe(WIN + ".plan")
        figures = [LOADS[i % len(LOADS)] for i in range(rig.probe(WIN + ".threads"))]
        _sample(rig, figures)
        shown = rig.probe("[%s.after, %s.levels, %s.since]" % (WIN, WIN, WIN))
        other = [round(1 - f, 2) for f in figures]
        try:
            rig.ctl("fullscreen", 1)
            rig.wait_probe(WIN + ".live", False, 5)
            rig.probe(WIN + ".usage = " + json.dumps(other))
            rig.settle(0.7)
            assert rig.probe("[%s.after, %s.levels, %s.since]" % (WIN, WIN, WIN)) == shown, "a sample was taken unseen"
            assert rig.probe(WIN + ".mix") == 1
        finally:
            rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".live", True, 5)
        rig.wait_for(lambda: rig.probe(WIN + ".levels") == _cells(other, plan)[0], 5, what="the last sample shown once it is seen again")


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
        for n in (2, 9, 32, 96):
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
