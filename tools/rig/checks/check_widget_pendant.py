# tools/rig/checks/check_widget_pendant.py
"""PENDANT STATION, the desk widget of the keys that start what you pick
for them (modules/widgets/PendantStation.qml).

Its name is on it; each of its three banks has the design's outline with
its own tab standing, in a shape the plugin would take; the tab that is
up is lit and the other two are engraved; DESK and PLANT hold the shell's
own keys by their names in the registry; the header tells the bar's time
and date; a key's lamp is lit while its app is open; a press opens the
app and the next one shuts it; a tool's key goes by the frame and is
never lit; a key whose part of the shell is off is dead; a middle click
on a key is the frame's; USED ranks the apps started most, stands as
ranked until its tab is asked for, and each of its keys goes to the app's
window or starts the app; a click on a tab or the wheel over the tabs
brings a bank up, with one tear of the keys; the key pointed at is named
in the header, and the cut corner of a key is no key; unseen, no reading is taken; with the ambient tick stopped
a reading is shown at once; the lamp test lights every lamp; and the bank
that was up comes back."""

import contextlib
import json
import os

import widgets

RIG = dict(widgets.RIG)

KEY = "pendant"
WIN = widgets.win(KEY)
# where the pictures of a failure are kept
SHOTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "crit-rig-widgets")
# a spot of bare desktop for the pointer to rest on, and one for the widget
REST = (1500, 900)
AT = (700, 300)

# the keys of the two banks that are the shell's own, as the design has
# them, and the line under each name
DESK = [("files", "fuel handling"), ("editor", "text and code"), ("term", "dashboard tray"), ("assistant", "claude"),
        ("calc", "quick sums"), ("calendar", "shift calendar")]
PLANT = [("plant", "system updates"), ("mimic", "every workspace"), ("processes", "what is running"),
         ("netmon", "network monitor"), ("storage", "spent fuel pool"), ("alarms", "alarm history")]
# what the header's dim line calls each bank
TITLES = ["DESK BANK", "PLANT BANK", "MOST USED"]

# what the six keys show, in one probe: the texts of each, and how it stands
TILES = ("[1, 2, 3, 4, 5, 6].map(n => { const f = (part, prop) => (root.find(%s.contentItem, 'objectName', 'tile-' + n + part) ?? {})[prop] ?? null; "
         "return { number: f('-number', 'text'), name: f('-name', 'text'), line: f('-line', 'text'), word: f('-word', 'text'), "
         "starts: f('-starts', 'text'), lit: f('', 'lit'), dead: f('', 'dead'), lamp: f('', 'lamp') }; })" % WIN)
IDS = "Apps.entries.map(e => e.id).filter(i => i.startsWith('rigpendant-')).sort()"


def _design(up):
    """The design's outline with the tab of bank `up` standing, in design px."""
    def tab(n, a, b, c, d):
        top = 0 if n == up else 14
        return [(a, 40), (a, top + 8), (b, top), (c, top), (d, top + 8), (d, 40)]
    return ([(0, 50), (10, 40)] + tab(0, 16, 24, 100, 108) + tab(1, 120, 128, 204, 212) + tab(2, 224, 232, 308, 316)
            + [(350, 40), (372, 62), (372, 150), (400, 178), (400, 242), (372, 270), (372, 398), (361, 409), (357, 409),
               (346, 420), (152, 420), (147, 415), (113, 415), (108, 420), (10, 420), (0, 410)])


@contextlib.contextmanager
def _out(rig, bank=None):
    """`with _out(rig) as box:` has the widget out and the pointer off it
    (on `bank`, when one is given, as the bank it was left on). When the
    block is over the widget is away, the pointer at rest and no bank
    kept."""
    try:
        if bank is not None:
            rig.probe("Widgets.setState('pendant', 'bank', %d)" % bank)
        with widgets.out(rig, KEY, at=AT) as box:
            rig.move(*REST)
            yield box
    finally:
        rig.move(*REST)
        rig.probe("Widgets.setState('pendant', 'bank', null)")


def _bank(rig, n):
    """Bring a bank up from outside, through the widget's kept state."""
    assert rig.probe("Widgets.setState('pendant', 'bank', %d)" % n) is True
    rig.wait_probe(WIN + ".bank", n, 5)


def _at(rig, name):
    """The middle of one of the widget's items on the screen."""
    at = widgets.spot(rig, KEY, "objectName", name)
    assert at is not None, "%s is not on the widget" % name
    return at


def _red(p):
    return p[0] > p[1] + 60 and p[0] > p[2] + 60


def _lamp(rig, n):
    """Whether the lamp of key n is lit on the screen: the bar down the
    key's left edge is red."""
    return _red(rig.pixel(*_at(rig, "tile-%d-lamp" % n)))


def _stripe(rig, tab, up):
    """Whether the top of a tab is lit on the screen: `up` says where its
    top is."""
    return _red(rig.pixel(*widgets.design(rig, KEY, 62 + 104 * tab, (0 if up else 14) + 1.5)))


def _is(rig, name, colour):
    """Whether the item of that name is in Colours.<colour>."""
    return rig.probe("Qt.colorEqual(root.find(%s.contentItem, 'objectName', %s).color, Colours.%s)" % (WIN, json.dumps(name), colour))


def _readout(rig, text):
    rig.wait_for(lambda: widgets.read(rig, KEY, "readout") == text, 5, what="the header's line to say %r (it says %r)" % (text, widgets.read(rig, KEY, "readout")))


def _counter(rig, name, target, handler):
    """A counter of a signal, made in the shell once and set back to
    nothing each time it is asked for: the probe expression of it."""
    made = "root.made.find(o => o.objectName === '%s')" % name
    if rig.probe("!!" + made) is not True:
        rig.probe("root.make('import QtQuick\\nimport qs.services\\nConnections { objectName: \"%s\"; property var got: []; target: %s; %s }').objectName"
                  % (name, target, handler))
    rig.probe("(%s.got = []).length" % made)
    return made


