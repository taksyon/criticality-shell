# tools/rig/checks/check_widget_tank.py
"""DECAY TANK, the desk widget of the timer
(modules/widgets/DecayTank.qml).

Its outline, figures, levels and lamps follow the shell's timer, in whole
seconds and one reading a second; its keys, presets, wheel and clicks work
that timer, and the line under the figures says first what they would do;
gone off it flashes until the bell is stopped; unseen it takes no reading
and does not hold Chrono's clock; and it says so when the timer is turned
off, has no reading or refuses a change.

A check that needs made-up readings sets the window's own properties
(`remaining`, `setMs`, `running`, ...), which follow services/Chrono.qml
until then; one that works the timer works the shell's own, and puts it
back as it found it."""

import contextlib
import json
import math
import os

import widgets

RIG = dict(widgets.RIG)

KEY = "tank"
WIN = widgets.win(KEY)
# where the pictures of a failure are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")
# a spot of bare desktop for the pointer to rest on, and one for the widget
REST, AT = (1500, 900), (700, 300)

# the design: what the upper tank holds stands between BRIM (full) and BED,
# what the lower one holds between CREST (full) and SILL
BRIM, BED, CREST, SILL = 102, 178, 204, 280
# the middle of the figures, of the upper tank under them, of the lower
# tank over its keys, and of the two flanges (design px)
FIGURES, UPPER, LOWER, TOP, BOTTOM = (110, 58), (110, 140), (110, 250), (110, 15), (110, 365)
REFUSAL = "chrono.json can't be read: fix it first"
# the Tear over the figures (out of sight between its runs: the probe's own find passes it by)
TEAR = ("(function walk(i) { if (i.objectName === 'tear') return i; for (let n = 0; n < i.children.length; n++) { const f = walk(i.children[n]); if (f) return f; } "
        "return null; })(%s.contentItem)" % WIN)


@contextlib.contextmanager
def _quiet(rig):
    """`with _quiet(rig):` and the shell may log no error meanwhile."""
    mark = rig.mark()
    yield
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


@contextlib.contextmanager
def _kept(rig, section, name):
    """`with _kept(rig, "appearance", "fontScale") as was:` puts that
    setting back as it was found, whatever happens."""
    was = rig.read_config()[section][name]
    try:
        yield was
    finally:
        rig.write_config({section: {name: was}})


@contextlib.contextmanager
def _timer(rig):
    """`with _timer(rig):` puts the shell's timer back as it was found,
    whatever happens: stopped, quiet, set as it was, and its plate away."""
    was = rig.probe("Chrono.setMs")
    try:
        yield
    finally:
        rig.probe("Chrono.set(%s)" % json.dumps(was))
        if rig.plates().get("chrono"):
            rig.ipc("timer", "close")
            rig.wait_plate("chrono", out=False)
        rig.move(*REST)


@contextlib.contextmanager
def _presets(rig, minutes):
    """`with _presets(rig, [5, 15, 25, 50]):` gives the timer plate those
    preset keys (timer.presets), and the ones it had back."""
    shown = lambda them: rig.wait_for(lambda: rig.probe("Array.from(Config.timer.presets)") == list(them), 10, what="timer.presets %s" % list(them))
    with _kept(rig, "timer", "presets") as was:
        rig.write_config({"timer": {"presets": list(minutes)}})
        shown(minutes)
        yield
    shown(was)


@contextlib.contextmanager
def _covered(rig):
    """`with _covered(rig):` has a fullscreen window over the tank, which is
    not live under it, and is seen again after."""
    try:
        rig.ctl("fullscreen", 1)
        rig.wait_probe(WIN + ".live", False, 5)
        yield
    finally:
        rig.ctl("fullscreen", 0)
    rig.wait_probe(WIN + ".live", True, 5)


def _give(rig, **readings):
    """Give the tank readings of the rig's own (from then on it reads the
    timer's no more): what it shows in the same moment."""
    body = "; ".join("w.%s = %s" % (name, json.dumps(value)) for name, value in readings.items())
    return rig.probe("(function(w) { %s; return w.shown; })(%s)" % (body, WIN))


def _item(name):
    """The probe expression of an item of the tank, by its objectName."""
    return "root.find(%s.contentItem, 'objectName', %s)" % (WIN, json.dumps(name))


def _in(rig, name, colour):
    """Whether the item's `color` is that name of Colours."""
    return rig.probe("Qt.colorEqual(%s.color, Colours.%s)" % (_item(name), colour))


def _key(rig, name):
    """Where on the screen a key of the tank is."""
    at = widgets.spot(rig, KEY, "objectName", name)
    assert at, "the key %s is not on the widget" % name
    return at


def _count(rig, name, target, signal):
    """A counter of a signal, made in the shell: the probe expression of
    it (`.n`)."""
    rig.probe("root.make('import QtQuick\\nimport qs.services\\nConnections { objectName: \"%s\"; property int n: 0; target: %s; "
              "function on%s() { n += 1; } }').objectName" % (name, target, signal))
    return "root.made.find(o => o.objectName === '%s')" % name


def _row(level, unit_y):
    """The whole px of the window a level of the design is drawn on."""
    return math.floor(level * unit_y + 0.5)


def _teal(p):
    return p[1] > p[0] + 60 and p[2] > p[0] + 50


def _red(p):
    return p[0] > p[1] + 60 and p[0] > p[2] + 60


def check_it_says_its_name(rig):
    """Out, the widget has its name on its top flange and beside it what
    the timer is set to."""
    with _quiet(rig), widgets.out(rig, KEY, at=AT):
        legend = rig.probe(WIN + ".legend")
        assert legend == "DECAY TANK", legend
        at = widgets.spot(rig, KEY, "text", legend)
        assert at, "%r is not on the widget" % legend
        assert at[1] < widgets.design(rig, KEY, 0, 30)[1], "the name is not on the top flange"
        assert widgets.read(rig, KEY, "set") == rig.probe("Chrono.format(Chrono.setMs, false)"), widgets.read(rig, KEY, "set")


