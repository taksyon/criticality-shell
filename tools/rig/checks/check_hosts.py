# tools/rig/checks/check_hosts.py
"""A machine's own settings (the `hosts` key of shell.json, config/Config.qml):
its entry is laid over the rest on that machine only, followed live, never
moving a key it does not touch, a null in it taking a key out, and a change
of a key it holds (ShellJson, the settings window's Store, the bar's sizes
with its side) is written into it while the rest stay shared; and in the
settings window a HOST key beside a setting turns this machine's own value
on and off, asking first where it would drop one that differs."""

import json
import os

from rig import SAFETY, on_rig

# A rig of its own, which is told it runs on a machine named "rigbox"
# ($CRITICALITY_HOST, Config.hostName). The checks rewrite shell.json and
# put it back as they found it.
HOST = "rigbox"
OTHER = "otherbox"
RIG = {"group": "hosts", "env": {"CRITICALITY_HOST": HOST}}


def _text(rig):
    with open(rig.config_path) as f:
        return f.read()


def _write(rig, doc):
    """shell.json exactly as `doc`, through a rename, as an editor saves.
    The safety keys stay as they are, in the shared part and in every
    entry of hosts."""
    for section, keys in SAFETY.items():
        for key, value in keys.items():
            assert doc.get(section, {}).get(key) == value, "refusing to write %s.%s" % (section, key)
            for name, entry in (doc.get("hosts") or {}).items():
                assert section not in entry or isinstance(entry[section], dict), "refusing to write hosts.%s.%s" % (name, section)
                assert key not in (entry.get(section) or {}), "refusing to write hosts.%s.%s.%s" % (name, section, key)
    tmp = rig.config_path + ".hosts"
    with open(tmp, "w") as f:
        f.write(json.dumps(doc, indent=4) + "\n")
    os.replace(tmp, rig.config_path)


def _put_back(rig, text):
    with open(rig.config_path + ".hosts", "w") as f:
        f.write(text)
    os.replace(rig.config_path + ".hosts", rig.config_path)
    doc = json.loads(text)
    rig.wait_probe("Config.hosts", doc.get("hosts", {}), 10)
    rig.wait_probe("Config.toasts.timeout", doc["toasts"]["timeout"], 10)


def _with_hosts(base, hosts, **shared):
    """A copy of the parsed shell.json `base` with these entries of hosts,
    and the dotted keys of `shared` set in the shared part."""
    doc = json.loads(json.dumps(base))
    for key, value in shared.items():
        node = doc
        parts = key.split("__")
        for part in parts[:-1]:
            node = node.setdefault(part, {})
        node[parts[-1]] = value
    doc["hosts"] = hosts
    return doc


def check_entry_applies_on_its_host_only(rig):
    """The entry of the machine the shell runs on is laid over the shared
    keys (maps merged key by key, a list replaced whole); another machine's
    entry changes nothing here."""
    assert rig.probe("Config.hostName") == HOST, "the shell does not take its host name from $CRITICALITY_HOST"
    assert rig.probe("Plant.hostName") == HOST and rig.probe("Idle.hostName") == HOST, "Plant and Idle look up another host name than Config"
    text = _text(rig)
    base = json.loads(text)
    mark = rig.mark()
    charger = base["toasts"]["charger"]
    caption = rig.probe("Config.closeEffect.caption")
    try:
        doc = _with_hosts(base, {
            HOST: {"toasts": {"timeout": 4801}, "sounds": {"own": {"rig-b": "/two.wav"}}, "bar": {"tray": {"hidden": ["rig-three"]}}},
            OTHER: {"toasts": {"charger": not charger, "timeout": 4802}, "closeEffect": {"caption": "OTHER BOX"}},
        }, sounds__own={"rig-a": "/one.wav"}, bar__tray__hidden=["rig-one", "rig-two"])
        _write(rig, doc)
        rig.wait_probe("Config.toasts.timeout", 4801, 10)
        assert rig.probe("Config.sounds.own") == {"rig-a": "/one.wav", "rig-b": "/two.wav"}, "a map in the entry is not merged with the shared one: %r" % rig.probe("Config.sounds.own")
        assert rig.probe("Config.bar.tray.hidden") == ["rig-three"], "a list in the entry does not replace the shared one: %r" % rig.probe("Config.bar.tray.hidden")
        assert rig.probe("Config.toasts.charger") is charger, "another machine's entry was laid over this one's settings (toasts.charger)"
        assert rig.probe("Config.closeEffect.caption") == caption, "another machine's entry was laid over this one's settings (closeEffect.caption)"
        assert rig.probe("Config.hosts") == doc["hosts"], "Config.hosts is not the file's"
        # what the adapter runs with, written down
        with open(os.path.join(rig.run_dir, "criticality", "shell.in-force.json")) as f:
            held = json.load(f)
        assert held["toasts"]["timeout"] == 4801 and held["hosts"] == doc["hosts"], "the settings in force are not the file with the entry laid over it"
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        _put_back(rig, text)