def _apps(rig, apps):
    """Desktop entries of a check's own, installed in the rig: {id: (name,
    generic name, window class)}, each started by a `touch` of a file in
    the rig's own scratch dir. Gives {id: that file}."""
    folder = os.path.join(rig.dir, "data", "applications")
    # (the rig makes the folder before the shell starts: Quickshell only
    # watches the folders that were there then)
    assert os.path.isdir(folder), folder
    ran = {}
    for ident, (name, generic, cls) in apps.items():
        ran[ident] = os.path.join(rig.work_dir, ident + ".ran")
        if os.path.exists(ran[ident]):
            os.unlink(ran[ident])
        with open(os.path.join(folder, ident + ".desktop"), "w") as f:
            f.write("[Desktop Entry]\nType=Application\nName=%s\n%s%sExec=touch %s\n"
                    % (name, "GenericName=%s\n" % generic if generic else "", "StartupWMClass=%s\n" % cls if cls else "", ran[ident]))
    rig.wait_probe(IDS, sorted(apps), 20)
    return ran


@contextlib.contextmanager
def _launcher(rig):
    """`with _launcher(rig):` puts back what the launcher counts when the
    block is over (Apps.counts, Apps.last and their two files), and takes
    away the desktop entries and the files a check of this file made."""
    held = rig.probe("[Apps.counts, Apps.last]")
    files = {n: rig.read_state(n) for n in ("launcher.json", "launcher-order.json")}
    try:
        yield
    finally:
        for folder in (os.path.join(rig.dir, "data", "applications"), rig.work_dir):
            for f in os.listdir(folder):
                if f.startswith("rigpendant-"):
                    os.unlink(os.path.join(folder, f))
        rig.wait_probe(IDS, [], 20)
        # (a launch writes both files a moment later: wait for that, so
        # that what is put back is not written over)
        rig.settle(0.6)
        for name, was in files.items():
            if was is not None or rig.read_state(name) is not None:
                rig.write_state(name, was if was is not None else {})
        rig.probe("(function() { Apps.counts = %s; Apps.last = %s; return true; })()" % (json.dumps(held[0]), json.dumps(held[1])))


