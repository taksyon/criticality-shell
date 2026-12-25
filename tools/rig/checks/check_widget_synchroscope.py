# tools/rig/checks/check_widget_synchroscope.py
"""SYNCHROSCOPE, the desk widget of the music player
(modules/widgets/Synchroscope.qml). Its outline is the design's in every
state; the glass shows what the deck says (the title and the artist as
plain text, cut short where they are too long; the place and the length;
the pointer a whole number of degrees round, parked at six with no
timecode; the lamp lit while the source plays, and by the lamp test);
with no source it says NO FEED and its hub brings the dashboard down on
its media page, unless the dashboard is off; the hub, the feet, a click
on the scale and the wheel ask the deck for what they should, and for
nothing the source cannot do; the line over the dial says what the hand
would do; a new track sweeps the pointer home once and hits the title
block once; a reading that changes nothing on the glass is not drawn
again; unseen, nothing is taken, and the reading of the moment is shown
once it is seen again; nothing waits for the ambient tick; and the
widget keeps nothing of its own.

The rig has no media player. So the widget's readings are given by the
probe (each is a plain property bound to services/Players.qml), and what
it asks of the deck is heard through its `asked` signal: that a real
player then does it is not seen here."""

import json
import math
import os
import re

import widgets

RIG = dict(widgets.RIG)

KEY = "synchroscope"
WIN = widgets.win(KEY)
# where the pictures of a failure are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")
# a spot of bare desktop for the pointer to rest on, and one for the widget
REST = (1500, 900)
AT = (700, 300)

# the design, in design px: the body and its two feet; the middle of the
# dial, of each foot's face and of the title block; the lamp
BODY = [(164, 0), (220, 0), (310, 155.85), (310, 336), (214, 336), (209, 331), (175, 331), (170, 336), (74, 336), (74, 155.85)]
LEFT = [(0, 284), (50, 197.41), (62, 197.41), (62, 336), (14, 336), (0, 322)]
RIGHT = [(322, 197.41), (334, 197.41), (384, 284), (384, 322), (370, 336), (322, 336)]
HUB = (192, 194)
PREVIOUS = (31, 306)
NEXT = (353, 306)
TITLE = (192, 305)
LAMP = (192, 26)
# the dial's radii: its bezel, where its scale ring begins, its lit rim,
# and half way along its pointer
BEZEL, RING, RIM, HALF = 88, 58, 77.5, 40

# a track of the rig's own: 1:27 of 3:45, playing, on the one source
DEMO = dict(fed=True, playing=True, trackTitle="Neon Geometry", trackArtist="The Polygons", position=87, length=225,
            canToggle=True, canPrevious=True, canNext=True, canSeek=True, sources=["Demo"], source=0)

# what hears the widget, made in the shell: what the hand asked of the
# deck, how often the pointer swept home and the title block took a hit,
# every angle the pointer stood at, and how often the glass was given a
# new reading
WATCH = """import QtQuick
import qs.services
Connections {
    objectName: "synchro-watch"
    property var asked: []
    property int homes: 0
    property int hits: 0
    property var needles: []
    property int shows: 0
    target: Widgets.window("synchroscope")
    function onAsked(what, figure) { asked = asked.concat([[what, figure]]); }
    function onHomingChanged() { if (target.homing) homes += 1; }
    function onGlitchingChanged() { if (target.glitching) hits += 1; }
    function onNeedleChanged() { needles = needles.concat([target.needle]); }
    function onShownChanged() { shows += 1; }
}
"""
WATCHER = "root.made.find(o => o.objectName === 'synchro-watch')"


class _watched:
    """`with _watched(rig) as watch:` makes the watcher of the widget that
    is out and hands over the probe expression of it; it goes again
    whatever happens."""

    def __init__(self, rig):
        self.rig = rig

    def _drop(self):
        self.rig.probe("(() => { const o = %s; root.made = root.made.filter(m => m !== o); if (o) o.destroy(); return true; })()" % WATCHER)

    def __enter__(self):
        self._drop()
        self.rig.probe("root.make(%s).objectName" % json.dumps(WATCH))
        return WATCHER

    def __exit__(self, *_exc):
        self._drop()
        return False


def _clock(seconds):
    """A place in a track as the deck writes it: "4:07", "1:02:33"."""
    s = max(0, int(math.floor(seconds)))
    h, m, ss = s // 3600, s % 3600 // 60, s % 60
    return "%d:%02d:%02d" % (h, m, ss) if h else "%d:%02d" % (m, ss)


def _line(text):
    """A source's words as the glass shows them: on one line."""
    return re.sub(r"[\s\x00-\x1f\x7f\u200b-\u200f\u2028\u2029]+", " ", text or "").strip()


def _glass(r):
    """What the glass should show of the readings `r`: the widget's
    `shown`."""
    fed = r["fed"]
    timed = fed and 0 < r["length"] < 86400
    names = r["sources"]
    return {
        "fed": fed,
        "playing": fed and r["playing"],
        "title": (_line(r["trackTitle"]) or "UNTITLED") if fed else "NO FEED",
        "artist": _line(r["trackArtist"]) if fed else "",
        "at": _clock(r["position"]) if fed else "--:--",
        "of": _clock(r["length"]) if timed else "--:--",
        "timed": timed,
        # (half a degree goes up, as JavaScript's Math.round takes it)
        "angle": int(math.floor(360 * max(0.0, min(1.0, r["position"] / float(r["length"]))) + 0.5)) if timed else 180,
        "toggles": fed and r["canToggle"],
        "before": fed and r["canPrevious"],
        "after": fed and r["canNext"],
        "seeks": timed and r["canSeek"],
        "source": (_line(names[r["source"]]) if 0 <= r["source"] < len(names) else "") if fed else "",
        "sources": len(names),
        "index": r["source"],
    }


