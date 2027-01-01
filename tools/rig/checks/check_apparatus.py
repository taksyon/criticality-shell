# tools/rig/checks/check_apparatus.py
"""The apparatus rack as a picker: what's typed puts the best answers
first, the plate keeps its height while a search thins the keys, and the
picked key is lit lighter than the rest with a legend that reads. Every
app of services/ShellApps.qml stands on it (RackState's apps.json from
before a new key still loads, with the new key in its order)."""

import os
import re

from rig import REPO, static

RIG = {"group": "apparatus", "timeout": 120}

RACK = "root.panel('apps', '')"

# The apps kept off the rack on purpose, each with why. Every other entry
# of services/ShellApps.qml stands on it, so that a new app can't be
# forgotten there (it was: the checksum, scratch pad, regex and converter).
OFF_RACK = {}

# the tool rack's tools, and the apps, that came after the rack's keys
# first stood
NEW_KEYS = ["hash", "scratch", "regex", "converter", "sysmon", "spreadsheet", "maps", "touchtest", "pictures"]


def _registry():
    """services/ShellApps.qml's entries as written: [{field: text}]."""
    with open(os.path.join(REPO, "services", "ShellApps.qml")) as f:
        text = f.read()
    return [dict(re.findall(r"^            (\w+): (.*)$", m.group(1), re.M))
            for m in re.finditer(r"\n        ShellApp \{\n(.*?)\n        \}", text, re.S)]


def _rack_state(rig):
    """What RackState holds, as apps.json holds it."""
    return rig.probe("({view: RackState.view, sort: RackState.sort, counts: RackState.counts, last: RackState.last})")


def _put_back(rig, was):
    """apps.json and RackState as _rack_state found them (a key started
    counts, and the checks after this one share the shell)."""
    rig.write_state("apps.json", was)
    rig.wait_probe("[RackState.view, RackState.sort, RackState.counts, RackState.last]", [was["view"], was["sort"], was["counts"], was["last"]])


@static
def check_every_app_meant_for_the_rack_is_on_it():
    """Every app of the registry stands on the rack but those OFF_RACK
    names, each with a line to say what it is and more names to find it
    by, and every tool of the tool rack is one of them."""
    apps = _registry()
    assert len(apps) > 40, "only %d apps read from services/ShellApps.qml" % len(apps)
    keys = [a["key"].strip('"') for a in apps]
    # off, or there only at times: anything but no rack or "rack: true"
    off = [k for k, a in zip(keys, apps) if a.get("rack", "true") != "true"]
    assert sorted(off) == sorted(OFF_RACK), "off the apparatus rack (or by a binding) and not in OFF_RACK (or the other way): %s" % off
    for key, a in zip(keys, apps):
        if key in OFF_RACK:
            continue
        for field in ("name", "icon", "about", "words"):
            assert a.get(field, '""') != '""', "%s: on the rack with no %s" % (key, field)
    with open(os.path.join(REPO, "modules", "tools", "Toolbox.qml")) as f:
        toolbox = f.read()
    start = toolbox.index("readonly property var tools: [")
    tools = re.findall(r'^            key: "(\w+)",$', toolbox[start:toolbox.index("\n    ]\n", start)], re.M)
    assert len(tools) > 15, tools
    missing = [t for t in tools if t not in keys or t in OFF_RACK]
    assert not missing, "tools of the tool rack with no key on the apparatus rack: %s" % missing


def check_every_app_stands_in_the_shell(rig):
    """In the shell, the rack holds every app of the registry but those
    OFF_RACK names, the new tools at its end (after KEYBOARD, the last
    key before them, so that no key moved in RACK ORDER), each found by
    its name and by what it does, and one started puts the rack away and
    opens its window."""
    every = rig.probe("ShellApps.all.map(a => a.key)")
    keys = rig.probe(RACK + ".rack.apps.map(a => a.key)")
    assert keys == [k for k in every if k not in OFF_RACK], (keys, every)
    assert keys[-len(NEW_KEYS) - 2:] == ["magnifier", "osk"] + NEW_KEYS, keys
    was = _rack_state(rig)
    _open(rig)
    try:
        for query, key in (("checksum", "hash"), ("sha256", "hash"), ("scratch", "scratch"), ("base64", "scratch"),
                           ("regex", "regex"), ("pattern", "regex"), ("conv", "converter"), ("time zones", "converter")):
            assert _found(rig, query)[0] == key, (query, _found(rig, query))
        # what was found first before stays so
        assert _found(rig, "time")[0] == "timer", _found(rig, "time")
        assert _found(rig, "units")[0] == "units", _found(rig, "units")
        _found(rig, "")
        rig.probe(RACK + ".launch('converter')")
        rig.wait_probe("Instruments.converterOpen", True)
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Converter"], 20, what="the converter's window")
        rig.wait_plate("apps", out=False)
    finally:
        rig.ipc("instruments", "close")
        rig.ipc("apps", "close")
        rig.wait_probe("Instruments.converterOpen", False)
        _put_back(rig, was)