# a QtObject of the check's own that writes down every value Config's
# toasts.timeout takes, to see a key stand still through a save
WATCH = """import QtQuick
import qs.config
QtObject {
    objectName: "rigHostWatch"
    property var seen: []
    property Connections on: Connections {
        target: Config.toasts
        function onTimeoutChanged() { seen = seen.concat([Config.toasts.timeout]); }
    }
}"""
SEEN = "root.made.find(o => o && o.objectName === 'rigHostWatch').seen"


def check_entry_is_followed_live(rig):
    """An entry changed, a key taken out of it (back to the shared value, or
    to the default where the file has none) and the entry taken away are
    followed at once; a save that leaves a key the entry holds as it was
    never moves it, not even for a moment through the shared value."""
    text = _text(rig)
    base = json.loads(text)
    default = rig.probe("Config.defaultOf('notifications.timeout')")
    try:
        doc = _with_hosts(base, {HOST: {"toasts": {"timeout": 4811}, "notifications": {"timeout": 4812}}}, toasts__timeout=4810)
        _write(rig, doc)
        rig.wait_probe("Config.toasts.timeout", 4811, 10)
        rig.wait_probe("Config.notifications.timeout", 4812, 10)

        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(WATCH))
        # three saves that change other keys, the shared timeout among them
        for i, charger in enumerate((True, False, True)):
            doc["toasts"]["charger"] = charger
            doc["toasts"]["timeout"] = 4820 + i
            _write(rig, doc)
            rig.wait_probe("Config.toasts.charger", charger, 10)
        assert rig.probe("Config.toasts.timeout") == 4811
        assert rig.probe(SEEN) == [], "toasts.timeout, which this machine's entry holds, moved through a save that left the entry alone: %r" % rig.probe(SEEN)

        # the entry's value changed
        doc["hosts"][HOST]["toasts"]["timeout"] = 4813
        _write(rig, doc)
        rig.wait_probe("Config.toasts.timeout", 4813, 10)
        assert rig.probe(SEEN) == [4813], "one change of the entry's key took toasts.timeout through %r" % rig.probe(SEEN)
        # taken out of the entry: the shared value again
        del doc["hosts"][HOST]["toasts"]
        _write(rig, doc)
        rig.wait_probe("Config.toasts.timeout", doc["toasts"]["timeout"], 10)
        # a key the shared part does not have: its default
        del doc["notifications"]["timeout"]
        _write(rig, doc)
        rig.wait_probe("Config.notifications.timeout", 4812, 10)
        del doc["hosts"][HOST]
        _write(rig, doc)
        rig.wait_probe("Config.notifications.timeout", default, 10)
        # and back, through an entry made anew
        doc["hosts"][HOST] = {"notifications": {"timeout": 4814}}
        _write(rig, doc)
        rig.wait_probe("Config.notifications.timeout", 4814, 10)
    finally:
        rig.probe("(() => { const o = root.made.find(o => o && o.objectName === 'rigHostWatch'); if (o) o.destroy(); return true; })()")
        _put_back(rig, text)