def _set(rig, **readings):
    """Set readings of the widget (from then on it reads the deck's no
    more), all in one moment."""
    rig.probe("(function(w) { %s return true; })(%s)" % (" ".join("w.%s = %s;" % (k, json.dumps(v)) for k, v in readings.items()), WIN))


def _give(rig, readings, **more):
    """Give the widget readings of the rig's own and wait for the glass to
    show them, the pointer at rest. Returns the readings as they now are."""
    now = dict(readings, **more)
    _set(rig, **now)
    want = _glass(now)
    rig.wait_for(lambda: rig.probe("[%s.shown, %s.needle, %s.homing]" % (WIN, WIN, WIN)) == [want, want["angle"], False], 5, what="the glass showing %s" % (more or "the track"))
    return now


def _at(angle, radius):
    """A point of the dial, in design px: `angle` degrees clockwise from
    twelve, `radius` from the hub."""
    a = math.radians(angle)
    return (HUB[0] + radius * math.sin(a), HUB[1] - radius * math.cos(a))


def _amber(p):
    """The deck's amber, burning."""
    return p[0] > 200 and 130 < p[1] < 215 and p[2] < 130


def _held(p):
    """The same at half strength: a source that holds."""
    return 90 < p[0] < 175 and 55 < p[1] < 130 and p[2] < 80


def _count(rig, at, test, half=3):
    """How many px round a point of the design pass `test`."""
    x, y = widgets.design(rig, KEY, at[0], at[1])
    return rig.image((round(x) - half, round(y) - half, half * 2 + 1, half * 2 + 1)).count_if(test)


def _coloured(rig, name, colour):
    """Wait for the item of that objectName to be drawn in a colour of
    Colours (a colour is eased to, not set)."""
    rig.wait_for(lambda: rig.probe("Qt.colorEqual(root.find(%s.contentItem, 'objectName', %s).color, Colours.%s)" % (WIN, json.dumps(name), colour)),
                 5, what="%s drawn in Colours.%s" % (name, colour))


