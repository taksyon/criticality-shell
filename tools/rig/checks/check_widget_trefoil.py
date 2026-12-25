# tools/rig/checks/check_widget_trefoil.py
"""TREFOIL, the desk widget of the plant's readings
(modules/widgets/Trefoil.qml). Its readings are the plant's own; each of
its three blades is lit from its throat as far as its reading goes, in its
system's colour, with a graduation at every fifth; a blade is amber from
its warn line; over temperature the lower blade is red, and it flashes
with the annunciator until that alarm is acknowledged; the hub is a lamp
in the regime's colour with k-eff on it; the pointer on a blade brings up
its long reading; a click opens the processes window, the core monitor or
the plant room; unseen, no reading is taken; a reading is eased on the
ambient tick, and shown at once with the tick stopped; the lamp test
lights all of it; with no sensor the lower blade is dark; and in every
state it is drawn in its outline, with the design's own shape.

But where a check holds the widget to the plant itself, the readings are
the rig's own (`_give`): what the machine it runs on reads is no matter."""

import json
import math
import os

import widgets
from rig import Skip

RIG = dict(widgets.RIG)

KEY = "trefoil"
WIN = widgets.win(KEY)
# where the pictures of a failure are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")
# a spot of bare desktop for the pointer to rest on, and one for the widget
REST, AT = (1500, 900), (700, 300)
GIB = 1024 ** 3

# The design, in design px: its size and its four pieces (the blades for
# the load, the memory and the outlet, and the hub), the middle they stand
# round, how far out of it a blade begins and ends, the angle each blade
# begins at (it is 60 degrees wide, with one joint in its rim half way), a
# point in the middle of each, and their names and legends.
SIZE = (328, 306)
PIECES = [[(100, 142), (0, 142), (21.97, 60), (82, 0), (132, 86.57)],
          [(196, 86.57), (246, 0), (306.03, 60), (328, 142), (228, 142)],
          [(132, 197.43), (196, 197.43), (246, 284.03), (164, 306), (82, 284.03)],
          [(164, 112), (189.98, 127), (189.98, 157), (164, 172), (138.02, 157), (138.02, 127)]]
MIDDLE, THROAT, RIM = (164.0, 142.0), 64.0, 164.0
FROM = [180, 300, 60]
HEARTS = [(67, 86), (261, 86), (164, 254)]
NAMES = ["power", "press", "outlet"]
LEGENDS = [["THERMAL", "POWER"], ["PRIMARY", "PRESS"], ["CORE", "OUTLET"]]
# a point of each piece's outline, and the way across the edge there
EDGES = [(50, 142, 0, 1), (278, 142, 0, 1), (164, 197.43, 0, 1), (138.02, 142, 1, 0)]
# the leading edge's width (its far side is the reading), and how far
# inside a blade's second side the pictures are read
LEAD, INSET = 1.5, 9.5

# readings of the rig's own: every one the widget has
CALM = dict(power=0.42, pressure=0.63, temperature=58, hasTemperature=True, tempMax=105, tempWarn=95, overTemp=False, loadWarn=0.85,
            keff=1.002, regimeColour="Colours.coolant", memUsed=20.16 * GIB, memTotal=32 * GIB, load1=3.12, unacked=False, beat=True,
            lampTest=False)
HOT = dict(CALM, temperature=97, overTemp=True, regimeColour="Colours.accent")


def _give(rig, **readings):
    """Give the widget readings of the rig's own (it reads the plant's no
    more; a text is an expression) and wait for the blades to rest at them."""
    said = "".join("w.%s = %s; " % (k, v if isinstance(v, str) else json.dumps(v)) for k, v in readings.items())
    rig.probe("(function(w) { %s return true; })(%s)" % (said, WIN))
    rig.wait_probe(WIN + ".mix", 1, 8)


def _colour(rig, name):
    """A colour of the shell, Colours.<name>, as (r, g, b)."""
    text = rig.probe("String(Colours.%s)" % name)
    return tuple(int(text[i:i + 2], 16) for i in (1, 3, 5))


def _is(p, colour, least=130, under=256, slack=0.22):
    """Whether a px is lit in a colour: bright, and of its hue."""
    hue = lambda c: [v / (float(max(c)) or 1.0) for v in c]
    return least <= max(p) < under and all(abs(a - b) < slack for a, b in zip(hue(p), hue(colour)))


def _tinted(p, colour):
    """Whether a px of the glass is lit faintly in a colour."""
    return _is(p, colour, 22, 130, 0.25)


_read = lambda rig, name: widgets.read(rig, KEY, name)


def _inked(rig, name, colour):
    """Whether the text of that name is in that colour (Colours.<colour>)."""
    return rig.probe("Qt.colorEqual(root.find(%s.contentItem, 'objectName', %s).color, Colours.%s)" % (WIN, json.dumps(name), colour))