def check_the_valve_opens_and_shuts_with_the_timer(rig):
    """Standing, the tank is two pieces with the desktop through the slot
    across its neck. Started, it is one piece in the same moment as it is
    drawn running, with the stream and the drip lamp in the neck; paused,
    two again in the moment it is drawn paused, the slot empty. Each
    outline is one the plugin takes, and the picture is that outline."""
    look = "(function(w) { %s; return [w.spec.split('poly:').length - 1, w.shown.phase, w.flowing]; })(" + WIN + ")"
    with _quiet(rig), _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        neck = widgets.design(rig, KEY, 110, 190)

        def held_to(state):
            problems = widgets.spec_problems(widgets.spec(rig, KEY))
            assert problems == [], "%s: %s" % (state, problems)
            rig.wait_for(lambda: widgets.magenta(rig.pixel(*neck)) == (state != "running"), 5, what="the neck of a tank that is %s" % state)
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-tank-%s.png" % state))
            assert not wrong, "%s (picture in %s): %s" % (state, SHOTS, wrong[:6])
            in_neck = [widgets.read(rig, KEY, name, "visible") for name in ("stream", "drip")]
            assert in_neck == ([True, True] if state == "running" else [None, None]), "%s: the stream and the drip lamp are %s" % (state, in_neck)
        assert rig.probe(look % "Chrono.set(1500000)") == [2, "set", False]
        held_to("standing")
        got = rig.probe(look % "Chrono.start()")
        assert got == [1, "running", True], "started, the outline and what is drawn are %s in the same moment" % got
        held_to("running")
        got = rig.probe(look % "Chrono.pause()")
        assert got == [2, "paused", False], "paused, the outline and what is drawn are %s in the same moment" % got
        held_to("paused")


def check_the_figures_tear_once_as_the_valve_opens(rig):
    """As the timer starts the figures tear once: not for a second that
    goes by, not as it is paused, not for a start that happened unseen and
    not with animations off. What tears is the figures, with room in the
    upper tank for a band pushed aside; while they tear nothing is drawn
    outside the outline, and a tear is cut short when the tank is covered."""
    runs = lambda: rig.probe(TEAR + ".runs")
    with _quiet(rig), _kept(rig, "appearance", "animationSpeed") as speed, widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, setMs=1500000, remaining=1500000, running=False, paused=False, ringing=False, loaded=True, enabled=True)
        n = runs()
        _give(rig, running=True)
        assert speed > 0 and runs() == n + 1, "started, the figures tore %d times" % (runs() - n)
        assert rig.probe("%s.target === %s" % (TEAR, _item("figures"))) is True, "what tears is not the figures"
        x, y, w, h, shove = rig.probe("(function(f, t) { return [f.x, f.y, f.width, f.height, t.shove]; })(%s, %s)" % (_item("figures"), TEAR))
        upper = widgets.outline(rig, KEY)[0]
        off = [(cx, cy) for cx in (x - shove, x + w + shove) for cy in (y, y + h) if not widgets.inside(upper, cx, cy)]
        assert shove >= 1 and not off, "a band of the figures pushed %s px aside leaves the glass at %s" % (shove, off)
        rig.wait_probe(TEAR + ".active", False, 5)
        _give(rig, remaining=1499000)
        _give(rig, running=False, paused=True)
        assert runs() == n + 1, "the figures tore for a second gone by, or as the timer was paused"
        _give(rig, running=True, paused=False)
        assert runs() == n + 2, "started again, the figures tore %d times" % (runs() - n - 1)
        rig.wait_probe(TEAR + ".active", False, 5)
        # unseen: nothing, and none owed when it is seen again
        _give(rig, running=False, paused=True)
        with _covered(rig):
            _give(rig, running=True, paused=False)
            rig.settle(0.3)
            assert runs() == n + 2, "the figures tore unseen"
        rig.wait_probe(WIN + ".shown.phase", "running", 5)
        assert runs() == n + 2, "seen again, the figures tore for a start that happened unseen"
        # animations off
        _give(rig, running=False, paused=True)
        rig.write_config({"appearance": {"animationSpeed": 0}})
        rig.wait_probe("Tokens.anim.speed", 0, 10)
        _give(rig, running=True, paused=False)
        assert rig.probe(WIN + ".shown.phase") == "running" and runs() == n + 2, "the figures tore with animations off"
        rig.write_config({"appearance": {"animationSpeed": speed}})
        rig.wait_probe("Tokens.anim.speed > 0", True, 10)
        # a long tear, looked at while it runs, and then covered
        rig.probe(TEAR + ".run(240)")
        for _ in range(3):
            assert rig.probe(TEAR + ".active") is True, "the tear was over before it was looked at"
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-tank-tear.png"))
            assert not wrong, "torn (picture in %s): %s" % (SHOTS, wrong[:6])
        with _covered(rig):
            assert rig.probe(TEAR + ".active") is False, "covered, the figures go on tearing"
    rig.wait_probe("Tokens.anim.speed > 0", True, 10)


def check_the_figures_and_their_colour_follow_the_timer(rig):
    """Set, the figures are white and the line under them says READY;
    running, teal, and the line says when the timer ends, as the shell's
    clock writes a time of day; paused, amber and PAUSED; gone off, red and
    TIME UP, with the whole edge red; stopped at nothing, white and DONE.
    The top flange says what it is set to throughout, and the middle key
    shows what it would do, lit while the timer runs or rings."""
    with _quiet(rig), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        ends = rig.probe("new Date(2026, 0, 1, 21, 30).getTime()")
        edge = widgets.design(rig, KEY, 0.5, 20)
        _give(rig, setMs=1500000, twentyFour=True, loaded=True, enabled=True)
        for readings, phase, figures, colour, says, tone, icon in (
            (dict(running=False, paused=False, ringing=False, remaining=1500000, endsAt=0), "set", "25:00", "displayText", "READY", "displayLabel", "play_arrow"),
            (dict(running=True, remaining=1062000, endsAt=ends), "running", "17:42", "displayCoolant", "ENDS 21:30", "displayLabel", "pause"),
            (dict(running=False, paused=True, endsAt=0), "paused", "17:42", "displayHazard", "PAUSED", "displayHazard", "play_arrow"),
            (dict(paused=False, ringing=True, remaining=0), "ringing", "00:00", "displayAccent", "TIME UP", "displayAccent", "notifications_off"),
            (dict(ringing=False), "set", "00:00", "displayText", "DONE", "displayLabel", "play_arrow"),
        ):
            shown = _give(rig, **readings)
            assert shown["phase"] == phase, "%s: shown as %s" % (readings, shown)
            assert widgets.read(rig, KEY, "figures") == figures, "%s: the figures are %r" % (phase, widgets.read(rig, KEY, "figures"))
            assert _in(rig, "figures", colour), "%s: the figures are not in %s" % (phase, colour)
            assert widgets.read(rig, KEY, "readout") == says, "%s: the line says %r" % (phase, widgets.read(rig, KEY, "readout"))
            rig.wait_for(lambda: _in(rig, "readout", tone), 5, what="%s: the line in %s" % (phase, tone))
            assert widgets.read(rig, KEY, "set") == "25:00", widgets.read(rig, KEY, "set")
            key = [widgets.read(rig, KEY, "toggle", "icon"), widgets.read(rig, KEY, "toggle", "lit")]
            assert key == [icon, phase in ("running", "ringing")], "%s: the middle key shows %s" % (phase, key)
            assert rig.probe(WIN + ".alarm") is (phase == "ringing"), "%s: the alarm edge" % phase
            rig.wait_for(lambda: _red(rig.pixel(*edge)) == (phase == "ringing"), 5, what="%s: the edge %s" % (phase, "red" if phase == "ringing" else "in its own colour"))
        # a clock that counts to twelve
        assert _give(rig, running=True, remaining=1062000, endsAt=ends, twentyFour=False)["ends"] == "9:30 PM"
        assert widgets.read(rig, KEY, "readout") == "ENDS 9:30 PM", widgets.read(rig, KEY, "readout")
        # (a timer the rig says runs, with no moment to end at)
        _give(rig, endsAt=0)
        assert widgets.read(rig, KEY, "readout") == "RUNNING", widgets.read(rig, KEY, "readout")