def check_shell_writes_land_in_the_entry(rig):
    """ShellJson.put of a key this machine's entry holds writes it there,
    and the shared value stays; a key the entry does not hold is written
    to the shared part, as ever."""
    text = _text(rig)
    base = json.loads(text)
    try:
        doc = _with_hosts(base, {HOST: {"toasts": {"timeout": 4831}}, OTHER: {"toasts": {"timeout": 4839}}}, toasts__timeout=4830)
        _write(rig, doc)
        rig.wait_probe("Config.toasts.timeout", 4831, 10)
        assert rig.probe("ShellJson.put('toasts.timeout', 4832)") == ""
        after = json.loads(_text(rig))
        assert after["hosts"][HOST]["toasts"]["timeout"] == 4832, "the put did not land in this machine's entry: %r" % after.get("hosts")
        assert after["toasts"]["timeout"] == 4830, "the put changed the shared value too (%r)" % after["toasts"]["timeout"]
        assert after["hosts"][OTHER] == {"toasts": {"timeout": 4839}}, "the put changed another machine's entry"
        rig.wait_probe("Config.toasts.timeout", 4832, 10)
        charger = not after["toasts"]["charger"]
        assert rig.probe("ShellJson.put('toasts.charger', %s)" % json.dumps(charger)) == ""
        after = json.loads(_text(rig))
        assert after["toasts"]["charger"] is charger and "charger" not in after["hosts"][HOST]["toasts"], "a key the entry does not hold was not written to the shared part"
        rig.wait_probe("Config.toasts.charger", charger, 10)
    finally:
        _put_back(rig, text)


# the settings window's own copy of shell.json, made for the check
STORE = """import QtQuick
import qs.modules.settings
Store {
    objectName: "rigHostStore"
    schema: Schema {}
}"""
BOOK = "root.made.find(o => o && o.objectName === 'rigHostStore')"


def check_settings_window_writes_land_in_the_entry(rig):
    """The settings window's Store reads a key this machine's entry holds
    from there and sets it there; it can give a key a value of this
    machine's own, and take it back to the shared one, each a step that
    undoes."""
    text = _text(rig)
    base = json.loads(text)

    def doc_is(pred, what):
        def ok():
            assert pred(json.loads(_text(rig))), what
            return True
        rig.wait_for(ok, 10, what=what)

    try:
        doc = _with_hosts(base, {HOST: {"toasts": {"timeout": 4841}}}, toasts__timeout=4840)
        _write(rig, doc)
        rig.wait_probe("Config.toasts.timeout", 4841, 10)
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(STORE))
        rig.wait_probe(BOOK + ".value('toasts.timeout')", 4841, 10)
        assert rig.probe("[%s.hosted('toasts.timeout'), %s.hosted('toasts.charger'), %s.sharedValue('toasts.timeout')]" % (BOOK, BOOK, BOOK)) == [True, False, 4840]

        rig.probe(BOOK + ".set('toasts.timeout', 4842)")
        doc_is(lambda d: d["hosts"][HOST]["toasts"]["timeout"] == 4842 and d["toasts"]["timeout"] == 4840,
               "the window's change of toasts.timeout to land in hosts.%s, the shared 4840 kept" % HOST)
        rig.wait_probe("Config.toasts.timeout", 4842, 10)

        # a key of this machine's own from here on, starting at its value
        charger = base["toasts"]["charger"]
        rig.probe(BOOK + ".hostOnly('toasts.charger')")
        doc_is(lambda d: d["hosts"][HOST]["toasts"].get("charger") is charger, "toasts.charger to be copied into the entry")
        rig.probe(BOOK + ".set('toasts.charger', %s)" % json.dumps(not charger))
        doc_is(lambda d: d["hosts"][HOST]["toasts"]["charger"] is (not charger) and d["toasts"]["charger"] is charger,
               "toasts.charger to change in the entry only")
        rig.wait_probe("Config.toasts.charger", not charger, 10)

        # back to the shared value: the entry loses the key, then the
        # whole entry once nothing is left in it
        rig.probe(BOOK + ".shared('toasts.charger')")
        doc_is(lambda d: "charger" not in d["hosts"][HOST]["toasts"], "toasts.charger to leave the entry")
        rig.wait_probe("Config.toasts.charger", charger, 10)
        rig.probe(BOOK + ".shared('toasts.timeout')")
        doc_is(lambda d: HOST not in d.get("hosts", {}) and d["toasts"]["timeout"] == 4840, "the emptied entry to go")
        rig.wait_probe("Config.toasts.timeout", 4840, 10)
        # and undone: the entry's value is back
        rig.probe(BOOK + ".undo()")
        doc_is(lambda d: d.get("hosts", {}).get(HOST, {}).get("toasts", {}).get("timeout") == 4842, "the undo to put the entry's value back")
        rig.wait_probe("Config.toasts.timeout", 4842, 10)
    finally:
        rig.probe("(() => { const o = %s; if (o) o.destroy(); return true; })()" % BOOK)
        _put_back(rig, text)