def _hover(rig, at, zone):
    """Put the pointer on a point of the design and wait for the widget
    to know where it is."""
    rig.move(*widgets.design(rig, KEY, at[0], at[1]))
    rig.wait_probe(WIN + ".zone", zone, 5)


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        legend = rig.probe(WIN + ".legend")
        assert legend == "SYNCHROSCOPE", legend
        assert widgets.spot(rig, KEY, "text", legend), "%r is not on the widget" % legend
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_outline_is_the_designs_in_every_state(rig):
    """Playing, holding, with no source, with names far too long and with
    the pointer all the way round, the widget is the design's three
    pieces: a spec the plugin would take, and a picture with the wallpaper
    round every piece and in none."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        unit, unit_y = rig.probe("[%s.unit, %s.unitY]" % (WIN, WIN))
        states = [("playing", DEMO), ("holding", dict(DEMO, playing=False)), ("no source", dict(DEMO, fed=False)),
                  ("long names", dict(DEMO, trackTitle="A title " * 20, trackArtist="An artist " * 20, sources=["A source " * 10])),
                  ("the end", dict(DEMO, position=225))]
        for what, readings in states:
            _give(rig, readings)
            got = [[(x / unit, y / unit_y) for x, y in piece] for piece in widgets.outline(rig, KEY)]
            assert len(got) == 3 and all(len(a) == len(b) for a, b in zip(got, (BODY, LEFT, RIGHT))), "%s: %s" % (what, got)
            for piece, design in zip(got, (BODY, LEFT, RIGHT)):
                assert all(abs(a[0] - b[0]) < 0.01 and abs(a[1] - b[1]) < 0.01 for a, b in zip(piece, design)), "%s: a piece is %s, the design's is %s" % (what, piece, design)
            spec = widgets.spec(rig, KEY)
            assert spec == widgets.spec_of([BODY, LEFT, RIGHT], 384, 336), "%s: %s" % (what, spec)
            assert widgets.spec_problems(spec) == [], "%s: %s" % (what, widgets.spec_problems(spec))
            rig.wait_still(widgets.box(rig, KEY))
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-synchroscope.png"))
            assert not wrong, "%s (picture in %s): %s" % (what, SHOTS, wrong[:6])
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_glass_shows_the_track(rig):
    """A track 1:27 into its 3:45: the title, the artist, the two times
    and the source's name are on the glass, the pointer stands at 139
    degrees and is drawn there in amber with the turn behind it lit along
    the rim and the rest of the rim dark, the lamp burns and the hub
    offers a pause. Held, the lamp is dark, the hub offers play and the
    lit parts burn at half strength. A place within a degree's step
    counts in whole degrees; past an hour the times say so; a track with
    no title is UNTITLED; and with no timecode the pointer is parked at
    six, the length is dashes and the rim is dark."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO)
        assert [widgets.read(rig, KEY, n) for n in ("title", "artist", "position", "length", "readout", "breaker")] == \
            ["Neon Geometry", "The Polygons", "1:27", "3:45", "Demo", "pause"]
        assert rig.probe(WIN + ".needle") == 139 and widgets.read(rig, KEY, "dial", "angle") == 139
        rig.wait_still(widgets.box(rig, KEY))
        assert _count(rig, _at(139, HALF), _amber) >= 6, "the pointer is not drawn in amber at 139 degrees"
        assert _count(rig, _at(60, RIM), _amber) >= 6, "the rim behind the pointer is not lit"
        assert _count(rig, _at(200, RIM), _amber) == 0 and _count(rig, _at(200, RIM), _held) == 0, "the rim before the pointer is lit"
        assert _count(rig, LAMP, _amber) >= 16, "the lamp does not burn while the source plays"
        # held
        _give(rig, DEMO, playing=False)
        assert widgets.read(rig, KEY, "breaker") == "play_arrow" and widgets.read(rig, KEY, "lamp", "lit") is False
        rig.wait_still(widgets.box(rig, KEY))
        assert _count(rig, LAMP, _amber) == 0, "the lamp burns while the source holds"
        assert _count(rig, _at(139, HALF), _amber) == 0 and _count(rig, _at(139, HALF), _held) >= 6, "held, the pointer is not at half strength"
        assert _count(rig, _at(60, RIM), _held) >= 6, "held, the rim behind the pointer is not at half strength"
        # whole degrees, hours, no title
        _give(rig, DEMO, position=87.4)
        assert rig.probe(WIN + ".needle") == 140 and widgets.read(rig, KEY, "position") == "1:27"
        _give(rig, DEMO, position=3753, length=7200, trackTitle="")
        assert [widgets.read(rig, KEY, n) for n in ("title", "position", "length")] == ["UNTITLED", "1:02:33", "2:00:00"]
        assert rig.probe(WIN + ".needle") == 188
        # no timecode: the deck's own count, and nothing to point at
        _give(rig, DEMO, position=312, length=0)
        assert [widgets.read(rig, KEY, n) for n in ("position", "length")] == ["5:12", "--:--"]
        # (dashes to be read, as the length of a track is)
        _coloured(rig, "length", "displayLabel")
        assert rig.probe(WIN + ".needle") == 180 and widgets.read(rig, KEY, "dial", "timed") is False
        rig.wait_still(widgets.box(rig, KEY))
        assert _count(rig, _at(180, HALF), _amber) >= 6, "with no timecode the pointer is not parked at six"
        assert _count(rig, _at(60, RIM), _amber) == 0 and _count(rig, _at(120, RIM), _amber) == 0, "with no timecode the rim is lit"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_names_are_plain_text_cut_short(rig):
    """A title, an artist and a source's name are another program's
    words: markup in them is shown as it is written and never read as
    markup, and a name too long for its place is cut short inside it."""
    markup = "<b>Bold</b> <i>it</i> &amp; <br>"
    # (a label's last letter has its spacing after it: 3 px of nothing)
    plain = "(i => [i.text, i.textFormat === Text.PlainText, i.truncated, i.width <= %s.titleBox.width * %s.unit + 0.5, i.contentWidth <= i.width + 3])(root.find(%s.contentItem, 'objectName', %%s))" % (WIN, WIN, WIN)
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO, trackTitle=markup, trackArtist=markup, sources=[markup])
        for name in ("title", "artist", "readout"):
            got = rig.probe(plain % json.dumps(name))
            assert got[:2] == [markup, True], "%s: %s" % (name, got)
        long = ("A title that goes on and on " * 6).strip()
        _give(rig, DEMO, trackTitle=long, trackArtist=long, sources=[long])
        for name in ("title", "artist", "readout"):
            got = rig.probe(plain % json.dumps(name))
            assert got == [long, True, True, True, True], "%s too long for its place: %s" % (name, got)