def check_hours_are_written_round_an_h(rig):
    """Up to 99:59 the figures are minutes and seconds, the second the
    timer is in counted whole; from 100 minutes they are hours and minutes
    round an h. Whatever they say, they stand inside the upper tank; the
    flange writes the setting as the plate does."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, setMs=360000000, running=False, paused=True, ringing=False, loaded=True, enabled=True)
        box = widgets.box(rig, KEY)
        upper = widgets.outline(rig, KEY)[0]
        for ms, figures in ((500, "00:01"), (59000, "00:59"), (59001, "01:00"), (3600000, "60:00"), (5999000, "99:59"), (6000000, "1h40"),
                            (6059000, "1h40"), (7199001, "2h00"), (45296000, "12h34"), (360000000, "100h00")):
            _give(rig, remaining=ms)
            assert widgets.read(rig, KEY, "figures") == figures, "%d ms are written %r" % (ms, widgets.read(rig, KEY, "figures"))
            x, y, w, h = rig.probe("(function(f) { return [f.x, f.y, f.width, f.height]; })(%s)" % _item("figures"))
            assert all(widgets.inside(upper, px, py) for px in (x, x + w) for py in (y, y + h)), "%r leaves the upper tank: %s" % (figures, (x, y, w, h))
            assert abs(x + w / 2.0 - box[2] / 2.0) <= 1, "%r is not in the middle: %s" % (figures, (x, w))
        assert widgets.read(rig, KEY, "set") == "100:00:00", widgets.read(rig, KEY, "set")
        _give(rig, setMs=6000000, remaining=6000000)
        assert widgets.read(rig, KEY, "set") == "1:40:00", widgets.read(rig, KEY, "set")


def check_the_levels_follow_what_is_left(rig):
    """The upper tank's surface falls from its brim to its bed with the
    share of the set time that is left, the lower tank's rises from floor
    to crest with the share that is gone: each a bright teal line on a whole
    px, drawn where its level says. A tank that holds nothing has none."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        unit_y = rig.probe(WIN + ".unitY")
        box = widgets.box(rig, KEY)
        _give(rig, setMs=1500000, running=False, paused=True, ringing=False, loaded=True, enabled=True)
        for ms in (1500000, 1062000, 750000, 20000, 0):
            _give(rig, remaining=ms)
            share = ms / 1500000.0
            for tank, level, foot in (("upper", BED - (BED - BRIM) * share, BED), ("lower", SILL - (SILL - CREST) * (1 - share), SILL)):
                row = _row(level, unit_y)
                holds = _row(foot, unit_y) - row >= 1
                got = rig.probe("[%s.level * %s.unitY, %s.holding]" % (_item(tank), WIN, _item(tank)))
                assert abs(got[0] - row) < 0.01 and got[1] is holds, "%d of 25:00 left: the %s tank's level is at %s, holding %s; row %d" % (ms / 1000, tank, got[0], got[1], row)
                surface = widgets.read(rig, KEY, tank + "-surface", "y")
                assert surface == (row if holds else None), "%d of 25:00 left: the %s tank's surface is at %s, not %s" % (ms / 1000, tank, surface, row if holds else None)
                x = box[0] + box[2] / 2.0 - 8
                if holds:
                    rig.wait_for(lambda: _teal(rig.pixel(x, box[1] + row)), 5, what="the %s tank's surface drawn on row %d" % (tank, row))
                    assert not _teal(rig.pixel(x, box[1] + row - 3)), "the %s tank is lit over its surface" % tank


def check_the_stream_and_the_drip_lamp(rig):
    """Running, a stream falls from the upper tank's bed to the lower
    tank's surface, its dashes a third of their pitch further down each
    second, and the drip lamp in the neck is lit every other second."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        unit_y = rig.probe(WIN + ".unitY")
        lamp = widgets.design(rig, KEY, 110, 190)
        _give(rig, setMs=1500000, running=True, paused=False, ringing=False, loaded=True, enabled=True, remaining=1062000)
        pitch = widgets.read(rig, KEY, "stream", "pitch")
        fall = _row(SILL - (SILL - CREST) * (1 - 1062 / 1500.0), unit_y) - _row(BED, unit_y)
        assert widgets.read(rig, KEY, "stream", "height") == fall, "the stream is %s px long, not %d" % (widgets.read(rig, KEY, "stream", "height"), fall)
        for left, lit, step in ((1062, True, 2), (1061, False, 0), (1060, True, 1), (1059, False, 2)):
            _give(rig, remaining=left * 1000)
            assert widgets.read(rig, KEY, "drip", "lit") is lit, "with %d s left the drip lamp is %s" % (left, "lit" if not lit else "dark")
            rig.wait_for(lambda: _teal(rig.pixel(*lamp)) == lit, 5, what="the drip lamp %s" % ("lit" if lit else "dark"))
            got = widgets.read(rig, KEY, "stream", "step")
            assert abs(got - step * pitch / 3.0) < 0.01, "with %d s left the dashes stand %s px down their pitch of %s" % (left, got, pitch)


def check_it_steps_once_a_second(rig):
    """A timer that runs: what the tank shows is taken anew once a second,
    though Chrono's clock ticks five times in one. Standing, nothing is
    taken at all."""
    with _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        steps = _count(rig, "tank-steps", WIN, "ShownChanged")
        ticks = _count(rig, "tank-ticks", "Chrono", "NowChanged")
        zero = "[%s.n = 0, %s.n = 0]" % (steps, ticks)
        rig.probe("Chrono.set(600000)")
        rig.wait_probe(WIN + ".shown.span", 600, 5)
        rig.probe(zero)
        rig.settle(1.2)
        assert rig.probe("[%s.n, %s.n]" % (steps, ticks)) == [0, 0], "standing, readings were taken: %s" % rig.probe("[%s.n, %s.n]" % (steps, ticks))
        rig.probe("Chrono.start()")
        rig.wait_for(lambda: rig.probe(WIN + ".shown.left") < 600, 5, what="the first second gone")
        rig.probe(zero)
        rig.settle(3.0)
        taken, ticked = rig.probe("[%s.n, %s.n]" % (steps, ticks))
        assert 2 <= taken <= 4, "in three seconds %d readings were taken" % taken
        assert ticked >= 10, "Chrono's clock ticked only %d times in three seconds" % ticked
        assert rig.probe("%s.text === Chrono.format(Chrono.remaining, false)" % _item("figures")), widgets.read(rig, KEY, "figures")


def check_it_holds_the_clock_only_while_it_is_seen_and_runs(rig):
    """The tank counts itself among Chrono's watchers while the timer runs
    and it is seen, and not while it stands or a fullscreen window covers
    it; put away while the timer runs, it gives its count back."""
    base = rig.probe("Chrono.watchers")
    watchers = lambda n, what: rig.wait_for(lambda: rig.probe("Chrono.watchers") == base + n, 5, what="%d of Chrono's watchers %s" % (n, what))
    with _timer(rig):
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            rig.probe("Chrono.set(600000)")
            rig.settle(0.3)
            watchers(0, "while the timer stands")
            rig.probe("Chrono.start()")
            watchers(1, "while it runs")
            with _covered(rig):
                watchers(0, "while the tank is covered")
            watchers(1, "once it is seen again")
            rig.probe("Chrono.pause()")
            watchers(0, "while it is paused")
            rig.probe("Chrono.start()")
            watchers(1, "while it runs again")
        watchers(0, "once the tank is put away")


def check_unseen_it_takes_no_reading(rig):
    """While a fullscreen window covers its screen the tank is not live: a
    new reading changes nothing that is shown. The outline still follows
    `running`, and nothing is drawn in a neck that is desktop. Seen again,
    it shows the last reading."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        shown = _give(rig, setMs=1500000, remaining=1062000, running=True, paused=False, ringing=False, loaded=True, enabled=True)
        assert (shown["phase"], shown["left"]) == ("running", 1062), shown
        with _covered(rig):
            assert _give(rig, remaining=600000, running=False, paused=True) == shown, "a reading was taken unseen"
            rig.settle(0.5)
            assert rig.probe(WIN + ".shown") == shown, "a reading was taken unseen"
            assert widgets.spec(rig, KEY).count("poly:") == 2, "unseen, the outline did not follow the timer"
            assert rig.probe(WIN + ".flowing") is False, "the stream is drawn over the desktop in the neck"
        rig.wait_for(lambda: rig.probe("[%s.shown.phase, %s.shown.left]" % (WIN, WIN)) == ["paused", 600], 5, what="the last reading shown once it is seen again")
        assert widgets.read(rig, KEY, "figures") == "10:00", widgets.read(rig, KEY, "figures")