class _Picture:
    """The widget as it is on the screen once it stands still, read in
    design px. A blade's pane is the glass inside its body's second line
    (Tokens.s(5) in, and that line's px): `low` and `high` are how far out
    of the middle the pane's inner corners and its rim are, measured as
    the rim's two flat facets are, and a reading runs from the one to the
    other. A line across a blade (its leading edge, a graduation) is read
    where it crosses a line INSET px inside the blade's second side, which
    no word of the blade comes near."""

    def __init__(self, rig):
        self.box = widgets.box(rig, KEY)
        self.img = rig.wait_still(self.box, timeout=10)
        self.unit, self.unit_y, bezel = rig.probe("[%s.unit, %s.unitY, Tokens.s(5) + 1]" % (WIN, WIN))
        self.scale = self.img.width / float(self.box[2])
        self.moat = bezel / self.unit
        self.low = THROAT + self.moat * (math.tan(math.radians(30)) + math.tan(math.radians(15)))
        self.high = RIM - self.moat / math.cos(math.radians(15))

    def at(self, x, y):
        return self.img.pixel(x * self.unit * self.scale, y * self.unit_y * self.scale)

    def reach(self, share):
        """How far out of the middle a blade `share` full is lit."""
        return self.low + (self.high - self.low) * share

    def side(self, n):
        """Blade n along the line inside its second side, every half px of
        the pane: [(how far out the line across it through that px is, (r, g, b))]."""
        along, inward = math.radians(FROM[n] + 60), math.radians(FROM[n] - 30)
        shift = INSET * math.tan(math.radians(15))
        # (from where the line has entered the pane, over its throat)
        s = (THROAT * math.cos(math.radians(30)) + self.moat + 1 - INSET * 0.5) / math.cos(math.radians(30))
        found = []
        while s + shift <= self.high - 0.25:
            x = MIDDLE[0] + s * math.cos(along) + INSET * math.cos(inward)
            y = MIDDLE[1] + s * math.sin(along) + INSET * math.sin(inward)
            found.append((s + shift, self.at(x, y)))
            s += 0.5
        return found

    def lit(self, n):
        """How full blade n is drawn, by where its leading edge stands (the
        brightest px of the blade), and that edge's colour."""
        r, px = max(self.side(n), key=lambda found: sum(found[1]))
        return ((r + LEAD / 2.0 - self.low) / (self.high - self.low), px)

    def near(self, n, share, within=1.5):
        """The px of blade n within `within` px of the line across it at
        `share` of its pane."""
        return [px for r, px in self.side(n) if abs(r - self.reach(share)) <= within]

    def tip(self, n):
        """As lit(), for a blade that is all but empty: read along the
        blade's own middle, from its throat to short of its words."""
        a = math.radians(FROM[n] + 30)
        r, found = THROAT * math.cos(math.radians(30)) + self.moat + 1, []
        while r <= 82:
            found.append((r, self.at(MIDDLE[0] + r * math.cos(a), MIDDLE[1] + r * math.sin(a))))
            r += 0.5
        r, px = max(found, key=lambda f: sum(f[1]))
        return ((r + LEAD / 2.0 - self.low) / (self.high - self.low), px)

    def echo(self, n, share):
        """Blade n lit `share` full, as r + g + b: the brightest px where
        the faint line runs, 4 px behind the reading, and the dimmest
        between that line and the leading edge."""
        behind = [(self.reach(share) - r, sum(px)) for r, px in self.side(n)]
        return (max(s for d, s in behind if 3.3 <= d <= 4.8), min(s for d, s in behind if 2.3 <= d <= 3.35))

    def bezel(self, n):
        """Two px of blade n's bezel (its body between the hairline and the
        second line): half way across it, well out along each straight side."""
        found = []
        for along, inward in ((FROM[n], FROM[n] + 90), (FROM[n] + 60, FROM[n] - 30)):
            a, b = math.radians(along), math.radians(inward)
            found.append(self.at(MIDDLE[0] + 145 * math.cos(a) + self.moat / 2 * math.cos(b), MIDDLE[1] + 145 * math.sin(a) + self.moat / 2 * math.sin(b)))
        return found

    def edge(self, piece):
        """The px of a piece across a point of its outline, 3 px to either
        side: its hairline is among them."""
        x, y, dx, dy = EDGES[piece]
        return [self.at(x + dx * t, y + dy * t) for t in range(-3, 4)]