def check_no_feed(rig):
    """The rig has no player: as it comes out, reading the deck itself,
    the widget says NO FEED, its times are dashes, its pointer is parked
    at six, its lamp is dark and its feet are dim. A click on a foot and
    on the scale asks for nothing; one on the hub brings the dashboard
    down on its media page. With a source on the deck the hub does not."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            assert rig.probe("Players.active === null") is True, "the rig has a media player"
            assert rig.probe("(w => [w.fed, w.playing, w.trackTitle, w.trackArtist, w.position, w.length, w.canToggle, w.canPrevious, w.canNext, w.canSeek, w.sources, w.source])(%s)" % WIN) == \
                [False, False, "", "", 0, 0, False, False, False, False, [], -1]
            nothing = dict(DEMO, fed=False, playing=False, trackTitle="", trackArtist="", position=0, length=0, canToggle=False, canPrevious=False, canNext=False, canSeek=False, sources=[], source=-1)
            assert rig.probe(WIN + ".shown") == _glass(nothing), rig.probe(WIN + ".shown")
            assert [widgets.read(rig, KEY, n) for n in ("title", "artist", "position", "length", "readout", "breaker")] == ["NO FEED", "", "--:--", "--:--", "", "queue_music"]
            assert rig.probe(WIN + ".needle") == 180 and widgets.read(rig, KEY, "lamp", "lit") is False
            _coloured(rig, "previous", "engraving")
            _coloured(rig, "next", "engraving")
            _coloured(rig, "length", "displayEdge")
            rig.wait_still(widgets.box(rig, KEY))
            assert _count(rig, LAMP, _amber) == 0 and _count(rig, _at(180, HALF), _amber) == 0, "something burns with no source"
            with _watched(rig) as watch:
                rig.click(*widgets.design(rig, KEY, *PREVIOUS))
                rig.click(*widgets.design(rig, KEY, *NEXT))
                rig.click(*widgets.design(rig, KEY, *_at(90, 70)))
                rig.settle(0.3)
                assert rig.probe(watch + ".asked") == [] and rig.probe("ShellState.dashboardOpen") is False
                _hover(rig, HUB, "hub")
                assert widgets.read(rig, KEY, "readout") == "OPEN DECK"
                rig.click(*widgets.design(rig, KEY, *HUB))
                rig.wait_probe("ShellState.dashboardOpen", True, 10)
                rig.wait_probe("ShellState.dashboardTab", rig.probe("ShellState.tabIndex('media')"), 5)
                assert rig.probe(watch + ".asked") == [["deck", 0]]
                rig.ipc("dashboard", "close")
                rig.wait_probe("ShellState.dashboardOpen", False, 10)
                # a source on the deck: the hub is its breaker
                rig.move(*REST)
                _give(rig, DEMO)
                # (the dashboard is out of the way by then)
                rig.wait_still(widgets.box(rig, KEY))
                rig.click(*widgets.design(rig, KEY, *HUB))
                rig.wait_for(lambda: rig.probe(watch + ".asked") == [["deck", 0], ["toggle", 0]], 5, what="the breaker asked for")
                rig.settle(0.3)
                assert rig.probe("ShellState.dashboardOpen") is False, "with a source on the deck the hub brought the dashboard down"
    finally:
        rig.ipc("dashboard", "close")
        rig.move(*REST)
    rig.wait_probe("ShellState.dashboardOpen", False, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_with_the_dashboard_off_the_hub_has_no_deck(rig):
    """dashboard.enabled off, and no source: the hub's glyph is dim, the
    line over the dial says NO DECK, and a click on the hub asks for
    nothing. On again, it opens the deck."""
    mark = rig.mark()
    assert rig.read_config()["dashboard"]["enabled"] is True
    try:
        with widgets.out(rig, KEY, at=AT):
            _hover(rig, HUB, "hub")
            assert widgets.read(rig, KEY, "readout") == "OPEN DECK"
            _coloured(rig, "breaker", "bright")
            rig.write_config({"dashboard": {"enabled": False}})
            rig.wait_probe(WIN + ".deckable", False, 10)
            assert widgets.read(rig, KEY, "readout") == "NO DECK"
            _coloured(rig, "breaker", "engraving")
            with _watched(rig) as watch:
                rig.click(*widgets.design(rig, KEY, *HUB))
                rig.settle(0.4)
                assert rig.probe(watch + ".asked") == [] and rig.probe("ShellState.dashboardOpen") is False
                rig.write_config({"dashboard": {"enabled": True}})
                rig.wait_probe(WIN + ".deckable", True, 10)
                rig.click(*widgets.design(rig, KEY, *HUB))
                rig.wait_probe("ShellState.dashboardOpen", True, 10)
                assert rig.probe(watch + ".asked") == [["deck", 0]]
    finally:
        rig.write_config({"dashboard": {"enabled": True}})
        rig.ipc("dashboard", "close")
        rig.move(*REST)
    rig.wait_probe("ShellState.dashboardOpen", False, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_hub_is_the_breaker(rig):
    """A click on the hub asks the deck to play or pause, once a click.
    A source that cannot be told to is not asked: the hub's glyph is dim
    and the line over the dial says NO CONTROL."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO)
        with _watched(rig) as watch:
            rig.click(*widgets.design(rig, KEY, *HUB))
            rig.wait_for(lambda: rig.probe(watch + ".asked") == [["toggle", 0]], 5, what="the breaker asked for")
            rig.click(*widgets.design(rig, KEY, *_at(45, 12)))
            rig.wait_for(lambda: rig.probe(watch + ".asked") == [["toggle", 0], ["toggle", 0]], 5, what="the breaker asked for again")
            # (just off the cap is the dial's face, which is no key)
            rig.click(*widgets.design(rig, KEY, *_at(45, 30)))
            rig.move(*REST)
            _give(rig, DEMO, canToggle=False)
            rig.click(*widgets.design(rig, KEY, *HUB))
            rig.settle(0.3)
            assert rig.probe(watch + ".asked") == [["toggle", 0], ["toggle", 0]], rig.probe(watch + ".asked")
            assert widgets.read(rig, KEY, "readout") == "NO CONTROL"
            _coloured(rig, "breaker", "engraving")
    rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_feet_are_keys(rig):
    """A click anywhere on the left foot asks for the track before, one
    on the right foot for the next. A foot whose track the source does
    not have is dim and asks for nothing. A drag from a foot moves the
    window and asks for nothing."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT) as box:
        rig.move(*REST)
        _give(rig, DEMO)
        _coloured(rig, "previous", "text")
        _coloured(rig, "next", "text")
        with _watched(rig) as watch:
            rig.click(*widgets.design(rig, KEY, *PREVIOUS))
            rig.wait_for(lambda: rig.probe(watch + ".asked") == [["previous", 0]], 5, what="the track before asked for")
            rig.click(*widgets.design(rig, KEY, *NEXT))
            rig.wait_for(lambda: rig.probe(watch + ".asked") == [["previous", 0], ["next", 0]], 5, what="the next track asked for")
            # (the top of a foot, far from its glyph, is the key too)
            rig.click(*widgets.design(rig, KEY, 54, 210))
            rig.click(*widgets.design(rig, KEY, 330, 210))
            rig.wait_for(lambda: rig.probe(watch + ".asked")[2:] == [["previous", 0], ["next", 0]], 5, what="both asked for from the tops of the feet")
            rig.move(*REST)
            _give(rig, DEMO, canPrevious=False)
            _coloured(rig, "previous", "engraving")
            _coloured(rig, "next", "text")
            rig.click(*widgets.design(rig, KEY, *PREVIOUS))
            rig.click(*widgets.design(rig, KEY, *NEXT))
            rig.wait_for(lambda: len(rig.probe(watch + ".asked")) == 5, 5, what="the next track asked for")
            assert rig.probe(watch + ".asked")[4] == ["next", 0]
            rig.move(*REST)
            _give(rig, DEMO, canNext=False)
            _coloured(rig, "next", "engraving")
            _coloured(rig, "previous", "text")
            rig.click(*widgets.design(rig, KEY, *NEXT))
            rig.settle(0.3)
            assert len(rig.probe(watch + ".asked")) == 5, rig.probe(watch + ".asked")
            # held by a foot
            _give(rig, DEMO)
            start = widgets.design(rig, KEY, *PREVIOUS)
            rig.drag(start, (start[0] + 120, start[1] + 60), steps=60)
            rig.wait_for(lambda: widgets.box(rig, KEY) != box, 5, what="the window moved by a foot")
            rig.wait_still(widgets.box(rig, KEY))
            assert len(rig.probe(watch + ".asked")) == 5, "a drag from a foot was a press of its key: %s" % rig.probe(watch + ".asked")
    rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_scale_and_the_wheel_seek(rig):
    """A click on the scale ring sends the pointer to that angle of the
    track. The wheel over the dial is 5 s a notch, up for on and down for
    back, each notch on from the last and never past either end; a
    touchpad's fingers step it by their travel and not once an event. A
    source that cannot seek, and one with no timecode, is asked for
    nothing."""
    mark = rig.mark()
    asked = lambda watch: rig.probe(watch + ".asked")
    near = lambda got, want: len(got) == len(want) and all(g[0] == "seek" and abs(g[1] - w) < 0.004 for g, w in zip(got, want))
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO)
        with _watched(rig) as watch:
            for n, angle in enumerate((90, 180, 270, 315)):
                rig.click(*widgets.design(rig, KEY, *_at(angle, 70)))
                rig.wait_for(lambda: len(asked(watch)) == n + 1, 5, what="a seek asked for")
            assert near(asked(watch), [0.25, 0.5, 0.75, 0.875]), asked(watch)
            # (inside the ring the face is no key; outside the bezel is body)
            rig.click(*widgets.design(rig, KEY, *_at(90, RING - 8)))
            rig.click(*widgets.design(rig, KEY, *_at(135, BEZEL + 6)))
            rig.settle(0.3)
            assert len(asked(watch)) == 4, asked(watch)
        with _watched(rig) as watch:
            rig.move(*widgets.design(rig, KEY, *_at(200, 40)))
            rig.wheel(-1)
            rig.wait_for(lambda: len(asked(watch)) == 1, 5, what="a notch of the wheel")
            rig.wheel(-2)
            rig.wait_for(lambda: len(asked(watch)) == 3, 5, what="two notches more")
            rig.wheel(4)
            rig.wait_for(lambda: len(asked(watch)) == 7, 5, what="four notches back")
            assert near(asked(watch), [s / 225.0 for s in (92, 97, 102, 97, 92, 87, 82)]), asked(watch)
            assert rig.probe(WIN + ".aim") == 82
            # the source says where it is: on from there, and not past the ends
            _give(rig, DEMO, position=3)
            assert rig.probe(WIN + ".aim") == -1
            rig.wheel(2)
            rig.wait_for(lambda: len(asked(watch)) == 9, 5, what="two notches back at the start")
            _give(rig, DEMO, position=222)
            rig.wheel(-2)
            rig.wait_for(lambda: len(asked(watch)) == 11, 5, what="two notches on at the end")
            assert near(asked(watch)[7:], [0, 0, 1, 1]), asked(watch)[7:]
        # A finger's 160 px up the touchpad, in eight events: a step to 40
        # px of travel (the first event may only begin the scroll).
        _give(rig, DEMO)
        with _watched(rig) as watch:
            rig.move(*widgets.design(rig, KEY, *_at(200, 40)))
            rig.pointer.scroll(-160)
            rig.settle(0.4)
            got = asked(watch)
            assert 3 <= len(got) <= 4 and near(got, [(87 + 5 * (k + 1)) / 225.0 for k in range(len(got))]), "160 px of a finger's travel asked for %s" % got
        with _watched(rig) as watch:
            for readings in (dict(DEMO, canSeek=False), dict(DEMO, length=0)):
                rig.move(*REST)
                _give(rig, readings)
                rig.click(*widgets.design(rig, KEY, *_at(90, 70)))
                rig.wheel(-1)
                rig.wheel(1)
                rig.settle(0.3)
                assert asked(watch) == [], asked(watch)
    rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_wheel_on_the_title_steps_the_source(rig):
    """With more than one source, the wheel over the title block asks for
    the next one (down) or the one before (up), a notch a step. With one
    source it asks for nothing, and off the title block and the dial the
    wheel does nothing at all."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO, sources=["Demo", "Other", "Third"], source=1)
        assert widgets.read(rig, KEY, "readout") == "Other"
        with _watched(rig) as watch:
            _hover(rig, TITLE, "title")
            rig.wheel(1)
            rig.wait_for(lambda: rig.probe(watch + ".asked") == [["source", 1]], 5, what="the next source asked for")
            rig.wheel(-2)
            rig.wait_for(lambda: rig.probe(watch + ".asked") == [["source", 1], ["source", -1], ["source", -1]], 5, what="the source before asked for, twice")
            # bare body, and a foot
            for at in ((192, 60), PREVIOUS):
                rig.move(*widgets.design(rig, KEY, *at))
                rig.wheel(1)
                rig.wheel(-1)
            rig.settle(0.3)
            assert len(rig.probe(watch + ".asked")) == 3, rig.probe(watch + ".asked")
            rig.move(*REST)
            _give(rig, DEMO)
            _hover(rig, TITLE, "title")
            rig.wheel(1)
            rig.wheel(-1)
            rig.settle(0.3)
            assert len(rig.probe(watch + ".asked")) == 3, "the wheel stepped the one source there is: %s" % rig.probe(watch + ".asked")
    rig.move(*REST)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_line_over_the_dial_says_what_the_hand_would_do(rig):
    """The line over the dial names the source. With the pointer on the
    hub it says PAUSE or PLAY; on the scale, the place a click would seek
    to, which the dial marks; on a foot, PREVIOUS or NEXT, or that there
    is none; on the title block, which source of how many. Off them all
    it names the source again."""
    mark = lambda: widgets.read(rig, KEY, "dial", "mark")

    def says(want, where):
        got = widgets.read(rig, KEY, "readout")
        assert got == want, "with the pointer %s the line over the dial says %r, not %r" % (where, got, want)

    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO, sources=["Demo", "Other"])
        says("Demo", "off the widget")
        assert mark() == -1, mark()
        _hover(rig, HUB, "hub")
        says("PAUSE", "on the hub")
        assert widgets.read(rig, KEY, "dial", "hot") is True, "the hub does not know the pointer is on it"
        _hover(rig, _at(90, 70), "ring")
        says("SEEK 0:56", "on the scale at three")
        assert abs(mark() - 90) < 1, "the scale marks %s degrees with the pointer at three" % mark()
        _hover(rig, _at(270, 70), "ring")
        says("SEEK 2:48", "on the scale at nine")
        _hover(rig, _at(90, 40), "dial")
        says("Demo", "on the dial's face")
        assert mark() == -1, mark()
        _hover(rig, PREVIOUS, "previous")
        says("PREVIOUS", "on the left foot")
        _coloured(rig, "previous", "bright")
        _hover(rig, NEXT, "next")
        says("NEXT", "on the right foot")
        _coloured(rig, "next", "bright")
        _coloured(rig, "previous", "text")
        _hover(rig, TITLE, "title")
        says("SOURCE 1/2", "on the title, with two sources")
        _hover(rig, (192, 60), "")
        says("Demo", "on bare body")
        # what the source cannot do
        rig.move(*REST)
        _give(rig, DEMO, playing=False, canNext=False, canPrevious=False, canSeek=False)
        _hover(rig, HUB, "hub")
        says("PLAY", "on the hub of a source that holds")
        _hover(rig, _at(90, 70), "ring")
        says("NO SEEK", "on the scale of a source that cannot seek")
        assert mark() == -1, mark()
        _hover(rig, PREVIOUS, "previous")
        says("NO PREVIOUS", "on the left foot with no track before")
        _coloured(rig, "previous", "engraving")
        _hover(rig, NEXT, "next")
        says("NO NEXT", "on the right foot with no next track")
        _hover(rig, TITLE, "title")
        says("Demo", "on the title, with one source")
        rig.move(*REST)
        rig.wait_probe(WIN + ".zone", "", 5)
        says("Demo", "off the widget again")