def check_an_older_apps_json(rig):
    """An apps.json written before the new keys were (an order chosen, the
    old keys' counts), there as the shell starts, loads as it was, and the
    new keys stand in every order: at their places in the rack's, and with
    the ones never started in MOST USED and LAST USED."""
    was = _rack_state(rig)
    old = {"view": "grid", "sort": "used", "counts": {"ruler": 3, "files": 1, "trim": 2}, "last": {"ruler": 2000, "files": 3000, "trim": 1000}}
    rig.stop_shell()
    rig.write_state("apps.json", old)
    rig.start_shell()
    try:
        rig.wait_probe("[RackState.sort, RackState.view]", ["used", "grid"])
        _open(rig)
        assert rig.probe("RackState.counts") == old["counts"], rig.probe("RackState.counts")
        _found(rig, "")
        rack = rig.probe(RACK + ".rack.available.map(a => a.key)")
        assert all(k in rack for k in NEW_KEYS), rack
        rest = [k for k in rack if k not in ("ruler", "trim", "files")]
        assert _keys(rig) == ["ruler", "trim", "files"] + rest, _keys(rig)
        rig.ipc("apps", "sort", "recent")
        assert _keys(rig) == ["files", "ruler", "trim"] + rest, _keys(rig)
        rig.ipc("apps", "sort", "rack")
        assert _keys(rig) == rack
        # the counts were kept, and a new key counts as the old ones do
        rig.probe(RACK + ".launch('regex')")
        rig.wait_probe("Instruments.regexOpen", True)
        rig.wait_for(lambda: ((rig.read_state("apps.json") or {}).get("counts") or {}).get("regex") == 1, what="the regex's count in apps.json")
        assert rig.read_state("apps.json")["counts"]["ruler"] == 3, rig.read_state("apps.json")
    finally:
        rig.ipc("instruments", "close")
        rig.ipc("apps", "close")
        rig.wait_probe("Instruments.regexOpen", False)
        _put_back(rig, was)


def _open(rig):
    rig.ipc("apps", "open")
    rig.wait_plate("apps")
    rig.wait_probe(RACK + ".reveal", 1)


def _found(rig, query):
    rig.probe("%s.query = %s" % (RACK, '"%s"' % query))
    return rig.probe(RACK + ".shown.map(a => a.key)")


def check_ranked(rig):
    """A name that starts with what's typed beats a key that only goes by
    it, and the rack's order settles two that do; initials find a key;
    nothing typed is the rack's order."""
    _open(rig)
    try:
        assert _found(rig, "net")[:2] == ["netmon", "network"], _found(rig, "net")
        logs = _found(rig, "log")
        assert logs[:2] == ["shiftlog", "notifs"] and "journal" in logs, logs
        assert _found(rig, "sl")[0] == "shiftlog", _found(rig, "sl")
        assert _found(rig, "el")[0] == "notifs", _found(rig, "el")
        assert _found(rig, "time")[0] == "timer", _found(rig, "time")
        # every word typed somewhere still finds (the oldest rule)
        assert "netmon" in _found(rig, "traffic"), _found(rig, "traffic")
        assert _found(rig, "zzzz") == []
        every = rig.probe(RACK + ".rack.available.map(a => a.key)")
        assert _found(rig, "") == every
    finally:
        rig.ipc("apps", "close")