# ---- the settings window itself ---------------------------------------------

TITLE = "Shell settings"
WIN = "Zoom.open['settings']"
TOP = "(Object.values(Zoom.open).find(w => w.title === '%s')?.zoomStage ?? null)" % TITLE


def _box(rig, item):
    return rig.probe("(i => { if (!i || !i.visible) return null; const p = i.mapToItem(null, 0, 0); return [p.x, p.y, i.width, i.height]; })(%s)" % item)


def _row(key):
    return "%s.shows.rows[%s]" % (WIN, json.dumps(key))


def _tag(rig, key):
    """The box of a setting's HOST key, and whether it is lit, or None
    while it is not shown."""
    item = "root.find(%s ?? null, 'objectName', 'hostTag')" % _row(key)
    box = _box(rig, item)
    return None if box is None else (box, rig.probe("%s.lit" % item))


def _sheet(name):
    """A sheet of the window's (they are the desk's own, not among its
    children)."""
    return "(d => { for (let i = 0; i < d.data.length; i++) if (d.data[i].objectName === %s) return d.data[i]; return null; })(%s.shows)" % (json.dumps(name), WIN)


def check_this_machine_only_beside_a_setting(rig):
    """In the settings window a setting this machine has a value of its own
    for carries a lit HOST key, the This machine tab lists every one of
    them (and counts them), and the table of all settings finds them. The
    key shows unlit on the setting under the pointer: clicked, the value
    in force is written to this machine's entry and the shared one is left
    alone. Clicked again while the two are the same, the entry's is dropped
    with no question, and the file is as it was, key for key and in the
    same order. Where they differ a sheet shows both first and nothing
    changes until it is answered: the shared value (this machine's is
    dropped), or this machine's for every machine (it becomes the shared
    one); Escape leaves both. At the user's text size the key stays on its
    row, clear of the control."""
    text = _text(rig)
    base = json.loads(text)
    mark = rig.mark()
    own, plain = "toasts.timeout", "toasts.charger"
    charger = base["toasts"]["charger"]

    def doc_is(pred, what):
        def ok():
            assert pred(json.loads(_text(rig))), what
            return True
        rig.wait_for(ok, 10, what=what)

    def rect():
        return rig.wait_for(lambda: [w["rect"] for w in rig.windows() if w["title"] == TITLE][0], 10, what="the settings window")

    def click(item):
        box = rig.wait_for(lambda: _box(rig, item), 10, what=item)
        r = rect()
        rig.click(round(r[0] + box[0] + box[2] / 2), round(r[1] + box[1] + box[3] / 2))

    def point(key):
        """The pointer on a setting's row, over its name."""
        box = rig.wait_for(lambda: _box(rig, _row(key)), 10, what="the row of " + key)
        r = rect()
        rig.move(round(r[0] + box[0] + 30), round(r[1] + box[1] + box[3] / 2))
        return box

    try:
        for scale in (1, 1.35):
            what = "at text scale %s" % scale
            doc = _with_hosts(base, {HOST: {"toasts": {"timeout": 4861}}}, toasts__timeout=4860)
            doc["appearance"]["fontScale"] = scale
            _write(rig, doc)
            rig.wait_probe("[Config.toasts.timeout, Config.appearance.fontScale]", [4861, scale], 15)
            written = json.loads(_text(rig))
            # the list of them, and their count on its tab
            rig.ipc("settings", "section", "machine")
            rig.wait_probe(TOP + " !== null", True, 15)
            rig.wait_probe("%s.shows.here?.id ?? ''" % WIN, "machine", 10)
            rig.wait_probe("%s.shows.groups.map(g => g.fields.map(fd => fd.k))" % WIN, [[own]], 10)
            assert rig.probe("%s.shows.hostedCount" % WIN) == 1
            rig.wait_for(lambda: _tag(rig, own), 10, what="the HOST key of a setting this machine has its own value of")
            assert _tag(rig, own)[1] is True, "the HOST key of %s is not lit" % own
            # the table of every setting finds them
            rig.ipc("settings", "section", "all")
            rig.wait_probe("%s.shows.all" % WIN, True, 5)
            rig.probe("(f => { f.text = 'host %s'; return true; })(root.find(%s, 'objectName', 'tableFilter'))" % (HOST, TOP))
            rig.wait_probe("root.find(%s, 'objectName', 'settingsTable').rows.map(r => r.key)" % TOP, [own], 5)
            rig.probe("(f => { f.text = ''; return true; })(root.find(%s, 'objectName', 'tableFilter'))" % TOP)
            # where they live: unlit on the row under the pointer only
            rig.probe("(%s.shows.reveal(%s), true)" % (WIN, json.dumps(plain)))
            rig.wait_for(lambda: _box(rig, _row(plain)), 10, what="the row of " + plain)
            rig.move(5, 5)
            rig.settle(0.4)
            rig.probe("(%s.shows.forceActiveFocus(), true)" % WIN)
            rig.wait_for(lambda: _tag(rig, plain) is None, 5, what="no HOST key on a shared setting the pointer is not on")
            assert _tag(rig, own)[1] is True
            row = point(plain)
            tag = rig.wait_for(lambda: _tag(rig, plain), 5, what="the HOST key on the setting under the pointer")
            assert tag[1] is False, "the key of a shared setting is lit"
            ctl = _box(rig, "root.find(%s, 'objectName', 'fieldControl')" % _row(plain))
            ctl_end = rig.probe("(c => c.mapToItem(null, 0, 0).x + Math.min(c.width, c.item.implicitWidth))(root.find(%s, 'objectName', 'fieldControl'))" % _row(plain))
            selfnamed = rig.probe("%s.selfNamed" % _row(plain))
            assert tag[0][1] >= row[1] - 0.5 and tag[0][1] + tag[0][3] <= row[1] + row[3] + 0.5 and tag[0][0] + tag[0][2] <= row[0] + row[2] + 0.5, "%s: the key is off its row: %s in %s" % (what, tag, row)
            assert (tag[0][0] >= ctl_end - 0.5) if selfnamed else (tag[0][0] + tag[0][2] <= ctl[0] + 0.5), "%s: the key lies over the control: %s, %s" % (what, tag, ctl)
            # on: the value in force goes into the entry, the shared one stays
            click("root.find(%s, 'objectName', 'hostTag')" % _row(plain))
            doc_is(lambda d: d["hosts"][HOST]["toasts"].get("charger") is charger and d["toasts"]["charger"] is charger, "%s written to this machine's entry, the shared one kept" % plain)
            rig.wait_for(lambda: (_tag(rig, plain) or (None, None))[1] is True, 5, what="the key lit")
            # off while the two are the same: no question, and the file as it was
            click("root.find(%s, 'objectName', 'hostTag')" % _row(plain))
            doc_is(lambda d: "charger" not in d["hosts"][HOST]["toasts"], "%s out of the entry" % plain)
            assert rig.probe("%s.opened" % _sheet("settingsUnhost")) is False, "asked about two values that are the same"
            assert json.dumps(json.loads(_text(rig))) == json.dumps(written), "on and off again left the file changed or reordered"
            # off where they differ: both shown, nothing changed until answered
            rig.probe("(%s.shows.reveal(%s), true)" % (WIN, json.dumps(own)))
            point(own)
            click("root.find(%s, 'objectName', 'hostTag')" % _row(own))
            sheet = _sheet("settingsUnhost")
            rig.wait_probe("%s.opened" % sheet, True, 5)
            shown = rig.probe("['ownValue', 'sharedValue'].map(n => root.find(%s.contentItem, 'objectName', n).text)" % sheet)
            assert shown == ["4861", "4860"], "the sheet shows %s, not both values" % shown
            box = rig.probe("[%s.x, %s.y, %s.width, %s.height]" % (sheet, sheet, sheet, sheet))
            r = rect()
            assert box[0] >= 0 and box[1] >= 0 and box[0] + box[2] <= r[2] and box[1] + box[3] <= r[3], "%s: the sheet runs out of the window: %s in %s" % (what, box, r)
            keys = [_box(rig, "root.find(%s.contentItem, 'objectName', %s)" % (sheet, json.dumps(n))) for n in ("unhostDrop", "unhostShare")]
            assert all(k and k[0] >= box[0] and k[0] + k[2] <= box[0] + box[2] + 0.5 and k[1] + k[3] <= box[1] + box[3] + 0.5 for k in keys), "%s: the sheet's keys run out of it: %s in %s" % (what, keys, box)
            assert json.loads(_text(rig)) == written, "the file changed before the sheet was answered"
            rig.key("Escape")
            rig.wait_probe("%s.opened" % sheet, False, 5)
            rig.settle(0.4)
            assert json.loads(_text(rig)) == written and rig.probe(TOP + " !== null"), "Escape changed the file, or shut the window"
            # the shared value: this machine's is dropped
            point(own)
            click("root.find(%s, 'objectName', 'hostTag')" % _row(own))
            rig.wait_probe("%s.opened" % sheet, True, 5)
            click("root.find(%s.contentItem, 'objectName', 'unhostDrop')" % sheet)
            doc_is(lambda d: HOST not in d.get("hosts", {}) and d["toasts"]["timeout"] == 4860, "this machine's value dropped, the shared one kept")
            rig.wait_probe("Config.toasts.timeout", 4860, 10)
            # (undone: it has its own again)
            book = "%s.store" % _row(own)
            rig.probe("(%s.undo(), true)" % book)
            doc_is(lambda d: d == written, "the undo to put this machine's value back")
            rig.wait_probe("Config.toasts.timeout", 4861, 10)
            # this machine's for every machine
            rig.move(5, 5)
            point(own)
            click("root.find(%s, 'objectName', 'hostTag')" % _row(own))
            rig.wait_probe("%s.opened" % sheet, True, 5)
            click("root.find(%s.contentItem, 'objectName', 'unhostShare')" % sheet)
            doc_is(lambda d: HOST not in d.get("hosts", {}) and d["toasts"]["timeout"] == 4861, "this machine's value made the shared one")
            rig.wait_probe("Config.toasts.timeout", 4861, 10)
            assert list(json.loads(_text(rig))) == [k for k in written if k != "hosts"], "the file's keys were reordered"
            rig.probe("(%s.undo(), true)" % book)
            doc_is(lambda d: d == written, "one undo to take both back")
            rig.move(5, 5)
            rig.ipc("settings", "close")
            rig.wait_probe(TOP + " === null", True, 10)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        if rig.probe(TOP + " !== null"):
            rig.ipc("settings", "close")
            rig.wait_probe(TOP + " === null", True, 10)
        _put_back(rig, text)
        rig.wait_probe("Config.appearance.fontScale", base["appearance"]["fontScale"], 15)