def _edged(across, colour, least=70):
    """Whether a piece's hairline is in a colour: one of the px across its
    outline is (between two rows of px the hairline is shared by them, the
    outer one with the desktop beyond: not at the colour's full strength)."""
    return any(_is(p, colour, least) for p in across if not widgets.magenta(p))


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body once, in the first blade."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        legend = rig.probe(WIN + ".legend")
        assert legend == "TREFOIL", legend
        at = widgets.spot(rig, KEY, "text", legend)
        assert at, "%r is not on the widget" % legend
        # (the texts that say it: the nameplate's own `text` is no text on the screen)
        times = "(function count(item) { return !item || item.visible === false ? 0 : (item.font !== undefined && item.text === %s ? 1 : 0) + Array.prototype.reduce.call(item.children || [], (n, kid) => n + count(kid), 0); })(%s.contentItem)"
        assert rig.probe(times % (json.dumps(legend), WIN)) == 1, "%r is on the widget %s times" % (legend, rig.probe(times % (json.dumps(legend), WIN)))
        box = widgets.box(rig, KEY)
        assert widgets.inside(widgets.outline(rig, KEY)[0], at[0] - box[0], at[1] - box[1]), "its name is not on the first blade"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_it_reads_the_plant(rig):
    """With nothing made up, every reading of the widget is the service's
    own that the bar and the dashboard read (Plant, plant.* of the
    settings, the annunciator's CORE OUTLET window, its slow flash and its
    lamp test), and what it shows is the plant's sample of that moment,
    also a sample later; a setting changed reaches it."""
    mark = rig.mark()
    conf = rig.read_config()["plant"]
    off = """(function(w) {
        const tile = Alarms.tiles.find(t => t.key === "outlet");
        const share = v => Math.max(0, Math.min(1, v));
        const of = { power: Plant.power, pressure: Plant.pressure, temperature: Plant.temperature, hasTemperature: Plant.hasTemperature,
            tempMax: Config.plant.tempMax, tempWarn: Plant.tempWarn, overTemp: Plant.overTemp, loadWarn: Config.plant.loadWarn,
            keff: Plant.keff, memUsed: Plant.monitor.memUsed, memTotal: Plant.monitor.memTotal, load1: Plant.monitor.load1,
            unacked: tile.latched && !tile.acked, beat: Alarms.slow, lampTest: Alarms.lampTest };
        const wrong = Object.keys(of).filter(k => w[k] !== of[k]);
        if (!Qt.colorEqual(w.regimeColour, Plant.regimeColour))
            wrong.push("regimeColour");
        const s = w.shown;
        const to = [share(Plant.power), share(Plant.pressure), Plant.hasTemperature && Config.plant.tempMax > 0 ? share(Plant.temperature / Config.plant.tempMax) : 0];
        if (s.power !== to[0] || s.pressure !== to[1] || (Plant.hasTemperature && s.temperature !== Plant.temperature) || s.keff !== Plant.keff || s.loadWarn !== Config.plant.loadWarn || s.tempWarn !== Plant.tempWarn)
            wrong.push("shown");
        if (w.after.some((v, i) => v !== to[i]))
            wrong.push("after");
        if (!Qt.colorEqual(w.hubTone, Colours.lit(Plant.regimeColour)))
            wrong.push("hubTone");
        const text = name => root.find(w.contentItem, "objectName", name).text;
        if (text("power") !== String(Math.round(to[0] * 100)) || text("press") !== String(Math.round(to[1] * 100)) || text("keff") !== Plant.keff.toFixed(3))
            wrong.push("figures");
        return wrong;
    })(%s)""" % WIN
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            assert rig.probe(WIN + ".live") is True
            assert rig.probe(off) == [], "not the plant's own: %s" % rig.probe(off)
            # (a sample of the plant is plant.interval apart)
            rig.settle(conf["interval"] / 1000.0 + 0.6)
            assert rig.probe(off) == [], "a sample later, not the plant's own: %s" % rig.probe(off)
            rig.write_config({"plant": {"loadWarn": 0.5, "tempMax": 90}})
            rig.wait_probe("[%s.loadWarn, %s.tempMax, %s.shown.loadWarn, %s.shown.tempMax]" % (WIN, WIN, WIN, WIN), [0.5, 90, 0.5, 90], 10)
            assert rig.probe(off) == [], "with other settings, not the plant's own: %s" % rig.probe(off)
            # (it keeps nothing of its own from one time out to the next)
            assert rig.probe("Object.keys(%s.store)" % WIN) == []
    finally:
        rig.write_config({"plant": {"loadWarn": conf["loadWarn"], "tempMax": conf["tempMax"]}})
    rig.wait_probe("[Config.plant.loadWarn, Config.plant.tempMax]", [conf["loadWarn"], conf["tempMax"]], 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_each_blade_shows_its_reading(rig):
    """Each blade has its legend and under it, in bold, its figure: the
    load and the memory in hundredths, the outlet in degrees. It is lit
    faintly from its throat as far as the reading goes (the outlet's
    temperature of plant.tempMax), with its leading edge at full strength
    in its system's colour (teal for the load and the outlet, violet for
    the memory) and one faint line behind that edge. A reading past its
    scale fills the blade's pane and no more: the bezel stays the body's."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **CALM)
        teal, violet = _colour(rig, "displayCoolant"), _colour(rig, "displayIon")
        assert teal != violet
        assert rig.probe(WIN + ".levels") == [0.42, 0.63, 0.552], rig.probe(WIN + ".levels")
        assert [[_read(rig, name + "-1"), _read(rig, name + "-2")] for name in NAMES] == LEGENDS
        assert [_read(rig, name) for name in NAMES] == ["42", "63", "58"], [_read(rig, name) for name in NAMES]
        box, pieces = widgets.box(rig, KEY), widgets.outline(rig, KEY)
        for n, name in enumerate(NAMES):
            spots = [widgets.spot(rig, KEY, "objectName", item) for item in (name + "-1", name + "-2", name)]
            assert all(at and widgets.inside(pieces[n], at[0] - box[0], at[1] - box[1]) for at in spots), "%s: its words are not on its blade: %s" % (name, spots)
            assert spots[0][1] < spots[1][1] < spots[2][1], "%s: its figure is not under its legend: %s" % (name, spots)
        assert rig.probe("%s.map(name => root.find(%s.contentItem, 'objectName', name).font.bold)" % (json.dumps(NAMES), WIN)) == [True] * 3, "a figure is not in bold"
        pic = _Picture(rig)
        assert abs(rig.probe(WIN + ".reach(0)") - pic.low) < 0.01 and abs(rig.probe(WIN + ".reach(1)") - pic.high) < 0.01, "a reading does not run over the pane"
        for n, (level, colour) in enumerate(((0.42, teal), (0.63, violet), (0.552, teal))):
            drawn, px = pic.lit(n)
            assert abs(drawn - level) < 0.02, "%s at %s is lit as far as %.3f" % (NAMES[n], level, drawn)
            assert _is(px, colour), "%s: its leading edge is %s, not %s" % (NAMES[n], px, colour)
            behind, ahead = pic.near(n, level - 0.09, 0.6), pic.near(n, level + 0.09, 0.6)
            assert all(_tinted(p, colour) for p in behind), "%s is not lit behind its leading edge: %s" % (NAMES[n], behind)
            assert all(max(p) < 22 for p in ahead), "%s is lit ahead of its leading edge: %s" % (NAMES[n], ahead)
            line, gap = pic.echo(n, level)
            assert 1.25 * gap < line < 0.8 * sum(px), "%s: no faint line behind its leading edge: %s, with %s before it and the edge %s" % (NAMES[n], line, gap, px)
        # another sample: the blades follow; one past its scale fills the blade
        _give(rig, **dict(CALM, power=0.07, pressure=1.4, temperature=120, tempWarn=200))
        assert rig.probe(WIN + ".levels") == [0.07, 1, 1], rig.probe(WIN + ".levels")
        assert [_read(rig, name) for name in NAMES] == ["7", "100", "120"], [_read(rig, name) for name in NAMES]
        pic = _Picture(rig)
        for n, level in enumerate((0.07, 1, 1)):
            assert abs(pic.lit(n)[0] - level) < 0.02, "%s at %s is lit as far as %.3f" % (NAMES[n], level, pic.lit(n)[0])
        for n in (1, 2):
            assert all(max(p) < 40 and not widgets.magenta(p) for p in pic.bezel(n)), "%s, full: it is lit on its bezel: %s" % (NAMES[n], pic.bezel(n))
        # nothing to read: a sliver at each throat is all that is lit
        _give(rig, **dict(CALM, power=0, pressure=0, temperature=0))
        assert rig.probe(WIN + ".levels") == [0, 0, 0]
        pic = _Picture(rig)
        for n, colour in enumerate((teal, violet, teal)):
            drawn, px = pic.tip(n)
            assert abs(drawn) < 0.02 and _is(px, colour), "%s at nothing: its leading edge at %.3f, %s" % (NAMES[n], drawn, px)
            assert all(max(p) < 60 for p in pic.near(n, 0.5, 8)), "%s at nothing is lit half way out" % NAMES[n]
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_hub_is_the_regimes_lamp(rig):
    """The hub has k-eff on it to three places, in the regime's colour as
    the display has it, with its hairline in that colour and its glass
    lit faintly in it (glass, not a hole: nothing of the desktop shows
    through), for each regime."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        for keff, plate, lit, text in ((1.002, "coolant", "displayCoolant", "1.002"), (1.0314, "hazard", "displayHazard", "1.031"),
                                       (0.9871, "ion", "displayIon", "0.987"), (0.2, "accent", "displayAccent", "0.200"), (1, "coolant", "displayCoolant", "1.000")):
            _give(rig, **dict(CALM, keff=keff, regimeColour="Colours." + plate))
            assert _read(rig, "keff") == text, _read(rig, "keff")
            rig.wait_for(lambda: _inked(rig, "keff", lit), 5, what="k-eff in the regime's colour")
            assert rig.probe("Qt.colorEqual(%s.hubTone, Colours.%s)" % (WIN, lit)) is True
            pic = _Picture(rig)
            colour = _colour(rig, lit)
            assert _edged(pic.edge(3), colour), "%s: the hub's hairline is %s" % (plate, pic.edge(3))
            # (under the figure, clear of it and of the body's own lines)
            glass = pic.at(MIDDLE[0], MIDDLE[1] + 13)
            assert _tinted(glass, colour) and not widgets.magenta(glass), "%s: the hub's glass is %s" % (plate, glass)
            # the blades keep the widget's own hairline
            assert _edged(pic.edge(0), _colour(rig, "displayUranium")), pic.edge(0)