def check_a_new_track_sweeps_the_pointer_home(rig):
    """A new track, its title, its length and its place all changed in
    one moment: the pointer goes back to twelve in one sweep from where it
    stood (back from before six, on to the index mark from past it) and
    then stands where the new track is, and the title block takes one
    hit: a hit of 0.4, aimed at a block that lies inside the body. A new
    track with no timecode is hit and not swept. With animations off
    there is neither: the pointer is at the new place at once."""
    mark = rig.mark()
    speed = rig.read_config()["appearance"]["animationSpeed"]
    assert speed > 0 and rig.probe("Tokens.anim.normal") > 0, "animations are off to begin with"
    counted = lambda watch: rig.probe("(w => [w.homes, w.hits])(%s)" % watch)
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, DEMO)
            aimed = rig.probe("(b => (h => [h.intensity, h.fade === b, b.x / %s.unit, b.y / %s.unitY, b.width / %s.unit, b.height / %s.unitY])(Array.prototype.find.call(b.children, c => c.intensity !== undefined)))"
                              "(root.find(%s.contentItem, 'objectName', 'titleBlock'))" % (WIN, WIN, WIN, WIN, WIN))
            assert aimed[:2] == [0.4, True], "the hit is %s, and aimed at the title block: %s" % (aimed[0], aimed[1])
            x, y, w, h = aimed[2:]
            for corner in ((x, y), (x + w, y), (x + w, y + h), (x, y + h)):
                assert widgets.inside(BODY, *corner) and widgets.edge_distance(BODY, *corner) >= 5, "the title block's corner %s is not inside the body" % (corner,)
            with _watched(rig) as watch:
                _set(rig, track=1, trackTitle="Second", position=1, length=180)
                rig.wait_for(lambda: counted(watch) == [1, 1] and rig.probe(WIN + ".homing") is False, 5, what="one sweep home and one hit")
                needles = rig.probe(watch + ".needles")
                # (the servo's curve goes a hair past its end and comes back)
                assert needles[-1] == 2 and max(needles) <= 139 and min(needles) > -15 and min(needles[:-1]) <= 0.5, "from 139 degrees the pointer went %s" % needles
                assert widgets.read(rig, KEY, "title") == "Second" and widgets.read(rig, KEY, "dial", "angle") == 2
                rig.settle(0.4)
                assert counted(watch) == [1, 1], "a new track: %s sweeps and hits" % counted(watch)
            _give(rig, dict(DEMO, trackTitle="Second", length=180), position=160)
            assert rig.probe(WIN + ".needle") == 320
            with _watched(rig) as watch:
                _set(rig, track=2, trackTitle="Third", position=0, length=200)
                rig.wait_for(lambda: counted(watch) == [1, 1] and rig.probe(WIN + ".homing") is False, 5, what="one sweep on to twelve and one hit")
                needles = rig.probe(watch + ".needles")
                assert needles[-1] == 0 and min(needles[:-1]) >= 320 and 359.5 <= max(needles) < 375, "from 320 degrees the pointer went %s" % needles
            # no timecode: nothing to sweep to
            _give(rig, dict(DEMO, trackTitle="Third", length=200), position=50)
            with _watched(rig) as watch:
                _set(rig, track=3, trackTitle="Fourth", position=0, length=0)
                rig.wait_for(lambda: counted(watch) == [0, 1] and rig.probe(WIN + ".needle") == 180, 5, what="a hit and no sweep")
                assert rig.probe(watch + ".needles") == [180], rig.probe(watch + ".needles")
            # animations off
            _give(rig, DEMO)
            rig.write_config({"appearance": {"animationSpeed": 0}})
            rig.wait_probe("Tokens.anim.normal", 0, 10)
            with _watched(rig) as watch:
                _set(rig, track=4, trackTitle="Fifth", position=0, length=180)
                rig.wait_for(lambda: rig.probe(WIN + ".needle") == 0, 5, what="the pointer at the new place")
                rig.settle(0.4)
                assert counted(watch) == [0, 0] and rig.probe(watch + ".needles") == [0], "with animations off: %s sweeps and hits, the pointer at %s" % (counted(watch), rig.probe(watch + ".needles"))
    finally:
        rig.write_config({"appearance": {"animationSpeed": speed}})
    rig.wait_probe("Tokens.anim.normal > 0", True, 10)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_reading_that_changes_nothing_is_not_drawn_again(rig):
    """The deck reads a playing source's place twice a second. A place
    that is the same second and the same degree gives the glass nothing
    new; the next degree does, once. Between two readings nothing on the
    widget moves, and a source that holds leaves the picture standing
    still."""
    counted = lambda watch: rig.probe("(w => [w.shows, w.needles])(%s)" % watch)
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO)
        with _watched(rig) as watch:
            for place in (87.1, 87.15, 87.18):
                _set(rig, position=place)
                rig.settle(0.2)
            assert counted(watch) == [0, []], "a place within the same second and degree was shown anew: %s" % counted(watch)
            assert rig.probe(WIN + ".position") == 87.18
            _set(rig, position=87.5)
            rig.wait_for(lambda: counted(watch) == [1, [140]], 5, what="the next degree shown once")
            for what, readings in (("plays", dict(DEMO, position=87.5)), ("holds", dict(DEMO, playing=False))):
                _give(rig, readings)
                shows = rig.probe(watch + ".shows")
                before = rig.wait_still(widgets.box(rig, KEY))
                rig.settle(1.2)
                assert rig.image(widgets.box(rig, KEY)).diff(before) == 0, "the picture of a source that %s moved with no new reading" % what
                assert rig.probe(watch + ".shows") == shows, "a source that %s: the glass was given a reading nobody took" % what