def _counts(rig, counts):
    """Have the launcher count these starts (in the shell, not on disk)."""
    rig.probe("(Apps.counts = %s) !== null" % json.dumps(counts))


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body."""
    mark = rig.mark()
    with _out(rig):
        legend = rig.probe(WIN + ".legend")
        assert legend == "PENDANT STATION", legend
        assert widgets.spot(rig, KEY, "text", legend), "%r is not on the widget" % legend
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_bank_that_is_up_stands_taller(rig):
    """The tab of the bank kept in the widget's state reaches the top of
    the window, and the other two stop 14 design px short of it: 7 px down
    from the top the one is plate and the others are the desktop."""
    tabs = [62, 166, 270]
    # (dark, as the plate is even under its lamp's light: the light alone,
    # drawn where no tab stands, is nearly the wallpaper)
    plate = lambda p: max(p) < 110
    with _out(rig):
        for bank in (2, 0, 1):
            _bank(rig, bank)
            rig.wait_still(widgets.box(rig, KEY))
            top = [rig.pixel(*widgets.design(rig, KEY, x, 7)) for x in tabs]
            assert [plate(p) for p in top] == [n == bank for n in range(3)], "bank %d: 7 px down, the three tabs are %s" % (bank, top)
            assert [widgets.magenta(p) for p in top] == [n != bank for n in range(3)], "bank %d: 7 px down, the three tabs are %s" % (bank, top)


def check_each_bank_in_its_outline(rig):
    """Each bank has the design's outline with its own tab standing: one
    piece of 36 points in a window of 400 by 420, a shape the plugin would
    take, and what is drawn fills exactly that. Three banks, three shapes."""
    mark = rig.mark()
    scale = rig.probe("Tokens.ui")
    specs = []
    with _out(rig) as box:
        assert (box[2], box[3]) == (round(400 * scale), round(420 * scale)), "a window of %dx%d" % (box[2], box[3])
        unit, unit_y = rig.probe("[%s.unit, %s.unitY]" % (WIN, WIN))
        for bank in (1, 2, 0):
            _bank(rig, bank)
            want = _design(bank)
            pieces = widgets.outline(rig, KEY)
            assert len(pieces) == 1 and len(pieces[0]) == 36, "bank %d: %d pieces, the first of %d points" % (bank, len(pieces), len(pieces[0]))
            off = [(got, w) for got, w in zip(pieces[0], want) if abs(got[0] - w[0] * unit) > 0.01 or abs(got[1] - w[1] * unit_y) > 0.01]
            assert not off, "bank %d: points that are not the design's (drawn, design): %s" % (bank, off[:4])
            spec = widgets.spec(rig, KEY)
            assert spec == widgets.spec_of([want], 400, 420), "bank %d: %s" % (bank, spec)
            assert widgets.spec_problems(spec) == [], "bank %d: %s" % (bank, widgets.spec_problems(spec))
            specs.append(spec)
            rig.wait_still(widgets.box(rig, KEY))
            wrong = widgets.picture_problems(rig, KEY, name=os.path.join(SHOTS, "wrong-pendant-own-%d.png" % bank))
            assert not wrong, "bank %d (picture in %s): %s" % (bank, SHOTS, wrong[:6])
        assert len(set(specs)) == 3, "the three banks do not have three shapes"
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_tab_that_is_up_is_lit(rig):
    """The top of the tab that is up is a red stripe and its legend is
    bright; the other two have no stripe and their legends are engraved."""
    names = ["DESK", "PLANT", "USED"]
    with _out(rig):
        for bank in (2, 1, 0):
            _bank(rig, bank)
            rig.wait_still(widgets.box(rig, KEY))
            for n in range(3):
                legend = "tab-%d-legend" % n
                assert widgets.read(rig, KEY, legend) == names[n], widgets.read(rig, KEY, legend)
                rig.wait_for(lambda: _is(rig, legend, "bright" if n == bank else "engraving"), 5,
                             what="bank %d: the legend of tab %d %s" % (bank, n, "bright" if n == bank else "engraved"))
                assert _stripe(rig, n, n == bank) == (n == bank), "bank %d: the stripe of tab %d is %s" % (bank, n, "dark" if n == bank else "lit")


def check_the_keys_of_the_shell(rig):
    """DESK and PLANT are the design's twelve keys of the shell's own,
    numbered 01 to 06: each with the name the registry gives the app and
    one dim line under it. With nothing open no lamp is lit and the
    header's line is the bank's name."""
    mark = rig.mark()
    with _out(rig):
        for bank, keys in ((0, DESK), (1, PLANT)):
            _bank(rig, bank)
            assert rig.probe(WIN + ".faces.map(f => f.id)") == [k for k, _line in keys], rig.probe(WIN + ".faces.map(f => f.id)")
            names = rig.probe("%s.map(k => ShellApps.find(k).name)" % json.dumps([k for k, _line in keys]))
            assert all(names) and len(set(names)) == 6, names
            tiles = rig.probe(TILES)
            assert [t["number"] for t in tiles] == ["01", "02", "03", "04", "05", "06"], tiles
            assert [t["name"] for t in tiles] == names, "bank %d shows %s, the registry has %s" % (bank, [t["name"] for t in tiles], names)
            assert [t["line"] for t in tiles] == [line for _k, line in keys], [t["line"] for t in tiles]
            assert not any(t["lit"] or t["dead"] or t["lamp"] or t["word"] or t["starts"] for t in tiles), tiles
            rig.wait_still(widgets.box(rig, KEY))
            assert not any(_lamp(rig, n) for n in range(1, 7)), "bank %d: a lamp is lit with nothing open" % bank
            _readout(rig, TITLES[bank])
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_header_tells_the_time(rig):
    """The glass shows the bar's hours and minutes in the display's red,
    and am or pm beside them on a twelve-hour clock; the date stands right
    of it as the bar writes it. A reading given by the rig is shown as it
    is."""
    now = "Time.hours + ':' + Time.minutes"
    twenty_four = rig.read_config()["bar"]["clock"]["twentyFourHour"]
    try:
        with _out(rig):
            rig.wait_for(lambda: widgets.read(rig, KEY, "clock") == rig.probe(now), 5, what="the bar's time on the glass")
            assert _is(rig, "clock", "displayAccent"), "the digits are not the display's red"
            rig.wait_still(widgets.box(rig, KEY))
            x, y = _at(rig, "clock")
            lit = rig.image((round(x - 40), round(y - 16), 80, 32)).count_if(_red)
            assert lit > 40, "%d red px where the digits are" % lit
            today = rig.probe("Qt.formatDateTime(new Date(), 'ddd dd MMM').toUpperCase()")
            assert widgets.read(rig, KEY, "date") == today and len(today.split()) == 3, (widgets.read(rig, KEY, "date"), today)
            for mode in (not twenty_four, twenty_four):
                rig.write_config({"bar": {"clock": {"twentyFourHour": mode}}})
                rig.wait_probe("Time.twentyFour", mode, 10)
                rig.wait_for(lambda: widgets.read(rig, KEY, "clock") == rig.probe(now), 5, what="the bar's time, twenty-four hours %s" % mode)
                rig.wait_for(lambda: widgets.read(rig, KEY, "meridiem") == (None if mode else rig.probe("Time.amPm")), 5,
                             what="am or pm on a twelve-hour clock only (twenty-four hours %s)" % mode)
            assert rig.probe("Time.amPm") in ("AM", "PM")
            # readings of the rig's own
            rig.probe(WIN + ".clock = '12:34'")
            rig.probe(WIN + ".day = 'MON 01 JAN'")
            rig.probe(WIN + ".meridiem = 'PM'")
            rig.wait_for(lambda: [widgets.read(rig, KEY, n) for n in ("clock", "date", "meridiem")] == ["12:34", "MON 01 JAN", "PM"], 5, what="the rig's readings shown")
    finally:
        rig.write_config({"bar": {"clock": {"twentyFourHour": twenty_four}}})
    rig.wait_probe("Time.twentyFour", twenty_four, 10)


def check_a_lamp_for_an_open_app(rig):
    """While an app of the shell is open its key is lit: the lamp down its
    left edge is red, the key says OPEN and the header counts it. Shut, it
    is dark again. No other key is lit by it."""
    mark = rig.mark()
    open_now = "ShellApps.find('processes').isOpen"
    try:
        with _out(rig):
            _bank(rig, 1)
            assert rig.probe(open_now) is False
            rig.ipc("processes", "open")
            rig.wait_probe(open_now, True, 15)
            rig.wait_for(lambda: widgets.read(rig, KEY, "tile-3", "lit") is True, 5, what="the PROCESSES key lit")
            rig.wait_for(lambda: _lamp(rig, 3), 5, what="its lamp red")
            tiles = rig.probe(TILES)
            assert [t["lit"] for t in tiles] == [False, False, True, False, False, False], tiles
            assert [t["word"] for t in tiles] == ["", "", "OPEN", "", "", ""], tiles
            assert not _lamp(rig, 1) and not _lamp(rig, 4), "a lamp beside it is lit too"
            _readout(rig, "PLANT BANK · 1 OPEN")
            rig.ipc("processes", "close")
            rig.wait_probe(open_now, False, 15)
            rig.wait_for(lambda: widgets.read(rig, KEY, "tile-3", "lit") is False, 5, what="the PROCESSES key dark")
            rig.wait_for(lambda: not _lamp(rig, 3), 5, what="its lamp dark")
            _readout(rig, "PLANT BANK")
            # on the other bank, by a reading of the rig's own
            _bank(rig, 0)
            rig.probe(WIN + ".opened = ['files', 'calendar']")
            rig.wait_for(lambda: [t["lit"] for t in rig.probe(TILES)] == [True, False, False, False, False, True], 5, what="FILES and CALENDAR lit")
            _readout(rig, "DESK BANK · 2 OPEN")
    finally:
        rig.ipc("processes", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_key_opens_and_shuts_its_app(rig):
    """A press on the key of an app that is shut opens it, and counts a
    use for the apparatus rack's MOST USED; a press on it while it is open
    and here shuts it, and counts nothing."""
    mark = rig.mark()
    open_now = "ShellApps.find('processes').isOpen"
    uses = "RackState.counts.processes ?? 0"
    rack = rig.probe("({ view: RackState.view, sort: RackState.sort, counts: RackState.counts, last: RackState.last })")
    window = lambda: [w for w in rig.windows() if w["title"] == "Processes"]
    try:
        with _out(rig):
            _bank(rig, 1)
            before = rig.probe(uses)
            assert rig.probe(open_now) is False and not window()
            rig.click(*_at(rig, "tile-3"))
            rig.wait_for(window, 15, what="the processes window")
            rig.wait_probe(open_now, True, 5)
            assert rig.probe(uses) == before + 1, "the rack counted %s uses, %s before" % (rig.probe(uses), before)
            rig.wait_for(lambda: widgets.read(rig, KEY, "tile-3", "lit") is True, 5, what="the key lit")
            rig.click(*_at(rig, "tile-3"))
            rig.wait_probe(open_now, False, 10)
            rig.wait_for(lambda: not window(), 10, what="the processes window gone")
            assert rig.probe(uses) == before + 1, "shutting it counted a use"
    finally:
        rig.ipc("processes", "close")
        rig.probe("(function() { RackState.takeFile(%s); RackState.save(); return true; })()" % json.dumps(rack))
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_tool_key_goes_by_the_frame(rig):
    """The key of a tool that does not open by itself (the calculator)
    asks the frame for it once, with no delay, and the frame brings it
    out. Such a key is never lit."""
    mark = rig.mark()
    rack = rig.probe("({ view: RackState.view, sort: RackState.sort, counts: RackState.counts, last: RackState.last })")
    asked = _counter(rig, "pendant-tool-runs", "ShellState", "function onToolRunRequested(key, delay) { got = [...got, [key, delay]]; }")
    try:
        with _out(rig):
            assert rig.probe("['term', 'calc'].map(k => ShellApps.find(k).openable)") == [False, False]
            assert rig.plates()["calc"] is False
            rig.click(*_at(rig, "tile-5"))
            rig.wait_for(lambda: rig.probe(asked + ".got") == [["calc", 0]], 5, what="the calculator asked for once, with no delay (asked: %s)" % rig.probe(asked + ".got"))
            rig.wait_plate("calc", True)
            rig.settle(0.4)
            tiles = rig.probe(TILES)
            assert not tiles[4]["lit"] and tiles[4]["word"] == "", "the calculator's key is lit: %s" % tiles[4]
            assert rig.probe(asked + ".got") == [["calc", 0]], rig.probe(asked + ".got")
    finally:
        rig.ipc("calc", "close")
        rig.probe("(function() { RackState.takeFile(%s); RackState.save(); return true; })()" % json.dumps(rack))
    rig.wait_plate("calc", False)
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_key_whose_part_is_off_is_dead(rig):
    """With the calendar turned off its key is dead: dark, OFF where OPEN
    would be, its name engraved and no line under it, and named so in the
    header when pointed at. A press on it opens nothing: it is plate, and
    the press is the body's. Turned on again the key is as before."""
    was = rig.read_config()["calendar"]["enabled"]
    taps = _counter(rig, "pendant-taps", "Widgets.window(\"pendant\")", "function onTapped(at, piece) { got = [...got, piece]; }")
    try:
        with _out(rig):
            # (made before the widget was out: its target is taken now)
            rig.probe("(%s.target = %s) !== null" % (taps, WIN))
            assert was is True and rig.probe(TILES)[5]["dead"] is False
            rig.write_config({"calendar": {"enabled": False}})
            rig.wait_probe("ShellApps.find('calendar').on", False, 10)
            rig.wait_for(lambda: rig.probe(TILES)[5]["dead"] is True, 5, what="the CALENDAR key dead")
            tile = rig.probe(TILES)[5]
            assert (tile["number"], tile["name"], tile["line"], tile["word"], tile["lit"]) == ("06", "CALENDAR", None, "OFF", False), tile
            rig.wait_for(lambda: _is(rig, "tile-6-name", "engraving"), 5, what="its name engraved")
            assert [t["dead"] for t in rig.probe(TILES)] == [False] * 5 + [True], "another key is dead too"
            rig.move(*_at(rig, "tile-6"))
            _readout(rig, "CALENDAR · OFF")
            rig.click(*_at(rig, "tile-6"))
            rig.wait_for(lambda: rig.probe(taps + ".got") == [0], 5, what="the press on a dead key taken as the body's")
            rig.settle(0.4)
            assert rig.probe("Agenda.windowOpen") is False, "a dead key opened its app"
            rig.move(*REST)
            rig.write_config({"calendar": {"enabled": True}})
            rig.wait_for(lambda: rig.probe(TILES)[5]["dead"] is False, 10, what="the CALENDAR key alive again")
            tile = rig.probe(TILES)[5]
            assert (tile["line"], tile["word"]) == ("shift calendar", ""), tile
    finally:
        rig.write_config({"calendar": {"enabled": was}})
    rig.wait_probe("ShellApps.find('calendar').on", was, 10)