def check_the_keys_start_pause_and_trim_it(rig):
    """The middle key starts the timer and pauses it. A minute more is a
    minute more of what is left, running or paused, and of the setting
    while it stands at that; a minute less is not offered while it runs,
    and never takes the setting under a minute."""
    with _quiet(rig), _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.probe("Chrono.set(1500000)")
        offered = lambda name, want: rig.wait_for(lambda: widgets.read(rig, KEY, name, "enabled") is want, 5, what="the key %s %s" % (name, "offered" if want else "not offered"))
        rig.click(*_key(rig, "toggle"))
        rig.wait_probe("Chrono.running", True, 5)
        offered("minus", False)
        rig.click(*_key(rig, "minus"))
        rig.click(*_key(rig, "plus"))
        rig.wait_probe("Chrono.setMs", 1560000, 5)
        assert rig.probe("Chrono.running && Chrono.remaining > 1550000 && Chrono.remaining <= 1560000"), "a minute more of a running timer left %s" % rig.probe("Chrono.remaining")
        rig.click(*_key(rig, "toggle"))
        rig.wait_probe("[Chrono.running, Chrono.paused]", [False, True], 5)
        left = rig.probe("Chrono.remaining")
        offered("minus", True)
        rig.click(*_key(rig, "minus"))
        rig.wait_probe("[Chrono.remaining, Chrono.setMs, Chrono.paused]", [left - 60000, 1560000, True], 5)
        rig.click(*_key(rig, "plus"))
        rig.wait_probe("[Chrono.remaining, Chrono.setMs, Chrono.paused]", [left, 1560000, True], 5)
        # standing at what it is set to: the setting itself, down to a minute
        rig.probe("Chrono.set(150000)")
        rig.wait_probe(WIN + ".shown.span", 150, 5)
        rig.click(*_key(rig, "plus"))
        rig.wait_probe("[Chrono.setMs, Chrono.remaining, Chrono.running]", [210000, 210000, False], 5)
        rig.click(*_key(rig, "minus"))
        rig.click(*_key(rig, "minus"))
        rig.wait_probe("[Chrono.setMs, Chrono.remaining]", [90000, 90000], 5)
        offered("minus", False)
        rig.click(*_key(rig, "minus"))
        rig.settle(0.3)
        assert rig.probe("[Chrono.setMs, Chrono.running]") == [90000, False], "a minute less took the setting to %s" % rig.probe("Chrono.setMs")


def check_a_preset_sets_the_timer_and_starts_it(rig):
    """The bottom flange carries the timer plate's presets (timer.presets:
    the first four, whole minutes, whole hours written as hours), two to
    each side with its middle bare. A click on one sets the timer to it
    and starts it, and it is lit while the timer runs from it."""
    name = lambda i: "preset-%d" % i
    with _quiet(rig), _timer(rig):
        with _presets(rig, [5, 15, 25, 50]), widgets.out(rig, KEY, at=AT):
            assert [widgets.read(rig, KEY, name(i)) for i in range(4)] == ["5", "15", "25", "50"]
            unit = rig.probe(WIN + ".unit")
            spans = [rig.probe("(function(k) { return [k.x, k.x + k.width]; })(%s)" % _item(name(i))) for i in range(4)]
            assert spans[0][1] <= spans[1][0] and spans[1][1] <= 96 * unit and spans[2][0] >= 124 * unit and spans[2][1] <= spans[3][0], "the presets stand at %s" % spans
            lit = lambda: [widgets.read(rig, KEY, name(i), "lit") for i in range(4)]
            assert lit() == [False] * 4, lit()
            rig.click(*_key(rig, name(2)))
            rig.wait_probe("[Chrono.setMs, Chrono.running]", [1500000, True], 5)
            rig.wait_for(lambda: lit() == [False, False, True, False], 5, what="the preset the timer runs from lit")
            rig.click(*_key(rig, name(0)))
            rig.wait_probe("[Chrono.setMs, Chrono.running]", [300000, True], 5)
            rig.wait_for(lambda: lit() == [True, False, False, False], 5, what="the other preset lit")
            rig.probe("Chrono.pause()")
            rig.wait_for(lambda: lit() == [False] * 4, 5, what="no preset lit on a timer that stands")
        with _presets(rig, [90, 120, 0]), widgets.out(rig, KEY, at=AT):
            assert [widgets.read(rig, KEY, name(i)) for i in range(4)] == ["90", "2H", None, None]
            rig.click(*_key(rig, name(1)))
            rig.wait_probe("[Chrono.setMs, Chrono.running]", [7200000, True], 5)