def check_unseen_it_takes_nothing(rig):
    """While a fullscreen window covers its screen the widget is not
    live: a new track, a new place and a source that stopped change
    nothing on it, the pointer does not sweep and the title block takes
    no hit. Seen again it shows the reading of the moment at once, and
    the track that came on unseen is no event."""
    seen = lambda watch: rig.probe("(w => [w.shows, w.homes, w.hits, w.needles])(%s)" % watch)
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO)
        other = dict(DEMO, playing=False, trackTitle="Unseen", trackArtist="Nobody", position=30, length=120, canNext=False, sources=["Demo", "Other"], source=1)
        with _watched(rig) as watch:
            try:
                rig.ctl("fullscreen", 1)
                rig.wait_probe(WIN + ".live", False, 5)
                _set(rig, track=7, **other)
                rig.settle(0.7)
                assert rig.probe("[%s.shown, %s.needle]" % (WIN, WIN)) == [_glass(DEMO), 139], "a reading was taken unseen: %s" % rig.probe(WIN + ".shown")
                assert [widgets.read(rig, KEY, n) for n in ("title", "position", "breaker")] == ["Neon Geometry", "1:27", "pause"]
                assert seen(watch) == [0, 0, 0, []], seen(watch)
                assert rig.probe(WIN + ".trackTitle") == "Unseen"
            finally:
                rig.ctl("fullscreen", 0)
            rig.wait_probe(WIN + ".live", True, 5)
            rig.wait_for(lambda: rig.probe("[%s.shown, %s.needle]" % (WIN, WIN)) == [_glass(other), 90], 5, what="the reading of the moment shown once it is seen again")
            assert [widgets.read(rig, KEY, n) for n in ("title", "artist", "position", "readout", "breaker")] == ["Unseen", "Nobody", "0:30", "Other", "play_arrow"]
            rig.settle(0.5)
            assert seen(watch) == [1, 0, 0, [90]], "seen again: %s" % seen(watch)