# The apps whose key says what they are and whose window keeps its plant
# name: {key: (the name on the key, the window's title, what finds it first)}
PLAIN_NAMES = {
    "editor": ("TEXT EDITOR", "Procedures", ["text editor", "procedures", "te"]),
    "netmon": ("NETMON", "Effluent monitor", ["netmon", "effluent", "effluent monitor"]),
    "diff": ("DIFF VIEWER", "Channel check", ["diff viewer", "compare", "channel check"]),
    "pdf": ("PDF VIEWER", "Records room", ["pdf viewer", "pdf", "records room"]),
    "gitconsole": ("GIT CONSOLE", "Configuration control", ["git console", "git", "configuration control"]),
    "reader": ("MARKDOWN READER", "Document control", ["markdown reader", "reader", "document control"]),
    "spreadsheet": ("SPREADSHEET", "Heat balance", ["spreadsheet", "csv", "heat balance"]),
    "maps": ("MAPS", "Site survey", ["maps", "openstreetmap", "site survey"]),
}


def check_keys_say_what_the_app_is(rig):
    """The eight apps with a plant name that says little have a key that
    says what they are; their windows keep the plant name, and each is
    still found first by its key's old name and by its plant name."""
    _open(rig)
    try:
        names = {k: [n, t] for k, n, t in rig.probe(RACK + ".rack.apps.map(a => [a.key, a.name, a.title])")}
        for key, (name, title, queries) in PLAIN_NAMES.items():
            assert names[key] == [name, title], (key, names[key])
            for query in queries:
                assert _found(rig, query)[:1] == [key], (query, _found(rig, query))
    finally:
        rig.ipc("apps", "close")


# every text of the rack's keys that is shown: [its text, cut short, its
# lines, its top in its key and its bottom from the key's, its column's
# room over its own width]
_LEGENDS = "(() => { const out = []; function w(i, tile){ if (!i || !i.visible) return;" \
           " if (i.picked !== undefined && i.modelData?.about) tile = i;" \
           " if (tile && i.truncated !== undefined && /[A-Za-z]{2}/.test(i.text) && tile.modelData.name === i.text) {" \
           " const y = i.mapToItem(tile, 0, 0).y;" \
           " out.push([i.text, i.truncated, i.lineCount, y, tile.height - tile.skirt - y - i.height, i.width - i.contentWidth]); }" \
           " for (const k of i.children) w(k, tile); }" \
           " w(%s, null); return out; })()" % RACK


def check_legends_whole(rig):
    """At a text size of 1.35 and of 1 no name is cut short, on the grid's
    keys or in the list's rows. The longest name stands on two lines of its key, inside it,
    and makes no key wider than the others' names need."""
    _open(rig)
    try:
        for scale in (1.35, 1):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            for view in ("grid", "list"):
                rig.ipc("apps", "view", view)
                rig.wait_probe("RackState.view", view)
                rig.wait_for(lambda: len(rig.probe(_LEGENDS)) > 40, what="the rack's legends")
                got = rig.probe(_LEGENDS)
                assert ["MARKDOWN READER", False, 2 if view == "grid" else 1] in [g[:3] for g in got], got
                for text, cut, lines, top, below, room in got:
                    assert not cut and top >= 0 and below >= 0 and room > -1, (scale, view, text, cut, lines, top, below, room)
                if view == "grid":
                    assert [g[0] for g in got if g[2] > 1] == ["MARKDOWN READER"], got
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.ipc("apps", "view", "list")
        rig.ipc("apps", "close")


def check_height_kept(rig):
    """The plate is as tall with two keys found, or none, as with all, and
    takes no more than half of the screen; the rest of the keys scroll."""
    _open(rig)
    try:
        full = rig.probe(RACK + ".bodyHeight")
        assert full < rig.probe(RACK + ".height") * 0.5, (full, rig.probe(RACK + ".height"))
        for q in ("net", "zzzz"):
            _found(rig, q)
            rig.wait_probe(RACK + ".shown.length", lambda n: n < 5)
            assert rig.probe(RACK + ".bodyHeight") == full, (q, rig.probe(RACK + ".bodyHeight"), full)
    finally:
        rig.ipc("apps", "close")