# the settings window's Sounds page and a Store of its own, made for the
# check
PAGE = """import QtQuick
import qs.modules.settings
Item {
    objectName: "rigHostPage"
    property alias book: book
    property alias sounds: sounds
    Store {
        id: book
        schema: Schema {}
    }
    SoundMapEditor {
        id: sounds
        store: book
    }
}"""
PAGED = "root.made.find(o => o && o.objectName === 'rigHostPage')"


def check_null_in_the_entry_takes_a_key_out(rig):
    """A null in this machine's entry takes the key out of what it runs
    with: a key of a shared map is dropped, a setting goes to its default.
    A key taken out of a map in the settings window (Your sounds' DEFAULT),
    where the entry holds that map, is written to it as a null, and the
    shared map stays whole; undone, the key is back."""
    text = _text(rig)
    base = json.loads(text)
    default = rig.probe("Config.defaultOf('toasts.timeout')")

    def own():
        return json.loads(_text(rig))["hosts"].get(HOST, {}).get("sounds", {}).get("own")

    try:
        doc = _with_hosts(base, {HOST: {"sounds": {"own": {"rig-a": None, "rig-c": "/three.wav"}}, "toasts": {"timeout": None}}},
                          sounds__own={"rig-a": "/one.wav", "rig-b": "/two.wav"}, toasts__timeout=4860)
        _write(rig, doc)
        rig.wait_probe("Config.sounds.own", {"rig-b": "/two.wav", "rig-c": "/three.wav"}, 10)
        assert rig.probe("Config.toasts.timeout") == default, "a null in the entry did not take toasts.timeout back to its default: %r" % rig.probe("Config.toasts.timeout")

        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(PAGE))
        rig.wait_probe(PAGED + ".book.value('sounds.own')", {"rig-b": "/two.wav", "rig-c": "/three.wav"}, 10)
        assert rig.probe(PAGED + ".book.value('toasts.timeout')") == default
        # the Sounds page takes rig-b's file away, as its DEFAULT does
        rig.probe(PAGED + ".sounds.setFile('rig-b', '')")
        rig.wait_for(lambda: own() == {"rig-a": None, "rig-b": None, "rig-c": "/three.wav"}, 10,
                     what="the entry's map to hold rig-b as a null")
        assert json.loads(_text(rig))["sounds"]["own"] == {"rig-a": "/one.wav", "rig-b": "/two.wav"}, "the shared map was changed"
        rig.wait_probe("Config.sounds.own", {"rig-c": "/three.wav"}, 10)
        assert rig.probe(PAGED + ".book.value('sounds.own')") == {"rig-c": "/three.wav"}
        # undone: the shared file again; redone: gone again
        rig.probe(PAGED + ".book.undo()")
        rig.wait_probe("Config.sounds.own", {"rig-b": "/two.wav", "rig-c": "/three.wav"}, 10)
        assert own() == {"rig-a": None, "rig-c": "/three.wav"}, own()
        rig.probe(PAGED + ".book.redo()")
        rig.wait_probe("Config.sounds.own", {"rig-c": "/three.wav"}, 10)
        # given a file again on this machine: the null gives way
        rig.probe(PAGED + ".sounds.setFile('rig-b', '/four.wav')")
        rig.wait_probe("Config.sounds.own", {"rig-b": "/four.wav", "rig-c": "/three.wav"}, 10)
        assert own() == {"rig-a": None, "rig-b": "/four.wav", "rig-c": "/three.wav"}, own()
    finally:
        rig.probe("(() => { const o = %s; if (o) o.destroy(); return true; })()" % PAGED)
        _put_back(rig, text)