def check_a_graduation_at_every_fifth(rig):
    """Four graduations cross each blade, at fifths of its pane: quiet
    grey lines ahead of the reading, cuts in the light behind it. An amber
    line stands where the blade turns amber, and on the lower blade a red
    one at the plant's limit; a line the reading has passed is gone."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **dict(CALM, power=0, pressure=0, temperature=0))
        pic = _Picture(rig)
        grey = lambda p: 24 <= max(p) < 110 and max(p) - min(p) < 22
        amber = lambda p: p[0] > 45 and p[2] < 0.7 * p[0] and 0.5 * p[0] <= p[1] < 0.95 * p[0]
        red = lambda p: p[0] > 45 and p[1] < 0.5 * p[0] and p[2] < 0.5 * p[0]
        for n in range(3):
            for fifth in (1, 2, 3):
                assert any(grey(p) for p in pic.near(n, fifth / 5.0)), "%s: no graduation at %d fifths: %s" % (NAMES[n], fifth, pic.near(n, fifth / 5.0))
                assert all(max(p) < 22 for p in pic.near(n, fifth / 5.0 + 0.1, 2)), "%s: something between its graduations past %d fifths" % (NAMES[n], fifth)
            assert any(max(p) >= 24 for p in pic.near(n, 0.8)), "%s: no graduation at four fifths" % NAMES[n]
        # the warn lines: plant.loadWarn, nine tenths, ten degrees short of the limit; and the limit
        for n, share in enumerate((0.85, 0.9, 85 / 105.0)):
            assert any(amber(p) for p in pic.near(n, share)), "%s: no amber line at %.3f: %s" % (NAMES[n], share, pic.near(n, share))
        assert any(red(p) for p in pic.near(2, 95 / 105.0)), "the outlet has no red line at its limit: %s" % pic.near(2, 95 / 105.0)
        assert not any(red(p) for n in (0, 1) for r, p in pic.side(n)), "a blade with no limit has a red line"
        # behind the reading a graduation is a cut in the light, and the line it has passed is gone
        _give(rig, **dict(CALM, power=0.5, pressure=0.99, temperature=52.5))
        pic = _Picture(rig)
        for n, behind in ((0, (1, 2)), (1, (1, 2, 3, 4)), (2, (1, 2))):
            for fifth in behind:
                cut = min(sum(p) for p in pic.near(n, fifth / 5.0))
                beside = [sum(p) for p in pic.near(n, fifth / 5.0 - 0.04, 0.6) + pic.near(n, fifth / 5.0 + 0.04, 0.6)]
                assert cut < 0.8 * min(beside), "%s: no cut at %d fifths: %s beside %s" % (NAMES[n], fifth, cut, beside)
        assert any(grey(p) for p in pic.near(0, 0.6)), "the load's graduation ahead of it is gone"
        line, light = max(sum(p) for p in pic.near(1, 0.9, 1)), max(sum(p) for p in pic.near(1, 0.87, 0.6))
        assert line < 1.3 * light, "the memory's warn line stands behind its reading: %s against %s" % (line, light)


def check_past_its_warn_line_a_blade_is_amber(rig):
    """A blade is in its own colour under its warn line and amber from it:
    the load from plant.loadWarn, the memory from nine tenths, the outlet
    from ten degrees short of the plant's limit. Its figure is amber with
    it; the other blades are not."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        own = [_colour(rig, "displayCoolant"), _colour(rig, "displayIon"), _colour(rig, "displayCoolant")]
        amber = _colour(rig, "displayHazard")
        for n, reading, under, over in ((0, "power", 0.84, 0.85), (1, "pressure", 0.89, 0.9), (2, "temperature", 84, 85)):
            for value, warned in ((under, False), (over, True), (under, False)):
                _give(rig, **dict(CALM, **{reading: value}))
                what = "%s at %s" % (NAMES[n], value)
                assert rig.probe(WIN + ".marks") == ["warn" if warned and m == n else "" for m in range(3)], "%s: %s" % (what, rig.probe(WIN + ".marks"))
                rig.wait_for(lambda: _inked(rig, NAMES[n], "displayHazard" if warned else "displayText"), 5, what=what + ": its figure's colour")
                pic = _Picture(rig)
                for m in range(3):
                    colour = amber if warned and m == n else own[m]
                    assert _is(pic.lit(m)[1], colour), "%s: the leading edge of %s is %s, not %s" % (what, NAMES[m], pic.lit(m)[1], colour)
        # the load's line is the setting's, the outlet's goes with the plant's limit
        _give(rig, **dict(CALM, loadWarn=0.4, tempWarn=66))
        assert rig.probe(WIN + ".marks") == ["warn", "", "warn"], rig.probe(WIN + ".marks")
        _give(rig, **dict(CALM, loadWarn=0.43, tempWarn=69))
        assert rig.probe(WIN + ".marks") == ["", "", ""], rig.probe(WIN + ".marks")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_too_hot_the_lower_blade_is_red(rig):
    """While the plant is over temperature the lower blade is red: its
    light, its figure and its hairline, as the hub is in the scram's red.
    The other blades and their hairlines are not. With no alarm
    unacknowledged it is steady whatever the annunciator's flash does.
    Under the limit again it is as before; hot without the plant's word
    for it, it is amber and no more."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        teal, violet, lime, red = (_colour(rig, name) for name in ("displayCoolant", "displayIon", "displayUranium", "displayAccent"))
        _give(rig, **CALM)
        pic = _Picture(rig)
        assert [_edged(pic.edge(n), lime) for n in range(3)] == [True] * 3, "the blades' hairlines: %s" % [pic.edge(n) for n in range(3)]
        assert rig.probe(WIN + ".outletLine === undefined") is True
        for beat in (True, False):
            _give(rig, **dict(HOT, beat=beat))
            assert rig.probe(WIN + ".marks") == ["", "", "alarm"], rig.probe(WIN + ".marks")
            assert rig.probe("[%s.flashing, %s.dimmed]" % (WIN, WIN)) == [False, False]
            rig.wait_for(lambda: _inked(rig, "outlet", "displayAccent"), 5, what="the outlet's figure red")
            assert _inked(rig, "power", "displayText") and _inked(rig, "press", "displayText")
            pic = _Picture(rig)
            drawn, px = pic.lit(2)
            assert abs(drawn - 97 / 105.0) < 0.02 and _is(px, red), "the outlet at 97 of 105: lit as far as %.3f, its edge %s" % (drawn, px)
            assert _edged(pic.edge(2), red) and not _edged(pic.edge(2), lime), "the lower blade's hairline is %s" % (pic.edge(2),)
            assert rig.probe("Qt.colorEqual(%s.outletLine, Colours.displayAccent)" % WIN) is True
            assert all(_edged(pic.edge(n), lime) and not _edged(pic.edge(n), red) for n in (0, 1)), "another blade's hairline changed: %s, %s" % (pic.edge(0), pic.edge(1))
            assert _is(pic.lit(0)[1], teal) and _is(pic.lit(1)[1], violet)
            assert _edged(pic.edge(3), red), "the hub's hairline in a scram is %s" % (pic.edge(3),)
        # hot, but the plant does not say over temperature: amber
        _give(rig, **dict(HOT, overTemp=False, regimeColour="Colours.coolant"))
        assert rig.probe(WIN + ".marks") == ["", "", "warn"], rig.probe(WIN + ".marks")
        pic = _Picture(rig)
        assert _edged(pic.edge(2), lime) and _is(pic.lit(2)[1], _colour(rig, "displayHazard")), "hot and not over: %s, %s" % (pic.edge(2), pic.lit(2)[1])
        _give(rig, **CALM)
        assert rig.probe(WIN + ".marks") == ["", "", ""]
        rig.wait_for(lambda: _inked(rig, "outlet", "displayText"), 5, what="the outlet's figure as it was")
        pic = _Picture(rig)
        assert _edged(pic.edge(2), lime) and _is(pic.lit(2)[1], teal), "under the limit again: %s, %s" % (pic.edge(2), pic.lit(2)[1])
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_alarm_flashes_until_acknowledged(rig):
    """Over temperature with the annunciator's CORE OUTLET window not yet
    acknowledged, the lower blade flashes on the annunciator's slow rate:
    in the half that is out its hairline and its light are dim, and its
    figure stays. Acknowledged, it is steady. Under the limit nothing
    flashes, nor with animations off."""
    mark = rig.mark()
    speed = rig.read_config()["appearance"]["animationSpeed"]
    red = _colour(rig, "displayAccent")
    reddish = lambda p: max(p) >= 35 and p[0] > p[1] + 20 and p[0] > p[2] + 20
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, **dict(HOT, unacked=True, beat=True))
            assert rig.probe("[%s.flashing, %s.dimmed]" % (WIN, WIN)) == [True, False]
            pic = _Picture(rig)
            assert _edged(pic.edge(2), red, 90) and _is(pic.lit(2)[1], red), "lit: %s, %s" % (pic.edge(2), pic.lit(2)[1])
            for lit in (False, True, False):
                rig.probe("%s.beat = %s" % (WIN, json.dumps(lit)))
                rig.wait_probe(WIN + ".dimmed", not lit, 5)
                pic = _Picture(rig)
                edge, lead = pic.edge(2), pic.lit(2)[1]
                if lit:
                    assert _edged(edge, red, 90) and _is(lead, red), "the half that is lit: %s, %s" % (edge, lead)
                    assert rig.probe("Qt.colorEqual(%s.outletLine, Colours.displayAccent)" % WIN) is True
                else:
                    # (out is dim, not dark: the blade is in alarm still)
                    assert not _edged(edge, red, 90) and any(reddish(p) for p in edge), "the hairline in the half that is out: %s" % (edge,)
                    assert reddish(lead) and max(lead) < 160, "the leading edge in the half that is out: %s" % (lead,)
                    assert rig.probe("Qt.colorEqual(%s.outletLine, Colours.displayAccent)" % WIN) is False
                assert _inked(rig, "outlet", "displayAccent"), "the figure went with the flash"
                assert _edged(pic.edge(0), _colour(rig, "displayUranium")) and _is(pic.lit(0)[1], _colour(rig, "displayCoolant")), "another blade flashes"
            # acknowledged: steady, in the half that would be out too
            _give(rig, **dict(HOT, unacked=False, beat=False))
            assert rig.probe("[%s.flashing, %s.dimmed]" % (WIN, WIN)) == [False, False]
            assert _edged(_Picture(rig).edge(2), red, 90)
            # a window that tripped and is not acknowledged, the plant under its limit again
            _give(rig, **dict(CALM, unacked=True, beat=False))
            assert rig.probe("[%s.flashing, %s.dimmed]" % (WIN, WIN)) == [False, False]
            # animations off: no flash
            _give(rig, **dict(HOT, unacked=True, beat=False))
            assert rig.probe("[%s.flashing, %s.dimmed]" % (WIN, WIN)) == [True, True]
            rig.write_config({"appearance": {"animationSpeed": 0}})
            rig.wait_probe("Tokens.anim.speed", 0, 10)
            rig.wait_probe("[%s.flashing, %s.dimmed]" % (WIN, WIN), [False, False], 5)
            assert _edged(_Picture(rig).edge(2), red, 90)
    finally:
        rig.write_config({"appearance": {"animationSpeed": speed}})
    rig.wait_probe("Tokens.anim.speed", speed, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_it_follows_the_plant_over_its_limit(rig):
    """The plant itself over its limit (plant.tempWarn set under what the
    machine reads): the lower blade and the hub are red. With the
    annunciator's CORE OUTLET window out of service nothing flashes; with
    it in service the window trips and the blade flashes with it, until
    ACK; RESET and the limit put back leave it as it was."""
    if not rig.probe("Plant.hasTemperature"):
        raise Skip("this machine reports no temperature")
    if rig.probe("Plant.overTemp"):
        raise Skip("this machine is over plant.tempWarn as it is")
    mark = rig.mark()
    conf = rig.read_config()
    board, toast = conf["alarms"]["disabled"], conf["alarms"]["toast"]
    assert "outlet" in board, "the rig's CORE OUTLET window is in service to begin with"
    red = lambda p: p[0] > 180 and p[0] > p[1] + 80 and p[0] > p[2] + 80
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            edge = widgets.design(rig, KEY, *EDGES[2][:2])
            hairline = lambda: any(red(rig.pixel(edge[0], edge[1] + dy)) for dy in (-1, 0, 1))
            assert rig.probe(WIN + ".marks")[2] != "alarm" and not hairline()
            rig.write_config({"plant": {"tempWarn": 1}})
            rig.wait_probe("Plant.overTemp", True, 10)
            rig.wait_for(lambda: rig.probe(WIN + ".marks")[2] == "alarm", 5, what="the lower blade in alarm")
            rig.wait_for(hairline, 5, what="the lower blade's hairline red")
            rig.wait_for(lambda: _inked(rig, "outlet", "displayAccent") and _inked(rig, "keff", "displayAccent"), 5, what="the outlet's figure and k-eff red")
            assert rig.probe("[%s.unacked, %s.flashing, %s.dimmed]" % (WIN, WIN, WIN)) == [False, False, False], "it flashes with no window to flash with"
            rig.write_config({"plant": {"tempWarn": 0}})
            rig.wait_probe("Plant.overTemp", False, 10)
            rig.wait_for(lambda: rig.probe(WIN + ".marks")[2] != "alarm" and not hairline(), 5, what="the lower blade as it was")
            # the window in service: it trips, and the blade flashes with it
            rig.write_config({"alarms": {"disabled": [k for k in board if k != "outlet"], "toast": False}, "plant": {"tempWarn": 1}})
            rig.wait_probe("[%s.unacked, %s.flashing]" % (WIN, WIN), [True, True], 10)
            for out in (True, False, True):
                rig.wait_probe(WIN + ".dimmed", out, 5)
            rig.ipc("alarms", "ack")
            rig.wait_probe("[%s.unacked, %s.flashing, %s.dimmed]" % (WIN, WIN, WIN), [False, False, False], 5)
            for _ in range(6):
                rig.settle(0.3)
                assert rig.probe(WIN + ".dimmed") is False and hairline(), "acknowledged, it flashes still"
            assert rig.probe(WIN + ".marks")[2] == "alarm"
    finally:
        # (out of service again the window is clear, whatever the plant reads)
        rig.write_config({"plant": {"tempWarn": 0}, "alarms": {"disabled": board, "toast": toast}})
        rig.ipc("alarms", "ack")
        rig.ipc("alarms", "reset")
        rig.ipc("toast", "clear")
    rig.wait_probe("Plant.overTemp", False, 10)
    rig.wait_probe("Alarms.tiles.filter(t => t.latched).length", 0, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_pointer_brings_up_the_long_reading(rig):
    """The pointer on a blade: its legend gives way to the long reading
    (the load average; the memory used of what there is, in GiB; where the
    outlet turns amber and where the plant's limit is), the figure stays,
    and the other blades keep their legends. On the hub the lamp is
    brighter and every legend is back; off the widget all is as before."""
    more = [["LOAD AVG", "3.12"], ["20.2 GiB", "OF 32.0"], ["WARN 85 \u00b0C", "LIMIT 95 \u00b0C"]]
    words = lambda: [[_read(rig, name + "-1"), _read(rig, name + "-2")] for name in NAMES]
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **CALM)
        assert words() == LEGENDS, words()
        lamp = sum(_Picture(rig).at(MIDDLE[0], MIDDLE[1] + 13))
        for n in range(3):
            rig.move(*widgets.design(rig, KEY, *HEARTS[n]))
            rig.wait_probe(WIN + ".pointedPiece", n, 5)
            want = [more[m] if m == n else LEGENDS[m] for m in range(3)]
            rig.wait_for(lambda: words() == want, 5, what="the long reading of %s" % NAMES[n])
            assert [_read(rig, name) for name in NAMES] == ["42", "63", "58"]
            rig.wait_for(lambda: _inked(rig, NAMES[n] + "-1", "displayText") and _inked(rig, NAMES[(n + 1) % 3] + "-1", "displayLabel"), 5, what="the long reading bright")
        rig.move(*widgets.design(rig, KEY, *MIDDLE))
        rig.wait_probe(WIN + ".pointedPiece", 3, 5)
        rig.wait_for(lambda: words() == LEGENDS, 5, what="every legend back with the pointer on the hub")
        assert sum(_Picture(rig).at(MIDDLE[0], MIDDLE[1] + 13)) > 1.4 * lamp, "the hub's lamp is no brighter under the pointer"
        rig.move(*REST)
        rig.wait_probe(WIN + ".pointedPiece", -1, 5)
        assert words() == LEGENDS and sum(_Picture(rig).at(MIDDLE[0], MIDDLE[1] + 13)) == lamp


def check_a_click_opens_the_plant(rig):
    """A click on THERMAL POWER opens the processes window; one on PRIMARY
    PRESS or CORE OUTLET the bar's core monitor; one on the hub the plant
    room, and with the updates off (no plant room) the core monitor. A
    drag by a blade moves the widget and opens nothing; the wheel over it
    does nothing."""
    mark = rig.mark()
    updates = rig.read_config()["updates"]["enabled"]
    titled = lambda title: [w for w in rig.windows() if w["title"] == title]
    nothing = lambda: not titled("Processes") and not titled("Plant room") and rig.plates()["current"] == ""
    try:
        with widgets.out(rig, KEY, at=AT) as box:
            _give(rig, **CALM)
            hold = widgets.design(rig, KEY, *HEARTS[0])
            rig.drag(hold, (hold[0] + 120, hold[1] + 60), steps=60)
            rig.wait_for(lambda: widgets.box(rig, KEY) != box, 5, what="the widget moved by a blade")
            rig.wait_still(widgets.box(rig, KEY))
            shown = rig.probe("[%s.shown, %s.levels]" % (WIN, WIN))
            rig.wheel(2)
            rig.wheel(-3)
            rig.settle(0.5)
            assert nothing(), "a drag or the wheel opened something"
            assert rig.probe("[%s.shown, %s.levels]" % (WIN, WIN)) == shown, "the wheel changed what it shows"
            rig.click(*widgets.design(rig, KEY, *HEARTS[0]))
            rig.wait_for(lambda: titled("Processes"), 15, what="the processes window")
            assert not titled("Plant room") and rig.plates()["current"] == ""
            rig.ipc("processes", "close")
            rig.wait_for(lambda: not titled("Processes"), 10, what="the processes window gone")
            for n in (1, 2):
                rig.click(*widgets.design(rig, KEY, *HEARTS[n]))
                rig.wait_plate("core")
                assert not titled("Processes") and not titled("Plant room"), "a click on %s opened a window" % NAMES[n]
                rig.ipc("bar", "close")
                rig.wait_plate("core", False)
            rig.click(*widgets.design(rig, KEY, *MIDDLE))
            rig.wait_for(lambda: titled("Plant room"), 15, what="the plant room")
            assert not titled("Processes") and rig.plates()["current"] == ""
            rig.ipc("plant-room", "close")
            rig.wait_for(lambda: not titled("Plant room"), 10, what="the plant room gone")
            rig.write_config({"updates": {"enabled": False}})
            rig.wait_probe("ShellApps.find('plant').on", False, 10)
            rig.click(*widgets.design(rig, KEY, *MIDDLE))
            rig.wait_plate("core")
            assert not titled("Plant room"), "the plant room opened with the updates off"
            rig.ipc("bar", "close")
            rig.wait_plate("core", False)
    finally:
        rig.write_config({"updates": {"enabled": updates}})
        rig.ipc("bar", "close")
        rig.ipc("processes", "close")
        rig.ipc("plant-room", "close")
        rig.move(*REST)
    rig.wait_for(nothing, 10, what="all it opened shut again")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_unseen_it_takes_no_reading(rig):
    """While a fullscreen window covers its screen the widget is not live:
    a new reading changes nothing in it and nothing eases. Seen again it
    shows the reading of that moment."""
    state = "[%s.shown, %s.after, %s.levels, %s.since, %s.marks, String(%s.hubTone)]" % ((WIN,) * 6)
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **CALM)
        shown = rig.probe(state)
        try:
            rig.ctl("fullscreen", 1)
            rig.wait_probe(WIN + ".live", False, 5)
            rig.probe("(function(w) { w.power = 0.9; w.pressure = 0.11; w.temperature = 97; w.overTemp = true; w.keff = 1.02; w.regimeColour = Colours.hazard; return true; })(%s)" % WIN)
            rig.settle(0.7)
            assert rig.probe(state) == shown, "a reading was taken unseen"
            assert rig.probe(WIN + ".mix") == 1 and [_read(rig, name) for name in NAMES] == ["42", "63", "58"]
        finally:
            rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".live", True, 5)
        rig.wait_for(lambda: rig.probe(WIN + ".levels") == [0.9, 0.11, 0.924], 5, what="the last reading shown once it is seen again")
        assert [_read(rig, name) for name in NAMES] + [_read(rig, "keff")] == ["90", "11", "97", "1.020"]
        assert rig.probe(WIN + ".marks") == ["warn", "", "alarm"]


def check_a_reading_is_eased_on_the_ambient_tick(rig):
    """A new reading does not jump: in the moment it is taken the blades
    stand where they stood, and they go to it as the shell's ambient
    clock (Pulse.time) steps, part of the way after a part of the ease and
    all of it once the ease's time is over."""
    assert rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
    span = rig.probe("Tokens.anim.slow") / 1000.0
    assert span > 0.1
    stepped = """(function(w) {
        w.power = 0.9;
        const taken = [w.mix, w.levels[0]];
        Pulse.time = w.since + %s;
        const part = [w.mix, w.levels[0]];
        Pulse.time = w.since + %s;
        return [taken, part, [w.mix, w.levels[0]]];
    })(%s)""" % (span * 0.25, span * 1.5, WIN)
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **CALM)
        taken, part, whole = rig.probe(stepped)
        assert taken == [0, 0.42], "taken, a reading is at once at mix %s, level %s" % tuple(taken)
        assert abs(part[0] - 0.25) < 0.01 and 0.42 < part[1] < 0.9, "a quarter of the ease on: mix %s, level %s" % tuple(part)
        assert whole == [1, 0.9], "the ease's time over: mix %s, level %s" % tuple(whole)
        # and by itself, on the tick
        assert rig.probe("(function(w) { w.power = 0.2; return w.mix; })(%s)" % WIN) == 0
        rig.wait_probe("[%s.mix, %s.levels[0]]" % (WIN, WIN), [1, 0.2], 5)