def check_the_middle_button_on_a_key_is_the_frames(rig):
    """A key takes the left button and no other: a middle click on one
    puts the widget away, as it does anywhere on the body, and opens
    nothing."""
    mark = rig.mark()
    asked = _counter(rig, "pendant-tool-runs", "ShellState", "function onToolRunRequested(key, delay) { got = [...got, [key, delay]]; }")
    widgets.put_out(rig, KEY, at=AT)
    try:
        rig.move(*REST)
        assert rig.probe("Widgets.out").count(KEY) == 1
        rig.click(*_at(rig, "tile-2"), button="middle")
        rig.wait_for(lambda: widgets.box(rig, KEY) is None, 10, what="the widget put away by a middle click on a key")
        assert KEY not in rig.probe("Widgets.out"), rig.probe("Widgets.out")
        rig.settle(0.4)
        assert rig.probe("ShellApps.find('editor').isOpen") is False and rig.probe(asked + ".got") == [], "the middle click pressed the key"
    finally:
        rig.move(*REST)
        if widgets.box(rig, KEY) is not None:
            widgets.put_away(rig, KEY)
        rig.ipc("editor", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_used_bank_ranks_the_most_started(rig):
    """USED is the six apps of the launcher's catalogue started most, the
    most first and equals by name: each key with the app's name, its
    generic name in small letters (its id for an app with none) and how
    often it was started. An app never started is not on it, nor one that
    is counted but not installed. With fewer than six the other keys are
    SPARE and dead."""
    mark = rig.mark()
    generic = {"alpha": "Web Browser", "bravo": "Terminal", "charlie": "", "delta": "Mail Client", "echo": "Image Editor",
               "foxtrot": "3D Modelling", "golf": "Digital Painting", "hotel": "Never Started"}
    apps = {"rigpendant-" + n: ("Rigpen " + n.title(), g, "") for n, g in generic.items()}
    counts = {"rigpendant-golf": 40, "rigpendant-charlie": 31, "rigpendant-bravo": 31, "rigpendant-alpha": 12, "rigpendant-foxtrot": 7,
              "rigpendant-echo": 3, "rigpendant-delta": 1, "rigpendant-gone": 99}
    with _launcher(rig):
        _apps(rig, apps)
        _counts(rig, counts)
        with _out(rig, bank=2):
            assert rig.probe(WIN + ".bank") == 2
            tiles = rig.probe(TILES)
            assert [t["name"] for t in tiles] == ["Rigpen Golf", "Rigpen Bravo", "Rigpen Charlie", "Rigpen Alpha", "Rigpen Foxtrot", "Rigpen Echo"], [t["name"] for t in tiles]
            assert [t["line"] for t in tiles] == ["digital painting", "terminal", "rigpendant-charlie", "web browser", "3d modelling", "image editor"], [t["line"] for t in tiles]
            assert [t["starts"] for t in tiles] == ["×40", "×31", "×31", "×12", "×7", "×3"], [t["starts"] for t in tiles]
            assert [t["number"] for t in tiles] == ["01", "02", "03", "04", "05", "06"]
            assert not any(t["dead"] or t["lit"] for t in tiles), tiles
            _readout(rig, "MOST USED")
            rig.move(*_at(rig, "tile-2"))
            _readout(rig, "Rigpen Bravo · 31 STARTS")
            rig.move(*REST)
            # two apps started: four keys to spare
            _counts(rig, {"rigpendant-echo": 1, "rigpendant-delta": 2})
            rig.click(*_at(rig, "tab-2"))
            rig.wait_for(lambda: [t["name"] for t in rig.probe(TILES)] == ["Rigpen Delta", "Rigpen Echo"] + ["SPARE"] * 4, 5, what="two keys and four to spare")
            tiles = rig.probe(TILES)
            assert [t["dead"] for t in tiles] == [False, False, True, True, True, True], tiles
            assert all(t["line"] is None and t["starts"] is None and t["word"] == "" and not t["lit"] for t in tiles[2:]), tiles[2:]
            assert [t["number"] for t in tiles] == ["01", "02", "03", "04", "05", "06"]
            rig.wait_for(lambda: _is(rig, "tile-4-name", "engraving"), 5, what="SPARE engraved")
            rig.move(*_at(rig, "tile-4"))
            _readout(rig, "SPARE")
            rig.click(*_at(rig, "tile-4"))
            rig.move(*REST)
            _readout(rig, "MOST USED")
            assert rig.probe(WIN + ".bank") == 2
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_used_bank_stands_until_its_tab_is_asked(rig):
    """What is on USED is read as the widget is put out and each time its
    tab is asked for, and stands in between: the launcher counting other
    starts moves no key and changes no figure. A click on its tab while it
    is up ranks it again, with a tear of the keys; so does coming back to
    it from another bank. A bank with nothing on it says so in the header,
    and takes its first key as soon as there is one."""
    a, b, c = "Rigpen Alpha", "Rigpen Bravo", "Rigpen Charlie"
    apps = {"rigpendant-" + name.split()[1].lower(): (name, "", "") for name in (a, b, c)}
    shown = lambda: [(t["name"], t["starts"]) for t in rig.probe(TILES)[:3]]
    with _launcher(rig):
        _apps(rig, apps)
        _counts(rig, {"rigpendant-alpha": 9, "rigpendant-bravo": 7, "rigpendant-charlie": 5})
        with _out(rig, bank=2):
            assert shown() == [(a, "×9"), (b, "×7"), (c, "×5")], shown()
            # other starts are counted: nothing moves
            _counts(rig, {"rigpendant-alpha": 9, "rigpendant-bravo": 7, "rigpendant-charlie": 30})
            rig.move(*_at(rig, "tile-1"))
            rig.settle(0.6)
            rig.move(*REST)
            assert shown() == [(a, "×9"), (b, "×7"), (c, "×5")], "the bank was ranked again while it stood: %s" % shown()
            # its tab asked for again
            tears = rig.probe(WIN + ".tears")
            rig.click(*_at(rig, "tab-2"))
            rig.wait_for(lambda: shown() == [(c, "×30"), (a, "×9"), (b, "×7")], 5, what="the bank ranked again on a click of its tab")
            assert rig.probe(WIN + ".tears") == tears + 1, "ranked again, the keys tore %d times" % (rig.probe(WIN + ".tears") - tears)
            # away to another bank and back
            rig.click(*_at(rig, "tab-0"))
            rig.wait_probe(WIN + ".bank", 0, 5)
            _counts(rig, {"rigpendant-alpha": 9, "rigpendant-bravo": 70, "rigpendant-charlie": 30})
            rig.settle(0.3)
            rig.click(*_at(rig, "tab-2"))
            rig.wait_probe(WIN + ".bank", 2, 5)
            rig.wait_for(lambda: shown() == [(b, "×70"), (c, "×30"), (a, "×9")], 5, what="the bank ranked as its tab came up")
            # nothing on it: the first app counted comes on by itself,
            # the next one does not
            _counts(rig, {})
            rig.click(*_at(rig, "tab-2"))
            rig.wait_for(lambda: [t["name"] for t in rig.probe(TILES)] == ["SPARE"] * 6, 5, what="six keys to spare")
            rig.move(*REST)
            _readout(rig, "MOST USED · NONE YET")
            _counts(rig, {"rigpendant-charlie": 1})
            rig.wait_for(lambda: [t["name"] for t in rig.probe(TILES)] == [c] + ["SPARE"] * 5, 5, what="the first app counted on the empty bank")
            _counts(rig, {"rigpendant-charlie": 1, "rigpendant-alpha": 4})
            rig.settle(0.6)
            assert [t["name"] for t in rig.probe(TILES)] == [c] + ["SPARE"] * 5, "a second app came on by itself"
        # put out again, it is ranked from what is counted now
        with _out(rig, bank=2):
            assert rig.probe(WIN + ".bank") == 2
            assert shown()[:2] == [(a, "×4"), (c, "×1")], shown()


def check_a_used_key_goes_to_the_window_or_starts_the_app(rig):
    """The key of an app that has a window (its class found as the window
    switcher finds an app's) is lit and says RUNNING, and a press on it
    asks Hyprland for that window and starts nothing. The key of an app
    with no window is dark, and a press starts the app through the
    launcher, which counts the start; the key stays where it was."""
    mark = rig.mark()
    apps = {
        "rigpendant-run": ("Rigpen Run", "Terminal", "foot"),
        "rigpendant-idle": ("Rigpen Idle", "Notes", "RigPendantIdle"),
    }
    # a window Hyprland does not have, so that asking for it moves nothing
    # in the rig: the fake Hyprland notes what it was asked and does no more
    ghost = "5a5a0000beef"
    with _launcher(rig):
        ran = _apps(rig, apps)
        _counts(rig, {"rigpendant-run": 5, "rigpendant-idle": 3})
        with _out(rig, bank=2):
            listed = rig.probe("Hyprland.toplevels.values.map(t => t.address + ' ' + (t.lastIpcObject?.class ?? ''))")
            assert any(line.endswith(" foot") for line in listed), listed
            rig.wait_for(lambda: rig.probe(WIN + ".clients") == "\n".join(listed), 5, what="Hyprland's windows read")
            rig.wait_for(lambda: [t["lit"] for t in rig.probe(TILES)[:2]] == [True, False], 5, what="the key of the app with a window lit")
            tiles = rig.probe(TILES)
            assert [(t["name"], t["word"]) for t in tiles[:2]] == [("Rigpen Run", "RUNNING"), ("Rigpen Idle", "")], tiles[:2]
            rig.wait_for(lambda: _lamp(rig, 1), 5, what="its lamp red")
            assert not _lamp(rig, 2)
            _readout(rig, "MOST USED · 1 RUNNING")
            rig.move(*_at(rig, "tile-1"))
            _readout(rig, "Rigpen Run · RUNNING")
            # a press goes to the window
            rig.probe(WIN + ".clients = %s" % json.dumps(ghost + " foot"))
            since = len(rig.dispatches())
            asked = lambda: [d for d in rig.dispatches(since) if ghost in d]
            rig.click(*_at(rig, "tile-1"))
            rig.wait_for(lambda: len(asked()) == 1, 5, what="Hyprland asked for the window")
            assert "focus" in asked()[0] and "address:0x" + ghost in asked()[0], asked()
            # with no window the lamp is dark, and a press starts it
            rig.probe(WIN + ".clients = ''")
            rig.wait_for(lambda: rig.probe(TILES)[0]["lit"] is False, 5, what="the key dark with its window gone")
            rig.move(*REST)
            _readout(rig, "MOST USED")
            assert not os.path.exists(ran["rigpendant-run"]) and not os.path.exists(ran["rigpendant-idle"]), "an app was started by the way"
            rig.click(*_at(rig, "tile-2"))
            rig.wait_for(lambda: os.path.exists(ran["rigpendant-idle"]), 15, what="the app's command to run")
            rig.wait_probe("Apps.counts['rigpendant-idle']", 4, 5)
            rig.settle(0.5)
            assert not os.path.exists(ran["rigpendant-run"]), "the other app ran too"
            assert len(asked()) == 1, asked()
            tiles = rig.probe(TILES)
            assert [(t["name"], t["starts"]) for t in tiles[:2]] == [("Rigpen Run", "×5"), ("Rigpen Idle", "×3")], tiles[:2]
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_a_click_on_a_tab_brings_its_bank_up(rig):
    """A click on a tab brings its bank up: its keys, its outline and its
    shape at once, one tear of the keys, and the bank kept in
    widgets.json. A click on the tab that is up changes nothing, nor does
    one in the cut corner of a tab, which is no part of it."""
    mark = rig.mark()
    kept = lambda: rig.read_state("widgets.json", {}).get("state", {}).get("pendant", {}).get("bank")
    with _out(rig):
        assert rig.probe("Tokens.anim.speed") > 0, "the rig runs with no motion: no tear to count"
        assert rig.probe("[%s.bank, %s.tears]" % (WIN, WIN)) == [0, 0]
        for n, (bank, keys) in enumerate(((1, PLANT), (2, None), (0, DESK)), 1):
            rig.click(*_at(rig, "tab-%d" % bank))
            rig.wait_probe(WIN + ".bank", bank, 5)
            assert widgets.spec(rig, KEY) == widgets.spec_of([_design(bank)], 400, 420), "bank %d up, the shape is another's" % bank
            if keys:
                assert rig.probe(WIN + ".faces.map(f => f.id)") == [k for k, _line in keys]
            _readout(rig, TITLES[bank] + (" · NONE YET" if bank == 2 else ""))
            rig.wait_for(lambda: kept() == bank, 5, what="the bank kept in widgets.json")
            assert rig.probe("Widgets.state('pendant').bank") == bank
            assert rig.probe(WIN + ".tears") == n, "%d tears after %d changes of bank" % (rig.probe(WIN + ".tears"), n)
        # the tab that is up, and the cut corner of another
        rig.click(*_at(rig, "tab-0"))
        assert not widgets.inside(_design(0), 121, 15) and widgets.inside(_design(0), 125, 30)
        rig.click(*widgets.design(rig, KEY, 121, 15))
        rig.settle(0.5)
        assert rig.probe("[%s.bank, %s.tears]" % (WIN, WIN)) == [0, 3], rig.probe("[%s.bank, %s.tears]" % (WIN, WIN))
        rig.wait_still(widgets.box(rig, KEY))
        assert not widgets.picture_problems(rig, KEY), widgets.picture_problems(rig, KEY)[:6]
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_wheel_over_the_tabs_turns_the_banks(rig):
    """The wheel over the tab row: a notch down is the next bank and a
    notch up the one before, with a tear each; at either end it stays.
    Over the keys the wheel turns nothing."""
    turned = lambda: rig.probe("[%s.bank, %s.tears]" % (WIN, WIN))
    with _out(rig):
        assert turned() == [0, 0]
        rig.move(*_at(rig, "tab-1"))
        rig.settle(0.3)
        for notch, want in ((1, [1, 1]), (1, [2, 2]), (1, [2, 2]), (-1, [1, 3]), (-1, [0, 4]), (-1, [0, 4])):
            rig.wheel(notch)
            if want != turned():
                rig.wait_for(lambda: turned() == want, 5, what="a notch %s to give bank and tears %s (they are %s)" % ("down" if notch > 0 else "up", want, turned()))
            rig.settle(0.3)
            assert turned() == want, turned()
        rig.move(*_at(rig, "tile-3"))
        rig.settle(0.3)
        rig.wheel(1)
        rig.settle(0.5)
        assert turned() == [0, 4], "the wheel over a key turned the banks: %s" % turned()


def check_the_key_pointed_at_is_named(rig):
    """The pointer on a key: the header's dim line gives the key's name,
    and how it stands, in place of the bank's, and brighter; off the key
    it is the bank's again."""
    with _out(rig):
        rig.probe(WIN + ".opened = ['files']")
        _readout(rig, "DESK BANK · 1 OPEN")
        names = rig.probe("['files', 'editor', 'calendar'].map(k => ShellApps.find(k).name)")
        rig.move(*_at(rig, "tile-2"))
        rig.wait_probe(WIN + ".pointing", 1, 5)
        _readout(rig, names[1])
        rig.wait_for(lambda: rig.probe("Qt.colorEqual(root.find(%s.contentItem, 'objectName', 'readout').children[0].color, Colours.label)" % WIN), 5, what="the line brighter")
        rig.move(*_at(rig, "tile-1"))
        rig.wait_probe(WIN + ".pointing", 0, 5)
        _readout(rig, names[0] + " · OPEN")
        rig.move(*_at(rig, "tile-6"))
        rig.wait_probe(WIN + ".pointing", 5, 5)
        _readout(rig, names[2])
        # the gap between two keys is no key
        first, second = _at(rig, "tile-1"), _at(rig, "tile-2")
        rig.move((first[0] + second[0]) / 2, first[1])
        rig.wait_probe(WIN + ".pointing", -1, 5)
        _readout(rig, "DESK BANK · 1 OPEN")
        rig.move(*_at(rig, "tile-6"))
        rig.move(*REST)
        rig.wait_probe(WIN + ".pointing", -1, 5)
        rig.wait_for(lambda: rig.probe("Qt.colorEqual(root.find(%s.contentItem, 'objectName', 'readout').children[0].color, Colours.engraving)" % WIN), 5, what="the line dim again")


def check_the_cut_corner_of_a_key_is_no_key(rig):
    """A key is the shape that is drawn: the cut corner at its bottom
    right is plate, so the pointer there names no key and a press there
    opens nothing."""
    with _out(rig):
        rig.move(*widgets.design(rig, KEY, 357, 196))
        rig.settle(0.3)
        assert rig.probe(WIN + ".pointing") == -1, "the cut corner of key 2 is taken as the key"
        rig.click(*widgets.design(rig, KEY, 357, 196))
        rig.settle(0.4)
        assert rig.probe("ShellApps.find('editor').isOpen") is False, "a press in the cut corner opened the editor"
        rig.move(*widgets.design(rig, KEY, 340, 180))
        rig.wait_probe(WIN + ".pointing", 1, 5)
    rig.ipc("editor", "close")


def check_unseen_it_takes_no_reading(rig):
    """While a fullscreen window covers its screen the widget is not live:
    a new time, a new date and an app opened change nothing on it, and it
    does not read Hyprland's windows. Seen again it shows the last of
    each."""
    shown = lambda: [widgets.read(rig, KEY, "clock"), widgets.read(rig, KEY, "date"), rig.probe(TILES)[0]["lit"]]
    with _out(rig):
        rig.probe(WIN + ".clock = '10:10'")
        rig.probe(WIN + ".day = 'MON 01 JAN'")
        rig.probe(WIN + ".opened = []")
        rig.wait_for(lambda: shown() == ["10:10", "MON 01 JAN", False], 5, what="the first readings shown")
        _bank(rig, 2)
        rig.wait_for(lambda: len(rig.probe(WIN + ".clients")) > 0, 5, what="Hyprland's windows read while USED is seen")
        _bank(rig, 0)
        assert rig.probe(WIN + ".clients") == "", "Hyprland's windows are read with another bank up"
        try:
            rig.ctl("fullscreen", 1)
            rig.wait_probe(WIN + ".live", False, 5)
            rig.probe(WIN + ".clock = '11:11'")
            rig.probe(WIN + ".day = 'TUE 02 JAN'")
            rig.probe(WIN + ".opened = ['files']")
            rig.settle(0.7)
            assert shown() == ["10:10", "MON 01 JAN", False], "a reading was taken unseen: %s" % shown()
            # (the bank itself is the outline: it follows at once,
            # seen or not, but no window is read for it and no key tears)
            tears = rig.probe(WIN + ".tears")
            _bank(rig, 2)
            rig.settle(0.4)
            assert rig.probe("[%s.clients, %s.tears]" % (WIN, WIN)) == ["", tears], "unseen, USED read Hyprland's windows or tore its keys"
            _bank(rig, 0)
        finally:
            rig.ctl("fullscreen", 0)
        rig.wait_probe(WIN + ".live", True, 5)
        rig.wait_for(lambda: shown() == ["11:11", "TUE 02 JAN", True], 5, what="the last readings shown once it is seen again")


def check_with_the_tick_stopped_a_reading_is_shown_at_once(rig):
    """Nothing on the widget waits for the ambient tick: with it stopped
    (appearance.ambientFps 0) a new reading is on the glass and on the
    keys in the moment it is given, as it is with the tick running."""
    fps = rig.read_config()["appearance"]["ambientFps"]
    assert fps > 0 and rig.probe("Pulse.running") is True, "the ambient tick is stopped to begin with"
    given = ("(function(w) { w.clock = %s; w.opened = %s; return [w.seen.clock, w.faces.map(f => f.state === 'lit'), "
             "root.find(w.contentItem, 'objectName', 'clock').text, root.find(w.contentItem, 'objectName', 'tile-2').lit]; })(" + WIN + ")")
    lit = lambda *keys: [n in keys for n in range(6)]
    try:
        with _out(rig):
            got = rig.probe(given % ("'10:10'", "['files']"))
            assert got == ["10:10", lit(0), "10:10", False], "on the tick a reading is not shown at once: %s" % got
            rig.write_config({"appearance": {"ambientFps": 0}})
            rig.wait_probe("Pulse.running", False, 10)
            got = rig.probe(given % ("'11:11'", "['editor', 'calendar']"))
            assert got == ["11:11", lit(1, 5), "11:11", True], "with no tick a reading is not shown at once: %s" % got
            rig.wait_for(lambda: _lamp(rig, 2) and _lamp(rig, 6) and not _lamp(rig, 1), 5, what="the lamps of the new reading on the screen")
    finally:
        rig.write_config({"appearance": {"ambientFps": fps}})
    rig.wait_probe("Pulse.running", True, 10)


def check_the_lamp_test_lights_every_lamp(rig):
    """While the annunciator's lamp test is held the glass shows 88:88,
    every key's lamp is lit (a dead key's too) and so is the top of all
    three tabs; let go, each is as it was."""
    was = rig.read_config()["calendar"]["enabled"]
    try:
        with _out(rig):
            rig.probe(WIN + ".clock = '10:10'")
            rig.probe(WIN + ".opened = ['editor']")
            rig.write_config({"calendar": {"enabled": False}})
            rig.wait_for(lambda: rig.probe(TILES)[5]["dead"] is True, 10, what="the CALENDAR key dead")
            rig.wait_for(lambda: [_lamp(rig, n) for n in range(1, 7)] == [False, True, False, False, False, False], 5, what="one lamp lit")
            assert [_stripe(rig, n, n == 0) for n in range(3)] == [True, False, False]
            rig.probe("Alarms.lampTest = true")
            rig.wait_for(lambda: widgets.read(rig, KEY, "clock") == "88:88", 5, what="88:88 on the glass")
            rig.wait_for(lambda: all(_lamp(rig, n) for n in range(1, 7)), 5, what="every lamp lit")
            assert [_stripe(rig, n, n == 0) for n in range(3)] == [True, True, True], "the tabs' stripes under the lamp test"
            tiles = rig.probe(TILES)
            assert [t["lamp"] for t in tiles] == [True] * 6 and [t["lit"] for t in tiles] == [False, True, False, False, False, False], tiles
            rig.wait_still(widgets.box(rig, KEY))
            assert not widgets.picture_problems(rig, KEY), widgets.picture_problems(rig, KEY)[:6]
            rig.probe("Alarms.lampTest = false")
            rig.wait_for(lambda: widgets.read(rig, KEY, "clock") == "10:10", 5, what="the time on the glass again")
            rig.wait_for(lambda: [_lamp(rig, n) for n in range(1, 7)] == [False, True, False, False, False, False], 5, what="one lamp lit again")
            assert [_stripe(rig, n, n == 0) for n in range(3)] == [True, False, False]
    finally:
        rig.probe("Alarms.lampTest = false")
        rig.write_config({"calendar": {"enabled": was}})
    rig.wait_probe("ShellApps.find('calendar').on", was, 10)


def check_the_bank_comes_back(rig):
    """Put away and out again, the widget stands on the bank it was left
    on, in that bank's outline, with no tear as it comes; with nothing
    kept it is the first."""
    mark = rig.mark()
    try:
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            assert rig.probe(WIN + ".bank") == 0
            rig.click(*_at(rig, "tab-1"))
            rig.wait_probe(WIN + ".bank", 1, 5)
            rig.wait_for(lambda: rig.read_state("widgets.json", {}).get("state", {}).get("pendant", {}).get("bank") == 1, 5, what="the bank kept")
        rig.wait_probe(WIN, None, 5)
        with widgets.out(rig, KEY, at=AT):
            rig.move(*REST)
            assert rig.probe("[%s.bank, %s.tears]" % (WIN, WIN)) == [1, 0], rig.probe("[%s.bank, %s.tears]" % (WIN, WIN))
            assert rig.probe(WIN + ".faces.map(f => f.id)") == [k for k, _line in PLANT]
            assert widgets.spec(rig, KEY) == widgets.spec_of([_design(1)], 400, 420)
            rig.wait_for(lambda: _stripe(rig, 1, True) and not _stripe(rig, 0, False), 5, what="the PLANT tab lit")
            rig.wait_still(widgets.box(rig, KEY))
            assert not widgets.picture_problems(rig, KEY), widgets.picture_problems(rig, KEY)[:6]
            _readout(rig, "PLANT BANK")
        rig.probe("Widgets.setState('pendant', 'bank', null)")
        with widgets.out(rig, KEY, at=AT):
            assert rig.probe(WIN + ".bank") == 0
    finally:
        rig.probe("Widgets.setState('pendant', 'bank', null)")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