def check_pick_lit(rig):
    """For every lamp in every scheme: the lit face stands 2:1 from a key
    at rest, and its legend reads on it 4.5:1."""
    schemes = rig.probe("Object.keys(Colours.builtins)")
    assert len(schemes) > 4, schemes
    # (a scheme picked in the launcher would win over the file's)
    rig.probe("Colours.picked = ''")
    try:
        for scheme in schemes:
            rig.write_config({"appearance": {"scheme": scheme}})
            rig.wait_probe("Colours.current", scheme)
            lamps = rig.probe(RACK + ".rack.apps.map(a => [a.key, Colours.contrast(Colours.lampLit(a.lamp), Colours.surfaceContainer),"
                              " Colours.contrast(Colours.lampLit(a.lamp), Colours.lampInk(a.lamp)),"
                              " Colours.contrast(Colours.lampLit(a.lamp), Colours.mix(Colours.surfaceContainer, a.lamp, 0.5))])")
            for key, lift, ink, drift in lamps:
                assert lift >= 2, (scheme, key, lift)
                assert ink >= 4.5, (scheme, key, ink)
                # the lamp's own hue is kept, not given up for the text's
                assert drift < 3, (scheme, key, drift)
    finally:
        rig.write_config({"appearance": {"scheme": "dark"}})


def _keys(rig):
    return rig.probe(RACK + ".shown.map(a => a.key)")


def check_sorted(rig):
    """The drop-down's orders: by name either way, the most started and
    the last started first; the choice is kept in apps.json, and what's
    typed still puts the best answer first."""
    _open(rig)
    try:
        _found(rig, "")
        rack = _keys(rig)
        names = dict(rig.probe(RACK + ".rack.available.map(a => [a.key, a.name])"))
        assert rig.ipc("apps", "sort", "az") == "ok"
        assert _keys(rig) == sorted(rack, key=lambda k: names[k]), _keys(rig)
        rig.wait_for(lambda: (rig.read_state("apps.json") or {}).get("sort") == "az", what="the order in apps.json")
        rig.ipc("apps", "sort", "za")
        assert _keys(rig) == sorted(rack, key=lambda k: names[k], reverse=True)
        assert _found(rig, "net")[0] == "network"
        _found(rig, "")
        rig.probe("RackState.used('ruler')")
        rig.probe("RackState.used('ruler')")
        rig.probe("RackState.used('timer')")
        rig.ipc("apps", "sort", "used")
        assert _keys(rig)[:2] == ["ruler", "timer"], _keys(rig)[:3]
        assert _keys(rig)[2:] == [k for k in rack if k not in ("ruler", "timer")]
        rig.ipc("apps", "sort", "recent")
        assert _keys(rig)[:2] == ["timer", "ruler"], _keys(rig)[:3]
        assert rig.ipc("apps", "sort", "sideways").startswith("unknown")
        rig.ipc("apps", "sort", "rack")
        assert _keys(rig) == rack
    finally:
        rig.ipc("apps", "sort", "rack")
        rig.ipc("apps", "close")


def check_list_view(rig):
    """The two view keys: the list is a row to each app, one under the
    other and the plate's width, and the grid comes back; the drop-down's
    key opens it and a choice in it sets the order."""
    _open(rig)
    try:
        rig.click(*rig.spot("objectName", "rack-view-list"))
        rig.wait_probe("RackState.view", "list")
        a, b = rig.spot("text", "FILES"), rig.spot("text", "TEXT EDITOR")
        assert a[0] == b[0] and b[1] > a[1], (a, b)
        full = rig.probe(RACK + ".bodyHeight")
        _found(rig, "net")
        assert rig.probe(RACK + ".bodyHeight") == full
        _found(rig, "")
        rig.wait_for(lambda: (rig.read_state("apps.json") or {}).get("view") == "list", what="the view in apps.json")
        rig.click(*rig.spot("objectName", "rack-view-grid"))
        rig.wait_probe("RackState.view", "grid")
        a, b = rig.spot("text", "FILES"), rig.spot("text", "TEXT EDITOR")
        assert a[1] == b[1] and b[0] > a[0], (a, b)
        rig.click(*rig.spot("objectName", "rack-sort"))
        rig.wait_probe(RACK + ".sortOpen", True)
        # (the menu names every order in full, on the plate)
        menu = rig.probe("(m => { const a = m.parent.parent, p = a.parent; return [a.x >= 0, a.x + a.width <= p.width]; })(root.find(null, 'objectName', 'rack-sort-az'))")
        assert menu == [True, True], menu
        rig.click(*rig.spot("objectName", "rack-sort-az"))
        rig.wait_probe("RackState.sort", "az")
        rig.wait_probe(RACK + ".sortOpen", False)
        assert rig.ipc("apps", "view", "heap").startswith("unknown")
    finally:
        rig.ipc("apps", "view", "list")
        rig.ipc("apps", "sort", "rack")
        rig.ipc("apps", "close")