def check_null_section_in_the_entry(rig):
    """A whole section null in this machine's entry puts it at its defaults
    here, and its keys count as this machine's: the settings window shows
    the default, and a write of one of them (ShellJson, the window) goes
    into the entry, the null giving way to the section's defaults with the
    key written, so the shared section changes nothing here and stays as it
    was for the others; undone in the window, the null is back."""
    text = _text(rig)
    base = json.loads(text)
    defaults = rig.probe("Config.defaultOf('files')")
    # (a key the section gains later is written with the rest of them)
    assert (defaults["portal"], defaults["vimKeys"], defaults["preview"]) == (False, False, True), "files' defaults changed (%r): fix the check" % defaults
    shared = {"portal": False, "vimKeys": True, "preview": False, "rigOnly": 1}

    def entry():
        return json.loads(_text(rig)).get("hosts", {}).get(HOST, {}).get("files", "gone")

    try:
        doc = _with_hosts(base, {HOST: {"files": None}}, files=shared)
        _write(rig, doc)
        rig.wait_probe("Config.hosts", doc["hosts"], 10)
        rig.wait_probe("[Config.files.vimKeys, Config.files.preview]", [False, True], 10)
        rig.probe("(() => { root.make(%s); return true; })()" % json.dumps(STORE))
        rig.wait_probe(BOOK + ".sharedValue('files.preview')", False, 10)
        assert rig.probe("[%s.hosted('files.preview'), %s.value('files.preview')]" % (BOOK, BOOK)) == [True, True], \
            "under a null section the window shows %r, not this machine's default" % rig.probe("[%s.hosted('files.preview'), %s.value('files.preview')]" % (BOOK, BOOK))

        # the reproduction: a write of a key under the null
        assert rig.probe("ShellJson.put('files.preview', false)") == ""
        after = json.loads(_text(rig))
        assert after["files"] == shared, "the put went to the shared section: %r" % after["files"]
        assert entry() == dict(defaults, preview=False, rigOnly=None), \
            "the null did not give way to the section's defaults and the key: %r" % entry()
        rig.wait_probe("[Config.files.vimKeys, Config.files.preview]", [False, False], 10)

        # the window, through a null again: one step, undone to the null
        doc = _with_hosts(base, {HOST: {"files": None}}, files=shared)
        _write(rig, doc)
        rig.wait_probe("[Config.files.vimKeys, Config.files.preview]", [False, True], 10)
        rig.wait_for(lambda: rig.probe(BOOK + ".value('files.preview')") is True, 10, what="the window to read the null again")
        rig.probe(BOOK + ".set('files.vimKeys', true)")
        rig.wait_for(lambda: entry() == dict(defaults, vimKeys=True, rigOnly=None), 10,
                     what="the window's write to replace the null with the defaults and the key")
        assert json.loads(_text(rig))["files"] == shared, "the window's write changed the shared section"
        rig.wait_probe("[Config.files.vimKeys, Config.files.preview]", [True, True], 10)
        rig.probe(BOOK + ".undo()")
        rig.wait_for(lambda: entry() is None, 10, what="the undo to put the null back")
        rig.wait_probe("[Config.files.vimKeys, Config.files.preview]", [False, True], 10)
    finally:
        rig.probe("(() => { const o = %s; if (o) o.destroy(); return true; })()" % BOOK)
        _put_back(rig, text)