def check_the_wheel_over_the_upper_tank_sets_it(rig):
    """With the pointer on the upper tank the wheel sets a timer that
    stands, a minute a notch, up for more, and never to under a minute;
    paused, it is a minute of what is left. Over the lower tank it turns
    nothing, and a timer that runs is not set under the hand."""
    with _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.probe("Chrono.set(1500000)")
        upper = widgets.design(rig, KEY, *UPPER)
        rig.move(*upper)
        rig.wait_probe(WIN + ".zone", "upper", 5)
        rig.wheel(-1)
        rig.wait_probe("Chrono.setMs", 1560000, 5)
        rig.wheel(-2)
        rig.wait_probe("Chrono.setMs", 1680000, 5)
        rig.wheel(3)
        rig.wait_probe("[Chrono.setMs, Chrono.remaining, Chrono.running]", [1500000, 1500000, False], 5)
        rig.move(*widgets.design(rig, KEY, *FIGURES))
        rig.wait_probe(WIN + ".zone", "figures", 5)
        rig.wheel(1)
        rig.wait_probe("Chrono.setMs", 1440000, 5)
        rig.move(*widgets.design(rig, KEY, *LOWER))
        rig.wait_probe(WIN + ".zone", "", 5)
        rig.wheel(-1)
        rig.settle(0.3)
        assert rig.probe("Chrono.setMs") == 1440000, "the wheel over the lower tank set the timer to %s" % rig.probe("Chrono.setMs")
        rig.probe("Chrono.set(120000)")
        rig.move(*upper)
        rig.wait_probe(WIN + ".zone", "upper", 5)
        rig.wheel(1)
        rig.wait_probe("Chrono.setMs", 60000, 5)
        rig.wheel(1)
        rig.settle(0.3)
        assert rig.probe("Chrono.setMs") == 60000, "the wheel took the setting to %s" % rig.probe("Chrono.setMs")
        rig.probe("(function() { Chrono.set(1500000); Chrono.start(); })()")
        rig.wait_probe(WIN + ".shown.phase", "running", 5)
        rig.wheel(-1)
        rig.settle(0.3)
        assert rig.probe("[Chrono.setMs, Chrono.running]") == [1500000, True], "the wheel set a timer that runs: %s" % rig.probe("Chrono.setMs")
        rig.probe("Chrono.pause()")
        rig.wait_probe("Chrono.paused", True, 5)
        left = rig.probe("Chrono.remaining")
        rig.wheel(1)
        rig.wait_probe("[Chrono.remaining, Chrono.paused]", [left - 60000, True], 5)
        rig.wheel(-1)
        rig.wait_probe("[Chrono.remaining, Chrono.paused]", [left, True], 5)


def check_a_right_click_on_the_upper_tank_resets_it(rig):
    """A right click on the upper tank puts the timer back to what it is
    set to, stopped, paused or running; one on the lower tank or on a
    flange does nothing."""
    with _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.probe("(function() { Chrono.set(1500000); Chrono.start(); })()")
        rig.wait_for(lambda: rig.probe(WIN + ".shown.left") < 1500, 5, what="a second gone")
        rig.probe("Chrono.pause()")
        rig.wait_probe("Chrono.paused", True, 5)
        for where in (LOWER, TOP, BOTTOM):
            rig.click(*widgets.design(rig, KEY, *where), button="right")
        rig.settle(0.4)
        assert rig.probe("Chrono.paused") is True, "a right click off the upper tank reset the timer"
        rig.click(*widgets.design(rig, KEY, *UPPER), button="right")
        rig.wait_probe("[Chrono.paused, Chrono.running, Chrono.remaining]", [False, False, 1500000], 5)
        rig.probe("Chrono.start()")
        rig.wait_probe(WIN + ".shown.phase", "running", 5)
        rig.click(*widgets.design(rig, KEY, *FIGURES), button="right")
        rig.wait_probe("[Chrono.running, Chrono.remaining]", [False, 1500000], 5)
        assert rig.plates()["chrono"] is False, "a right click on the figures opened the timer plate"


def check_a_click_on_the_figures_opens_the_timer_plate(rig):
    """A click on the figures brings the timer's plate out, on the timer;
    one on the rest of the body opens nothing."""
    with _quiet(rig), _timer(rig), widgets.out(rig, KEY, at=AT):
        assert rig.plates()["chrono"] is False
        for where in (UPPER, LOWER, TOP, BOTTOM):
            rig.click(*widgets.design(rig, KEY, *where))
        rig.settle(0.4)
        assert rig.plates()["chrono"] is False, "a click on the bare body opened the timer plate"
        rig.click(*widgets.design(rig, KEY, *FIGURES))
        rig.wait_plate("chrono")
        assert rig.probe("root.panel('chrono', '').mode") == "timer", "the plate came out on %s" % rig.probe("root.panel('chrono', '').mode")


def check_the_line_under_the_figures_says_what_the_hand_would_do(rig):
    """With the pointer on a key, a preset, the figures or the upper tank,
    the line under the figures says what the hand would do there, as the
    timer stands; off them it says how the timer stands again."""
    with _timer(rig), _presets(rig, [5, 15, 25, 50]), widgets.out(rig, KEY, at=AT):
        rig.probe("Chrono.set(1500000)")
        design = lambda where: widgets.design(rig, KEY, *where)

        def says(where, want):
            rig.move(*where)
            rig.wait_for(lambda: widgets.read(rig, KEY, "readout") == want, 5, what="%r under the figures, which say %r" % (want, widgets.read(rig, KEY, "readout")))
        says(REST, "READY")
        says(_key(rig, "toggle"), "START")
        says(_key(rig, "plus"), "1 MIN MORE")
        says(_key(rig, "minus"), "1 MIN LESS")
        says(_key(rig, "preset-2"), "RUN 25 MIN")
        says(design(FIGURES), "OPEN TIMER")
        says(design(UPPER), "WHEEL ±1 MIN")
        rig.wait_for(lambda: _in(rig, "readout", "displayText"), 5, what="the hand's line in the text colour")
        rig.wait_for(lambda: _in(rig, "set", "bright"), 5, what="the setting bright where the wheel would set it")
        says(design(LOWER), "READY")
        rig.wait_for(lambda: _in(rig, "set", "label"), 5, what="the setting as it was, off the upper tank")
        says(design(TOP), "READY")
        rig.probe("Chrono.start()")
        rig.wait_probe(WIN + ".shown.phase", "running", 5)
        says(_key(rig, "toggle"), "PAUSE")
        says(design(UPPER), "RIGHT: RESET")
        rig.probe("Chrono.pause()")
        says(_key(rig, "toggle"), "RESUME")
        says(REST, "PAUSED")
        rig.probe("(function() { Chrono.leftMs = 0; Chrono.ringing = true; })()")
        says(_key(rig, "toggle"), "STOP BELL")
        says(_key(rig, "plus"), "SNOOZE 1 MIN")
        says(REST, "TIME UP")


