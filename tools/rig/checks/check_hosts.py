# tools/rig/checks/check_hosts.py
"""A machine's own settings (the `hosts` key of shell.json, config/Config.qml):
its entry is laid over the rest on that machine only, followed live, never
moving a key it does not touch, and a change of a key it holds (ShellJson,
the settings window's Store) is written into it while the rest stay shared."""

import json
import os

from rig import SAFETY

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