def check_not_on_the_rack(rig):
    """The dashboard, the launcher and the simulator have no key."""
    keys = rig.probe(RACK + ".rack.apps.map(a => a.key)")
    assert not {"dashboard", "launcher", "simulator"} & set(keys), keys
    assert len(keys) == 53, len(keys)


def check_sound_trimmer_has_a_key(rig):
    """TRIM SOUND stands right after TRIM VIDEO, is found by its name
    (TRIM VIDEO first for "trim") and by "audio", and started it puts the
    rack away and opens the sound trimmer."""
    _open(rig)
    try:
        keys = rig.probe(RACK + ".rack.apps.map(a => a.key)")
        assert keys.index("soundtrim") == keys.index("trim") + 1, keys
        assert _found(rig, "trim")[:2] == ["trim", "soundtrim"], _found(rig, "trim")
        assert _found(rig, "trim s")[0] == "soundtrim", _found(rig, "trim s")
        assert _found(rig, "audio")[0] == "soundtrim", _found(rig, "audio")
        rig.probe(RACK + ".launch('soundtrim')")
        rig.wait_probe("Instruments.soundTrimOpen", True)
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Trim sound"], 20, what="the sound trimmer's window")
        rig.wait_plate("apps", out=False)
    finally:
        rig.ipc("instruments", "close")
        rig.ipc("apps", "close")
        rig.wait_probe("Instruments.soundTrimOpen", False)


# the launcher's deck of commands, found in its plate by what it alone has
_COMMANDS = "(() => { function w(i){ if(!i) return null; if (i.commands !== undefined && i.schemeNotes !== undefined) return i;" \
            " for (const k of (i.children||[])) { const f = w(k); if (f) return f; }" \
            " if (i.contentItem && i.contentItem!==i) return w(i.contentItem); return null; }" \
            " return w(root.panel('launcher', '')); })()"


def check_video_trimmer_is_named_trim_video(rig):
    """The video trimmer is TRIM VIDEO to you: its key on the apparatus
    rack and on the tool rack, and its launcher command, :trimvideo,
    which :trim (its old word) still finds first and opens. Its key in
    code and its IPC calls keep the old name."""
    _open(rig)
    try:
        names = dict(rig.probe(RACK + ".rack.apps.map(a => [a.key, a.name])"))
        assert names.get("trim") == "TRIM VIDEO", names.get("trim")
        assert _found(rig, "trim video")[0] == "trim", _found(rig, "trim video")
    finally:
        rig.ipc("apps", "close")
    try:
        rig.ipc("tools", "open")
        rig.wait_plate("tools", True, 10)
        rig.wait_for(lambda: rig.spot("text", "TRIM VIDEO"), 10, what="the TRIM VIDEO key on the tool rack")
    finally:
        rig.ipc("tools", "close")
        rig.wait_plate("tools", False, 10)
    # (the launcher's own line, put there as `launcher command` puts it)
    rig.ipc("launcher", "command", "trim")
    rig.wait_plate("launcher")
    try:
        rig.wait_for(lambda: rig.probe(_COMMANDS + ".word") == "trim", 5, what=":trim on the line")
        rows = rig.probe(_COMMANDS + ".results.map(c => [c.name, c.detail])")
        assert rows and rows[0][0] == "trimvideo", rows
        assert rows[0][1].startswith("Trim video"), rows
        # (a click on the command line gives it the keys, as check_desktop's
        # LAUNCHER_LINE)
        rig.click(900, 728)
        rig.key_until("Return", lambda: rig.probe("VideoTrim.open") is True, what=":trim to open TRIM VIDEO")
        rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Trim video"], 20, what="the video trimmer's window")
    finally:
        rig.ipc("instruments", "close")
        rig.ipc("launcher", "close")
        rig.wait_probe("VideoTrim.open", False)
        # (the launcher keeps a line put away: the next check starts on none)
        rig.probe("root.panel('launcher', '').forget()")