def check_gone_off_it_flashes_until_the_bell_is_stopped(rig):
    """A timer that has gone off: the tank's edge and figures are red, the
    lower tank is full, red, and flashes on the ambient tick. A click on
    the bare body stops the bell; so does the middle key, which also puts
    the timer back to what it was set to; a minute more, by its key or by
    the wheel turned up, is a snooze."""
    ring = lambda: (rig.probe("(function() { Chrono.set(1500000); Chrono.leftMs = 0; Chrono.ringing = true; })()"), rig.wait_probe(WIN + ".shown.phase", "ringing", 5))
    with _quiet(rig), _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        unit_y = rig.probe(WIN + ".unitY")
        ring()
        assert rig.probe("[%s.alarm, %s.flashing]" % (WIN, WIN)) == [True, True]
        assert widgets.read(rig, KEY, "figures") == "00:00" and _in(rig, "figures", "displayAccent")
        assert widgets.read(rig, KEY, "lower-surface", "y") == _row(CREST, unit_y) and widgets.read(rig, KEY, "upper-surface", "y") is None
        assert rig.probe("Qt.colorEqual(%s.tint, Colours.displayAccent) && Qt.colorEqual(%s.tint, Colours.displayCoolant)" % (_item("lower"), _item("upper")))
        assert widgets.spec_problems(widgets.spec(rig, KEY)) == [] and widgets.spec(rig, KEY).count("poly:") == 2
        wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-tank-ringing.png"))
        assert not wrong, "gone off (picture in %s): %s" % (SHOTS, wrong[:6])
        # the flash, and the lower tank lit and dim with it
        both = "[%s.glare, %s.strength > 1]" % (WIN, _item("lower"))
        for lit in (False, True, False):
            rig.wait_probe(both, [lit, lit], 5)
        # the bare body: the bell stops, and the timer stands at nothing
        rig.click(*widgets.design(rig, KEY, *BOTTOM))
        rig.wait_probe("Chrono.ringing", False, 5)
        rig.wait_probe("[%s.shown.phase, %s.alarm, %s.flashing]" % (WIN, WIN, WIN), ["set", False, False], 5)
        assert widgets.read(rig, KEY, "figures") == "00:00" and rig.probe("Chrono.remaining") == 0
        # the middle key: stopped and back to what it was set to
        ring()
        rig.click(*_key(rig, "toggle"))
        rig.wait_probe("[Chrono.ringing, Chrono.running, Chrono.remaining]", [False, False, 1500000], 5)
        # a minute more: it runs for a minute, and rings again then
        ring()
        rig.click(*_key(rig, "plus"))
        rig.wait_probe("[Chrono.ringing, Chrono.running, Chrono.setMs]", [False, True, 60000], 5)
        # so is the wheel turned up over the upper tank; turned down it is nothing
        ring()
        rig.move(*widgets.design(rig, KEY, *UPPER))
        rig.wait_probe(WIN + ".zone", "upper", 5)
        rig.wheel(1)
        rig.settle(0.3)
        assert rig.probe("[Chrono.ringing, Chrono.running]") == [True, False], "the wheel turned down did something to a timer gone off"
        rig.wheel(-1)
        rig.wait_probe("[Chrono.ringing, Chrono.running, Chrono.setMs]", [False, True, 60000], 5)


def check_with_the_bar_hidden_it_still_flashes(rig):
    """The ambient tick runs only while something counts itself in
    (Pulse.users), and with the bar hidden nothing else need: a tank that
    has gone off counts itself in while it flashes, so it flashes as it
    does with the bar up, and out again once the bell is stopped, so the
    tick stops."""
    assert rig.probe("Pulse.running") is True, "the ambient tick is stopped"
    with _quiet(rig), _timer(rig), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        # (a hidden bar still shows under a pointer at its edge: REST is not)
        rig.ipc("bar", "toggle")
        try:
            rig.wait_probe("Pulse.ticking", False, 10)
            rig.probe("(function() { Chrono.set(1500000); Chrono.leftMs = 0; Chrono.ringing = true; })()")
            rig.wait_probe(WIN + ".shown.phase", "ringing", 5)
            got = rig.probe("[%s.flashing, %s.pulseCounted, Pulse.ticking]" % (WIN, WIN))
            assert got == [True, True, True], "the tank did not keep the tick going as it flashed: flashing, counted in, ticking = %s" % got
            for lit in (False, True, False):
                rig.wait_probe(WIN + ".glare", lit, 5)
            rig.probe("Chrono.quiet()")
            rig.wait_probe("[%s.shown.phase, %s.flashing]" % (WIN, WIN), ["set", False], 5)
            assert rig.probe(WIN + ".pulseCounted") is False, "the tank is still counted in with its bell stopped"
            rig.wait_probe("Pulse.ticking", False, 3)
        finally:
            rig.ipc("bar", "toggle")
    rig.wait_probe("Pulse.ticking", True, 10)


def check_with_the_tick_stopped_a_reading_is_shown_at_once(rig):
    """With the ambient tick stopped (appearance.ambientFps 0) a timer that
    runs still steps, for it goes by Chrono's clock; a reading given is
    shown whole in the moment it is given; and a timer that has gone off
    does not flash but stands lit, whatever the flash's last turn was."""
    with _kept(rig, "appearance", "ambientFps") as fps, _timer(rig), widgets.out(rig, KEY, at=AT):
        assert fps > 0 and rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
        rig.move(*REST)
        unit_y = rig.probe(WIN + ".unitY")
        rig.write_config({"appearance": {"ambientFps": 0}})
        rig.wait_probe("Pulse.running", False, 10)
        rig.probe("(function() { Chrono.set(600000); Chrono.start(); })()")
        rig.wait_for(lambda: rig.probe(WIN + ".shown.left") < 600, 5, what="a second gone on a timer that runs")
        rig.probe("Chrono.pause()")
        got = rig.probe("(function(w) { w.setMs = 1500000; w.paused = true; w.remaining = 750000; return [w.shown.phase, w.shown.left, w.upperLevel * w.unitY]; })(%s)" % WIN)
        assert got == ["paused", 750, _row(BED - (BED - BRIM) / 2.0, unit_y)], "with no tick a reading is not shown at once: %s" % got
        shown = _give(rig, paused=False, ringing=True, remaining=0)
        assert shown["phase"] == "ringing", shown
        rig.probe(WIN + ".flash = false")
        assert rig.probe("[%s.flashing, %s.glare]" % (WIN, WIN)) == [False, True], "with no tick a tank gone off does not stand lit"
        assert widgets.read(rig, KEY, "lower", "strength") > 1, "with no tick the lower tank is lit %s" % widgets.read(rig, KEY, "lower", "strength")
    rig.wait_probe("Pulse.running", True, 10)