def check_with_the_tick_stopped_a_reading_is_shown_at_once(rig):
    """Nothing on the widget steps on the ambient tick: with it stopped
    (appearance.ambientFps 0) a new place is on the glass, and the pointer
    at it, by the next thing asked of the shell."""
    fps = rig.read_config()["appearance"]["ambientFps"]
    assert fps > 0 and rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            _give(rig, DEMO)
            rig.write_config({"appearance": {"ambientFps": 0}})
            rig.wait_probe("Pulse.running", False, 10)
            _set(rig, position=150, playing=False)
            got = rig.probe("(w => [w.shown.angle, w.shown.at, w.shown.playing, w.needle])(%s)" % WIN)
            assert got == [240, "2:30", False, 240], "with no tick a reading is not shown at once: %s" % got
            assert [widgets.read(rig, KEY, n) for n in ("position", "breaker")] == ["2:30", "play_arrow"] and widgets.read(rig, KEY, "dial", "angle") == 240
    finally:
        rig.write_config({"appearance": {"ambientFps": fps}})
    rig.wait_probe("Pulse.running", True, 10)


def check_the_lamp_test_lights_the_lamp(rig):
    """The annunciator's lamp test lights the widget's lamp though the
    source holds, and with no source too; over, the lamp is dark again."""
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            for readings in (dict(DEMO, playing=False), dict(DEMO, fed=False)):
                _give(rig, readings)
                rig.wait_still(widgets.box(rig, KEY))
                assert widgets.read(rig, KEY, "lamp", "lit") is False and _count(rig, LAMP, _amber) == 0
                rig.probe("Alarms.lampTest = true")
                rig.wait_for(lambda: widgets.read(rig, KEY, "lamp", "lit") is True and _count(rig, LAMP, _amber) >= 16, 5, what="the lamp lit by the test")
                rig.probe("Alarms.lampTest = false")
                rig.wait_for(lambda: widgets.read(rig, KEY, "lamp", "lit") is False and _count(rig, LAMP, _amber) == 0, 5, what="the lamp dark again")
    finally:
        rig.probe("Alarms.lampTest = false")