def check_width_by_view(rig):
    """The plate is as narrow as the list's names and its own title line
    need, and widens for the grid's four keys to a row; it is as tall
    either way and scrolls. At the text sizes 1, 1.1 and 1.35."""
    _open(rig)
    try:
        for scale in (1, 1.1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            sizes = {}
            for view in ("grid", "list"):
                rig.ipc("apps", "view", view)
                rig.wait_probe("RackState.view", view)
                rig.settle(0.8)
                sizes[view] = rig.probe("[%s.bodyWidth, %s.bodyHeight]" % (RACK, RACK))
                if os.environ.get("RIG_KEEP_SHOTS") == "1":
                    rig.shot("rack-%s-%s" % (view, scale))
                assert rig.probe("root.find(%s, 'objectName', 'rackScroll') !== null" % RACK), "nothing says the %s scrolls" % view
                # the title line's parts stand side by side, on the plate
                title = rig.probe("(t => [t.mapToItem(null, 0, 0).x, t.mapToItem(null, t.width, 0).x])(root.find(%s, 'text', 'APPARATUS'))" % RACK)
                keys = [rig.probe("(t => [t.mapToItem(null, 0, 0).x, t.mapToItem(null, t.width, 0).x])(root.find(%s, 'objectName', '%s'))" % (RACK, n))
                        for n in ("rack-find", "rack-sort", "rack-view-grid", "rack-view-list", "rack-lock")]
                row = [title] + keys
                assert all(p[1] <= q[0] for p, q in zip(row, row[1:])), (scale, view, row)
                assert max(k[1] - k[0] for k in keys) - min(k[1] - k[0] for k in keys) < 1, (scale, keys)
            assert sizes["grid"][1] == sizes["list"][1], sizes
            longest = rig.probe("root.spot(root.find(%s, 'text', 'MARKDOWN READER')) && root.find(%s, 'text', 'MARKDOWN READER').width" % (RACK, RACK))
            assert longest < sizes["list"][0] < longest * 2.4, (scale, longest, sizes)
            assert sizes["list"][0] < sizes["grid"][0] * 0.65, (scale, sizes)
    finally:
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
        rig.ipc("apps", "view", "list")
        rig.ipc("apps", "close")


def check_hover_says_what_an_app_is(rig):
    """The list's rows are names alone: held over one, the pointer brings
    up what it is, beside the plate and not over the rows."""
    blank = rig.probe(RACK + ".rack.apps.filter(a => !(a.about && a.about.length > 8)).map(a => a.key)")
    assert blank == [], blank
    _open(rig)
    tip = "Array.from(root.find(%s, 'objectName', 'rackKeys').data).find(o => String(o).includes('SetTip'))" % RACK
    try:
        rig.settle(0.5)
        about = rig.probe(RACK + ".rack.available.find(a => a.key === 'calc').about")
        assert rig.spot("text", about, top=RACK) is None
        rig.move(*rig.spot("text", "CALCULATOR"))
        rig.wait_probe("[%s.visible, %s.text]" % (tip, tip), [True, about], 5)
        x, w = rig.probe("(t => [t.contentItem.mapToItem(null, 0, 0).x, t.contentItem.width])(%s)" % tip)
        left, right = rig.probe("(k => [k.mapToItem(null, 0, 0).x, k.mapToItem(null, k.width, 0).x])(root.find(%s, 'objectName', 'rackKeys'))" % RACK)
        assert x + w <= left or x >= right, (x, w, left, right)
        rig.move(5, 5)
        rig.wait_probe("%s.visible" % tip, False, 5)
    finally:
        rig.move(900, 400)
        rig.ipc("apps", "close")


def check_find_line(rig):
    """The search line is out of sight in its magnifier key; typing alone
    brings it out over the title and finds, emptied it goes back; its key
    does both by hand."""
    line, title = "root.find(%s, 'objectName', 'rack-find-line')" % RACK, "root.find(%s, 'text', 'APPARATUS')" % RACK
    _open(rig)
    try:
        rig.wait_probe("[%s.out, %s !== null]" % (line, title), [0, True], 5)
        # (sway gives the rack the keyboard at a click)
        rig.settle(0.8)
        rig.click(*rig.spot("text", "APPARATUS"))
        rig.type("net")
        rig.wait_probe("[%s.query, %s.out, %s === null]" % (RACK, line, title), ["net", 1, True], 5)
        assert _keys(rig)[0] == "netmon"
        rig.key("BackSpace", "BackSpace", "BackSpace")
        rig.wait_probe("[%s.query, %s.out]" % (RACK, line), ["", 0], 5)
        rig.click(*rig.spot("objectName", "rack-find"))
        rig.wait_probe("%s.out" % line, 1, 5)
        rig.type("cal")
        rig.wait_probe(RACK + ".query", "cal", 5)
        rig.click(*rig.spot("objectName", "rack-find"))
        rig.wait_probe("[%s.query, %s.out]" % (RACK, line), ["", 0], 5)
        assert rig.probe(RACK + ".isOpen") is True
    finally:
        rig.ipc("apps", "close")


def check_lock(rig):
    """The lock key keeps the rack out: a key started and a soft close
    (Escape, a click elsewhere) leave it there, the second without the
    keyboard; its IPC close puts it away and unlocks it."""
    _open(rig)
    try:
        rig.click(*rig.spot("objectName", "rack-lock"))
        rig.wait_probe(RACK + ".locked", True)
        rig.probe(RACK + ".query = 'proc'")
        rig.probe(RACK + ".launch('processes')")
        rig.wait_probe("Processes.windowOpen", True)
        assert rig.probe(RACK + ".isOpen") is True
        rig.probe("Processes.windowOpen = false")
        rig.probe(RACK + ".close()")
        assert rig.probe("[%s.isOpen, %s.pinned, %s.locked]" % (RACK, RACK, RACK)) == [True, False, True]
        rig.ipc("apps", "close")
        rig.wait_plate("apps", out=False)
        assert rig.probe(RACK + ".locked") is False
    finally:
        rig.probe("Processes.windowOpen = false")
        rig.ipc("apps", "close")


def check_the_lock_lights_no_key(rig):
    """Brought out by the pointer, the rack has not the keyboard and no key
    of it is lit; its lock key holds it out and leaves that so. (It took
    the keyboard, which lit the first key as the one Enter starts.)"""
    lit = "root.find(%s, 'objectName', 'rackKeys').showPick" % RACK
    rig.probe(RACK + ".open(false)")
    rig.wait_plate("apps")
    rig.wait_probe(RACK + ".reveal", 1)
    try:
        assert rig.probe("[%s.pinned, %s]" % (RACK, lit)) == [False, False]
        rig.click(*rig.spot("objectName", "rack-lock"))
        rig.wait_probe(RACK + ".locked", True)
        rig.settle(0.3)
        assert rig.probe("[%s.pinned, %s]" % (RACK, lit)) == [False, False]
        rig.move(900, 400)
        rig.settle(0.8)
        assert rig.probe(RACK + ".isOpen") is True, "the lock did not hold it"
    finally:
        rig.move(900, 400)
        rig.ipc("apps", "close")
        rig.wait_plate("apps", out=False)


def check_turned_to_the_list_it_stays(rig):
    """The grid's plate narrows to the list's from under the pointer that
    pressed the list's key: it stays out, until the pointer has been on it
    again and left."""
    # (a bar across the top: the plate is in the left corner, and narrows
    # away from the keys at its right end)
    rig.write_config({"bar": {"side": "top"}})
    rig.wait_probe(RACK + ".atRight", False, 15)
    rig.settle(1)
    rig.ipc("apps", "view", "grid")
    rig.wait_probe("RackState.view", "grid")
    rig.probe(RACK + ".open(false)")
    rig.wait_plate("apps")
    rig.wait_probe(RACK + ".reveal", 1)
    try:
        rig.settle(0.5)
        at = rig.spot("objectName", "rack-view-list")
        rig.click(*at)
        rig.wait_probe("RackState.view", "list")
        rig.settle(1.6)
        x, y, w, h = rig.probe("(h => [h.mapToItem(null, 0, 0).x, h.mapToItem(null, 0, 0).y, h.width, h.height])(%s.hitbox)" % RACK)
        assert not (x <= at[0] <= x + w), "the plate is still under the pointer: this shows nothing"
        assert rig.probe("[%s.isOpen, %s.pinned]" % (RACK, RACK)) == [True, False]
        rig.move(x + w / 2, y + h / 2)
        rig.settle(0.3)
        rig.move(900, 400)
        rig.wait_probe(RACK + ".isOpen", False, 5)
    finally:
        rig.move(900, 400)
        rig.ipc("apps", "view", "list")
        rig.ipc("apps", "close")
        rig.wait_plate("apps", out=False)
        rig.write_config({"bar": {"side": "left"}})
        rig.wait_probe(RACK + ".atRight", True, 15)