def check_the_lamp_test_lights_it(rig):
    """Under the lamp test the figures are 88:88, and the middle key, the
    presets and the drip lamp are lit; after it they are as before."""
    with _presets(rig, [5, 15, 25, 50]), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        lamps = lambda: [widgets.read(rig, KEY, name, "lit") for name in ("toggle", "preset-0", "preset-1", "preset-2", "preset-3", "drip")]
        _give(rig, setMs=1500000, remaining=1061000, running=True, paused=False, ringing=False, loaded=True, enabled=True)
        assert widgets.read(rig, KEY, "figures") == "17:41" and lamps() == [True, False, False, True, False, False], lamps()
        assert _give(rig, lampTest=True)["test"] is True
        assert widgets.read(rig, KEY, "figures") == "88:88", widgets.read(rig, KEY, "figures")
        assert lamps() == [True] * 6, lamps()
        _give(rig, running=False)
        assert widgets.read(rig, KEY, "figures") == "88:88" and lamps() == [True] * 5 + [None], lamps()
        _give(rig, lampTest=False)
        assert widgets.read(rig, KEY, "figures") == "17:41" and lamps() == [False] * 5 + [None], lamps()


def check_dark_while_the_timer_is_turned_off(rig):
    """With timer.enabled off the tank is dark: no figures, no setting, no
    charge, every key dim, and the line says TIMER OFF. Nothing on it does
    anything, and it does not hold Chrono's clock for a timer that runs
    all the same. Turned on again it shows the timer."""
    base = rig.probe("Chrono.watchers")
    keys = ("minus", "toggle", "plus", "preset-0")
    with _quiet(rig), _kept(rig, "timer", "enabled") as enabled, _timer(rig), widgets.out(rig, KEY, at=AT):
        assert enabled is True, "the timer is turned off to begin with"
        rig.probe("Chrono.set(1500000)")
        rig.wait_probe(WIN + ".shown.span", 1500, 5)
        rig.write_config({"timer": {"enabled": False}})
        rig.wait_probe(WIN + ".shown.phase", "off", 10)
        assert widgets.read(rig, KEY, "figures") == "    " and widgets.read(rig, KEY, "readout") == "TIMER OFF"
        gone = [widgets.read(rig, KEY, name, "visible") for name in ("set", "upper-surface", "lower-surface", "refusal")]
        assert gone == [None] * 4, "dark, it still shows %s" % gone
        assert [widgets.read(rig, KEY, name, "enabled") for name in keys] == [False] * 4
        rig.wait_still(widgets.box(rig, KEY))
        wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-tank-off.png"))
        assert not wrong, "dark (picture in %s): %s" % (SHOTS, wrong[:6])
        for name in keys:
            rig.click(*_key(rig, name))
        rig.click(*widgets.design(rig, KEY, *FIGURES))
        rig.click(*widgets.design(rig, KEY, *UPPER), button="right")
        rig.wheel(-1)
        rig.settle(0.4)
        assert rig.probe("[Chrono.setMs, Chrono.remaining, Chrono.running]") == [1500000, 1500000, False], "dark, the hand still worked the timer"
        assert rig.plates()["chrono"] is False
        assert widgets.read(rig, KEY, "readout") == "TIMER OFF", "dark, the line says %r under the pointer" % widgets.read(rig, KEY, "readout")
        rig.probe("Chrono.start()")
        rig.settle(0.5)
        assert rig.probe("[Chrono.watchers, %s.shown.phase, %s.flowing]" % (WIN, WIN)) == [base, "off", False]
        rig.write_config({"timer": {"enabled": True}})
        rig.wait_probe(WIN + ".shown.phase", "running", 10)
        rig.wait_for(lambda: rig.probe("Chrono.watchers") == base + 1, 5, what="the clock held again")
    rig.wait_probe("Config.timer.enabled", True, 10)