def check_with_the_bar_hidden_a_reading_still_eases_in(rig):
    """The ambient tick runs only while something counts itself in
    (Pulse.users), and with the bar hidden nothing else need: the trefoil
    counts itself in while a reading eases in, so the ease ends as it does
    with the bar up, and out again once it has, so the tick stops."""
    assert rig.probe("Pulse.running") is True, "the ambient tick is stopped"
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **CALM)
        # (a hidden bar still shows under a pointer at its edge: REST is not)
        rig.ipc("bar", "toggle")
        try:
            rig.wait_probe("Pulse.ticking", False, 10)
            mix = rig.probe("(function(w) { w.power = 0.9; return w.mix; })(%s)" % WIN)
            assert mix < 1, "a reading on the tick was not eased to: mix %s" % mix
            got = rig.probe("[%s.pulseCounted, Pulse.ticking]" % WIN)
            assert got == [True, True], "the trefoil did not keep the tick going as it eased: counted in, ticking = %s" % got
            rig.wait_probe("[%s.mix, %s.levels[0]]" % (WIN, WIN), [1, 0.9], 5)
            assert rig.probe(WIN + ".pulseCounted") is False, "the trefoil is still counted in at rest"
            rig.wait_probe("Pulse.ticking", False, 3)
        finally:
            rig.ipc("bar", "toggle")
    rig.wait_probe("Pulse.ticking", True, 10)