def check_bar_sizes_go_with_the_side(rig):
    """The bar moved on a machine whose entry holds bar.side: the size it
    stood at on the edge it left (bar.sideSizes) and the one put back on
    the edge it comes to are written into the entry too, so the shared
    sizes, and so another machine's bar, stay as they were."""
    text = _text(rig)
    base = json.loads(text)
    try:
        doc = _with_hosts(base, {HOST: {"bar": {"side": "left"}}}, bar__side="left", bar__width=52, bar__height=44,
                          bar__sideSizes={"left": 0, "right": 0, "top": 50, "bottom": 0})
        _write(rig, doc)
        rig.wait_probe("[Config.bar.side, Config.bar.width, Config.bar.height, Config.bar.sideSizes.top]", ["left", 52, 44, 50], 10)
        shared = json.loads(_text(rig))["bar"]
        assert rig.probe("ShellJson.put('bar.side', 'top')") == ""
        rig.wait_probe("[Config.bar.side, Config.bar.height]", ["top", 50], 10)

        def entry():
            return json.loads(_text(rig))["hosts"][HOST]["bar"]
        rig.wait_for(lambda: entry().get("sideSizes", {}).get("left") == 52, 10,
                     what="the left edge's width to be kept in the entry (it has %r)" % (entry(),))
        after = json.loads(_text(rig))
        assert entry() == {"side": "top", "sideSizes": {"left": 52}, "height": 50}, "the entry is %r" % entry()
        assert after["bar"] == shared, "the bar's move on this machine changed the shared bar: %r" % {k: v for k, v in after["bar"].items() if shared.get(k) != v}
        # and back, so putting the file back moves nothing
        assert rig.probe("ShellJson.put('bar.side', 'left')") == ""
        rig.wait_probe("[Config.bar.side, Config.bar.width, Config.bar.sideSizes.top]", ["left", 52, 50], 10)
        assert entry()["side"] == "left" and json.loads(_text(rig))["bar"] == shared, "the bar's move back changed the shared bar"
    finally:
        _put_back(rig, text)