def check_with_no_reading_it_says_so(rig):
    """Before Chrono has read its file, and with figures that are no time,
    the tank shows dashes, NO DATA and no charge, and its keys are dim;
    with a reading again it shows it."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, setMs=1500000, remaining=1062000, running=False, paused=True, ringing=False, loaded=True, enabled=True)
        for readings in (dict(loaded=False), dict(loaded=True, remaining=float("nan")), dict(remaining=1062000, setMs=0)):
            shown = _give(rig, **readings)
            assert shown["phase"] == "none", "%s: shown as %s" % (readings, shown)
            said = [widgets.read(rig, KEY, name) for name in ("figures", "readout", "set")]
            assert said == ["--:--", "NO DATA", "--:--"], "%s: it says %s" % (readings, said)
            assert _in(rig, "figures", "displayLabel")
            assert [widgets.read(rig, KEY, name, "visible") for name in ("upper-surface", "lower-surface")] == [None, None]
            assert [widgets.read(rig, KEY, name, "enabled") for name in ("minus", "toggle", "plus")] == [False] * 3
            _give(rig, setMs=1500000, remaining=1062000, loaded=True)
            assert widgets.read(rig, KEY, "figures") == "17:42" and widgets.read(rig, KEY, "toggle", "enabled") is True


def check_a_refusal_is_written_on_the_lower_flange(rig):
    """While chrono.json can't be read, so that every change is refused,
    the lower flange says so in the presets' place, inside the flange; with
    it read again the presets are back."""
    with _presets(rig, [5, 15, 25, 50]), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        box = widgets.box(rig, KEY)
        assert widgets.read(rig, KEY, "refusal") is None and widgets.read(rig, KEY, "preset-0") == "5"
        _give(rig, refusal=REFUSAL)
        assert widgets.read(rig, KEY, "refusal") == REFUSAL, widgets.read(rig, KEY, "refusal")
        assert [widgets.read(rig, KEY, "preset-%d" % i) for i in range(4)] == [None] * 4
        x, y, w, h, cw, ch = rig.probe("(function(t) { return [t.x, t.y, t.width, t.height, t.contentWidth, t.contentHeight]; })(%s)" % _item("refusal"))
        flange = widgets.design(rig, KEY, 0, 350)[1] - box[1]
        assert y >= flange and y + h <= box[3] and cw <= w + 0.5 and ch <= h + 0.5, "the refusal is written at %s, %s by %s in a box of %s by %s" % (x, y, (cw, ch), w, h)
        rig.wait_still(box)
        wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-tank-refusal.png"))
        assert not wrong, "refused (picture in %s): %s" % (SHOTS, wrong[:6])
        _give(rig, refusal="")
        assert widgets.read(rig, KEY, "refusal") is None and widgets.read(rig, KEY, "preset-0") == "5"


def check_put_away_and_out_it_shows_the_timer_as_it_stands(rig):
    """The tank keeps nothing of its own: put away and out again it shows
    the shell's timer as it stands then, from its first moment. One piece
    for a timer that runs, two and what is left for one paused meanwhile."""
    # (and the whole seconds really left of a timer that runs, by the wall clock)
    first = "(function(w) { return [w.spec.split('poly:').length - 1, w.shown.phase, w.shown.left, w.shown.span, Math.ceil((Chrono.endsAt - Date.now()) / 1000)]; })(%s)" % WIN
    with _quiet(rig), _timer(rig):
        with widgets.out(rig, KEY, at=AT):
            rig.probe("(function() { Chrono.set(1500000); Chrono.start(); })()")
            rig.wait_probe(WIN + ".shown.phase", "running", 5)
        assert rig.probe("Widgets.state('tank')") in ({}, None), "the tank keeps %s" % rig.probe("Widgets.state('tank')")
        # (a second and more away, so that out again it cannot show what the timer was set to)
        rig.settle(1.2)
        with widgets.out(rig, KEY, at=AT):
            pieces, phase, left, span, real = rig.probe(first)
            # (Chrono's clock is a tick behind the wall clock at most)
            assert (pieces, phase, span) == (1, "running", 1500) and left < 1500 and 0 <= left - real <= 1, "out again on a timer that runs: %s" % [pieces, phase, left, span, real]
            assert rig.probe("%s.text === Chrono.format(Chrono.remaining, false)" % _item("figures")), widgets.read(rig, KEY, "figures")
            rig.probe("Chrono.pause()")
        left = math.ceil(rig.probe("Chrono.remaining") / 1000.0)
        with widgets.out(rig, KEY, at=AT):
            assert rig.probe(first)[:4] == [2, "paused", left, 1500], "out again on a paused timer: %s" % rig.probe(first)
            assert rig.probe("%s.text === Chrono.format(Chrono.remaining, false)" % _item("figures")) and _in(rig, "figures", "displayHazard")
            assert widgets.magenta(rig.pixel(*widgets.design(rig, KEY, 110, 190))), "the neck of a paused tank is not open"
        # (put out under a fullscreen window it is never seen in its first
        # moment, so only the reading taken as it is made can be on it)
        try:
            rig.ctl("fullscreen", 1)
            with widgets.out(rig, KEY, at=AT):
                rig.wait_probe(WIN + ".live", False, 5)
                assert rig.probe(first)[:4] == [2, "paused", left, 1500], "put out unseen: %s" % rig.probe(first)
        finally:
            rig.ctl("fullscreen", 0)


def check_at_a_large_text_scale_nothing_leaves_its_place(rig):
    """At a text scale of 1.35, where the words grow more than the tank
    does, the longest it has to say still fits: the setting beside the
    name, the line under the figures (when a timer ends, by a clock that
    counts to twelve), the refusal and the figures, in both outlines."""
    ui = rig.probe("Tokens.ui")
    fits = "(function(t) { return [t.contentWidth <= t.width + 0.5 && t.contentHeight <= t.height + 0.5, t.contentWidth, t.width]; })(%s)"
    with _kept(rig, "appearance", "fontScale"):
        rig.write_config({"appearance": {"fontScale": 1.35}})
        rig.wait_for(lambda: rig.probe("Tokens.ui") != ui, 10, what="the UI scale changed")
        with widgets.out(rig, KEY, at=(600, 200)):
            rig.move(*REST)
            assert rig.probe(WIN + ".unit") > 1.1 and rig.probe("Tokens.font.tiny / %s.unit" % WIN) > 11.5
            ends = rig.probe("new Date(2026, 0, 1, 22, 30).getTime()")
            _give(rig, setMs=360000000, remaining=360000000, paused=False, ringing=False, loaded=True, enabled=True, twentyFour=False, refusal=REFUSAL)
            for running in (False, True):
                _give(rig, running=running, endsAt=ends if running else 0)
                assert widgets.read(rig, KEY, "readout") == ("ENDS 10:30 PM" if running else "READY"), widgets.read(rig, KEY, "readout")
                for name in ("set", "readout", "refusal"):
                    got = rig.probe(fits % _item(name))
                    assert got[0] is True, "%s: %s px of words in %s" % (name, got[1], got[2])
                gap = rig.probe("(function(c, l, s) { return s.mapToItem(c, 0, 0).x - (l.x + l.width); })(%s.contentItem, %s, %s)" % (WIN, _item("legend"), _item("set") + ".parent"))
                assert gap >= 4, "the name and the setting are %s px apart" % gap
                upper = widgets.outline(rig, KEY)[0]
                x, y, w, h = rig.probe("(function(f) { return [f.x, f.y, f.width, f.height]; })(%s)" % _item("figures"))
                assert widgets.read(rig, KEY, "figures") == "100h00" and all(widgets.inside(upper, px, py) for px in (x, x + w) for py in (y, y + h)), (x, y, w, h)
                rig.wait_for(lambda: widgets.spec(rig, KEY).count("poly:") == (1 if running else 2), 5, what="the outline")
                rig.wait_still(widgets.box(rig, KEY))
                wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-tank-x135.png"))
                assert not wrong, "at 1.35 (picture in %s): %s" % (SHOTS, wrong[:6])
    rig.wait_for(lambda: rig.probe("Tokens.ui") == ui, 10, what="the UI scale as it was")


def check_odd_readings_stay_in_their_place(rig):
    """Readings no timer should give: a time of more than a thousand hours
    (once an int, it wrapped round to a negative and said "0-12123000:0-28"),
    and presets that cannot be written on a chip (a hundred thousand
    minutes, a sign, a word) or are not whole: no figure goes wrong, no
    chip says what it has no room for, and nothing is logged."""
    with _quiet(rig), widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, setMs=1e15, remaining=1e15, running=False, paused=False, ringing=False, loaded=True, enabled=True, refusal="")
        said = [widgets.read(rig, KEY, name) for name in ("figures", "set")]
        assert said[0] == "999h59" and "-" not in said[1], "at 1e15 ms it says %s" % said
        _give(rig, presets=[100000, 7.5, -3, "abc"])
        assert rig.probe(WIN + ".chips") == [8], rig.probe(WIN + ".chips")
        assert [widgets.read(rig, KEY, "preset-%d" % i) for i in range(2)] == ["8", None], [widgets.read(rig, KEY, "preset-%d" % i) for i in range(4)]
        _give(rig, presets=[5, 15, 25, 6000], setMs=1500000, remaining=1500000)
        assert widgets.read(rig, KEY, "preset-3") == "100H", widgets.read(rig, KEY, "preset-3")