def check_it_keeps_nothing_of_its_own(rig):
    """Every key pressed and the wheel turned, the widget has kept nothing
    in widgets.json: which source is on the deck is the deck's to keep
    (media.json), and the place in a track the source's."""
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO, sources=["Demo", "Other"])
        with _watched(rig) as watch:
            for at in (HUB, PREVIOUS, NEXT, _at(90, 70)):
                rig.click(*widgets.design(rig, KEY, *at))
            rig.wheel(-1)
            _hover(rig, TITLE, "title")
            rig.wheel(1)
            rig.wait_for(lambda: [a[0] for a in rig.probe(watch + ".asked")] == ["toggle", "previous", "next", "seek", "seek", "source"], 5, what="all of it asked for")
        rig.settle(0.5)
        assert rig.probe(WIN + ".store") == {}, rig.probe(WIN + ".store")
        assert KEY not in rig.read_state("widgets.json", {}).get("state", {}), rig.read_state("widgets.json", {}).get("state")
    rig.move(*REST)


def check_odd_readings_stay_on_one_line_and_read_as_figures(rig):
    """A source's odd readings are shown as nothing worse than dashes: a
    place or a length that is no number, a stream's length of centuries,
    a title or a name with line breaks and control characters in it (on
    one line), and a track that is NaN (no new track on every reading).
    Nothing says NaN, nothing spills to a second line, nothing throws."""
    mark = rig.mark()
    texts = "(w => ['position', 'length', 'title', 'artist', 'readout'].map(n => root.find(w.contentItem, 'objectName', n)).map(i => [i.text, i.lineCount]))(%s)" % WIN
    with widgets.out(rig, KEY, at=AT):
        rig.move(*REST)
        _give(rig, DEMO)
        rig.probe("(function(w) { w.position = NaN; w.length = Infinity; return true; })(%s)" % WIN)
        rig.wait_for(lambda: rig.probe("%s.shown.at" % WIN) == "--:--", 5, what="the place as dashes")
        got = rig.probe(texts)
        assert got[0][0] == "--:--" and got[1][0] == "--:--" and rig.probe("%s.needle" % WIN) == 180, got
        _give(rig, DEMO)
        rig.probe("%s.length = 9223372036854.775" % WIN)
        rig.wait_for(lambda: rig.probe("%s.shown.of" % WIN) == "--:--", 5, what="a stream's length as dashes")
        _give(rig, DEMO, trackTitle="One\nTwo\tThree\u0000", trackArtist="A\r\nB", sources=["X\nY"])
        for text, lines in rig.probe(texts):
            assert "NaN" not in text and "undefined" not in text and lines == 1, rig.probe(texts)
        assert rig.probe(texts)[2][0] == "One Two Three", rig.probe(texts)
        rig.probe("%s.track = NaN" % WIN)
        rig.wait_for(lambda: rig.probe(WIN + ".glitching") is False and rig.probe(WIN + ".homing") is False, 5, what="the hit of the NaN track over")
        with _watched(rig) as watch:
            for at in (90, 93, 96):
                rig.probe("%s.position = %d" % (WIN, at))
                rig.wait_for(lambda: rig.probe(WIN + ".shown.at") == _clock(at), 5, what="the place at %d" % at)
            assert rig.probe("(w => [w.homes, w.hits])(%s)" % watch) == [0, 0], "a NaN track is new on every reading"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)