def check_with_the_tick_stopped_a_reading_is_shown_at_once(rig):
    """With the ambient tick stopped (appearance.ambientFps 0) nothing
    eases: a reading is shown whole in the moment it is taken, where an
    ease begun on a tick that never comes would leave the old one
    standing; and an ease the tick stops under is finished."""
    fps = rig.read_config()["appearance"]["ambientFps"]
    assert fps > 0 and rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
    taken = "(function(w) { w.power = %s; return [w.mix, w.levels[0]]; })(" + WIN + ")"
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, **CALM)
            assert rig.probe(taken % 0.9) == [0, 0.42], "a reading on the tick was not eased to"
            rig.write_config({"appearance": {"ambientFps": 0}})
            rig.wait_probe("Pulse.running", False, 10)
            rig.wait_probe("[%s.mix, %s.levels[0]]" % (WIN, WIN), [1, 0.9], 5)
            got = rig.probe(taken % 0.2)
            assert got == [1, 0.2], "with no tick a reading is not shown at once: mix %s, level %s" % tuple(got)
    finally:
        rig.write_config({"appearance": {"ambientFps": fps}})
    rig.wait_probe("Pulse.running", True, 10)


def check_the_lamp_test_lights_everything(rig):
    """In the annunciator's lamp test every blade is lit to its rim in its
    own colour and reads 888, whatever it read (a warn or an alarm is not
    shown: a test is no reading), and the hub reads 8.888; the test over,
    the readings are back."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            # (the test itself stays the annunciator's own)
            _give(rig, **{k: v for k, v in dict(HOT, power=0.9).items() if k != "lampTest"})
            assert rig.probe(WIN + ".marks") == ["warn", "", "alarm"]
            rig.probe("Alarms.lampTest = true")
            rig.wait_probe(WIN + ".shown.test", True, 5)
            rig.wait_probe("[%s.mix, %s.levels]" % (WIN, WIN), [1, [1, 1, 1]], 8)
            assert [_read(rig, name) for name in NAMES] + [_read(rig, "keff")] == ["888", "888", "888", "8.888"]
            assert rig.probe("[%s.marks, %s.flashing]" % (WIN, WIN)) == [["", "", ""], False]
            pic = _Picture(rig)
            for n, name in enumerate(("displayCoolant", "displayIon", "displayCoolant")):
                drawn, px = pic.lit(n)
                assert abs(drawn - 1) < 0.02 and _is(px, _colour(rig, name)), "%s in the lamp test: lit as far as %.3f, %s" % (NAMES[n], drawn, px)
            assert _edged(pic.edge(2), _colour(rig, "displayUranium")), "the lower blade's hairline in the lamp test is %s" % (pic.edge(2),)
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-trefoil-lamptest.png"))
            assert not wrong, "in the lamp test (picture in %s): %s" % (SHOTS, wrong[:6])
            rig.probe("Alarms.lampTest = false")
            rig.wait_probe("[%s.mix, %s.levels]" % (WIN, WIN), [1, [0.9, 0.63, 0.924]], 8)
            assert [_read(rig, name) for name in NAMES] + [_read(rig, "keff")] == ["90", "63", "97", "1.002"]
            assert rig.probe(WIN + ".marks") == ["warn", "", "alarm"]
    finally:
        rig.probe("Alarms.lampTest = false")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_with_no_sensor_the_lower_blade_is_dark(rig):
    """With no temperature sensor the lower blade reads the shell's mark
    for no reading, is not lit at all and has no warn line or limit, and
    the pointer on it says NO SENSOR; the other blades are as ever. With
    no memory read, the pointer on PRIMARY PRESS says NO READING."""
    mark = rig.mark()
    words = lambda name: [_read(rig, name + "-1"), _read(rig, name + "-2")]
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        # (a temperature left over from before the sensor went is not shown)
        _give(rig, **dict(CALM, hasTemperature=False, memTotal=0, memUsed=0))
        assert rig.probe(WIN + ".levels") == [0.42, 0.63, 0], rig.probe(WIN + ".levels")
        assert [_read(rig, name) for name in NAMES] == ["42", "63", "\u2014"], [_read(rig, name) for name in NAMES]
        assert words("outlet") == LEGENDS[2]
        assert rig.probe("[%s.marks, %s.warnAt[2], %s.limitAt[2]]" % (WIN, WIN, WIN)) == [["", "", ""], -1, -1]
        pic = _Picture(rig)
        grey = lambda p: max(p) < 110 and max(p) - min(p) < 22
        assert all(grey(p) for r, p in pic.side(2)), "the lower blade with no sensor has light or a coloured line on it"
        assert all(max(p) < 22 for p in pic.near(2, 0.1, 3)), "the lower blade with no sensor is lit at its throat"
        assert abs(pic.lit(0)[0] - 0.42) < 0.02 and abs(pic.lit(1)[0] - 0.63) < 0.02
        wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-trefoil-nosensor.png"))
        assert not wrong, "with no sensor (picture in %s): %s" % (SHOTS, wrong[:6])
        for n, said in ((2, ["NO", "SENSOR"]), (1, ["NO", "READING"])):
            rig.move(*widgets.design(rig, KEY, *HEARTS[n]))
            rig.wait_probe(WIN + ".pointedPiece", n, 5)
            rig.wait_for(lambda: words(NAMES[n]) == said, 5, what="%s said of %s" % (" ".join(said), NAMES[n]))
        rig.move(*REST)
        # the sensor back: the reading with it
        _give(rig, **CALM)
        assert rig.probe(WIN + ".levels") == [0.42, 0.63, 0.552] and _read(rig, "outlet") == "58"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_in_its_outline_in_every_state(rig):
    """The widget's four pieces are the design's, and its shape is one the
    plugin would take; the shape does not follow the readings. In every
    state (as it should be, empty, full, a blade amber, the alarm lit and
    out, the lamp test, no sensor, the pointer on each piece) it is drawn
    on every px of its pieces and on none of the desktop round them."""
    mark = rig.mark()
    states = [("calm", CALM), ("empty", dict(CALM, power=0, pressure=0, temperature=0)),
              ("full", dict(CALM, power=1, pressure=1, temperature=105, tempWarn=200)),
              ("amber", dict(CALM, power=0.93, pressure=0.95, temperature=88)), ("alarm", dict(HOT, unacked=True, beat=True)),
              ("alarm-out", dict(HOT, unacked=True, beat=False)), ("lamptest", dict(HOT, lampTest=True)),
              ("nosensor", dict(CALM, hasTemperature=False))]
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        assert rig.probe("[%s.designWidth, %s.designHeight]" % (WIN, WIN)) == list(SIZE)
        pieces = rig.probe(WIN + ".pieces.map(p => p.points)")
        assert [[tuple(p) for p in piece] for piece in pieces] == PIECES, "its pieces are not the design's: %s" % pieces
        spec = widgets.spec(rig, KEY)
        assert spec == widgets.spec_of(PIECES, *SIZE), spec
        assert widgets.spec_problems(spec) == [], widgets.spec_problems(spec)
        for name, readings in states:
            _give(rig, **readings)
            rig.wait_still(widgets.box(rig, KEY))
            assert widgets.spec(rig, KEY) == spec, "%s: the shape changed" % name
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-trefoil-%s.png" % name))
            assert not wrong, "%s (picture in %s): %s" % (name, SHOTS, wrong[:6])
        _give(rig, **CALM)
        for n, at in enumerate(HEARTS + [MIDDLE]):
            rig.move(*widgets.design(rig, KEY, *at))
            rig.wait_probe(WIN + ".pointedPiece", n, 5)
            rig.wait_still(widgets.box(rig, KEY))
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-trefoil-pointed-%d.png" % n))
            assert not wrong, "the pointer on piece %d (picture in %s): %s" % (n, SHOTS, wrong[:6])
        rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_reading_that_is_no_number_shows_a_dash(rig):
    """A reading that is not a number or is infinite (a sensor gone wrong)
    is shown as the dash and fills nothing, in the figures and in the long
    readings; the memory used is never under nothing."""
    mark = rig.mark()
    bad = '"NaN"', '"Infinity"', '"-Infinity"'
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, **dict(CALM, power="NaN", temperature="Infinity", keff="Infinity", load1="NaN", tempWarn="NaN", memUsed=-5))
        assert rig.probe(WIN + ".levels") == [0, 0.63, 0], rig.probe(WIN + ".levels")
        assert [_read(rig, n) for n in ("power", "outlet", "keff")] == ["0", "—", "—"]
        more = json.dumps(rig.probe(WIN + ".more"), ensure_ascii=False)
        assert not any(b.strip('"') in more for b in bad + ('"-0',)) and "-" not in more, more
        _give(rig, **dict(CALM, tempWarn="NaN"))
        assert rig.probe("[%s.more[2], %s.limitAt[2]]" % (WIN, WIN)) == [["NO", "LIMIT"], -1]
        _give(rig, **CALM)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