# shell.json as the rig writes it before the shell starts, with an entry
# for this machine: the bar on another edge than the shared one (left), a
# value and a null
FIRST = {"hosts": {HOST: {"bar": {"side": "top"}, "toasts": {"timeout": 4871}, "notifications": {"timeout": None}}},
         "notifications": {"timeout": 4870}}


@on_rig(config=FIRST)
def check_entry_applies_from_the_start(rig):
    """An entry already in shell.json when the shell starts is in force from
    its first frame: the bar comes up on the entry's edge, never standing
    on the shared one first (ShellJson would then have kept that edge's
    size, writing to the file), and the entry's keys hold."""
    assert rig.probe("[Config.bar.side, Config.toasts.timeout, Config.notifications.timeout]") == \
        ["top", 4871, rig.probe("Config.defaultOf('notifications.timeout')")], \
        rig.probe("[Config.bar.side, Config.toasts.timeout, Config.notifications.timeout]")
    assert rig.probe("Tokens.bar.horizontal") is True, "the bar is not along the top"
    doc = json.loads(_text(rig))
    assert doc["hosts"][HOST] == FIRST["hosts"][HOST], "the shell wrote to this machine's entry as it came up: %r" % doc["hosts"][HOST]
    assert set(doc["bar"]["sideSizes"].values()) == {0}, "the bar stood on the shared edge first: its size there was kept (%r)" % doc["bar"]["sideSizes"]
    errors = rig.log_errors()
    assert not errors, errors
